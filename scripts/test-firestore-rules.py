#!/usr/bin/env python3
"""Checks the DEPLOYED Firestore rules for households and invites.

Run from the repo root after `firebase deploy --only firestore:rules`:

    python3 scripts/test-firestore-rules.py

Self-contained: it signs up two throwaway guest accounts, creates its own
household, attacks it, then deletes the household and both accounts. It never
reads or writes any other household. Exits non-zero if any check is wrong.

Photos: it adds and deletes one photo of its own, so the project-wide photo
counter at /meta/photoUsage ends where it started. To test the 2,000 cap it
raises that counter to the cap with the Firebase CLI's admin login, tries to
add a photo, and lowers it again; both are increments, so a phone adding or
deleting a photo at the same moment is still counted correctly. The
per-household counter (cap 200) is tested on its own household only.

There is no local emulator run because that needs Java; this talks to the
real project with the app's own client key, exactly as the app does.

It also guards against the Nov 2026 outage, when a write loop used the free
plan's 20,000 daily writes and the server refused every write, so both phones
stopped syncing:
  - if the server answers 429 it stops at once and says the quota is gone,
    instead of reporting every rule as wrong;
  - it checks that the app's "nothing to publish" account write leaves no
    entry behind (the app must treat a missing entry as an empty one, or it
    writes again on every snapshot);
  - it reads the last 24 hours of write counts and fails if they are far
    above normal use. That check needs the Firebase CLI to be logged in and
    is skipped, with a note, if it isn't.

    python3 scripts/test-firestore-rules.py --usage-only     # just the write count
    python3 scripts/test-firestore-rules.py --scan-existing  # stored data vs. size limits
"""
import datetime
import json
import os
import plistlib
import secrets
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

cfg = plistlib.load(open("HouseholdApp/GoogleService-Info.plist", "rb"))
KEY, PROJECT = cfg["API_KEY"], cfg["PROJECT_ID"]
HEADERS = {"Content-Type": "application/json", "X-Ios-Bundle-Identifier": cfg["BUNDLE_ID"]}
ROOT = f"projects/{PROJECT}/databases/(default)/documents"
BASE = f"https://firestore.googleapis.com/v1/{ROOT}"
AUTH = "https://identitytoolkit.googleapis.com/v1/accounts"
ALPHABET = "ABCDEFGHJKMNPQRSTUVWXYZ23456789"


def app_check_header():
    """App Check: once enforcement is on in the Firebase console, requests
    without a token are refused, like any script would be. Set
    APPCHECK_DEBUG_TOKEN to a debug token registered in the console
    (App Check -> Apps -> Manage debug tokens) and every request carries an
    App Check token exchanged for it. Unset: no header (fine while
    enforcement is off)."""
    debug = os.environ.get("APPCHECK_DEBUG_TOKEN")
    if not debug:
        return {}
    app_id = cfg["GOOGLE_APP_ID"]
    number = app_id.split(":")[1]
    url = (f"https://firebaseappcheck.googleapis.com/v1/projects/{number}/apps/"
           f"{app_id}:exchangeDebugToken?key={KEY}")
    req = urllib.request.Request(url, data=json.dumps({"debugToken": debug}).encode(),
                                 headers={"Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req) as resp:
            return {"X-Firebase-AppCheck": json.loads(resp.read())["token"]}
    except urllib.error.HTTPError as err:
        sys.exit(f"App Check debug token was refused ({err.code}); is it registered in the console?")


HEADERS.update(app_check_header())


def call(url, body=None, token=None, method=None):
    headers = dict(HEADERS)
    if token:
        headers["Authorization"] = "Bearer " + token
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(url, data=data, headers=headers, method=method)
    try:
        with urllib.request.urlopen(req) as resp:
            return resp.status, json.loads(resp.read() or b"{}")
    except urllib.error.HTTPError as err:
        return err.code, None


# Normal use is under 100 writes a day. The free plan stops at 20,000.
WRITE_ALARM = 2000


def admin_token():
    """The Firebase CLI's access token, refreshed by running a CLI command.
    None if the CLI isn't installed or logged in."""
    path = os.path.expanduser("~/.config/configstore/firebase-tools.json")
    for attempt in range(2):
        try:
            tokens = json.load(open(path))["tokens"]
            if tokens.get("expires_at", 0) / 1000 > time.time() + 60:
                return tokens["access_token"]
        except (OSError, KeyError, ValueError):
            pass
        if attempt == 0:
            try:
                subprocess.run(["firebase", "projects:list"], capture_output=True, timeout=60)
            except (OSError, subprocess.SubprocessError):
                return None
    return None


def writes_last_24h():
    """(total, busiest hour count, busiest hour end in local time), or None."""
    token = admin_token()
    if not token:
        return None
    now = datetime.datetime.now(datetime.timezone.utc)
    query = urllib.parse.urlencode({
        "filter": 'metric.type="firestore.googleapis.com/document/write_count"',
        "interval.startTime": (now - datetime.timedelta(hours=24)).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "interval.endTime": now.strftime("%Y-%m-%dT%H:%M:%SZ"),
        "aggregation.alignmentPeriod": "3600s",
        "aggregation.perSeriesAligner": "ALIGN_SUM",
        "aggregation.crossSeriesReducer": "REDUCE_SUM",
    })
    req = urllib.request.Request(
        f"https://monitoring.googleapis.com/v3/projects/{PROJECT}/timeSeries?{query}",
        headers={"Authorization": "Bearer " + token})
    try:
        with urllib.request.urlopen(req) as resp:
            series = json.loads(resp.read()).get("timeSeries", [])
    except urllib.error.HTTPError:
        return None
    points = [(int(p["value"].get("int64Value", 0)), p["interval"]["endTime"])
              for ts in series for p in ts["points"]]
    if not points:
        return 0, 0, None
    peak, peak_end = max(points)
    end = datetime.datetime.strptime(peak_end[:19], "%Y-%m-%dT%H:%M:%S").replace(
        tzinfo=datetime.timezone.utc).astimezone()
    return sum(c for c, _ in points), peak, end.strftime("%b %d %H:%M")


def check_write_usage():
    usage = writes_last_24h()
    if usage is None:
        print("skip         write usage: Firebase CLI not logged in (run `firebase login`)")
        return True
    total, peak, when = usage
    ok = total < WRITE_ALARM
    detail = f"{total} writes in the last 24h" + (f", busiest hour {peak} ending {when}" if when else "")
    print(f"{'ok' if ok else 'WRONG':6} {'':5} write usage: {detail} (alarm at {WRITE_ALARM}, plan limit 20000/day)")
    if not ok:
        print("       Something is writing in a loop. Check for a simulator left running the app,")
        print("       and for code that writes on every snapshot (see CLAUDE.md).")
    return ok


# Mirrors the size limits in firestore.rules (txt = string length, arr = list
# length, obj = map size; "fields" = most top-level fields). Keep in step.
LIMITS = {
    "households":   {"fields": 20, "txt": {"name": 100, "inviteCode": 20, "ownerId": 200},
                     "arr": {"memberIds": 20, "memberNames": 20}, "obj": {"accounts": 25, "joinCodes": 200, "premium": 10}},
    "chores":       {"txt": {"title": 500, "notes": 20000, "categoryId": 200, "tripId": 200,
                             "upkeepItemId": 200},
                     "arr": {"completedByMembers": 50, "supplies": 50}},
    "categories":   {"txt": {"name": 200, "colorHex": 20, "iconName": 100}},
    "completions":  {"txt": {"choreId": 200}},
    "shoppingItems": {"txt": {"name": 500, "quantity": 200, "store": 200, "itemType": 200,
                              "notes": 20000, "mealId": 200, "mealName": 500, "upkeepItemId": 200}},
    "meals":        {"txt": {"name": 500, "mealType": 50, "notes": 20000, "recipeURL": 2000,
                             "instructions": 50000, "tripId": 200}, "arr": {"ingredients": 300}},
    "savedMeals":   {"txt": {"name": 500, "mealType": 50, "recipeURL": 2000, "instructions": 50000,
                             "notes": 20000}, "arr": {"ingredientNames": 300}},
    "trips":        {"txt": {"name": 500, "notes": 20000}, "obj": {"reminders": 10}},
    "packingItems": {"txt": {"name": 500, "section": 200, "tripId": 200, "mealId": 200}},
    "gardenPlants": {"txt": {"name": 500, "quantity": 200, "room": 200, "light": 50, "pot": 200, "notes": 20000},
                     "arr": {"harvests": 100, "assignedToMembers": 50, "photoIds": 100}, "obj": {"photoDates": 100}},
    "wishes":       {"txt": {"name": 500, "status": 50, "budget": 200},
                     "arr": {"notes": 500, "criteria": 200, "links": 100}},
    "upkeepItems":  {"txt": {"name": 500, "kind": 50, "make": 200, "model": 200, "year": 50, "serial": 200,
                             "store": 200, "warrantyNotes": 20000, "notes": 20000, "distanceUnit": 20},
                     "arr": {"photoIds": 10, "odometer": 400}},
    "housePlants":  {"txt": {"name": 500, "room": 200, "light": 50, "pot": 200, "quantity": 200, "notes": 20000},
                     "arr": {"photos": 100, "harvests": 100}},
    "plantCare":    {"txt": {"plantId": 200, "kind": 50, "title": 500, "unit": 20}, "arr": {"doneDates": 200}},
    "serviceRecords": {"txt": {"itemId": 200, "title": 500, "doneBy": 200, "notes": 20000, "choreId": 200},
                       "arr": {"photoIds": 10}},
}
PEOPLE = {"chores", "shoppingItems", "meals", "wishes"}


def limit_problems(collection, fields):
    """Which limits a stored document (REST `fields`) breaks; [] if none."""
    rule = LIMITS[collection]
    out = []
    if len(fields) > rule.get("fields", 40):
        out.append(f"{len(fields)} fields")
    txt = dict(rule.get("txt", {}))
    arr = dict(rule.get("arr", {}))
    if collection != "households":
        txt["id"] = 200
    if collection in PEOPLE:
        arr.update({"assignedToMembers": 50, "photoIds": 10})
    for f, n in txt.items():
        v = fields.get(f)
        if v is None or "nullValue" in v:
            continue
        if "stringValue" not in v or len(v["stringValue"]) > n:
            out.append(f"{f} too long or not text")
    for f, n in arr.items():
        v = fields.get(f)
        if v is None or "nullValue" in v:
            continue
        if "arrayValue" not in v or len(v["arrayValue"].get("values", [])) > n:
            out.append(f"{f} too many entries")
    for f, n in rule.get("obj", {}).items():
        v = fields.get(f)
        if v is None or "nullValue" in v:
            continue
        if "mapValue" not in v or len(v["mapValue"].get("fields", {})) > n:
            out.append(f"{f} too many keys")
    return out


def list_docs(token, path):
    docs, page = [], None
    while True:
        url = f"{BASE}/{path}?pageSize=300" + (f"&pageToken={page}" if page else "")
        status, body = call(url, token=token)
        if status != 200:
            sys.exit(f"Couldn't list {path} ({status}).")
        docs += body.get("documents", [])
        page = body.get("nextPageToken")
        if not page:
            return docs


def scan_existing():
    """Checks every stored document against LIMITS with the Firebase CLI's
    admin login (reads only). Run before deploying tighter limits: a document
    that already breaks one can't be saved again from the phones. Prints only
    counts and field names, never contents."""
    token = admin_token()
    if not token:
        sys.exit("Needs the Firebase CLI logged in (`firebase login`).")
    households = list_docs(token, "households")
    checked, bad = 0, []
    for h in households:
        hid_ = h["name"].rsplit("/", 1)[1]
        for problem in limit_problems("households", h.get("fields", {})):
            bad.append(("households", problem))
        checked += 1
        for coll in LIMITS:
            if coll == "households":
                continue
            for d in list_docs(token, f"households/{hid_}/{coll}"):
                checked += 1
                for problem in limit_problems(coll, d.get("fields", {})):
                    bad.append((coll, problem))
    print(f"Scanned {checked} documents in {len(households)} households.")
    for coll, problem in bad:
        print(f"OVER LIMIT  {coll}: {problem}")
    print("All within the limits." if not bad else f"{len(bad)} over the limits: raise them before deploying.")
    return not bad


if "--scan-existing" in sys.argv:
    sys.exit(0 if scan_existing() else 1)


if "--usage-only" in sys.argv:
    sys.exit(0 if check_write_usage() else 1)


def sign_up():
    status, user = call(f"{AUTH}:signUp?key={KEY}", {"returnSecureToken": True})
    assert status == 200, "guest sign-up failed"
    return user["idToken"], user["localId"]


def new_code():
    return "".join(secrets.choice(ALPHABET) for _ in range(8))


def s(value):
    return {"stringValue": value}


def commit(token, writes):
    return call(f"{BASE}:commit", {"writes": writes}, token)[0]


results = []
quota_exhausted = False


class QuotaExhausted(Exception):
    """The first write came back 429: nothing else can be tested."""


def expect(name, got, want):
    results.append((name, got, got == want))


owner_token, owner = sign_up()
joiner_token, joiner = sign_up()
hid = "rulestest-" + secrets.token_hex(8)
code = new_code()
household = f"{ROOT}/households/{hid}"


def invite(c):
    return f"{ROOT}/invites/{c}"


def update(fields, mask, transforms=None):
    write = {"update": {"name": household, "fields": fields},
             "updateMask": {"fieldPaths": mask}, "currentDocument": {"exists": True}}
    if transforms:
        write["updateTransforms"] = transforms
    return write


def add_member(uid):
    return [{"fieldPath": "memberIds", "appendMissingElements": {"values": [s(uid)]}}]


def remove_member(uid):
    return [{"fieldPath": "memberIds", "removeAllFromArray": {"values": [s(uid)]}}]


def join_code(uid, value):
    return {"joinCodes": {"mapValue": {"fields": {uid: s(value)}}}}


def join(token, uid, value, extra=None, mask_extra=()):
    fields = join_code(uid, value)
    fields.update(extra or {})
    return commit(token, [update(fields, [f"joinCodes.`{uid}`", *mask_extra], add_member(uid))])


# ── Photos: each add/delete must move /meta/photoUsage by exactly one ──────
USAGE = f"{ROOT}/meta/photoUsage"
PHOTO_CAP = 2000      # firestore.rules and PhotoStore.projectCap
HOUSEHOLD_CAP = 200   # firestore.rules (photoUsage/count) and PhotoStore.householdCap
# householdPhotoCountRequired() in firestore.rules: True since Dec 14 2026
# (it was False while older builds that don't move it were on phones).
HOUSEHOLD_COUNT_REQUIRED = True
photos_left = set()   # created by this run and not yet deleted


def account_usage(uid):
    return f"{ROOT}/accountUsage/{uid}"


def count_household(uid, n=1):
    return {"transform": {"document": account_usage(uid), "fieldTransforms": [
        {"fieldPath": "households", "increment": {"integerValue": str(n)}}]}}


def item(coll, item_id):
    return f"{household}/{coll}/{item_id}"


def photo(p):
    return f"{ROOT}/households/{hid}/photos/{p}"


def new_photo_id():
    return secrets.token_hex(8).upper()


def photo_create(p, size=2000):
    import base64
    return {"update": {"name": photo(p), "fields": {
        "jpeg": {"bytesValue": base64.b64encode(b"\xff" * size).decode()},
        "createdAt": {"timestampValue": "2026-01-01T00:00:00Z"}}},
        "currentDocument": {"exists": False}}


def household_usage():
    return f"{ROOT}/households/{hid}/photoUsage/count"


def usage_move(p, delta):
    """The project counter step the app sends with each photo write (PhotoStore)."""
    return {"update": {"name": USAGE, "fields": {"lastHousehold": s(hid), "lastPhoto": s(p)}},
            "updateMask": {"fieldPaths": ["lastHousehold", "lastPhoto"]},
            "updateTransforms": [{"fieldPath": "count", "increment": {"integerValue": str(delta)}}]}


def household_move(p, delta):
    """The household counter step the app sends with each photo write."""
    return {"update": {"name": household_usage(), "fields": {"lastPhoto": s(p)}},
            "updateMask": {"fieldPaths": ["lastPhoto"]},
            "updateTransforms": [{"fieldPath": "count", "increment": {"integerValue": str(delta)}}]}


def moves(p, delta, household_delta):
    return [usage_move(p, delta)] + ([household_move(p, household_delta)] if household_delta else [])


def add_photo(token, p, size=2000, delta=1, household_delta=None):
    hd = delta if household_delta is None else household_delta
    status = commit(token, [photo_create(p, size)] + moves(p, delta, hd))
    if status == 200:
        photos_left.add(p)
    return status


def delete_photo(token, p, delta=-1, household_delta=None):
    hd = delta if household_delta is None else household_delta
    writes = [{"delete": photo(p)}] + (moves(p, delta, hd) if delta else [])
    status = commit(token, writes)
    if status == 200:
        photos_left.discard(p)
    return status


try:
    # ── Create (as the app does: household + invite in one batch) ──────────
    def create_writes(uid, counted=True):
        writes = [
            {"update": {"name": household, "fields": {
                "inviteCode": s(code), "ownerId": s(uid), "name": s("Rules test"),
                "memberIds": {"arrayValue": {"values": [s(uid)]}},
                "createdAt": {"timestampValue": "2026-01-01T00:00:00Z"}}},
             "currentDocument": {"exists": False}},
            {"update": {"name": invite(code), "fields": {"householdId": s(hid)}},
             "currentDocument": {"exists": False}},
        ]
        if counted:
            writes.append(count_household(uid))
        return writes

    first = commit(owner_token, create_writes(owner, counted=False))
    if first == 429:
        quota_exhausted = True
        raise QuotaExhausted
    expect("owner creates a household without counting it", first, 403)
    created = commit(owner_token, create_writes(owner))
    if created == 429:
        quota_exhausted = True
        raise QuotaExhausted
    expect("owner creates household + invite", created, 200)

    # ── A stranger who knows the code's household ID but not how to join ───
    expect("stranger reads household", call(f"{BASE}/households/{hid}", token=joiner_token)[0], 403)
    expect("stranger lists invites", call(f"{BASE}/invites", token=joiner_token)[0], 403)
    expect("stranger reads a chore", call(f"{BASE}/households/{hid}/chores/x", token=joiner_token)[0], 403)
    expect("join with no code", commit(joiner_token, [
        {"transform": {"document": household, "fieldTransforms": add_member(joiner)}}]), 403)
    expect("join with wrong code", join(joiner_token, joiner, "WRONGCODE"), 403)
    expect("join presenting the code under someone else's key", commit(joiner_token, [
        update(join_code(owner, code), [f"joinCodes.`{owner}`"], add_member(joiner))]), 403)
    expect("join with right code + rename household",
           join(joiner_token, joiner, code, {"name": s("Hijacked")}, ["name"]), 403)
    expect("join with right code + take ownership",
           join(joiner_token, joiner, code, {"ownerId": s(joiner)}, ["ownerId"]), 403)
    expect("join with right code, replacing the members", commit(joiner_token, [
        update({**join_code(joiner, code), "memberIds": {"arrayValue": {"values": [s(joiner)]}}},
               [f"joinCodes.`{joiner}`", "memberIds"])]), 403)
    expect("stranger mints an invite for the household", commit(joiner_token, [
        {"update": {"name": invite(new_code()), "fields": {"householdId": s(hid)}}}]), 403)
    expect("stranger adds a photo to the household", add_photo(joiner_token, new_photo_id()), 403)

    # ── The real join, then what a member may and may not do ───────────────
    expect("join with right code", join(joiner_token, joiner, code), 200)
    expect("member reads household", call(f"{BASE}/households/{hid}", token=joiner_token)[0], 200)
    expect("member renames household", commit(joiner_token, [update({"name": s("Ours")}, ["name"])]), 200)
    # What the app sends for a guest account with "I am" unset: nothing to
    # publish, so both fields are deleted. It must leave no usable entry, and
    # the app must treat that as "already published" (HouseholdController.
    # publishMyAccount), or every snapshot triggers another write.
    expect("guest publishes an empty account entry", commit(joiner_token, [update(
        {}, [f"accounts.`{joiner}`.email", f"accounts.`{joiner}`.memberIndex"])]), 200)
    _, doc_now = call(f"{BASE}/households/{hid}", token=joiner_token)
    entry = (((doc_now or {}).get("fields", {}).get("accounts", {}).get("mapValue", {})
              .get("fields", {}).get(joiner, {}).get("mapValue", {}).get("fields", {})))
    expect("…which stores no email or member for that account", entry, {})
    expect("member takes ownership", commit(joiner_token, [update({"ownerId": s(joiner)}, ["ownerId"])]), 403)
    expect("member adds another account", commit(joiner_token, [update({}, [], add_member("intruder"))]), 403)
    expect("member removes someone else", commit(joiner_token, [update({}, [], remove_member(owner))]), 403)
    expect("member mints a second invite", commit(joiner_token, [
        {"update": {"name": invite(new_code()), "fields": {"householdId": s(hid)}}}]), 403)

    # ── Photos and the project-wide photo counter ──────────────────────────
    pic = new_photo_id()
    expect("member adds a photo, counting it", add_photo(joiner_token, pic), 200)
    expect("member reads the photo", call(f"{BASE}/households/{hid}/photos/{pic}", token=joiner_token)[0], 200)
    expect("member adds a photo without counting it",
           commit(joiner_token, [photo_create(new_photo_id())]), 403)
    expect("member adds a photo over 400 KB", add_photo(joiner_token, new_photo_id(), size=450_000), 403)
    expect("member counts a photo as two", add_photo(joiner_token, new_photo_id(), delta=2), 403)
    a, b = new_photo_id(), new_photo_id()
    expect("member adds two photos, counting one",
           commit(joiner_token, [photo_create(a), photo_create(b), usage_move(b, 1)]), 403)
    expect("member lowers the counter without deleting a photo",
           commit(joiner_token, [usage_move(pic, -1)]), 403)
    expect("member resets the counter", commit(joiner_token, [
        {"update": {"name": USAGE, "fields": {"count": {"integerValue": "0"},
                                              "lastHousehold": s(hid), "lastPhoto": s(pic)}}}]), 403)
    expect("member edits a photo", commit(joiner_token, [
        {"update": {"name": photo(pic), "fields": {"createdAt": {"timestampValue": "2026-02-01T00:00:00Z"}}},
         "updateMask": {"fieldPaths": ["createdAt"]}}]), 403)
    expect("member deletes a photo without uncounting it", delete_photo(joiner_token, pic, delta=0), 403)
    # The household counter (per-household cap).
    expect("member counts a photo as two in the household",
           add_photo(joiner_token, new_photo_id(), household_delta=2), 403)
    expect("member lowers the household counter without deleting a photo",
           commit(joiner_token, [household_move(pic, -1)]), 403)
    expect("member resets the household counter", commit(joiner_token, [
        {"update": {"name": household_usage(), "fields": {"count": {"integerValue": "0"},
                                                          "lastPhoto": s(pic)}}}]), 403)
    expect("member deletes the household counter", commit(joiner_token, [{"delete": household_usage()}]), 403)
    expect("owner reads the household counter", call(f"{BASE}/households/{hid}/photoUsage/count",
                                                        token=owner_token)[0], 200)
    old = new_photo_id()
    if HOUSEHOLD_COUNT_REQUIRED:
        expect("older build adds a photo without the household counter",
               add_photo(joiner_token, old, household_delta=0), 403)
    else:
        expect("older build adds a photo without the household counter (allowed for now)",
               add_photo(joiner_token, old, household_delta=0), 200)
        expect("older build deletes it without the household counter (allowed for now)",
               delete_photo(joiner_token, old, household_delta=0), 200)
    expect("member deletes the photo, uncounting it", delete_photo(joiner_token, pic), 200)
    # The cap: with the Firebase CLI's admin login (which bypasses the rules),
    # raise the counter to 2,000, try to add, then lower it again. Increments,
    # not a set, so a phone adding or deleting a photo meanwhile isn't lost.
    admin = admin_token()
    if admin:
        status, doc = call(f"{BASE}/meta/photoUsage", token=admin)
        current = int(doc["fields"]["count"].get("integerValue", 0)) if status == 200 else 0
        gap = PHOTO_CAP - current

        def bump(n):
            return commit(admin, [{"transform": {"document": USAGE, "fieldTransforms": [
                {"fieldPath": "count", "increment": {"integerValue": str(n)}}]}}])
        if bump(gap) == 200:
            try:
                expect(f"member adds a photo when the project has {PHOTO_CAP}",
                       add_photo(joiner_token, new_photo_id()), 403)
            finally:
                expect("cap check: counter restored", bump(-gap), 200)
        # Household cap: this run's own household, so the counter can be set.
        def set_household_count(n):
            return commit(admin, [{"update": {"name": household_usage(), "fields": {
                "count": {"integerValue": str(n)}, "lastPhoto": s("captest")}}}])
        if set_household_count(HOUSEHOLD_CAP) == 200:
            try:
                expect(f"member adds a photo when the household has {HOUSEHOLD_CAP}",
                       add_photo(joiner_token, new_photo_id()), 403)
            finally:
                expect("household cap check: counter restored", set_household_count(0), 200)
    else:
        print("skip         photo cap: Firebase CLI not logged in (run `firebase login`)")

    # ── Households per account ─────────────────────────────────────────────
    expect("owner lowers their household count", commit(owner_token, [
        {"update": {"name": account_usage(owner), "fields": {"households": {"integerValue": "0"}}}}]), 403)
    expect("owner deletes their household count",
           commit(owner_token, [{"delete": account_usage(owner)}]), 403)
    expect("someone else's household count", commit(joiner_token, [count_household(owner)]), 403)
    if admin:
        # Give the joiner 10 households' worth with the admin login, then
        # they must not be able to create an 11th.
        if commit(admin, [count_household(joiner, 10)]) == 200:
            extra_hid = "rulestest-" + secrets.token_hex(8)
            extra_code = new_code()
            expect("account creates an 11th household", commit(joiner_token, [
                {"update": {"name": f"{ROOT}/households/{extra_hid}", "fields": {
                    "inviteCode": s(extra_code), "ownerId": s(joiner), "name": s("Too many"),
                    "memberIds": {"arrayValue": {"values": [s(joiner)]}},
                    "createdAt": {"timestampValue": "2026-01-01T00:00:00Z"}}},
                 "currentDocument": {"exists": False}},
                {"update": {"name": invite(extra_code), "fields": {"householdId": s(extra_hid)}},
                 "currentDocument": {"exists": False}},
                count_household(joiner)]), 403)

    # ── Size limits ────────────────────────────────────────────────────────
    def chore(fields):
        base = {"title": s("Rules test chore"), "createdAt": {"timestampValue": "2026-01-01T00:00:00Z"}}
        base.update(fields)
        return {"update": {"name": item("chores", "limits"), "fields": base}}
    expect("member adds a normal chore", commit(joiner_token, [chore({"notes": s("x" * 200)})]), 200)
    expect("member adds a chore with 20,001 characters of notes",
           commit(joiner_token, [chore({"notes": s("x" * 20001)})]), 403)
    expect("member adds a chore with 41 fields",
           commit(joiner_token, [chore({f"junk{i}": s("x") for i in range(40)})]), 403)
    expect("member adds a shopping item with 11 photos", commit(joiner_token, [
        {"update": {"name": item("shoppingItems", "limits"), "fields": {
            "name": s("Rules test item"),
            "photoIds": {"arrayValue": {"values": [s(f"p{i}") for i in range(11)]}}}}}]), 403)
    expect("member names the household with 101 characters",
           commit(joiner_token, [update({"name": s("x" * 101)}, ["name"])]), 403)
    expect("member sets a 21-character invite code",
           commit(joiner_token, [update({"inviteCode": s("X" * 21)}, ["inviteCode"])]), 403)
    expect("member deletes the chore", commit(joiner_token, [{"delete": item("chores", "limits")}]), 200)

    # ── Upkeep ─────────────────────────────────────────────────────────────
    def upkeep(fields=None):
        return {"update": {"name": item("upkeepItems", "upkeep"),
                           "fields": {"name": s("Rules test car"), "kind": s("vehicle"), **(fields or {})}}}

    def record(fields=None):
        return {"update": {"name": item("serviceRecords", "record"),
                           "fields": {"itemId": s("upkeep"), "title": s("Oil change"), **(fields or {})}}}
    expect("member adds an upkeep item", commit(joiner_token, [upkeep()]), 200)
    expect("member adds a service record", commit(joiner_token, [record()]), 200)
    expect("member adds an upkeep item with 401 odometer readings", commit(joiner_token, [
        upkeep({"odometer": {"arrayValue": {"values": [{"integerValue": "1"}] * 401}}})]), 403)
    expect("member adds a service record with 11 photos", commit(joiner_token, [
        record({"photoIds": {"arrayValue": {"values": [s(f"p{i}") for i in range(11)]}}})]), 403)

    # ── Indoor plants and plant care ───────────────────────────────────────
    def house_plant(fields=None):
        return {"update": {"name": item("housePlants", "fern"), "fields": {"name": s("Rules test fern"), **(fields or {})}}}

    def plant_care(fields=None):
        return {"update": {"name": item("plantCare", "water"),
                           "fields": {"plantId": s("fern"), "kind": s("water"), "unit": s("days"), **(fields or {})}}}
    expect("member adds an indoor plant", commit(joiner_token, [house_plant()]), 200)
    expect("member adds plant care", commit(joiner_token, [plant_care()]), 200)
    expect("member adds an indoor plant with 101 photos", commit(joiner_token, [
        house_plant({"photos": {"arrayValue": {"values": [s("p")] * 101}}})]), 403)
    expect("member adds plant care with 201 done dates", commit(joiner_token, [
        plant_care({"doneDates": {"arrayValue": {"values": [{"timestampValue": "2026-01-01T00:00:00Z"}] * 201}}})]), 403)

    # ── Leave, change the code, and the old code must stop working ─────────
    expect("owner deletes a household others are in", commit(owner_token, [{"delete": household}]), 403)
    # As the app does it: the uid, their email and their join code together.
    expect("member leaves", commit(joiner_token, [update(
        {}, [f"accounts.`{joiner}`", f"joinCodes.`{joiner}`"], remove_member(joiner))]), 200)
    expect("ex-member changes a service record", commit(joiner_token, [record()]), 403)
    expect("ex-member changes an indoor plant", commit(joiner_token, [house_plant()]), 403)
    expect("ex-member deletes plant care", commit(joiner_token, [{"delete": item("plantCare", "water")}]), 403)
    expect("owner deletes the indoor plant and care", commit(owner_token, [
        {"delete": item("housePlants", "fern")}, {"delete": item("plantCare", "water")}]), 200)
    expect("ex-member deletes an upkeep item", commit(joiner_token, [{"delete": item("upkeepItems", "upkeep")}]), 403)
    expect("owner deletes the upkeep item and record", commit(owner_token, [
        {"delete": item("upkeepItems", "upkeep")}, {"delete": item("serviceRecords", "record")}]), 200)
    old_code, code = code, new_code()
    expect("owner changes the invite code", commit(owner_token, [
        update({"inviteCode": s(code)}, ["inviteCode"]),
        {"delete": invite(old_code)},
        {"update": {"name": invite(code), "fields": {"householdId": s(hid)}},
         "currentDocument": {"exists": False}},
    ]), 200)
    expect("ex-member rejoins with no code", commit(joiner_token, [
        {"transform": {"document": household, "fieldTransforms": add_member(joiner)}}]), 403)
    expect("ex-member rejoins with the old code", join(joiner_token, joiner, old_code), 403)
    expect("rejoin with the new code", join(joiner_token, joiner, code), 200)

    # ── The owner removes someone, which must change the invite code ───────
    def swap_code(old, new):
        return [{"delete": invite(old)},
                {"update": {"name": invite(new), "fields": {"householdId": s(hid)}},
                 "currentDocument": {"exists": False}}]
    gone = [f"accounts.`{joiner}`", f"joinCodes.`{joiner}`"]
    expect("owner removes a member, keeping the invite code",
           commit(owner_token, [update({}, gone, remove_member(joiner))]), 403)
    old_code, new = code, new_code()
    removed = commit(owner_token, [
        update({"inviteCode": s(new)}, ["inviteCode", *gone], remove_member(joiner)), *swap_code(old_code, new)])
    if removed == 200:
        code = new
    expect("owner removes a member and changes the code", removed, 200)
    expect("removed member reads the household", call(f"{BASE}/households/{hid}", token=joiner_token)[0], 403)
    expect("removed member rejoins with the old code", join(joiner_token, joiner, old_code), 403)

    # ── An owner who has left has no say over the household ────────────────
    expect("removed member is invited back", join(joiner_token, joiner, code), 200)
    expect("owner leaves", commit(owner_token, [update({}, [], remove_member(owner))]), 200)
    expect("owner who left deletes the household", commit(owner_token, [{"delete": household}]), 403)
    expect("owner who left removes a member", commit(owner_token, [
        update({"inviteCode": s(new_code())}, ["inviteCode"], remove_member(joiner))]), 403)
    expect("owner rejoins", join(owner_token, owner, code), 200)
    expect("member leaves again", commit(joiner_token, [update({}, [], remove_member(joiner))]), 200)
except QuotaExhausted:
    pass
finally:
    # ── Clean up everything this run created ───────────────────────────────
    if not quota_exhausted:
        for p in list(photos_left):   # only if a delete check above failed
            expect(f"cleanup: owner deletes leftover photo {p}", delete_photo(owner_token, p), 200)
        # Only the last member may delete, so if a check above failed partway,
        # get the owner in and the joiner out first (refused when already so).
        join(owner_token, owner, code)
        commit(joiner_token, [update({}, [], remove_member(joiner))])
        expect("cleanup: owner deletes invite + household + its photo counter", commit(owner_token, [
            {"delete": invite(code)}, {"delete": household_usage()}, {"delete": household}]), 200)
        check_admin = admin_token()
        if check_admin:
            expect("cleanup: household photo counter is gone",
                   call(f"{BASE}/households/{hid}/photoUsage/count", token=check_admin)[0], 404)
        expect("cleanup: household is gone",
               call(f"{BASE}/households/{hid}", token=owner_token)[0] in (403, 404), True)
    cleanup_admin = admin_token()
    if cleanup_admin:   # the rules let no one delete these; the admin login can
        expect("cleanup: delete test accounts' household counts", commit(cleanup_admin, [
            {"delete": account_usage(owner)}, {"delete": account_usage(joiner)}]), 200)
    for label, token in (("owner", owner_token), ("joiner", joiner_token)):
        expect(f"cleanup: delete {label} test account",
               call(f"{AUTH}:delete?key={KEY}", {"idToken": token})[0], 200)

failed = [r for r in results if not r[2]]
for name, got, ok in results:
    print(f"{'ok' if ok else 'WRONG':6} {got!s:5} {name}")
if quota_exhausted:
    print("\nSTOPPED: the server refused the first write with 429. The project's daily write")
    print("quota (20,000 on the free plan) is used up, so no phone can save anything until")
    print("it resets at midnight Pacific. The rules were not tested.")
usage_ok = check_write_usage()
if not quota_exhausted:
    print(f"\n{len(results) - len(failed)}/{len(results)} checks as expected")
sys.exit(1 if failed or quota_exhausted or not usage_ok else 0)
