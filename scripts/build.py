#!/usr/bin/env python3
"""Build RetroBattery, run its Connect IQ tests, or export a signed IQ package."""
import argparse
import json
import os
from pathlib import Path
import re
import shutil
import socket
import subprocess
import sys
import tempfile
import time
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
BUILD = ROOT / "build"
LOCAL = ROOT / ".local"
NAMESPACE = "http://www.garmin.com/xml/connectiq"
DEVICES = [node.get("id") for node in ET.parse(ROOT / "manifest.xml").iterfind(".//{*}product")]
BETA_ID = "a01c7bddc3884f73a18f06e5bc2e778a"
TEST_ID = "57df416c661a44b0bba7f109397e8b01"
EXT = ".bat" if os.name == "nt" else ""


def sdk_path():
    home = Path.home()
    paths = [Path(os.environ.get("CIQ_HOME", LOCAL / "sdk")).expanduser()]
    for base in (home / "Library/Application Support/Garmin/ConnectIQ",
                 home / ".Garmin/ConnectIQ", home / "AppData/Roaming/Garmin/ConnectIQ"):
        cfg = base / "current-sdk.cfg"
        if cfg.exists():
            paths.append(Path(cfg.read_text().strip()))
    for path in paths:
        for folder in (path / "bin", path):
            if (folder / ("monkeyc" + EXT)).is_file():
                return folder.resolve()
    compiler = shutil.which("monkeyc" + EXT)
    if compiler:
        return Path(compiler).resolve().parent
    sys.exit("Select a Connect IQ SDK in SDK Manager or set CIQ_HOME.")


def build(args, sdk):
    key = Path(os.environ.get("CIQ_DEVELOPER_KEY", LOCAL / "developer_key.der")).expanduser().resolve()
    if not key.is_file():
        sys.exit("Set CIQ_DEVELOPER_KEY to your existing Connect IQ developer key (.der).")
    package = args.mode in ("store", "beta")
    output = BUILD / args.mode
    if not package:
        output /= args.device
    output.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=BUILD) as folder:
        work = Path(folder)
        for child in ROOT.iterdir():
            if child.is_dir() and (child.name.startswith(("source", "resources")) or child.name == "tests"):
                shutil.copytree(child, work / child.name)
        shutil.copyfile(ROOT / "monkey.jungle", work / "monkey.jungle")
        ET.register_namespace("iq", NAMESPACE)
        manifest = ET.parse(ROOT / "manifest.xml")
        app = manifest.find("{*}application")
        if args.mode in ("beta", "test"):
            app.set("id", BETA_ID if args.mode == "beta" else TEST_ID)
        manifest.write(work / "manifest.xml", encoding="utf-8")
        if args.mode == "demo":
            props = work / "resources/settings/properties.xml"
            xml = ET.parse(props)
            xml.find("property[@id='demo']").text = "true"
            xml.write(props, encoding="utf-8")
        name = "RetroBatteryBeta.iq" if args.mode == "beta" else "RetroBattery.iq"
        dest = work / (name if package else "RBATTERY.prg")
        target = ["-e"] if package else ["-d", args.device]
        flags = ["-t"] if args.mode == "test" else ["-r"]
        subprocess.run([sdk / ("monkeyc" + EXT), *target, "-f", "monkey.jungle", "-o", dest,
                        "-y", key, "-w", "-O", "3z", *flags], check=True, cwd=work)
        if not package:
            compiled = json.loads((work / "RBATTERY-settings.json").read_text())["settings"]
            expected = {"demo": args.mode == "demo", "updates": True, "rest": 0}
            if args.device == "fr965":
                expected["estimate"] = False
            if {p["key"]: p["defaultValue"] for p in compiled} != expected:
                sys.exit("The compiled settings do not match the requested build.")
        final = dest.replace(output / (name if package else "RBATTERY.PRG"))
    print(final.relative_to(ROOT), f"({final.stat().st_size:,} bytes)", flush=True)
    return final


def running():
    if shutil.which("lsof"):
        return subprocess.run(["lsof", "-n", "-iTCP:1234", "-sTCP:LISTEN"],
                              capture_output=True).returncode == 0
    with socket.socket() as sock:
        return sock.connect_ex(("127.0.0.1", 1234)) == 0


def test(sdk, program, device):
    sim = sdk / ("simulator.exe" if os.name == "nt" else "simulator")
    if sys.platform == "darwin":
        sim = sdk / "ConnectIQ.app/Contents/MacOS/simulator"
    process = None
    with tempfile.TemporaryDirectory(dir=BUILD) as temp:
        try:
            if not running():
                env = dict(os.environ, TMPDIR=temp + os.sep, TEMP=temp, TMP=temp)
                process = subprocess.Popen([sim], env=env)
                for _ in range(100):
                    if running():
                        break
                    if process.poll() is not None:
                        sys.exit("Simulator stopped during startup.")
                    time.sleep(0.1)
                else:
                    sys.exit("Simulator startup timed out.")
            result = subprocess.run([sdk / ("monkeydo" + EXT), program, device, "-t"],
                                    text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=100)
            print(result.stdout.rstrip())
            # Some SDK releases return non-zero after printing a successful suite.
            if not re.search(r"PASSED \(passed=[1-9]\d*, failed=0, errors=0\)", result.stdout):
                sys.exit("Simulator tests did not pass.")
        finally:
            if process and process.poll() is None:
                process.terminate()
                process.wait(timeout=10)


def main():
    os.umask(0o077)
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("device", choices=DEVICES, nargs="?")
    modes = parser.add_mutually_exclusive_group()
    for mode, description in [
        ("demo", "build an offline example"), ("test", "run tests in the Connect IQ simulator"),
        ("beta", "export the private beta package"), ("store", "export the public package")]:
        modes.add_argument("--" + mode, dest="mode", action="store_const", const=mode, help=description)
    parser.set_defaults(mode="")
    args = parser.parse_args()
    if args.device and args.mode in ("beta", "store"):
        parser.error("An IQ export includes every supported device.")
    args.device = args.device or "fr935"
    sdk = sdk_path()
    program = build(args, sdk)
    if args.mode == "test":
        test(sdk, program, args.device)


if __name__ == "__main__":
    try:
        main()
    except (OSError, subprocess.SubprocessError) as error:
        sys.exit(str(error))
