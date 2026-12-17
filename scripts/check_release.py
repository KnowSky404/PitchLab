"""Read-only SemVer preflight for PitchLab's independent release lines."""

import argparse
import json
import plistlib
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
NUMBER = r"(?:0|[1-9][0-9]*)"
IDENT = r"[0-9A-Za-z-]+"
LIST = rf"{IDENT}(?:\.{IDENT})*"
VERSION = re.compile(
    rf"({NUMBER})\.({NUMBER})\.({NUMBER})(?:-({LIST}))?(?:\+({LIST}))?",
    re.ASCII,
)


def numeric_key(number):
    return len(number), number


def precedence(version):
    match = VERSION.fullmatch(version)
    if not match:
        raise ValueError(f"invalid SemVer: {version!r}")
    major, minor, patch, pre, _ = match.groups()
    identifiers = []
    for ident in pre.split(".") if pre is not None else ():
        if ident.isdecimal():
            if len(ident) > 1 and ident.startswith("0"):
                raise ValueError(f"leading zero in prerelease: {ident!r}")
            identifiers.append((0, numeric_key(ident)))
        else:
            identifiers.append((1, ident))
    return tuple(map(numeric_key, (major, minor, patch))), pre is None, identifiers


def apple_source():
    project = ROOT / "apps/apple/PitchLab.xcodeproj/project.pbxproj"
    document = json.loads(
        subprocess.check_output(["plutil", "-convert", "json", "-o", "-", str(project)])
    )
    objects = document["objects"]
    targets = [
        obj
        for obj in objects.values()
        if obj.get("isa") == "PBXNativeTarget"
        and obj.get("productType") == "com.apple.product-type.application"
        and obj.get("name") == "PitchLab"
    ]
    if len(targets) != 1:
        raise ValueError("expected exactly one PitchLab application target")

    def settings(config_id):
        config = objects[config_id]
        if any(key.startswith("baseConfigurationReference") for key in config):
            raise ValueError("xcconfig present; validate effective Xcode settings instead")
        return config["buildSettings"]

    project_config = objects[objects[document["rootObject"]]["buildConfigurationList"]]
    project_settings = {
        objects[key]["name"]: settings(key) for key in project_config["buildConfigurations"]
    }
    target_config = objects[targets[0]["buildConfigurationList"]]
    values = set()
    names = set()
    for key in target_config["buildConfigurations"]:
        name = objects[key]["name"]
        names.add(name)
        resolved = project_settings[name] | settings(key)
        values.add((resolved["MARKETING_VERSION"], resolved["CURRENT_PROJECT_VERSION"]))
    if names != {"Debug", "Release"} or len(values) != 1:
        raise ValueError("Apple Debug and Release version/build settings must agree")
    version, build = next(iter(values))
    if not re.fullmatch(rf"{NUMBER}\.{NUMBER}\.{NUMBER}", version) or not re.fullmatch(
        r"[1-9][0-9]*", build
    ):
        raise ValueError("Apple marketing version must be a numeric triplet and build a positive integer")
    return version, build


def verify_candidate(unit, version, tag, history):
    prefix = f"{unit}-v"
    if tag != prefix + version:
        raise ValueError(f"tag must be {prefix}{version}")
    key = precedence(version)
    for previous in history:
        if previous.startswith(prefix) and key <= precedence(previous.removeprefix(prefix)):
            raise ValueError(f"candidate must exceed {previous} on the {unit} release line")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("unit", choices=("web", "apple"))
    parser.add_argument("--tag", help="proposed release tag; compares against local project tags")
    parser.add_argument("--apple-info-plist", type=Path, help="built app's Info.plist")
    args = parser.parse_args()
    if args.apple_info_plist and args.unit != "apple":
        parser.error("--apple-info-plist requires the apple unit")
    try:
        if args.unit == "web":
            version = json.loads((ROOT / "package.json").read_text())["version"]
        else:
            version, build = apple_source()
            if args.apple_info_plist:
                with args.apple_info_plist.open("rb") as file:
                    info = plistlib.load(file)
                if (info.get("CFBundleShortVersionString"), info.get("CFBundleVersion")) != (
                    version,
                    build,
                ):
                    raise ValueError("built Apple Info.plist does not match source settings")
        precedence(version)
        if args.tag:
            history = subprocess.check_output(
                ["git", "tag", "--list", f"{args.unit}-v*"], cwd=ROOT, text=True
            ).splitlines()
            verify_candidate(args.unit, version, args.tag, history)
    except (OSError, subprocess.CalledProcessError, ValueError, KeyError, TypeError) as error:
        parser.exit(1, f"release preflight: {error}\n")
    print(f"{args.unit}: {version} (read-only preflight passed)")


if __name__ == "__main__":
    main()
