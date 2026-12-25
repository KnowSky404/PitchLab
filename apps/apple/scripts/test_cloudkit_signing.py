import copy
from datetime import datetime, timezone
import unittest

from check_cloudkit_signing import APP, CONTAINERS, ENVIRONMENT, SERVICES, TEAM, profile_permits_leaf, validate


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

    def test_internal_distribution_rejects_other_environment_and_profiles(self):
        def result():
            return validate({"CFBundleIdentifier": APP}, self.signed, self.profile,
                            self.container, self.now, internal_testflight=True)

        self.assertIn("distribution", result())
        del self.profile["ProvisionedDevices"]
        allowed = self.profile["Entitlements"]
        allowed["beta-reports-active"] = True
        allowed["get-task-allow"] = False
        allowed[ENVIRONMENT] = ["Development", "Production"]
        allowed[SERVICES] = ["*"]
        self.signed.pop("get-task-allow")
        self.assertIn("Production", result())
        self.signed[ENVIRONMENT] = "Production"
        self.assertIsNone(result())
        allowed[SERVICES] = "*"
        self.assertIsNone(result())
        allowed[SERVICES] = "CloudDocuments"
        self.assertIn("CloudKit", result())
        allowed[SERVICES] = "*"
        self.signed[SERVICES] = ["*"]
        self.assertIn("CloudKit", result())
        self.signed[SERVICES] = ["CloudKit"]
        self.signed["aps-environment"] = "production"
        self.assertIn("unexpected", result())
        self.signed.pop("aps-environment")
        self.profile["ProvisionsAllDevices"] = True
        self.assertIn("distribution", result())

    def test_profile_must_list_exact_leaf_and_not_only_another_chain_certificate(self):
        profile = {"DeveloperCertificates": [b"other leaf", b"issuing certificate"]}
        self.assertFalse(profile_permits_leaf(profile, b"the leaf"))
        profile["DeveloperCertificates"].append(b"the leaf")
        self.assertTrue(profile_permits_leaf(profile, b"the leaf"))

    def test_profile_certificate_metadata_fails_closed(self):
        for certs, leaf in ((None, b"leaf"), (b"leaf", b"leaf"), ([], b"leaf"),
                            ([b"leaf", "not bytes"], b"leaf"), ([b""], b"")):
            with self.subTest(certs=certs, leaf=leaf):
                self.assertFalse(profile_permits_leaf({"DeveloperCertificates": certs}, leaf))
