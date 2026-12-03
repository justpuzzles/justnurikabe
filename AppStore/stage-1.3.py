#!/usr/bin/env python3
"""Stage Just Nurikabe 1.3 on iOS, Mac, Apple TV and Vision Pro. Never submits.

    python3 AppStore/stage-1.3.py <step> [...]

  create       the 1.3 version per platform (release after approval)
  text         description, keywords, What's New, review notes
  attach       attach the newest VALID 1.3 build per platform
  shots        add the trial-mode shot to the iOS iPhone 6.5" set, second place
  gate         Apple's readiness check: a draft reviewSubmission per platform (not submitted)
  status       read back

Review notes: each platform keeps the notes of the version before (they carry
that platform's controls), plus metadata/review-notes-1.3-addendum.txt with
only that platform's purchase steps. Descriptions are per platform
(metadata/description[-mac|-tv|-vision].txt). Vision Pro's 1.2 never went out
(it waited on the web-only high-motion answer): `create` renames it to 1.3.
iPhone Duo screenshots go up with studio/appstoreconnect/tools/duo_record.py nurikabe.

Credentials come from studio/appstoreconnect (asc.py); no ids or keys live here.
"""
import hashlib, importlib.util, json, os, re, sys, urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
META = os.path.join(HERE, "metadata")
ASC = os.path.join(HERE, "..", "..", "..", "studio", "appstoreconnect", "asc.py")
spec = importlib.util.spec_from_file_location("asc", ASC)
asc = importlib.util.module_from_spec(spec)
sys.argv, _argv = sys.argv[:1], sys.argv
spec.loader.exec_module(asc)
sys.argv = _argv

APP = "6816718565"
VERSION = "1.3"
PLATFORMS = {"IOS": "ios", "MAC_OS": "mac", "TV_OS": "tv", "VISION_OS": "vision"}
URL = "https://kaikunze.de/justnurikabe/"   # justpuzzles.app/nurikabe/privacy/ is still 404


def call(method, path, params=None, body=None, ok=True):
    r = asc.call(method, path, params=params, body=body)
    if ok and isinstance(r, dict) and "HTTP_ERROR" in r:
        raise SystemExit(f"{method} {path} failed: {json.dumps(r, indent=1)[:2000]}")
    return r


def text(name):
    return open(os.path.join(META, name), encoding="utf-8").read().strip()


def versions(platform):
    return call("GET", f"apps/{APP}/appStoreVersions", {"filter[platform]": platform, "limit": 20})["data"]


def version(platform):
    return next(v["id"] for v in versions(platform) if v["attributes"]["versionString"] == VERSION)


def previous(platform):
    """The live version before 1.3 on this platform (Vision Pro has none: its
    1.2 became 1.3, whose own notes are then the base)."""
    live = [v for v in versions(platform) if v["attributes"]["appStoreState"] == "READY_FOR_SALE"]
    if not live:
        return version(platform)
    live.sort(key=lambda v: [int(x) for x in v["attributes"]["versionString"].split(".")], reverse=True)
    return live[0]["id"]


def loc(vid):
    return call("GET", f"appStoreVersions/{vid}/appStoreVersionLocalizations")["data"][0]["id"]


def description(platform):
    suffix = {"IOS": "", "MAC_OS": "-mac", "TV_OS": "-tv", "VISION_OS": "-vision"}[platform]
    return text(f"description{suffix}.txt")


def step_create():
    for p in PLATFORMS:
        vs = versions(p)
        if any(v["attributes"]["versionString"] == VERSION for v in vs):
            print(p, "exists", version(p)); continue
        unsent = [v for v in vs if v["attributes"]["appStoreState"] == "PREPARE_FOR_SUBMISSION"]
        if unsent:
            vid = unsent[0]["id"]
            call("PATCH", f"appStoreVersions/{vid}", body={"data": {"type": "appStoreVersions", "id": vid,
                "attributes": {"versionString": VERSION, "releaseType": "AFTER_APPROVAL"}}})
            print(p, "renamed", unsent[0]["attributes"]["versionString"], "to", VERSION, vid); continue
        v = call("POST", "appStoreVersions", body={"data": {"type": "appStoreVersions",
            "attributes": {"platform": p, "versionString": VERSION, "releaseType": "AFTER_APPROVAL",
                           "copyright": "2026 Kai Kunze"},
            "relationships": {"app": {"data": {"type": "apps", "id": APP}}}}})
        print(p, "created", v["data"]["id"])


def notes_for(platform):
    old = call("GET", f"appStoreVersions/{previous(platform)}/appStoreReviewDetail", ok=False)
    base = (old.get("data") or {}).get("attributes", {}).get("notes") or text("review-notes.txt")
    base = re.split(r"\n\s*NEW IN 1\.1\b", base)[0].rstrip()
    # Sections that 1.3 makes stale or repeats (and the notes must fit 4000):
    # the 1.0 resubmission story, "first release on this platform", and the
    # purchase steps the addendum now gives for every platform.
    for heading in ("WHAT CHANGED SINCE THE PREVIOUS SUBMISSION", "SAME APP, SAME PURCHASE",
                    "HOW TO REACH THE IN-APP PURCHASE ON APPLE VISION PRO"):
        base = re.sub(r"\n?" + re.escape(heading) + r"\n.*?(?=\n[A-Z][A-Z ,()0-9.-]+\n|\Z)", "",
                      base, flags=re.S)
    add = text("review-notes-1.3-addendum.txt")
    if platform == "TV_OS":
        # Apple TV never asks for a rating (no review prompt on tvOS).
        add = re.sub(r"\n\nA rating request.*?during play\.", "", add, flags=re.S)
    # Only this platform's purchase steps.
    label = {"IOS": "iPhone and iPad:", "MAC_OS": "Mac:", "TV_OS": "Apple TV:",
             "VISION_OS": "Apple Vision Pro:"}[platform]
    head, steps = add.split("WHERE THE PURCHASE SHEET IS\n\n")
    blocks = re.split(r"\n(?=(?:iPhone and iPad|Mac|Apple TV|Apple Vision Pro):)", steps)
    add = head + "WHERE THE PURCHASE SHEET IS\n\n" + next(b for b in blocks if b.startswith(label))
    notes = base + "\n\n" + add
    if len(notes) > 4000:
        raise SystemExit(f"{platform}: review notes are {len(notes)} characters (limit 4000)")
    return notes


def step_text():
    for p, s in PLATFORMS.items():
        vid = version(p)
        attrs = {"description": description(p), "keywords": text("keywords.txt"),
                 "supportUrl": URL, "marketingUrl": URL}
        # A platform's first release takes no What's New (Vision Pro here).
        if any(v["attributes"]["appStoreState"] == "READY_FOR_SALE" for v in versions(p)):
            attrs["whatsNew"] = text(f"whatsnew-1.3-{s}.txt")
        lid = loc(vid)
        call("PATCH", f"appStoreVersionLocalizations/{lid}", body={"data": {
            "type": "appStoreVersionLocalizations", "id": lid, "attributes": attrs}})
        review = {"contactFirstName": "Kai", "contactLastName": "Kunze", "contactPhone": "<phone>",
                  "contactEmail": "kai.kunze@gmail.com", "demoAccountRequired": False,
                  "notes": notes_for(p)}
        have = call("GET", f"appStoreVersions/{vid}/appStoreReviewDetail", ok=False)
        if have.get("data"):
            rid = have["data"]["id"]
            call("PATCH", f"appStoreReviewDetails/{rid}", body={"data": {
                "type": "appStoreReviewDetails", "id": rid, "attributes": review}})
        else:
            call("POST", "appStoreReviewDetails", body={"data": {
                "type": "appStoreReviewDetails", "attributes": review,
                "relationships": {"appStoreVersion": {"data": {"type": "appStoreVersions", "id": vid}}}}})
        print(p, "text staged, notes", len(review["notes"]), "chars")


def step_attach():
    for p in PLATFORMS:
        r = call("GET", "builds", {"filter[app]": APP, "filter[processingState]": "VALID",
                                   "filter[preReleaseVersion.version]": VERSION,
                                   "filter[preReleaseVersion.platform]": p, "sort": "-uploadedDate", "limit": 1})
        if not r["data"]:
            print(p, "no VALID build yet"); continue
        b = r["data"][0]
        call("PATCH", f"appStoreVersions/{version(p)}/relationships/build",
             body={"data": {"type": "builds", "id": b["id"]}})
        print(p, "attached", b["attributes"]["version"])


def upload(set_id, path):
    data = open(path, "rb").read()
    name = os.path.basename(path)
    shot = call("POST", "appScreenshots", body={"data": {"type": "appScreenshots",
        "attributes": {"fileName": name, "fileSize": len(data)},
        "relationships": {"appScreenshotSet": {"data": {"type": "appScreenshotSets", "id": set_id}}}}})["data"]
    for op in shot["attributes"]["uploadOperations"]:
        req = urllib.request.Request(op["url"], data=data[op["offset"]:op["offset"] + op["length"]],
                                     method=op["method"])
        for h in op["requestHeaders"]:
            req.add_header(h["name"], h["value"])
        urllib.request.urlopen(req).read()
    call("PATCH", f"appScreenshots/{shot['id']}", body={"data": {"type": "appScreenshots", "id": shot["id"],
        "attributes": {"uploaded": True, "sourceFileChecksum": hashlib.md5(data).hexdigest()}}})
    return shot["id"]


def step_shots():
    """02b-light-trial goes second in the iPhone 6.5" set; the set is full
    (10), so the last shot (10-dark-win) makes room."""
    lid = loc(version("IOS"))
    sets = call("GET", f"appStoreVersionLocalizations/{lid}/appScreenshotSets")["data"]
    s = next(x for x in sets if x["attributes"]["screenshotDisplayType"] == "APP_IPHONE_65")
    shots = call("GET", f"appScreenshotSets/{s['id']}/appScreenshots")["data"]
    if any(x["attributes"]["fileName"].endswith("02b-light-trial.png") for x in shots):
        print("trial shot already there"); return
    if len(shots) >= 10:
        last = shots[-1]
        call("DELETE", f"appScreenshots/{last['id']}")
        print("removed", last["attributes"]["fileName"], "to make room")
        shots = shots[:-1]
    new = upload(s["id"], os.path.join(HERE, "screenshots", "iphone-65", "02b-light-trial.png"))
    order = [x["id"] for x in shots]
    order.insert(1, new)
    call("PATCH", f"appScreenshotSets/{s['id']}/relationships/appScreenshots",
         body={"data": [{"type": "appScreenshots", "id": i} for i in order]})
    print("trial shot uploaded at position 2 of", len(order))


def step_gate():
    for p in PLATFORMS:
        vid = version(p)
        subs = call("GET", "reviewSubmissions", {"filter[app]": APP, "filter[platform]": p})["data"]
        draft = next((x for x in subs if x["attributes"]["state"] == "READY_FOR_REVIEW"), None)
        sid = draft["id"] if draft else call("POST", "reviewSubmissions", body={"data": {
            "type": "reviewSubmissions", "attributes": {"platform": p},
            "relationships": {"app": {"data": {"type": "apps", "id": APP}}}}})["data"]["id"]
        if not call("GET", f"reviewSubmissions/{sid}/items")["data"]:
            r = call("POST", "reviewSubmissionItems", ok=False, body={"data": {
                "type": "reviewSubmissionItems", "relationships": {
                    "reviewSubmission": {"data": {"type": "reviewSubmissions", "id": sid}},
                    "appStoreVersion": {"data": {"type": "appStoreVersions", "id": vid}}}}})
            if "HTTP_ERROR" in r:
                print(p, "gate refused, draft", sid, json.dumps(r)[:1200]); continue
        print(p, "gate passed; draft", sid, "(not submitted)")


def step_status():
    for p in PLATFORMS:
        vid = version(p)
        v = call("GET", f"appStoreVersions/{vid}", {"include": "build"})
        a = v["data"]["attributes"]
        la = call("GET", f"appStoreVersionLocalizations/{loc(vid)}")["data"]["attributes"]
        print(p, vid, a["appStoreState"], "build", [b["attributes"]["version"] for b in v.get("included", [])],
              "desc", len(la.get("description") or ""), "whatsNew", bool(la.get("whatsNew")),
              "keywords", la.get("keywords"))


STEPS = {"create": step_create, "text": step_text, "attach": step_attach, "shots": step_shots,
         "gate": step_gate, "status": step_status}
if __name__ == "__main__":
    for s in sys.argv[1:] or ["status"]:
        STEPS[s]()
