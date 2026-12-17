import unittest

from check_release import precedence, verify_candidate


class ReleasePreflightTests(unittest.TestCase):
    def test_examples(self):
        for v in ("0.0.0", "0.3.0-dev.1", "1.2.3-alpha.1+build.000", "1.0.0-0a.00-"):
            precedence(v)

    def test_reject_invalid(self):
        for v in (
            "v1.0.0", "01.0.0", "1.00.0", "1.0.00", "1.0", "1.0.0-01",
            "1.0.0-", "1.0.0+", "1.0.0-alpha..1", "1.0.0-α", "1.0.0\n",
        ):
            with self.subTest(v=v), self.assertRaises(ValueError):
                precedence(v)

    def test_precedence(self):
        versions = [
            "1.0.0-alpha", "1.0.0-alpha.1", "1.0.0-alpha.beta", "1.0.0-beta",
            "1.0.0-beta.2", "1.0.0-beta.11", "1.0.0-rc.1", "1.0.0",
        ]
        self.assertEqual(sorted(reversed(versions), key=precedence), versions)
        self.assertEqual(precedence("1.0.0+x"), precedence("1.0.0+y"))
        self.assertLess(precedence("9" * 5000 + ".0.0"), precedence("1" + "0" * 5000 + ".0.0"))

    def test_reject_bad_candidate(self):
        with self.assertRaises(ValueError):
            verify_candidate("web", "1.2.3", "apple-v1.2.3", [])
        for history in ("web-v1.2.3", "web-v1.2.4", "web-v1.2.3+other", "web-v01.2.3"):
            with self.subTest(history=history), self.assertRaises(ValueError):
                verify_candidate("web", "1.2.3", "web-v1.2.3", [history])

    def test_check_platform_history_independently(self):
        verify_candidate(
            "web", "1.2.3-rc.10", "web-v1.2.3-rc.10",
            ["web-v1.2.3-rc.2", "apple-v99.0.0", "legacy-cut"],
        )


if __name__ == "__main__":
    unittest.main()
