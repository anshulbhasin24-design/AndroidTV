#!/usr/bin/env python3
"""Snapshot the TV's app state, and put it back exactly.

    backup.py backup [--out DIR]                     read-only snapshot into backup/<timestamp>/
    backup.py restore <DIR|latest> [--dry-run] [--keep-launcher]

restore compares the TV *now* with the snapshot and only changes the differences:
  - re-enables every package that was enabled at backup time but is disabled now
  - re-disables any package that was disabled at backup time but is enabled now
  - makes the Home app the one recorded in the backup
  - uninstalls the tv-home launcher (com.mihir.tvhome) if it wasn't installed at backup time
    (--keep-launcher leaves it installed, just no longer the Home app)
Apps installed after the backup are listed but never touched. Nothing else is uninstalled.
--dry-run connects and reads the TV's state but changes nothing; it prints the exact commands.

Same files as tools/backup.ps1, so either one's backups work here.
"""
import argparse
import datetime
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)  # -I doesn't add the script's own folder
import tv  # noqa: E402  (connects using TV_HOST or tools/.tv_host)

ROOT = os.path.dirname(HERE)
LAUNCHER = "com.mihir.tvhome"
HOME_QUERY = "cmd package resolve-activity --brief -a android.intent.action.MAIN -c android.intent.category.HOME"
SNAPSHOT = {
    "getprop.txt": "getprop",
    "packages-all.txt": "pm list packages -f -u",
    "packages-enabled.txt": "pm list packages -e",
    "packages-disabled.txt": "pm list packages -d",
    "packages-3rdparty.txt": "pm list packages -3",
    "home-activity.txt": HOME_QUERY,
    "home-candidates.txt": "cmd package query-activities --brief -a android.intent.action.MAIN -c android.intent.category.HOME",
}


def pkgs(text):
    """'package:x' or 'package:/path/base.apk=x' lines -> set of package names."""
    out = set()
    for line in text.splitlines():
        line = line.strip().lstrip("﻿")
        if line.startswith("package:"):
            out.add(line[len("package:"):].rsplit("=", 1)[-1])
    return out


def home_of(text):
    lines = [l.strip() for l in text.splitlines() if "/" in l and "=" not in l]
    return lines[-1] if lines else ""


def read(path):
    with open(path, encoding="utf-8-sig") as f:
        return f.read()


def do_backup(args):
    out = args.out or os.path.join(ROOT, "backup", datetime.datetime.now().strftime("%Y%m%d-%H%M%S"))
    os.makedirs(out, exist_ok=True)
    dev = tv.connect()
    for name, cmd in SNAPSHOT.items():
        text = dev.shell(cmd, read_timeout_s=120)
        with open(os.path.join(out, name), "w", encoding="utf-8", newline="\n") as f:
            f.write(text)
        print(f"  {name} ({len(text.splitlines())} lines)")
    dev.shell("screencap -p /sdcard/_shot.png")
    dev.pull("/sdcard/_shot.png", os.path.join(out, "before.png"))
    dev.shell("rm /sdcard/_shot.png")
    dev.close()
    print(f"Backup saved to {out}")


def resolve_dir(d):
    if d == "latest":
        base = os.path.join(ROOT, "backup")
        dirs = sorted(x for x in os.listdir(base) if os.path.isfile(os.path.join(base, x, "packages-enabled.txt")))
        if not dirs:
            sys.exit("No backups found in backup/")
        return os.path.join(base, dirs[-1])
    return d


def do_restore(args):
    d = resolve_dir(args.dir)
    for f in ("packages-all.txt", "packages-enabled.txt", "packages-disabled.txt", "home-activity.txt"):
        if not os.path.isfile(os.path.join(d, f)):
            sys.exit(f"{d} is not a backup folder ({f} missing)")
    was_all = pkgs(read(os.path.join(d, "packages-all.txt")))
    was_on = pkgs(read(os.path.join(d, "packages-enabled.txt")))
    was_off = pkgs(read(os.path.join(d, "packages-disabled.txt")))
    was_home = home_of(read(os.path.join(d, "home-activity.txt")))

    dev = tv.connect()
    now_all = pkgs(dev.shell("pm list packages -u"))
    now_on = pkgs(dev.shell("pm list packages -e"))
    now_off = pkgs(dev.shell("pm list packages -d"))
    now_home = home_of(dev.shell(HOME_QUERY))

    enable = sorted((was_on & now_off))
    disable = sorted((was_off & now_on))
    gone = sorted((was_all - now_all))
    added = sorted((now_all - was_all) - {LAUNCHER})
    remove_launcher = LAUNCHER in now_all and LAUNCHER not in was_all and not args.keep_launcher

    cmds = [f"pm enable {p}" for p in enable]
    cmds += [f"pm disable-user --user 0 {p}" for p in disable]
    if was_home and (was_home != now_home or remove_launcher):
        cmds.append(f"cmd package set-home-activity --user 0 {was_home}")
    if remove_launcher:
        cmds.append(f"pm uninstall {LAUNCHER}")
    if cmds:
        cmds.append("input keyevent KEYCODE_HOME")

    print(f"Backup: {d}")
    print(f"Home now: {now_home or '(none)'}   Home in backup: {was_home or '(unknown)'}")
    print(f"To re-enable: {len(enable)}   to re-disable: {len(disable)}   launcher: "
          f"{'uninstall' if remove_launcher else 'keep' if LAUNCHER in now_all else 'not installed'}")
    if gone:
        print(f"In backup but no longer installed (skipped): {', '.join(gone)}")
    if added:
        print(f"Installed since the backup (left alone): {', '.join(added)}")
    if not cmds:
        print("Nothing to do: the TV already matches the backup.")
        dev.close()
        return

    failed = []
    for c in cmds:
        if args.dry_run:
            print(f"[dry-run] $ {c}")
            continue
        out = dev.shell(c, read_timeout_s=120).strip()
        print(f"$ {c}\n{out}" if out else f"$ {c}")
        if any(w in out for w in ("Error", "Exception", "Failure", "Unknown package")):
            failed.append(c)
    dev.close()
    if args.dry_run:
        print(f"Dry run: {len(cmds)} commands above would run. Nothing was changed.")
    elif failed:
        sys.exit(f"{len(failed)} command(s) failed: {failed}")
    else:
        print("Restored. Press Home on the remote.")


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    b = sub.add_parser("backup", help="read-only snapshot")
    b.add_argument("--out", help="folder to write (default backup/<timestamp>)")
    r = sub.add_parser("restore", help="put the TV back to a snapshot")
    r.add_argument("dir", help="backup folder, or 'latest'")
    r.add_argument("--dry-run", action="store_true", help="show what would change; change nothing")
    r.add_argument("--keep-launcher", action="store_true", help="don't uninstall the tv-home launcher")
    args = ap.parse_args()
    do_backup(args) if args.cmd == "backup" else do_restore(args)


if __name__ == "__main__":
    main()
