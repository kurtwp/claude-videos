#!/usr/bin/env python3
"""Rip the music CD in the drive to FLAC with no questions about the CD.

It only asks for help when the drive or the CD is missing.

    python3 rip_cd.py                     saves to ~/Music/CDs
    python3 rip_cd.py /mnt/nas/music      saves to another folder, and
                                          remembers it for next time

Result: Artist/Album (Year)/01 - Title.flac, with cover.jpg. Discs of a set
share one album folder and are numbered 1-01, 2-01 and so on.

Needs cyanrip:  sudo apt install cyanrip flac
"""
import argparse
import csv
import fcntl
import json
import os
import re
import shutil
import stat
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request
from pathlib import Path

DEFAULT_FOLDER = "~/Music/CDs"
FOLDER_MEMORY = "~/.config/rip-cd/folder.txt"
CATALOG_NAME = "cd_collection.csv"
CATALOG_FOLDER = "~/Documents/LogMusicCDs"

# Read offset by drive model, as cyanrip's -s option wants it.
# GP65NS78: confirmed with AccurateRip matches. Don't use `cyanrip -f` for it.
DRIVE_OFFSETS = {"GP65NS78": 6}

FOLDER_SCHEME = "{album_artist}/{album}{if #year# > #0# (|year|)}"
MIN_FREE_BYTES = 1_500_000_000

# Linux cdrom.h
CDROMEJECT, CDROM_DRIVE_STATUS = 0x5309, 0x5326
CDS_NO_DISC, CDS_TRAY_OPEN, CDS_DRIVE_NOT_READY = 1, 2, 3


def stop(message):
    sys.exit(f"\nSTOPPED: {message}")


def ask_to_fix(problem, action):
    """Wait for the user to fix a problem, or stop if nobody can answer."""
    if not sys.stdin.isatty():
        stop(f"{problem}\n{action} and run this again.")
    print(f"\n{problem[0].upper()}{problem[1:]}")
    try:
        input(f"{action} and press Enter to try again (Ctrl+C to quit): ")
    except EOFError:
        stop("cancelled. Nothing was saved.")
    time.sleep(3)  # a drive that was just plugged in needs a moment


# --------------------------------------------------------- the music folder

def choose_folder(typed):
    """Use the typed folder and remember it, or else the remembered one."""
    memory = Path(FOLDER_MEMORY).expanduser()
    remembered = memory.read_text(encoding="utf-8").strip() if memory.is_file() else ""
    folder = Path(typed or remembered or DEFAULT_FOLDER).expanduser().resolve()
    try:
        if remembered and not typed and not folder.is_dir():
            # Don't recreate it: a NAS that isn't connected looks just like this.
            stop(f"your saved folder {folder} is missing. If it is on a NAS or USB drive,\n"
                 "connect it. To use another folder, type it after the script's name.")
        folder.mkdir(parents=True, exist_ok=True)
        if not os.access(folder, os.W_OK | os.X_OK):
            stop(f"you don't have permission to save in {folder}.")
    except OSError as error:
        stop(f"can't use the folder {folder}: {error.strerror}")
    if typed and str(folder) != remembered:
        try:
            memory.parent.mkdir(parents=True, exist_ok=True)
            memory.write_text(f"{folder}\n", encoding="utf-8")
            print("This folder will be used from now on.")
        except OSError as error:
            print(f"Could not remember this folder for next time: {error.strerror}")
    return folder


# ---------------------------------------------------------------- the drive

def drive_model(device):
    try:
        name = Path(device).resolve().name
        return Path(f"/sys/block/{name}/device/model").read_text().strip()
    except OSError:
        return ""


def known_offset(model):
    return next((o for name, o in DRIVE_OFFSETS.items() if name in model), None)


def find_drive():
    while not (drives := [f"/dev/{p.name}" for p in sorted(Path("/sys/block").glob("sr*"))]):
        ask_to_fix("no CD drive found.", "Plug in the drive")
    # With several drives, prefer one whose offset is known.
    return next((d for d in drives if known_offset(drive_model(d)) is not None), drives[0])


def drive_ioctl(device, request):
    fd = os.open(device, os.O_RDONLY | os.O_NONBLOCK)
    try:
        return fcntl.ioctl(fd, request, 0)
    finally:
        os.close(fd)


def is_real_drive(device):
    while not os.path.exists(device):
        ask_to_fix(f"can't find the drive {device}.", "Plug in the drive")
    return stat.S_ISBLK(os.stat(device).st_mode)


def disc_problem(device):
    """Return (problem, what to do about it), or None once a disc is ready."""
    for _ in range(30):
        try:
            status = drive_ioctl(device, CDROM_DRIVE_STATUS)
        except PermissionError:
            stop(f"no permission to use {device}. Run: sudo usermod -aG cdrom $USER\n"
                 "Then log out and back in.")
        except OSError as error:
            stop(f"can't use the drive {device}: {error}")
        if status == CDS_TRAY_OPEN:
            return "the drive tray is open.", "Put a CD in, close the tray"
        if status == CDS_NO_DISC:
            return "there is no CD in the drive.", "Put a CD in, close the tray"
        if status != CDS_DRIVE_NOT_READY:
            return None
        time.sleep(2)
    return "the drive did not become ready.", "Take the CD out, put it back in"


def load_disc(device, offset, real_drive):
    """Wait for a readable CD. Return its MusicBrainz ID and number of tracks."""
    while True:
        problem = disc_problem(device) if real_drive else None
        if not problem:
            disc, output = read_disc(device, offset)
            if disc:
                return disc
            message = f"the CD could not be read. This is what cyanrip said:\n{output[-1500:]}"
            if not real_drive:
                stop(message)
            problem = message, "Check that it is a music CD and is clean, put it back in"
        ask_to_fix(*problem)


def read_disc(device, offset):
    """Return ((disc ID, number of tracks) or None, what cyanrip printed)."""
    result = subprocess.run(
        ["cyanrip", "-d", device, "-s", str(offset), "-I", "-N", "-A", "-U", "-l", "1"],
        stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
        text=True, errors="replace")
    disc_id = re.search(r"^DiscID:\s+(\S+)", result.stdout, re.M)
    tracks = re.search(r"^Disc tracks:\s+(\d+)", result.stdout, re.M)
    disc = (disc_id[1], int(tracks[1])) if disc_id and tracks else None
    return disc, result.stdout.rstrip()


# ---------------------------------------------------- choosing the release

def find_releases(disc_id):
    """Ask MusicBrainz which releases this disc belongs to ([] if unknown)."""
    url = (f"https://musicbrainz.org/ws/2/discid/{disc_id}"
           "?fmt=json&cdstubs=no&inc=artist-credits+labels")
    request = urllib.request.Request(url, headers={"User-Agent": "rip-cd-script/1.0"})
    problem = None
    for attempt in range(10):
        if attempt:
            print(f"MusicBrainz is busy, trying again ({attempt} of 9)...", flush=True)
            time.sleep(min(2 * attempt, 10))
        try:
            with urllib.request.urlopen(request, timeout=30) as response:
                return json.load(response).get("releases", [])
        except urllib.error.HTTPError as error:
            if error.code == 404:
                return []
            problem = error
        except (OSError, ValueError) as error:
            problem = error
    stop(f"MusicBrainz could not be reached ({problem}).\n"
         "Nothing was ripped. Check the internet connection or try again in a few minutes.")


def load_catalog(path):
    candidates = [Path(path).expanduser()] if path else [
        Path(__file__).resolve().parent / CATALOG_NAME,
        Path(CATALOG_FOLDER).expanduser() / CATALOG_NAME]
    for candidate in candidates:
        if candidate.is_file():
            with open(candidate, newline="", encoding="utf-8-sig") as file:
                return list(csv.DictReader(file))
    if path:
        stop(f"can't find the CD log {path}.")
    return []


def same_barcode(a, b):
    a, b = (re.sub(r"\D", "", x or "").lstrip("0") for x in (a, b))
    # A barcode read from a photo may lack its last (check) digit.
    return min(len(a), len(b)) >= 9 and (a == b or a[:-1] == b or a == b[:-1])


def same_catalog_number(a, b):
    a, b = (re.sub(r"[^A-Z0-9]", "", (x or "").upper()) for x in (a, b))
    short, long = sorted((a, b), key=len)
    return len(short) >= 4 and (a == b or (len(short) >= 6 and short in long))


def catalog_match(release, rows):
    """(barcode matches, catalog number matches) for the best row of the CD log."""
    numbers = [info.get("catalog-number") for info in release.get("label-info", [])]
    return max(((same_barcode(release.get("barcode"), row.get("Barcode")),
                 any(same_catalog_number(n, row.get("Catalog #")) for n in numbers))
                for row in rows), default=(False, False))


def choose_release(releases, rows):
    """Best release first by CD log match, then US, official, with a cover."""
    def score(release):
        return (*catalog_match(release, rows),
                release.get("country") == "US",
                release.get("status") == "Official",
                bool(release.get("cover-art-archive", {}).get("front")))

    best = max(releases, key=score)  # a tie keeps MusicBrainz's own order
    if len(releases) == 1:
        reason = "the only match"
    else:
        barcode, number = catalog_match(best, rows)
        matched = " and ".join(["barcode"] * barcode + ["catalog number"] * number)
        reason = f"chosen from {len(releases)}: " + (
            f"{matched} match your CD log" if matched else "not in your CD log, so a best guess")
    return best, reason


def describe(release):
    artist = "".join(c["name"] + c.get("joinphrase", "") for c in release.get("artist-credit", []))
    extra = ", ".join(filter(None, (release.get("country"), release.get("date"))))
    return f"{artist} - {release['title']}" + (f" ({extra})" if extra else "")


# ----------------------------------------------------------------- ripping

def existing_rip(folder, disc_id):
    """Find the album folder where this same disc was already fully ripped."""
    for log in folder.glob("*/*/*.log"):
        text = log.read_text(encoding="utf-8", errors="replace")
        if re.search(rf"^DiscID:\s+{re.escape(disc_id)}\s*$", text, re.M):
            tracks = re.search(r"^Disc tracks:\s+(\d+)", text, re.M)
            ripped = re.search(r"^Tracks to rip:\s+all", text, re.M)
            good = [f for f in log.parent.glob("*.flac") if f.stat().st_size]
            if ripped and tracks and "Ripping finished" in text and good:
                return log.parent
    return None


def rip(device, offset, disc_id, tracks, release, work):
    """Rip into the work folder and return (album folder, log text)."""
    # cyanrip only writes "01" by itself on discs with 10 or more tracks.
    pad = "0" if tracks < 10 else ""
    command = ["cyanrip", "-d", device, "-s", str(offset), "-o", "flac",
               "-D", FOLDER_SCHEME,
               "-F", "{if #totaldiscs# > #1#|disc|-}" + pad + "{track} - {title}"]
    if release:
        command += ["-R", release["id"]]
    else:
        command += ["-N", "-U", "-a",
                    f"album=Unknown Album {disc_id}:album_artist=Unknown Artist"]

    for attempt in range(6):
        if attempt:
            print(f"\nThe online lookup failed, trying again ({attempt} of 5)...", flush=True)
            time.sleep(5 * attempt)
        code = subprocess.run(command, cwd=work, stdin=subprocess.DEVNULL).returncode
        logs = list(work.glob("*/*/*.log"))
        # cyanrip starts its log after the lookups, so no log means it never began.
        if logs:
            break
    else:
        stop(f"cyanrip could not start ripping (code {code}). See its messages above.")

    album = logs[0].parent
    text = logs[0].read_text(encoding="utf-8", errors="replace")
    # Data tracks (on enhanced CDs) are saved as .bin and are not music.
    music = list(album.glob("*.flac"))
    expected = tracks - len(list(album.glob("*.bin")))
    if "Ripping finished" not in text or len(music) != expected or not all(
            f.stat().st_size for f in music):
        stop("the rip did not finish, so nothing was saved. Clean the CD and try again.")
    if shutil.which("flac"):
        print("\nChecking the saved files...", flush=True)
        if subprocess.run(["flac", "-ts", *music]).returncode:
            stop("a music file failed its check, so nothing was saved. Please try again.")
    return album, text


def save_album(album, folder, force):
    """Move the finished album into the music folder without overwriting others."""
    front = album / "Front.jpg"
    if front.exists():
        front.rename(album / "cover.jpg")

    umask = os.umask(0)
    os.umask(umask)
    artist = folder / album.parent.name
    target = artist / album.name
    if not force:
        # A set's discs share a folder; another edition of an album gets its own.
        names = [f.name for f in album.iterdir() if f.suffix in (".flac", ".log")]
        number = 2
        while any((target / name).exists() for name in names):
            target = artist / f"{album.name} [{number}]"
            number += 1
    for directory in (artist, target):
        directory.mkdir(exist_ok=True)
        # cyanrip makes private folders; a music server needs to read them.
    for file in album.iterdir():
        if file.name == "cover.jpg" and (target / file.name).exists() and not force:
            continue
        file.chmod(0o666 & ~umask)
        file.replace(target / file.name)
    return target


def report(target, log, release):
    accurate = re.search(r"^Tracks ripped accurately: (\d+)/(\d+)", log, re.M)
    errors = re.search(r"^Ripping errors: (\d+)", log, re.M)
    errors = int(errors[1]) if errors else 0
    print(f"\nDONE. Saved in: {target}")
    if accurate:
        good, total = map(int, accurate.groups())
        print(f"Tracks confirmed perfect by AccurateRip: {good} of {total}")
        if good < total:
            print("  The others may still be fine. A scratch or a different pressing "
                  "can cause this.")
    else:
        print("AccurateRip has no usable data for this CD, so it could not be compared.")
    if errors:
        print(f"WARNING: {errors} read errors. Clean the CD, then run this again with --force.")
    if release and not (target / "cover.jpg").exists():
        print("No cover picture was found online for this CD.")
    if not release:
        print("This CD is not in MusicBrainz, so the artist and song names are missing.")
    return errors


def main():
    parser = argparse.ArgumentParser(
        description="Rip the music CD in the drive to FLAC. "
                    "Only asks for help when the drive or the CD is missing.")
    parser.add_argument("folder", nargs="?",
                        help=f"where to save the music; remembered for next time "
                             f"(at first: {DEFAULT_FOLDER})")
    parser.add_argument("--force", action="store_true",
                        help="rip again even if this CD is already there, replacing its files")
    parser.add_argument("--no-eject", action="store_true", help="leave the CD in the drive")
    parser.add_argument("--device", help="CD drive (default: found automatically)")
    parser.add_argument("--offset", type=int,
                        help="read offset, only needed for a drive this script doesn't know")
    parser.add_argument("--catalog", help=f"CD log used to pick the right release "
                                          f"(default: {CATALOG_NAME} next to this script)")
    args = parser.parse_args()

    if not shutil.which("cyanrip"):
        stop("cyanrip is not installed. Run: sudo apt install cyanrip flac")
    rows = load_catalog(args.catalog)

    device = os.path.abspath(args.device or find_drive())
    real_drive = is_real_drive(device)
    model = drive_model(device)
    offset = args.offset if args.offset is not None else known_offset(model)
    print(f"Drive:   {device} {model}")
    if offset is None:
        offset = 0
        print("Offset:  0 (this drive is not in the script's list, so AccurateRip may not match)")
    else:
        print(f"Offset:  {offset}")

    folder = choose_folder(args.folder)
    print(f"Folder:  {folder}", flush=True)
    free = shutil.disk_usage(folder).free
    if free < MIN_FREE_BYTES:
        stop(f"only {free / 1e9:.1f} GB is free there. A CD needs up to 1.5 GB while ripping.")

    disc_id, tracks = load_disc(device, offset, real_drive)

    errors = 0
    done = None if args.force else existing_rip(folder, disc_id)
    if done:
        print(f"\nThis CD is already ripped: {done}\nTo rip it again, add --force.")
    else:
        releases = find_releases(disc_id)
        release = None
        if releases:
            release, reason = choose_release(releases, rows)
            print(f"Album:   {describe(release)}\nRelease: {reason}\n", flush=True)
        else:
            print("Album:   not in MusicBrainz, ripping without names\n", flush=True)

        # Work in a hidden folder so a stopped rip never leaves half an album.
        try:
            with tempfile.TemporaryDirectory(prefix=".ripping-", dir=folder) as work:
                album, log = rip(device, offset, disc_id, tracks, release, Path(work))
                target = save_album(album, folder, args.force)
        except OSError as error:
            stop(f"could not save the music: {error}")
        errors = report(target, log, release)

    if real_drive and not args.no_eject and not errors:
        try:
            drive_ioctl(device, CDROMEJECT)
        except OSError:
            print("The CD could not be ejected. Press the button on the drive.")
    return 1 if errors else 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except KeyboardInterrupt:
        stop("cancelled. Nothing was saved.")
