"""Tests for the pure renderer. No root privileges required."""
import pathlib
import subprocess
import tempfile
import unittest

RENDER = pathlib.Path(__file__).resolve().parents[1] / "root/usr/libexec/passwall2-killswitch/render"

class RenderTests(unittest.TestCase):
    def render(self, mode="strict", devices="br-lan\n", endpoints="tcp,198.51.100.2,443\nudp,2001:db8::2,443\n", ir4="203.0.113.0/24\n", ir6="2001:db8:2::/48\n"):
        with tempfile.TemporaryDirectory() as d:
            paths = []
            for name, value in zip(("devices", "endpoints", "ir4", "ir6"), (devices, endpoints, ir4, ir6)):
                p = pathlib.Path(d) / name
                p.write_text(value)
                paths.append(str(p))
            (pathlib.Path(d) / "plan").write_text("1 accept all\n")
            for family, value in [(4, ir4), (6, ir6)]:
                (pathlib.Path(d) / f"set1_{family}").write_text(value)
            return subprocess.run([str(RENDER), mode, *paths[:2], d], capture_output=True, text=True)

    def test_strict_has_no_country_exceptions(self):
        r = self.render()
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("add table inet pw2ks\ndelete table inet pw2ks", r.stdout)
        self.assertNotIn("203.0.113.0/24", r.stdout)
        self.assertNotIn("2001:db8:2::/48", r.stdout)
        forward, egress = r.stdout.split("chain egress_guard")
        self.assertNotIn("198.51.100.2", forward)
        self.assertIn("ip daddr 198.51.100.2 tcp dport 443", egress)
        self.assertIn("ip6 daddr 2001:db8::2 udp dport 443", egress)
        self.assertIn("tcp dport { 53, 853 } counter drop", forward)
        self.assertIn("udp dport { 53, 853 } counter drop", egress)
        self.assertNotIn("ct state established", r.stdout)

    def test_smart_has_only_validated_country_lists(self):
        r = self.render(mode="smart")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("203.0.113.0/24", r.stdout)
        self.assertIn("2001:db8:2::/48", r.stdout)

    def test_reject_injection_and_wildcards(self):
        for kwargs in (
            {"devices": 'wan*"\n'}, {"devices": 'br-lan\n"; accept; #\n'},
            {"endpoints": "tcp,1.2.3.4,0\n"}, {"endpoints": "tcp,evil.example,443\n"},
            {"endpoints": "tcp,0.0.0.0,443\n"}, {"endpoints": "tcp,1.2.3.4;accept,443\n"},
            {"endpoints": "udp,1.2.3.4,65536\n"},
            {"mode": "smart", "ir4": "0.0.0.0/0\n"},
            {"mode": "smart", "ir6": "::/0\n"},
            {"mode": "invalid"},
        ):
            with self.subTest(kwargs=kwargs):
                self.assertNotEqual(self.render(**kwargs).returncode, 0)

if __name__ == "__main__":
    unittest.main()
