import copy
from datetime import datetime, timezone
import unittest

from check_cloudkit_signing import APP, CONTAINERS, ENVIRONMENT, SERVICES, TEAM, validate


class CloudKitSigningTests(unittest.TestCase):
    now = datetime(2026, 12, 20, tzinfo=timezone.utc)
    container = "iCloud.example.synthetic"

    def setUp(self):
        self.signed = {
            TEAM: "SYNTHETIC1",
            "application-identifier": f"SYNTHETIC1.{APP}",
            "get-task-allow": True,
            CONTAINERS: [self.container],
            SERVICES: ["CloudKit"],
            ENVIRONMENT: "Development",
        }
        self.profile = {
            "Entitlements": copy.deepcopy(self.signed),
            "ExpirationDate": datetime(2027, 1, 1),
            "ProvisionedDevices": ["synthetic-device"],
        }

    def validate(self):
        return validate({"CFBundleIdentifier": APP}, self.signed, self.profile, self.container, self.now)

    def test_accepts_development_in_profile_environment_list(self):
        self.profile["Entitlements"][ENVIRONMENT] = ["Development", "Production"]
        self.assertIsNone(self.validate())

    def test_plain_beta_profile_wildcard_is_not_eligible(self):
        self.profile["Entitlements"]["application-identifier"] = "SYNTHETIC1.*"
        self.assertIn("explicit", self.validate())

    def test_missing_cloudkit_or_wrong_container_is_not_eligible(self):
        self.profile["Entitlements"].pop(CONTAINERS)
        self.assertIn("container", self.validate())
        self.profile["Entitlements"][CONTAINERS] = [self.container]
        self.signed.pop(SERVICES)
        self.assertIn("CloudKit", self.validate())

    def test_rejects_production_or_accidental_second_container(self):
        self.signed[ENVIRONMENT] = "Production"
        self.assertIn("Development", self.validate())
        self.signed[ENVIRONMENT] = "Development"
        self.signed[CONTAINERS].append("iCloud.example.unapproved")
        self.assertIn("container", self.validate())

    def test_rejects_expired_profile_and_unknown_team(self):
        self.profile["ExpirationDate"] = datetime(2026, 1, 1)
        self.assertIn("expired", self.validate())
        self.signed[TEAM] = "OTHERTEAM1"
        self.assertIn("team", self.validate())
