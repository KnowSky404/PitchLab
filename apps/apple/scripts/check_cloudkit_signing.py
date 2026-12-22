"""Read-only preflight for PitchLab's private CloudKit validation build."""

import argparse
from datetime import datetime, timezone
from pathlib import Path
import plistlib
import subprocess
import sys
import tempfile

APP = "com.knowsky404.pitchlab"
TEAM = "com.apple.developer.team-identifier"
CONTAINERS = "com.apple.developer.icloud-container-identifiers"
SERVICES = "com.apple.developer.icloud-services"
ENVIRONMENT = "com.apple.developer.icloud-container-environment"


def validate(info, signed, profile, expected_container, now, *, internal_testflight=False):
    """Return non-identifying failure labels; do not print profile data."""
    allowed = profile.get("Entitlements", {})
    team = signed.get(TEAM)
    app_id = signed.get("application-identifier")
    if info.get("CFBundleIdentifier") != APP:
        return "wrong bundle identifier"
    if not isinstance(team, str) or not team or team != allowed.get(TEAM):
        return "signing team does not match profile"
    if app_id != f"{team}.{APP}" or allowed.get("application-identifier") != app_id:
        return "an explicit PitchLab provisioning profile is required"
    devices = profile.get("ProvisionedDevices")
    if internal_testflight:
        if (signed.get("get-task-allow", False) is not False
                or allowed.get("get-task-allow") is not False
                or "ProvisionedDevices" in profile or "ProvisionsAllDevices" in profile
                or allowed.get("beta-reports-active") is not True):
            return "not an App Store distribution signature and beta profile"
    else:
        if signed.get("get-task-allow") is not True or allowed.get("get-task-allow") is not True:
            return "not a development signature and profile"
        if not isinstance(devices, list) or not devices or profile.get("ProvisionsAllDevices"):
            return "not a registered-device development profile"
    expiration = profile.get("ExpirationDate")
    if not isinstance(expiration, datetime) or expiration.replace(tzinfo=timezone.utc) <= now:
        return "profile is expired or missing its expiration"
    allowed_containers = allowed.get(CONTAINERS)
    if (signed.get(CONTAINERS) != [expected_container] or not isinstance(allowed_containers, list)
            or expected_container not in allowed_containers):
        return "expected sole iCloud container is not signed and permitted"
    allowed_services = allowed.get(SERVICES)
    # Apple may encode a wildcard as a string in distribution profiles.
    if isinstance(allowed_services, str):
        allowed_services = [allowed_services]
    if (signed.get(SERVICES) != ["CloudKit"] or not isinstance(allowed_services, list)
            or not ({"CloudKit", "*"} & set(allowed_services))):
        return "CloudKit is not signed and permitted"
    signed_environment = signed.get(ENVIRONMENT)
    allowed_environment = allowed.get(ENVIRONMENT)
    if isinstance(allowed_environment, str):
        allowed_environment = [allowed_environment]
    expected_environment = "Production" if internal_testflight else "Development"
    if (signed_environment != expected_environment or not isinstance(allowed_environment, list)
            or expected_environment not in allowed_environment):
        return f"CloudKit {expected_environment} environment is not signed and permitted"
    if internal_testflight and any(key in signed for key in (
            "aps-environment", "com.apple.developer.ubiquity-container-identifiers",
            "com.apple.developer.ubiquity-kvstore-identifier")):
        return "unexpected push, iCloud Documents or key-value storage entitlement"
    return None


def profile_permits_leaf(profile, leaf):
    """Match the actual signing certificate, not the team identifier or name."""
    certs = profile.get("DeveloperCertificates")
    return (isinstance(leaf, bytes) and bool(leaf) and isinstance(certs, list)
            and all(isinstance(cert, bytes) and bool(cert) for cert in certs)
            and leaf in certs)


def signed_leaf(app):
    with tempfile.TemporaryDirectory(prefix="pitchlab-signing-") as directory:
        prefix = Path(directory) / "certificate"
        run("/usr/bin/codesign", "-d", f"--extract-certificates={prefix}", str(app))
        return (prefix.parent / "certificate0").read_bytes()


def run(*args):
    return subprocess.run(args, check=True, capture_output=True).stdout


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("app", type=Path, help="signed physical-device PitchLab.app")
    parser.add_argument("container", help="owner-approved sole container")
    parser.add_argument("--internal-testflight", action="store_true",
                        help="inspect distribution metadata for a Production CloudKit build; never uploads")
    args = parser.parse_args()
    if not args.container.startswith("iCloud.") or len(args.container) <= len("iCloud.") or "*" in args.container:
        parser.error("supply an explicit iCloud container")
    try:
        run("/usr/bin/codesign", "--verify", "--deep", "--strict", str(args.app))
        info = plistlib.loads((args.app / "Info.plist").read_bytes())
        signed = plistlib.loads(run("/usr/bin/codesign", "-d", "--entitlements", ":-", str(args.app)))
        profile = plistlib.loads(run(
            "/usr/bin/security", "cms", "-D", "-i", str(args.app / "embedded.mobileprovision")
        ))
        if not profile_permits_leaf(profile, signed_leaf(args.app)):
            failure = "signing certificate is not listed in the embedded profile"
        else:
            failure = validate(info, signed, profile, args.container, datetime.now(timezone.utc),
                               internal_testflight=args.internal_testflight)
    except (OSError, subprocess.CalledProcessError, plistlib.InvalidFileException, TypeError, AttributeError):
        failure = "could not verify the app signature or read the signed entitlements and profile"
    if failure:
        print(f"CloudKit signing preflight failed: {failure}.", file=sys.stderr)
        return 1
    print("CloudKit signing metadata matches. Runtime, schema, distribution and sync readiness are not verified.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
