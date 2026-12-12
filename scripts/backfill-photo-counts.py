#!/usr/bin/env python3
"""Sets each household's photo counter to the number of photos it really has.

The per-household photo cap (Dec 2026) keeps a counter at
/households/{id}/photoUsage/count that every photo add/delete moves by one.
Households that had photos before that counter existed, or that changed photos
from an older build that doesn't move it, need it set to the real count.

    python3 scripts/backfill-photo-counts.py           # report only, writes nothing
    python3 scripts/backfill-photo-counts.py --write   # fix the counters that are wrong

Run it right before switching householdPhotoCountRequired() to true in
firestore.rules, and while nobody is adding or deleting photos (it sets the
counter, so a photo change during the run could be miscounted; running it
again fixes that). Idempotent. Uses the Firebase CLI's admin login (bypasses
the rules) and reads only counts, never the photos themselves. Also compares
the total with the project-wide counter at /meta/photoUsage and reports a
difference, without changing it.
"""
import importlib.util
import os
import sys
import urllib.error

here = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("dashboard", os.path.join(here, "usage-dashboard.py"))
dash = importlib.util.module_from_spec(spec)
spec.loader.exec_module(dash)

write = "--write" in sys.argv
dash.TOKEN, error = dash.admin_token()
if not dash.TOKEN:
    sys.exit(error)


def stored_count(hid):
    try:
        doc = dash.call(f"{dash.DOCS}/households/{hid}/photoUsage/count")
    except urllib.error.HTTPError as e:
        if e.code == 404:
            return None
        raise
    return int(doc.get("fields", {}).get("count", {}).get("integerValue", 0))


total, wrong = 0, 0
for doc in dash.list_all("households"):
    hid = doc["name"].rsplit("/", 1)[1]
    real = dash.count_in(hid, "photos")
    stored = stored_count(hid)
    total += real
    if stored == real or (stored is None and real == 0):
        continue
    wrong += 1
    print(f"{hid}: {real} photos, counter {'missing' if stored is None else stored}"
          + (" -> fixed" if write else ""))
    if write:
        dash.call(f"{dash.DOCS}/households/{hid}/photoUsage/count", {"fields": {
            "count": {"integerValue": str(real)}, "lastPhoto": {"stringValue": "backfill"}}}, method="PATCH")

try:
    project = int(dash.call(f"{dash.DOCS}/meta/photoUsage").get("fields", {})
                  .get("count", {}).get("integerValue", 0))
except urllib.error.HTTPError:
    project = 0
print(f"{wrong} counter(s) {'fixed' if write else 'wrong'}; {total} photos in all households; "
      f"project counter says {project}" + ("" if project == total else "  <- differs"))
if wrong and not write:
    print("Run with --write to fix them.")
