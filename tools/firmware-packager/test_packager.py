import subprocess
import sys
import tempfile
import unittest
import zipfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from build_package import build_ifw_package
from generate_manifest import build_manifest
from verify_package import verify_ifw_package


class FirmwarePackagerTests(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = tempfile.TemporaryDirectory()
        self.dir = Path(self.tmp.name)
        self.priv_key = self.dir / "test_priv.pem"
        self.pub_key = self.dir / "test_pub.pem"

        subprocess.run(
            ["openssl", "ecparam", "-name", "prime256v1", "-genkey", "-noout", "-out", str(self.priv_key)],
            check=True,
            capture_output=True,
        )
        subprocess.run(
            ["openssl", "ec", "-in", str(self.priv_key), "-pubout", "-out", str(self.pub_key)],
            check=True,
            capture_output=True,
        )

        self.fw_bin = self.dir / "firmware.bin"
        self.fw_bin.write_bytes(b"INKFRAME_TEST_FIRMWARE_" * 100)
        self.notes = self.dir / "release-notes.md"
        self.notes.write_text("# v1.1.0\n- OTA support\n", encoding="utf-8")

    def tearDown(self) -> None:
        self.tmp.cleanup()

    def _build_valid_ifw(self, name: str = "InkFrame-C4-v1.1.0.ifw") -> Path:
        import json

        manifest = build_manifest(self.fw_bin, model="C4", firmware_version="1.1.0", minimum_firmware_version="1.0.0")
        manifest_path = self.dir / "manifest.json"
        manifest_path.write_text(json.dumps(manifest), encoding="utf-8")
        out_ifw = self.dir / name
        return build_ifw_package(
            firmware_bin=self.fw_bin,
            manifest_json=manifest_path,
            output_ifw=out_ifw,
            release_notes=self.notes,
            private_key_pem=self.priv_key,
        )

    def test_build_and_verify_success(self) -> None:
        ifw = self._build_valid_ifw()
        ok, msg, manifest = verify_ifw_package(
            ifw,
            public_key_pem=self.pub_key,
            max_partition_bytes=1728 * 1024,
            expected_model="C4",
        )
        self.assertTrue(ok, msg)
        self.assertIsNotNone(manifest)
        self.assertEqual(manifest["firmware_version"], "1.1.0")

    def test_reject_wrong_model(self) -> None:
        ifw = self._build_valid_ifw()
        ok, msg, _ = verify_ifw_package(ifw, public_key_pem=self.pub_key, expected_model="C3")
        self.assertFalse(ok)
        self.assertIn("Model mismatch", msg)

    def test_reject_oversized_firmware(self) -> None:
        ifw = self._build_valid_ifw()
        ok, msg, _ = verify_ifw_package(ifw, public_key_pem=self.pub_key, max_partition_bytes=100)
        self.assertFalse(ok)
        self.assertIn("exceeds partition limit", msg)

    def test_reject_tampered_firmware_or_signature(self) -> None:
        ifw = self._build_valid_ifw()
        tampered = self.dir / "tampered.ifw"
        with zipfile.ZipFile(ifw, "r") as zin, zipfile.ZipFile(tampered, "w") as zout:
            for item in zin.infolist():
                data = zin.read(item.filename)
                if item.filename == "firmware.sig":
                    data = b"\x00" * len(data)
                zout.writestr(item, data)

        ok, msg, _ = verify_ifw_package(tampered, public_key_pem=self.pub_key)
        self.assertFalse(ok)
        self.assertIn("Signature verification failed", msg)


if __name__ == "__main__":
    unittest.main()
