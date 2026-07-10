from __future__ import annotations

import json
import os
import stat
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
RENDERER = ROOT / "skills/deploy-secure-vps-proxy/scripts/render_client_configs.py"
FIXTURE = ROOT / "tests/fixtures/apple-auto-result.json"


class RenderConfigTests(unittest.TestCase):
    def setUp(self) -> None:
        self.temp = tempfile.TemporaryDirectory()
        self.output = Path(self.temp.name) / "configs"
        subprocess.run(
            [sys.executable, str(RENDERER), str(FIXTURE), "--output-dir", str(self.output)],
            check=True,
            stdout=subprocess.PIPE,
            text=True,
        )

    def tearDown(self) -> None:
        self.temp.cleanup()

    def read(self, name: str) -> str:
        return (self.output / name).read_text(encoding="utf-8")

    def test_client_protocol_matrix(self) -> None:
        loon = self.read("loon.conf")
        qx = self.read("quantumult-x.snippet")
        egern = self.read("egern.yaml")
        surge = self.read("surge.conf")

        for marker in ("VLESS", "Hysteria2", "AnyTLS"):
            self.assertIn(marker, loon)
        self.assertIn("vless=", qx)
        self.assertIn("anytls=", qx)
        self.assertNotIn("hysteria2=", qx.lower())
        for marker in ("vless:", "hysteria2:", "anytls:"):
            self.assertIn(marker, egern)
        self.assertIn("hysteria2", surge)
        self.assertIn("anytls", surge)
        self.assertNotIn("vless", surge.lower())

    def test_standard_tls_verification_remains_enabled(self) -> None:
        qx = self.read("quantumult-x.snippet")
        loon = self.read("loon.conf")
        egern = self.read("egern.yaml")
        surge = self.read("surge.conf")
        self.assertIn("tls-verification=true", qx)
        self.assertIn("AnyTLS", loon)
        self.assertIn("skip-cert-verify=false", loon)
        self.assertNotIn("skip_tls_verify: true", egern)
        self.assertNotIn("skip-cert-verify=true", surge)
        reality_lines = [line for line in loon.splitlines() if "Reality = VLESS" in line]
        self.assertEqual(1, len(reality_lines))
        self.assertIn("public-key=", reality_lines[0])
        self.assertIn("short-id=", reality_lines[0])

    def test_output_permissions_are_private(self) -> None:
        self.assertEqual(0o700, stat.S_IMODE(self.output.stat().st_mode))
        for path in self.output.iterdir():
            self.assertEqual(0o600, stat.S_IMODE(path.stat().st_mode), path.name)

    def test_private_reality_key_is_not_rendered(self) -> None:
        for path in self.output.iterdir():
            content = path.read_text(encoding="utf-8")
            self.assertNotIn("reality_private", content)
            self.assertNotIn("private_key", content)

    def test_invalid_result_is_rejected(self) -> None:
        invalid = Path(self.temp.name) / "invalid.json"
        data = json.loads(FIXTURE.read_text(encoding="utf-8"))
        del data["anytls_password"]
        invalid.write_text(json.dumps(data), encoding="utf-8")
        result = subprocess.run(
            [sys.executable, str(RENDERER), str(invalid), "--output-dir", str(Path(self.temp.name) / "bad")],
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
        )
        self.assertNotEqual(0, result.returncode)


if __name__ == "__main__":
    unittest.main()
