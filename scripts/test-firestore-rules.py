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
deleting a photo at the same moment is still counted correctly.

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

    python3 scripts/test-firestore-rules.py --usage-only   # just the write count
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
photos_left = set()   # created by this run and not yet deleted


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


def usage_move(p, delta):
    """What the app sends with each photo write (PhotoStore)."""
    return {"update": {"name": USAGE, "fields": {"lastHousehold": s(hid), "lastPhoto": s(p)}},
            "updateMask": {"fieldPaths": ["lastHousehold", "lastPhoto"]},
            "updateTransforms": [{"fieldPath": "count", "increment": {"integerValue": str(delta)}}]}


def add_photo(token, p, size=2000, delta=1):
    status = commit(token, [photo_create(p, size), usage_move(p, delta)])
    if status == 200:
        photos_left.add(p)
    return status


def delete_photo(token, p, delta=-1):
    writes = [{"delete": photo(p)}] + ([usage_move(p, delta)] if delta else [])
    status = commit(token, writes)
    if status == 200:
        photos_left.discard(p)
    return status


try:
    # ── Create (as the app does: household + invite in one batch) ──────────
    created = commit(owner_token, [
        {"update": {"name": household, "fields": {
            "inviteCode": s(code), "ownerId": s(owner), "name": s("Rules test"),
            "memberIds": {"arrayValue": {"values": [s(owner)]}},
            "createdAt": {"timestampValue": "2026-01-01T00:00:00Z"}}},
         "currentDocument": {"exists": False}},
        {"update": {"name": invite(code), "fields": {"householdId": s(hid)}},
         "currentDocument": {"exists": False}},
    ])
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
    else:
        print("skip         photo cap: Firebase CLI not logged in (run `firebase login`)")

    # ── Leave, change the code, and the old code must stop working ─────────
    expect("member leaves", commit(joiner_token, [update({}, [], remove_member(joiner))]), 200)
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
    expect("member leaves again", commit(joiner_token, [update({}, [], remove_member(joiner))]), 200)
except QuotaExhausted:
    pass
finally:
    # ── Clean up everything this run created ───────────────────────────────
    if not quota_exhausted:
        for p in list(photos_left):   # only if a delete check above failed
            expect(f"cleanup: owner deletes leftover photo {p}", delete_photo(owner_token, p), 200)
        expect("cleanup: owner deletes invite + household", commit(owner_token, [
            {"delete": invite(code)}, {"delete": household}]), 200)
        expect("cleanup: household is gone",
               call(f"{BASE}/households/{hid}", token=owner_token)[0] in (403, 404), True)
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
