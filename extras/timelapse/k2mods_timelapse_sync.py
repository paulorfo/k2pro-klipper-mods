#!/usr/bin/env python3
# k2mods_timelapse_sync.py - publish the K2's own (Creality) timelapses in Fluidd / Mainsail / Mobileraker.
#
# The K2 records a timelapse of every print (cam_app + master-server) into
#   /mnt/UDISK/creality/userdata/delay_image/video/<id>.mp4
# but the Creality app only lists the ones uploaded to the cloud.
# This script hard-links each finished video into Moonraker's timelapse folder
# with a readable name, plus a .jpg preview (last frame). A hard link uses no
# extra disk space. Run by cron every 5 minutes; safe to run by hand.
#
# Needs: the moonraker-timelapse component with output_path below (the Fluidd
# Timelapse page). Its own frame capture can stay disabled.
#
# Optional rotation:  --max-gb 3  keeps Creality's video folder under 3 GB by
# deleting the OLDEST originals (+ their link and preview). Default 0 = never
# delete anything.

import argparse, json, os, re, subprocess, time, urllib.request   # stdlib only (printer has Python 3.9)

SRC_JSON = "/mnt/UDISK/creality/userdata/delay_image/delay_image_info.json"  # Creality's video list
SRC_DIR = "/mnt/UDISK/creality/userdata/delay_image/video"   # Creality's video folder
DST_DIR = "/mnt/UDISK/printer_data/timelapse"                # Moonraker [timelapse] output_path
STATE = "/mnt/UDISK/k2mods/timelapse_synced.txt"             # ids already published (deletes in Fluidd stick)
FFMPEG = "/usr/bin/ffmpeg"                                   # stock ffmpeg on the K2
MIN_AGE_S = 120                                              # skip a video written in the last 2 min


def printing() -> bool:                                      # True while a print is running or paused
    try:
        url = "http://127.0.0.1:7125/printer/objects/query?print_stats=state"
        with urllib.request.urlopen(url, timeout=5) as r:
            state = json.load(r)["result"]["status"]["print_stats"]["state"]
        return state in ("printing", "paused")
    except Exception:
        return False                                         # Moonraker down: linking files is still harmless


def safe_name(entry: dict) -> str:                           # "2026-12-07_1824_<gcode name>"
    stamp = entry.get("dateTime", "")[:16].replace(" ", "_").replace(":", "")
    stem = os.path.splitext(entry.get("gcodename") or os.path.basename(entry.get("name", "print")))[0]
    stem = re.sub(r"[^A-Za-z0-9._+-]+", "_", stem).strip("_")[:100]
    return f"{stamp}_{stem}" if stamp else stem


def make_preview(video: str, jpg: str) -> None:              # last frame as thumbnail
    cmd = [FFMPEG, "-loglevel", "error", "-y", "-sseof", "-1", "-i", video,
           "-frames:v", "1", "-q:v", "4", jpg]
    try:
        subprocess.run(cmd, timeout=60, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    except Exception:
        pass                                                 # a missing preview is not a problem


def prune(max_bytes: int, dry_run: bool = False) -> list:    # rotate the REAL files, oldest first
    if max_bytes <= 0 or not os.path.isdir(SRC_DIR):
        return []
    vids = [os.path.join(SRC_DIR, f) for f in os.listdir(SRC_DIR) if f.endswith(".mp4")]
    vids.sort(key=os.path.getmtime)
    total = sum(os.path.getsize(v) for v in vids)
    links = {}                                               # inode -> published .mp4
    if os.path.isdir(DST_DIR):
        for f in os.listdir(DST_DIR):
            if f.endswith(".mp4"):
                p = os.path.join(DST_DIR, f)
                links[os.stat(p).st_ino] = p
    removed = []
    while vids and total > max_bytes:
        v = vids.pop(0)
        size = os.path.getsize(v)
        pub = links.get(os.stat(v).st_ino)
        targets = [v] + ([pub, pub[:-4] + ".jpg"] if pub else [])
        removed.append((v, pub, size))
        if not dry_run:
            for f in targets:
                try:
                    os.remove(f)
                except OSError:
                    pass
        total -= size
    return removed


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--max-gb", type=float, default=0.0, help="keep Creality's video folder under this size, 0 = never delete")
    ap.add_argument("--dry-run", action="store_true", help="print what would be linked or deleted")
    a = ap.parse_args()
    if printing():
        return
    try:
        with open(SRC_JSON) as f:
            entries = json.load(f).get("list", [])           # newest first
    except Exception:
        return
    if not a.dry_run:
        os.makedirs(DST_DIR, exist_ok=True)
        os.makedirs(os.path.dirname(STATE), exist_ok=True)
    done = set()
    if os.path.exists(STATE):
        with open(STATE) as f:
            done = {line.strip() for line in f if line.strip()}
    new_ids = []
    for e in reversed(entries):                              # oldest first
        vid_id = str(e.get("id", ""))
        src = e.get("video", "")
        if not vid_id or vid_id in done or not os.path.isfile(src):
            continue
        if time.time() - os.path.getmtime(src) < MIN_AGE_S:
            continue
        dst = os.path.join(DST_DIR, safe_name(e) + ".mp4")
        if a.dry_run:
            print("link", src, "->", dst)
            continue
        if not os.path.exists(dst):
            try:
                os.link(src, dst)
            except OSError:
                continue
        make_preview(dst, dst[:-4] + ".jpg")
        new_ids.append(vid_id)
    if new_ids:
        with open(STATE, "a") as f:
            f.write("".join(i + "\n" for i in new_ids))
    for v, pub, size in prune(int(a.max_gb * 1024 ** 3), a.dry_run):
        if a.dry_run:
            print("delete", v, pub or "", size)


if __name__ == "__main__":
    main()
