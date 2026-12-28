#!/usr/bin/env python3
"""MapleHome usage dashboard and alerts, for the Firebase free (Spark) plan.

    python3 scripts/usage-dashboard.py            # refresh the page, notify if needed
    python3 scripts/usage-dashboard.py --open     # ...and open it in the browser
    python3 scripts/usage-dashboard.py --no-notify
    python3 scripts/usage-dashboard.py --test-notify   # send one sample notification
    python3 scripts/usage-dashboard.py --stale         # list abandoned households
    python3 scripts/usage-dashboard.py --stale --delete  # ...and delete them, after you confirm

Reads Cloud Monitoring metrics and a few Firestore counts with the Firebase
CLI's own login (the same one `firebase deploy` uses; nothing new to set up),
then writes a self-contained page to

    ~/Library/Application Support/HouseholdApp/dashboard/index.html

That folder is outside the repo on purpose: the page holds project data. The
page reloads itself every 15 minutes, and launchd regenerates it hourly
(scripts/com.householdapp.usage-dashboard.plist, installed with
`scripts/install-refresh-agent.sh com.householdapp.usage-dashboard`).

Alerts are macOS notifications, sent when a check reaches Warning or
Critical. Each check notifies once per level per day (Pacific time, the
quota day), and again only if it gets worse. Thresholds are in THRESHOLDS.

Read-only (except --stale --delete). It costs a handful of Firestore reads
per run (two count queries and one document), well under 100 a day when run
hourly, plus the stale check once a day (see STALE_*).

Stale households: Firestore has no "last opened", but each member's Auth
account has lastRefreshAt, which moves about hourly while the app is open.
A guest who deletes the app never comes back, so it stops for good. See
stale_report() for the rules. Only --delete changes anything, and it asks
first; signed-in households are never deleted, only listed for review.
"""
import datetime
import json
import math
import os
import plistlib
import shutil
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from zoneinfo import ZoneInfo

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
cfg = plistlib.load(open(os.path.join(REPO, "HouseholdApp/GoogleService-Info.plist"), "rb"))
PROJECT = cfg["PROJECT_ID"]
DOCS = f"https://firestore.googleapis.com/v1/projects/{PROJECT}/databases/(default)/documents"
OUT_DIR = os.path.expanduser("~/Library/Application Support/HouseholdApp/dashboard")
STATE_PATH = os.path.join(OUT_DIR, "state.json")
PT = ZoneInfo("America/Los_Angeles")  # the free-plan quota resets at midnight Pacific
DAYS = 30

# Free-plan (Spark) daily limits, and the project's own photo cap (PhotoStore.projectCap).
LIMITS = {"reads": 50_000, "writes": 20_000, "deletes": 20_000,
          "storage": 1 << 30, "photos": 2_000}

# key: (label, warning at, critical at). Normal use is ~100 writes and
# ~1,000 reads a day; one rules-test run adds ~90 refused requests and 2 guests.
THRESHOLDS = {
    "writes":     ("Writes today", 2_000, 10_000),
    "reads":      ("Reads today", 25_000, 40_000),
    "deletes":    ("Deletes today", 5_000, 15_000),
    "storage":    ("Stored data", 700 * 1024 * 1024, 900 * 1024 * 1024),
    "photos":     ("Photos", 1_600, 1_900),
    "refused":    ("Refused requests today", 300, 1_000),
    "guests":     ("Active guest accounts today", 30, 150),
    "households": ("Households created in 24 h", 10, 50),
}

# Abandoned households (stale_report). Days since any member was last active.
STALE_GUEST_DAYS = 180   # only guests, none active this long -> delete
STALE_EMPTY_DAYS = 90    # only guests, nothing but default categories -> delete
STALE_REVIEW_DAYS = 180  # has a signed-in member, none active this long -> review only
SUBCOLLECTIONS = ["chores", "categories", "completions", "shoppingItems", "meals", "savedMeals",
                  "trips", "packingItems", "gardenPlants", "wishes", "upkeepItems",
                  "serviceRecords", "housePlants", "plantCare", "photos"]
CONTENT = [c for c in SUBCOLLECTIONS if c not in ("categories", "completions")]


# ---------------------------------------------------------------- access

def admin_token():
    """(token, None) or (None, reason). The Firebase CLI's access token,
    refreshed by running a CLI command. A refresh fails when the Mac is
    offline, e.g. launchd running an overdue job during a brief dark wake,
    which is not the same as being logged out."""
    path = os.path.expanduser("~/.config/configstore/firebase-tools.json")
    cli = shutil.which("firebase") or "/opt/homebrew/bin/firebase"
    logged_in = False
    for attempt in range(2):
        try:
            tokens = json.load(open(path))["tokens"]
            logged_in = bool(tokens.get("refresh_token"))
            if tokens.get("expires_at", 0) / 1000 > time.time() + 120:
                return tokens["access_token"], None
        except (OSError, KeyError, ValueError):
            pass
        if attempt == 0 and logged_in:
            try:
                subprocess.run([cli, "projects:list"], capture_output=True, timeout=90)
            except (OSError, subprocess.SubprocessError):
                break
    if not logged_in:
        return None, "The Firebase CLI isn't logged in, so no metrics could be read. Run `firebase login`."
    return None, "Couldn't refresh the Firebase login (offline?). It will try again next hour."


TOKEN = None


def call(url, body=None, method=None):
    headers = {"Authorization": "Bearer " + TOKEN, "Content-Type": "application/json"}
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(url, data=data, headers=headers, method=method)
    with urllib.request.urlopen(req, timeout=60) as resp:
        return json.loads(resp.read() or b"{}")


def iso(t):
    return t.astimezone(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def parse_time(s):
    return datetime.datetime.strptime(s[:19], "%Y-%m-%dT%H:%M:%S").replace(tzinfo=datetime.timezone.utc)


def series(metric, start, end, period, aligner="ALIGN_SUM", group=None):
    """{label value or '': {window end (UTC datetime): number}}. Some metrics come
    back once per monitored-resource type; those copies are merged by max."""
    params = {
        "filter": f'metric.type="{metric}"',
        "interval.startTime": iso(start), "interval.endTime": iso(end),
        "aggregation.alignmentPeriod": f"{int(period)}s",
        "aggregation.perSeriesAligner": aligner,
        "aggregation.crossSeriesReducer": "REDUCE_SUM",
    }
    if group:
        params["aggregation.groupByFields"] = f"metric.label.{group}"
    out, token = {}, None
    while True:
        if token:
            params["pageToken"] = token
        data = call(f"https://monitoring.googleapis.com/v3/projects/{PROJECT}/timeSeries?"
                    + urllib.parse.urlencode(params))
        for ts in data.get("timeSeries", []):
            key = ts["metric"].get("labels", {}).get(group, "") if group else ""
            points = out.setdefault(key, {})
            for p in ts.get("points", []):
                v = p["value"]
                n = float(v.get("int64Value", v.get("doubleValue", 0)))
                t = parse_time(p["interval"]["endTime"])
                points[t] = max(points.get(t, 0), n)
        token = data.get("nextPageToken")
        if not token:
            return out


def count(collection, field=None):
    """Firestore aggregation: number of documents, or the sum of a field."""
    agg = {"alias": "n", "sum": {"field": {"fieldPath": field}}} if field else {"alias": "n", "count": {}}
    rows = call(f"{DOCS}:runAggregationQuery", {"structuredAggregationQuery": {
        "structuredQuery": {"from": [{"collectionId": collection}]}, "aggregations": [agg]}})
    v = rows[0]["result"]["aggregateFields"]["n"]
    return int(float(v.get("integerValue", v.get("doubleValue", 0))))


# ---------------------------------------------------------------- collect

def collect():
    now = datetime.datetime.now(datetime.timezone.utc)
    today = now.astimezone(PT).date()
    midnight = datetime.datetime.combine(today, datetime.time(), PT)
    since_midnight = max(60, math.ceil((now - midnight).total_seconds()))
    hour = now.replace(minute=0, second=0, microsecond=0)        # last complete hour ends here
    start = datetime.datetime.combine(today - datetime.timedelta(days=DAYS - 1), datetime.time(), PT)
    day_keys = [(today - datetime.timedelta(days=i)).isoformat() for i in range(DAYS - 1, -1, -1)]

    def day_of(t):  # hourly window ending at t belongs to the Pacific day it started in
        return (t - datetime.timedelta(seconds=1)).astimezone(PT).date().isoformat()

    def daily(metric, aligner="ALIGN_SUM", group=None, combine=sum):
        """Per Pacific day for the last DAYS days; today exactly since midnight."""
        hourly = series(metric, start, hour, 3600, aligner, group)
        now_pts = series(metric, now - datetime.timedelta(seconds=since_midnight), now,
                         since_midnight, aligner, group)
        result = {}
        for key in set(hourly) | set(now_pts):
            buckets = {d: [] for d in day_keys}
            for t, v in hourly.get(key, {}).items():
                d = day_of(t)
                if d in buckets and d != day_keys[-1]:
                    buckets[d].append(v)
            buckets[day_keys[-1]] = list(now_pts.get(key, {}).values())
            result[key] = [combine(buckets[d]) if buckets[d] else 0 for d in day_keys]
        return result, hourly

    fs = "firestore.googleapis.com/"
    writes, writes_hourly = daily(fs + "document/write_count")
    reads, reads_hourly = daily(fs + "document/read_count")
    deletes, _ = daily(fs + "document/delete_count")
    rules, _ = daily(fs + "rules/evaluation_count", group="result")
    # Daily active users (a sign-in or token refresh, counted once per day),
    # split guest / signed in. Fresh installs and scripted sign-ups are guests.
    signins, _ = daily("identitytoolkit.googleapis.com/usage/daily_new_signin_count", group="is_anon")
    appcheck, _ = daily("firebaseappcheck.googleapis.com/services/verdict_count", group="result")

    def latest(metric):
        pts = series(metric, now - datetime.timedelta(hours=6), now, 3600, "ALIGN_MAX").get("", {})
        return pts[max(pts)] if pts else None

    storage = latest(fs + "storage/data_and_index_storage_bytes")
    listeners = latest(fs + "network/snapshot_listeners")

    def flat(d):
        return d.get("", [0] * DAYS)

    hours = []
    w, r = writes_hourly.get("", {}), reads_hourly.get("", {})
    for i in range(48, 0, -1):
        t = hour - datetime.timedelta(hours=i - 1)
        hours.append({"t": t.astimezone(PT).strftime("%a %-I %p"), "end": iso(t),
                      "writes": w.get(t, 0), "reads": r.get(t, 0)})

    refused = [a + b for a, b in zip(rules.get("DENY", [0] * DAYS), rules.get("ERROR", [0] * DAYS))]
    photo_doc = call(f"{DOCS}/meta/photoUsage")
    photos = int(photo_doc.get("fields", {}).get("count", {}).get("integerValue", 0))

    return {
        "generated": now.astimezone(PT).strftime("%a %b %-d, %-I:%M %p") + " Pacific",
        "generatedLocal": now.astimezone().strftime("%a %b %-d, %-I:%M %p"),
        "generatedIso": iso(now),
        "days": day_keys,
        "writes": flat(writes), "reads": flat(reads), "deletes": flat(deletes),
        "refused": refused, "allowed": rules.get("ALLOW", [0] * DAYS),
        "signinsGuest": signins.get("true", [0] * DAYS),
        "signinsLinked": signins.get("false", [0] * DAYS),
        "appcheck": {k: v for k, v in sorted(appcheck.items()) if any(v)},
        "hours": hours,
        "storage": storage, "listeners": listeners, "photos": photos,
        "households": count("households"),
        "householdsCreated": count("accountUsage", "households"),
        "countedAccounts": count("accountUsage"),
        "limits": LIMITS,
    }


# ---------------------------------------------------------------- stale households

def list_all(path):
    out, token = [], None
    while True:
        url = f"{DOCS}/{path}?pageSize=300" + (f"&pageToken={token}" if token else "")
        data = call(url)
        out += data.get("documents", [])
        token = data.get("nextPageToken")
        if not token:
            return out


def count_in(household_id, collection):
    rows = call(f"{DOCS}/households/{household_id}:runAggregationQuery", {"structuredAggregationQuery": {
        "structuredQuery": {"from": [{"collectionId": collection}]},
        "aggregations": [{"alias": "n", "count": {}}]}})
    return int(rows[0]["result"]["aggregateFields"]["n"]["integerValue"])


def auth_users(uids):
    """{uid: (is signed in, last active epoch seconds)} for accounts that exist."""
    out, uids = {}, list(uids)
    for i in range(0, len(uids), 100):
        found = call(f"https://identitytoolkit.googleapis.com/v1/projects/{PROJECT}/accounts:lookup",
                     {"localId": uids[i:i + 100]}).get("users", [])
        for u in found:
            last = int(u.get("lastLoginAt", 0)) / 1000
            if u.get("lastRefreshAt"):
                last = max(last, parse_time(u["lastRefreshAt"]).timestamp())
            out[u["localId"]] = (bool(u.get("providerUserInfo")), last)
    return out


def stale_report():
    """Every household with a verdict: delete, review or active.

    delete: nobody can reach it (no members, or every member's account is
            gone); or only guests and none active for STALE_GUEST_DAYS; or
            only guests, none active for STALE_EMPTY_DAYS, and nothing in
            it but the default categories.
    review: a signed-in member, but nobody active for STALE_REVIEW_DAYS.
            Never deleted here: they can come back on a new phone.
    Items are only counted for households already inactive 90+ days, so
    the daily check stays cheap as households grow."""
    homes = list_all("households")
    members = {d["name"].split("/")[-1]: [v["stringValue"] for v in
               d["fields"].get("memberIds", {}).get("arrayValue", {}).get("values", [])] for d in homes}
    users = auth_users({u for m in members.values() for u in m})
    now, rows = time.time(), []
    for hid, uids in members.items():
        known = [users[u] for u in uids if u in users]
        signed_in = sum(1 for s, _ in known if s)
        idle = (now - max(t for _, t in known)) / 86400 if known else None
        items = None
        if idle is None or idle >= min(STALE_EMPTY_DAYS, STALE_GUEST_DAYS):
            items = sum(count_in(hid, c) for c in CONTENT)
        if not known:
            verdict, why = "delete", "no member account left"
        elif signed_in:
            verdict, why = (("review", f"signed-in, nobody active {STALE_REVIEW_DAYS}+ days")
                            if idle >= STALE_REVIEW_DAYS else ("active", ""))
        elif idle >= STALE_GUEST_DAYS:
            verdict, why = "delete", f"guests only, nobody active {STALE_GUEST_DAYS}+ days"
        elif idle >= STALE_EMPTY_DAYS and items == 0:
            verdict, why = "delete", f"guests only, empty, nobody active {STALE_EMPTY_DAYS}+ days"
        else:
            verdict, why = "active", ""
        rows.append({"id": hid, "members": len(uids), "accounts": len(known), "signedIn": signed_in,
                     "idleDays": idle, "items": items, "verdict": verdict, "why": why})
    return rows


def delete_household(hid):
    """Everything under it, its invites, then the household. Photos go one at
    a time with the project photo counter stepped down in the same commit,
    the way the app does it, so the 2,000 cap stays right."""
    commit = f"https://firestore.googleapis.com/v1/projects/{PROJECT}/databases/(default)/documents:commit"
    counter = f"projects/{PROJECT}/databases/(default)/documents/meta/photoUsage"
    deleted = 0
    for coll in SUBCOLLECTIONS:
        for doc in list_all(f"households/{hid}/{coll}"):
            writes = [{"delete": doc["name"]}]
            if coll == "photos":
                writes.append({"transform": {"document": counter, "fieldTransforms": [
                    {"fieldPath": "count", "increment": {"integerValue": "-1"}}]}})
            call(commit, {"writes": writes})
            deleted += 1
    # The household's own photo counter (the app deletes it with the household).
    call(f"{DOCS}/households/{hid}/photoUsage/count", method="DELETE")
    invites = call(f"{DOCS}:runQuery", {"structuredQuery": {"from": [{"collectionId": "invites"}], "where": {
        "fieldFilter": {"field": {"fieldPath": "householdId"}, "op": "EQUAL", "value": {"stringValue": hid}}}}})
    for r in invites:
        if "document" in r:
            call("https://firestore.googleapis.com/v1/" + r["document"]["name"], method="DELETE")
    call(f"{DOCS}/households/{hid}", method="DELETE")
    return deleted


def stale_summary(rows):
    return {"day": datetime.datetime.now(PT).date().isoformat(),
            "delete": sum(r["verdict"] == "delete" for r in rows),
            "review": sum(r["verdict"] == "review" for r in rows), "total": len(rows)}


def run_stale(delete, state):
    rows = stale_report()
    state["stale"] = stale_summary(rows)
    order = {"delete": 0, "review": 1, "active": 2}
    print(f"{len(rows)} households. Rules: guests only + nobody active {STALE_GUEST_DAYS} days, or "
          f"guests only + empty + {STALE_EMPTY_DAYS} days -> delete; signed-in + {STALE_REVIEW_DAYS} days -> review.\n")
    print(f"{'verdict':8} {'household':10} {'members':>7} {'signed in':>9} {'idle days':>9} {'items':>5}  why")
    for r in sorted(rows, key=lambda r: (order[r["verdict"]], -(r["idleDays"] or 1e9))):
        idle = "never" if r["idleDays"] is None else f"{r['idleDays']:.0f}"
        items = "-" if r["items"] is None else r["items"]
        print(f"{r['verdict']:8} {r['id'][:8]:10} {r['members']:>7} {r['signedIn']:>9} {idle:>9} {items:>5}  {r['why']}")
    doomed = [r for r in rows if r["verdict"] == "delete"]
    if not delete:
        print(f"\n{len(doomed)} to delete, {state['stale']['review']} to review. Nothing was changed."
              + (" Run with --delete to remove them." if doomed else ""))
        return
    if not doomed:
        print("\nNothing to delete.")
        return
    if not sys.stdin.isatty():
        sys.exit("\n--delete asks for confirmation, so it has to be run in a terminal.")
    answer = input(f"\nPermanently delete these {len(doomed)} households and everything in them? "
                   f"Type 'delete {len(doomed)}' to confirm: ")
    if answer.strip() != f"delete {len(doomed)}":
        print("Not confirmed. Nothing was deleted.")
        return
    for r in doomed:
        n = delete_household(r["id"])
        print(f"deleted {r['id'][:8]} ({n} documents)")
    state["stale"] = stale_summary(stale_report())
    print("Done. Guest sign-in accounts are left as they are; without a household they reach nothing.")


# ---------------------------------------------------------------- alerts

def level_of(key, value):
    _, warn, crit = THRESHOLDS[key]
    if value is None:
        return "ok"
    return "critical" if value >= crit else "warning" if value >= warn else "ok"


def human(key, v):
    if v is None:
        return "no data"
    if key == "storage":
        return f"{v / 1024 / 1024:,.{0 if v >= 100 * 1024 * 1024 else 1}f} MB"
    return f"{int(v):,}"


def checks(data, state):
    # Households created in the last 24 h, from the counters' running total
    # (they never go down, unlike the household count).
    hist = state.get("history", [])
    cutoff = time.time() - 24 * 3600
    older = [h for h in hist if h["t"] <= cutoff]
    base = (older[-1] if older else (hist[0] if hist else None))
    created_24h = max(0, data["householdsCreated"] - base["created"]) if base else 0
    data["householdsCreated24h"] = created_24h
    data["historySince"] = (datetime.datetime.fromtimestamp(base["t"]).strftime("%b %-d, %-I %p")
                            if base else None)
    values = {
        "writes": data["writes"][-1], "reads": data["reads"][-1], "deletes": data["deletes"][-1],
        "storage": data["storage"], "photos": data["photos"], "refused": data["refused"][-1],
        "guests": data["signinsGuest"][-1],
        "households": created_24h,
    }
    out = []
    for key, (label, warn, crit) in THRESHOLDS.items():
        v = values[key]
        out.append({"key": key, "label": label, "value": human(key, v),
                    "level": level_of(key, v),
                    "rule": f"warning at {human(key, warn)}, critical at {human(key, crit)}"})
    return out


def notify(title, body):
    script = ['-e', 'on run argv', '-e',
              'display notification (item 2 of argv) with title (item 1 of argv) sound name "Funk"',
              '-e', 'end run']
    subprocess.run(["osascript", *script, title, body], capture_output=True)


def send_alerts(results, state, enabled):
    today = datetime.datetime.now(PT).date().isoformat()
    sent = state.setdefault("alerted", {})
    rank = {"ok": 0, "warning": 1, "critical": 2}
    for c in results:
        if c["level"] == "ok":
            continue
        prev = sent.get(c["key"], "")
        prev_day, _, prev_level = prev.partition(":")
        if prev_day == today and rank.get(prev_level, 0) >= rank[c["level"]]:
            continue
        if enabled:
            notify(f"MapleHome: {c['label']} — {c['level'].title()}",
                   f"{c['value']} ({c['rule']}). Open the usage dashboard for details.")
        sent[c["key"]] = f"{today}:{c['level']}"


# ---------------------------------------------------------------- output

def write_page(data, results, error=None):
    payload = json.dumps({"data": data, "checks": results, "error": error}).replace("</", "<\\/")
    page = PAGE.replace("/*DATA*/null", payload)
    tmp = os.path.join(OUT_DIR, "index.html.tmp")
    with open(tmp, "w") as f:
        f.write(page)
    os.replace(tmp, os.path.join(OUT_DIR, "index.html"))


def main():
    global TOKEN
    args = set(sys.argv[1:])
    os.makedirs(OUT_DIR, exist_ok=True)
    if "--test-notify" in args:
        notify("MapleHome: test alert", "Usage alerts will look like this.")
        print("Sent a test notification.")
        return
    try:
        state = json.load(open(STATE_PATH))
    except (OSError, ValueError):
        state = {}

    TOKEN, error = admin_token()
    if "--stale" in args:
        if not TOKEN:
            sys.exit(error)
        run_stale("--delete" in args, state)
        tmp = STATE_PATH + ".tmp"
        json.dump(state, open(tmp, "w"))
        os.replace(tmp, STATE_PATH)
        return
    data = None
    if TOKEN:
        try:
            data = collect()
        except (urllib.error.URLError, KeyError, ValueError, OSError) as err:
            error = f"Couldn't read the metrics: {err}"

    if error:
        results = []
        old = state.get("last")
        today = datetime.datetime.now(PT).date().isoformat()
        # One failed run is usually the Mac being offline for a moment (a
        # dark wake); only notify once it has failed 3 runs in a row.
        state["failStreak"] = state.get("failStreak", 0) + 1
        if (state["failStreak"] >= 3 and state.get("errorDay") != today
                and "--no-notify" not in args):
            notify("MapleHome: usage dashboard can't update", error)
            state["errorDay"] = today
        write_page(old["data"] if old else None, old["checks"] if old else [], error)
        print(datetime.datetime.now().strftime("%a %b %-d, %-I:%M %p") + ": " + error, file=sys.stderr)
    else:
        today = datetime.datetime.now(PT).date().isoformat()
        if state.get("stale", {}).get("day") != today:
            try:
                state["stale"] = stale_summary(stale_report())
            except (urllib.error.URLError, KeyError, ValueError, OSError):
                pass
        data["stale"] = state.get("stale")
        results = checks(data, state)
        send_alerts(results, state, "--no-notify" not in args)
        hist = state.setdefault("history", [])
        hist.append({"t": time.time(), "households": data["households"],
                     "created": data["householdsCreated"], "photos": data["photos"]})
        state["history"] = [h for h in hist if h["t"] > time.time() - 60 * 86400]
        state["last"] = {"data": data, "checks": results}
        state.pop("errorDay", None)
        state.pop("failStreak", None)
        write_page(data, results)
        bad = [c for c in results if c["level"] != "ok"]
        print(f"{data['generatedLocal']}: writes {data['writes'][-1]:,.0f}, reads {data['reads'][-1]:,.0f}, "
              f"{len(bad)} alert(s)" + (": " + ", ".join(c["label"] for c in bad) if bad else ""))

    tmp = STATE_PATH + ".tmp"
    json.dump(state, open(tmp, "w"))
    os.replace(tmp, STATE_PATH)
    if "--open" in args:
        subprocess.run(["open", os.path.join(OUT_DIR, "index.html")])


PAGE = r"""<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta http-equiv="refresh" content="900">
<title>MapleHome usage</title>
<style>
:root {
  color-scheme: light;
  --page: #f9f9f9; --surface: #ffffff;
  --ink: #191919; --ink-2: #666666;
  --grid: #e7e7e7; --axis: #c2c2c2;
  --border: rgba(11,11,11,0.10);
  --s1: #257de0; --s2: #f47230;
  --ok: #0aac23; --warn: #fbb315; --crit: #dc3c3d;
}
@media (prefers-color-scheme: dark) {
  :root {
    color-scheme: dark;
    --page: #0b0b0b; --surface: #191919;
    --ink: #efefef; --ink-2: #9c9c9c;
    --grid: #303030; --axis: #474747;
    --border: rgba(255,255,255,0.10);
    --s1: #338ced; --s2: #e76624;
  }
}
* { box-sizing: border-box; }
body { margin: 0; background: var(--page); color: var(--ink);
  font: 14px/1.45 system-ui, -apple-system, "Segoe UI", sans-serif; }
main { max-width: 1120px; margin: 0 auto; padding: 28px 20px 48px; }
h1 { font-size: 22px; margin: 0; font-weight: 600; }
h2 { font-size: 15px; margin: 0 0 2px; font-weight: 600; }
.sub { color: var(--ink-2); font-size: 13px; margin: 0; }
header { display: flex; justify-content: space-between; align-items: baseline; flex-wrap: wrap; gap: 8px; margin-bottom: 20px; }
section { margin-top: 28px; }
.section-title { font-size: 13px; font-weight: 600; color: var(--ink-2); text-transform: uppercase; letter-spacing: .04em; margin: 0 0 10px; }
.grid { display: grid; gap: 12px; }
.g-status { grid-template-columns: repeat(auto-fill, minmax(250px, 1fr)); }
.g-tiles { grid-template-columns: repeat(auto-fill, minmax(170px, 1fr)); }
.g-charts { grid-template-columns: repeat(auto-fill, minmax(340px, 1fr)); }
.card { background: var(--surface); border: 1px solid var(--border); border-radius: 12px; padding: 14px 16px; }
.banner { border-radius: 12px; padding: 12px 16px; background: var(--surface); border: 1px solid var(--border);
  display: flex; gap: 10px; align-items: flex-start; margin-bottom: 4px; }
.check { display: flex; gap: 10px; align-items: flex-start; }
.icon { flex: none; width: 22px; height: 22px; border-radius: 50%; display: grid; place-items: center;
  color: #fff; font-size: 13px; font-weight: 700; margin-top: 1px; }
.icon.ok { background: var(--ok); } .icon.warning { background: var(--warn); color: #0b0b0b; } .icon.critical { background: var(--crit); }
.check .name { font-weight: 600; }
.check .lvl { color: var(--ink-2); font-size: 12px; }
.value-line { font-size: 13px; }
.meter-row { display: flex; justify-content: space-between; align-items: baseline; gap: 8px; }
.meter-val { font-size: 20px; font-weight: 600; }
.track { height: 8px; border-radius: 4px; margin: 8px 0 6px; overflow: hidden; }
.fill { height: 100%; border-radius: 4px; }
.tile .label { color: var(--ink-2); font-size: 13px; }
.tile .val { font-size: 26px; font-weight: 600; margin-top: 2px; }
.tile .note { color: var(--ink-2); font-size: 12px; }
.chart { position: relative; margin-top: 10px; }
svg text { font-size: 11px; fill: var(--ink-2); font-variant-numeric: tabular-nums; }
.legend { display: flex; gap: 14px; color: var(--ink-2); font-size: 12px; margin-top: 6px; flex-wrap: wrap; }
.legend span { display: inline-flex; align-items: center; gap: 6px; }
.legend i { width: 10px; height: 10px; border-radius: 2px; display: inline-block; }
details { margin-top: 8px; font-size: 12px; color: var(--ink-2); }
details summary { cursor: pointer; }
table { border-collapse: collapse; width: 100%; margin-top: 6px; font-variant-numeric: tabular-nums; }
th, td { text-align: right; padding: 2px 6px; border-bottom: 1px solid var(--grid); color: var(--ink); }
th:first-child, td:first-child { text-align: left; }
th { color: var(--ink-2); font-weight: 600; }
.tip { position: fixed; pointer-events: none; background: var(--surface); border: 1px solid var(--border);
  border-radius: 8px; padding: 8px 10px; font-size: 12px; box-shadow: 0 4px 16px rgba(0,0,0,.12);
  display: none; z-index: 10; min-width: 120px; }
.tip .when { color: var(--ink-2); margin-bottom: 4px; }
.tip .row { display: flex; align-items: center; gap: 6px; }
.tip .row b { font-weight: 600; color: var(--ink); }
.tip .row span { color: var(--ink-2); }
.tip .key { width: 12px; height: 2px; border-radius: 1px; display: inline-block; }
.empty { color: var(--ink-2); font-size: 13px; padding: 24px 0; }
footer { margin-top: 32px; color: var(--ink-2); font-size: 12px; }
footer code { font-size: 12px; }
</style>
</head>
<body>
<main id="app"></main>
<div class="tip" id="tip" role="status"></div>
<script id="payload" type="application/json">/*DATA*/null</script>
<script>
(() => {
const P = JSON.parse(document.getElementById('payload').textContent);
const D = P.data, app = document.getElementById('app'), tip = document.getElementById('tip');
const el = (tag, cls, text) => { const e = document.createElement(tag); if (cls) e.className = cls; if (text != null) e.textContent = text; return e; };
const svgEl = (tag, attrs) => { const e = document.createElementNS('http://www.w3.org/2000/svg', tag); for (const k in attrs) e.setAttribute(k, attrs[k]); return e; };
const fmt = n => n == null ? '—' : Math.round(n).toLocaleString();
const compact = n => n >= 10000 ? (n / 1000).toLocaleString(undefined, {maximumFractionDigits: 1}) + 'K' : Math.round(n).toLocaleString();
const mb = b => b == null ? '—' : (b / 1048576).toLocaleString(undefined, {maximumFractionDigits: 1}) + ' MB';
const dayLabel = iso => { const [y, m, d] = iso.split('-').map(Number); return new Date(y, m - 1, d).toLocaleDateString(undefined, {month: 'short', day: 'numeric'}); };
const css = v => getComputedStyle(document.documentElement).getPropertyValue(v).trim();
const LEVEL = {ok: ['✓', 'OK'], warning: ['!', 'Warning'], critical: ['×', 'Critical']};

// Top of a 4-tick axis whose tick step is 1, 2 or 5 x 10^k (clean labels).
function niceMax(v) {
  const raw = Math.max(v, 4) / 4, p = Math.pow(10, Math.floor(Math.log10(raw))), f = raw / p;
  return 4 * (f <= 1 ? 1 : f <= 2 ? 2 : f <= 5 ? 5 : 10) * p;
}

function showTip(evt, when, rows) {
  tip.replaceChildren(el('div', 'when', when));
  for (const r of rows) {
    const row = el('div', 'row');
    if (r.color) { const k = el('i', 'key'); k.style.background = r.color; row.append(k); }
    row.append(el('b', null, r.value), el('span', null, r.name));
    tip.append(row);
  }
  tip.style.display = 'block';
  const w = tip.offsetWidth, h = tip.offsetHeight;
  let x = evt.clientX + 14, y = evt.clientY - h - 10;
  if (x + w > innerWidth - 8) x = evt.clientX - w - 14;
  if (y < 8) y = evt.clientY + 16;
  tip.style.left = x + 'px'; tip.style.top = y + 'px';
}
const hideTip = () => { tip.style.display = 'none'; };

function table(head, rows) {
  const d = el('details'); d.append(el('summary', null, 'Show as table'));
  const t = el('table'), tr = el('tr');
  head.forEach(h => tr.append(el('th', null, h))); t.append(tr);
  rows.forEach(r => { const row = el('tr'); r.forEach(c => row.append(el('td', null, c))); t.append(row); });
  d.append(t); return d;
}

function axes(svg, W, H, m, max) {
  for (let i = 0; i <= 4; i++) {
    const v = max * i / 4, y = H - m.b - (H - m.t - m.b) * i / 4;
    svg.append(svgEl('line', {x1: m.l, x2: W - m.r, y1: y, y2: y, stroke: i ? css('--grid') : css('--axis'), 'stroke-width': 1}));
    const t = svgEl('text', {x: m.l - 6, y: y + 4, 'text-anchor': 'end'}); t.textContent = compact(v); svg.append(t);
  }
}

function roundedTop(x, y, w, h, r) {
  r = Math.min(r, h, w / 2);
  return `M${x},${y + h}V${y + r}Q${x},${y} ${x + r},${y}H${x + w - r}Q${x + w},${y} ${x + w},${y + r}V${y + h}Z`;
}

// Daily columns. series: [{name, color var, values}]; >1 series stacks.
function columns(box, series, labels) {
  const draw = () => {
    box.replaceChildren();
    const W = Math.max(280, box.clientWidth), H = 170, m = {t: 8, r: 6, b: 22, l: 40};
    const n = labels.length, totals = labels.map((_, i) => series.reduce((s, se) => s + se.values[i], 0));
    const max = niceMax(Math.max(...totals));
    const svg = svgEl('svg', {width: W, height: H, role: 'img', 'aria-label': series.map(s => s.name).join(' and ') + ' per day'});
    axes(svg, W, H, m, max);
    const band = (W - m.l - m.r) / n, bw = Math.min(24, band * 0.7), ph = H - m.t - m.b;
    labels.forEach((lab, i) => {
      const x = m.l + band * i + (band - bw) / 2;
      let base = H - m.b; const g = svgEl('g', {});
      const visible = series.map(se => se.values[i]).map((v, k) => [v, k]).filter(([v]) => v > 0);
      visible.forEach(([v, k], j) => {
        let h = v / max * ph; const top = j === visible.length - 1;
        const gap = j > 0 ? 2 : 0; h = Math.max(1, h - gap);
        const y = base - gap - h;
        g.append(svgEl('path', {d: top ? roundedTop(x, y, bw, h, 4) : `M${x},${y}h${bw}v${h}h${-bw}Z`, fill: css(series[k].color)}));
        base = y;
      });
      const hit = svgEl('rect', {x: m.l + band * i, y: m.t, width: band, height: ph, fill: 'transparent'});
      hit.addEventListener('pointermove', e => { g.style.opacity = .75; showTip(e, dayLabel(lab), series.map(se => ({value: fmt(se.values[i]), name: se.name, color: series.length > 1 ? css(se.color) : null}))); });
      hit.addEventListener('pointerleave', () => { g.style.opacity = 1; hideTip(); });
      svg.append(g, hit);
      if (i % 7 === (n - 1) % 7) { const t = svgEl('text', {x: m.l + band * i + band / 2, y: H - 6, 'text-anchor': 'middle'}); t.textContent = i === n - 1 ? 'Today' : dayLabel(lab); svg.append(t); }
    });
    box.append(svg);
  };
  draw(); new ResizeObserver(draw).observe(box);
}

// Hourly line with crosshair.
function line(box, points, key, name) {
  const draw = () => {
    box.replaceChildren();
    const W = Math.max(280, box.clientWidth), H = 170, m = {t: 10, r: 46, b: 22, l: 40};
    const vals = points.map(p => p[key]), max = niceMax(Math.max(...vals)), n = vals.length;
    const svg = svgEl('svg', {width: W, height: H, role: 'img', 'aria-label': name + ' per hour, last 48 hours'});
    axes(svg, W, H, m, max);
    const X = i => m.l + (W - m.l - m.r) * i / (n - 1), Y = v => H - m.b - (H - m.t - m.b) * v / max;
    const d = vals.map((v, i) => (i ? 'L' : 'M') + X(i).toFixed(1) + ',' + Y(v).toFixed(1)).join('');
    const c = css('--s1');
    svg.append(svgEl('path', {d: d + `L${X(n - 1)},${H - m.b}L${X(0)},${H - m.b}Z`, fill: c, 'fill-opacity': .1}));
    svg.append(svgEl('path', {d, fill: 'none', stroke: c, 'stroke-width': 2, 'stroke-linejoin': 'round', 'stroke-linecap': 'round'}));
    svg.append(svgEl('circle', {cx: X(n - 1), cy: Y(vals[n - 1]), r: 4, fill: c, stroke: css('--surface'), 'stroke-width': 2}));
    const end = svgEl('text', {x: X(n - 1) + 8, y: Y(vals[n - 1]) + 4}); end.textContent = fmt(vals[n - 1]); end.style.fill = css('--ink'); svg.append(end);
    [0, 24, n - 1].forEach(i => { const t = svgEl('text', {x: X(i), y: H - 6, 'text-anchor': i === 0 ? 'start' : i === n - 1 ? 'end' : 'middle'}); t.textContent = points[i].t; svg.append(t); });
    const cross = svgEl('line', {y1: m.t, y2: H - m.b, stroke: css('--axis'), 'stroke-width': 1, visibility: 'hidden'});
    const dot = svgEl('circle', {r: 4, fill: c, stroke: css('--surface'), 'stroke-width': 2, visibility: 'hidden'});
    const hit = svgEl('rect', {x: m.l, y: m.t, width: W - m.l - m.r, height: H - m.t - m.b, fill: 'transparent'});
    hit.addEventListener('pointermove', e => {
      const r = svg.getBoundingClientRect(), i = Math.max(0, Math.min(n - 1, Math.round((e.clientX - r.left - m.l) / (W - m.l - m.r) * (n - 1))));
      cross.setAttribute('x1', X(i)); cross.setAttribute('x2', X(i)); cross.setAttribute('visibility', 'visible');
      dot.setAttribute('cx', X(i)); dot.setAttribute('cy', Y(vals[i])); dot.setAttribute('visibility', 'visible');
      showTip(e, 'Hour ending ' + points[i].t, [{value: fmt(vals[i]), name}]);
    });
    hit.addEventListener('pointerleave', () => { cross.setAttribute('visibility', 'hidden'); dot.setAttribute('visibility', 'hidden'); hideTip(); });
    svg.append(cross, dot, hit); box.append(svg);
  };
  draw(); new ResizeObserver(draw).observe(box);
}

function chartCard(parent, title, sub, build, legend, tableHead, tableRows) {
  const card = el('div', 'card'); card.append(el('h2', null, title), el('p', 'sub', sub));
  const box = el('div', 'chart'); card.append(box);
  if (legend) { const lg = el('div', 'legend'); legend.forEach(([name, v]) => { const s = el('span'), i = el('i'); i.style.background = css(v); s.append(i, document.createTextNode(name)); lg.append(s); }); card.append(lg); }
  card.append(table(tableHead, tableRows)); parent.append(card);
  requestAnimationFrame(() => build(box));
}

// ---- header
const header = el('header'), h = el('div');
h.append(el('h1', null, 'MapleHome usage'), el('p', 'sub', 'Firebase project on the free plan. Quotas reset at midnight Pacific; "today" means since then.'));
header.append(h, el('p', 'sub', D ? 'Updated ' + D.generatedLocal : 'No data yet'));
app.append(header);

if (P.error) {
  const b = el('div', 'banner'), i = el('div', 'icon warning', '!');
  const t = el('div'); t.append(el('div', 'name', 'Not up to date'), el('div', 'value-line', P.error + (D ? ' Showing the last good numbers.' : '')));
  b.append(i, t); app.append(b);
}

if (!D) { app.append(el('p', 'empty', 'Nothing to show yet.')); return; }

// ---- alerts
const s1 = el('section'); s1.append(el('h3', 'section-title', 'Alerts'));
const gs = el('div', 'grid g-status');
const order = {critical: 0, warning: 1, ok: 2};
[...P.checks].sort((a, b) => order[a.level] - order[b.level]).forEach(c => {
  const card = el('div', 'card check'), [glyph, word] = LEVEL[c.level];
  const ic = el('div', 'icon ' + c.level, glyph); ic.setAttribute('aria-hidden', 'true');
  const t = el('div'); t.append(el('div', 'name', c.label), el('div', 'value-line', c.value + ' · ' + word), el('div', 'lvl', c.rule));
  card.append(ic, t); gs.append(card);
});
s1.append(gs); app.append(s1);

// ---- today vs limits
const s2 = el('section'); s2.append(el('h3', 'section-title', 'Today vs. the free plan'));
const gm = el('div', 'grid g-tiles');
const meter = (label, value, limit, show, checkKey) => {
  const c = P.checks.find(x => x.key === checkKey), lvl = c ? c.level : 'ok';
  const card = el('div', 'card tile'); card.append(el('div', 'label', label));
  const row = el('div', 'meter-row'); row.append(el('div', 'meter-val', show(value)), el('div', 'sub', 'of ' + show(limit)));
  const color = lvl === 'critical' ? '--crit' : lvl === 'warning' ? '--warn' : '--s1';
  const track = el('div', 'track'); track.style.background = `color-mix(in srgb, ${css(color)} 18%, ${css('--surface')})`;
  const fill = el('div', 'fill'); fill.style.width = Math.min(100, Math.max(value ? 1 : 0, 100 * (value || 0) / limit)) + '%'; fill.style.background = css(color);
  track.append(fill); track.setAttribute('role', 'meter'); track.setAttribute('aria-label', label); track.setAttribute('aria-valuenow', value || 0); track.setAttribute('aria-valuemax', limit);
  card.append(row, track, el('div', 'note', ((100 * (value || 0) / limit).toFixed(1)) + '% used · ' + LEVEL[lvl][1]));
  gm.append(card);
};
const L = D.limits;
meter('Writes', D.writes.at(-1), L.writes, fmt, 'writes');
meter('Reads', D.reads.at(-1), L.reads, fmt, 'reads');
meter('Deletes', D.deletes.at(-1), L.deletes, fmt, 'deletes');
meter('Stored data', D.storage, L.storage, b => b >= 1073741824 ? '1 GiB' : mb(b), 'storage');
meter('Photos (project cap)', D.photos, L.photos, fmt, 'photos');
s2.append(gm); app.append(s2);

// ---- counts
const s3 = el('section'); s3.append(el('h3', 'section-title', 'Right now'));
const gt = el('div', 'grid g-tiles');
const tile = (label, value, note) => { const c = el('div', 'card tile'); c.append(el('div', 'label', label), el('div', 'val', value)); if (note) c.append(el('div', 'note', note)); gt.append(c); };
tile('Households', fmt(D.households), 'including empty guest ones');
tile('Households created, 24 h', fmt(D.householdsCreated24h), D.historySince ? 'since ' + D.historySince : 'counting starts now');
tile('Accounts that created one', fmt(D.countedAccounts), 'since the counter began (Dec 2026)');
tile('Live listeners', fmt(D.listeners), 'open app screens syncing now');
if (D.stale) tile('Abandoned households', fmt(D.stale.delete), D.stale.delete || D.stale.review
  ? fmt(D.stale.review) + ' to review · run usage-dashboard.py --stale' : 'checked daily; none to clean up');
tile('Active accounts today', fmt(D.signinsGuest.at(-1) + D.signinsLinked.at(-1)), fmt(D.signinsGuest.at(-1)) + ' guest, ' + fmt(D.signinsLinked.at(-1)) + ' signed in');
s3.append(gt); app.append(s3);

// ---- trends
const s4 = el('section'); s4.append(el('h3', 'section-title', 'Last 30 days'));
const gc = el('div', 'grid g-charts');
const dayRows = (...cols) => D.days.map((d, i) => [dayLabel(d), ...cols.map(c => fmt(c[i]))]).reverse();
chartCard(gc, 'Writes per hour', 'Last 48 complete hours. A runaway write loop shows up here first.',
  box => line(box, D.hours, 'writes', 'writes'), null, ['Hour ending', 'Writes'], D.hours.map(p => [p.t, fmt(p.writes)]).reverse());
chartCard(gc, 'Writes per day', `Free plan stops all writes at ${fmt(L.writes)}.`,
  box => columns(box, [{name: 'writes', color: '--s1', values: D.writes}], D.days), null, ['Day', 'Writes'], dayRows(D.writes));
chartCard(gc, 'Reads per day', `Free plan limit ${fmt(L.reads)}. Includes listener updates.`,
  box => columns(box, [{name: 'reads', color: '--s1', values: D.reads}], D.days), null, ['Day', 'Reads'], dayRows(D.reads));
chartCard(gc, 'Deletes per day', `Free plan limit ${fmt(L.deletes)}.`,
  box => columns(box, [{name: 'deletes', color: '--s1', values: D.deletes}], D.days), null, ['Day', 'Deletes'], dayRows(D.deletes));
chartCard(gc, 'Refused requests per day', 'Requests the security rules turned away. Each rules-test run adds about 90; a jump without one is worth a look.',
  box => columns(box, [{name: 'refused', color: '--s1', values: D.refused}], D.days), null, ['Day', 'Refused', 'Allowed'], dayRows(D.refused, D.allowed));
chartCard(gc, 'Active accounts per day', 'Accounts that used the app that day. Every fresh install is a new guest, and each rules-test run makes 2; a pile of guests means scripted sign-ups.',
  box => columns(box, [{name: 'guest', color: '--s1', values: D.signinsGuest}, {name: 'signed in', color: '--s2', values: D.signinsLinked}], D.days),
  [['Guest', '--s1'], ['Signed in', '--s2']], ['Day', 'Guest', 'Signed in'], dayRows(D.signinsGuest, D.signinsLinked));
const ac = Object.entries(D.appcheck);
if (ac.length) {
  const cols = ['--s1', '--s2'];
  const ser = ac.slice(0, 2).map(([k, v], i) => ({name: k.toLowerCase(), color: cols[i], values: v}));
  chartCard(gc, 'App Check verdicts per day', 'Requests checked by App Check, by result. Until enforcement is on, unverified requests are still let in.',
    box => columns(box, ser, D.days), ser.length > 1 ? ser.map(s => [s.name, s.color]) : null,
    ['Day', ...ser.map(s => s.name)], dayRows(...ser.map(s => s.values)));
}
s4.append(gc); app.append(s4);

const f = el('footer');
f.append(document.createTextNode('Made by scripts/usage-dashboard.py from Cloud Monitoring and Firestore, with the Firebase CLI login. Reloads every 15 minutes; launchd refreshes the data hourly. Metrics can lag a few minutes.'));
app.append(f);
})();
</script>
</body>
</html>
"""

if __name__ == "__main__":
    main()
