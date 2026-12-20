import hashlib
import re
import shutil
import subprocess
import tempfile
from pathlib import Path
from typing import Any, Dict, Tuple

SEMVER_RE = re.compile(r"^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)(?:-[0-9A-Za-z.-]+)?$")
SHA256_RE = re.compile(r"^[0-9a-f]{64}$")

REQUIRED_IFW_ENTRIES = (
    "manifest.json",
    "firmware.bin",
    "firmware.sig",
    "release-notes.md",
)


def compute_sha256(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def is_valid_semver(version: str) -> bool:
    return isinstance(version, str) and bool(SEMVER_RE.match(version))


def compare_semver(a: str, b: str) -> int:
    """Compare core X.Y.Z semver strings. Returns -1, 0, or 1."""
    pa = [int(x) for x in a.split("-")[0].split(".")]
    pb = [int(x) for x in b.split("-")[0].split(".")]
    if pa < pb:
        return -1
    if pa > pb:
        return 1
    return 0


def validate_manifest_dict(manifest: Dict[str, Any]) -> Tuple[bool, str]:
    if not isinstance(manifest, dict):
        return False, "manifest must be a JSON object"
    if manifest.get("format") != "IFW":
        return False, "manifest.format must be 'IFW'"
    if manifest.get("format_version") != 1:
        return False, "manifest.format_version must be 1"
    if manifest.get("product") != "InkFrame":
        return False, "manifest.product must be 'InkFrame'"
    if not isinstance(manifest.get("model"), str) or not manifest["model"]:
        return False, "manifest.model must be a non-empty string"
    if not isinstance(manifest.get("hardware_revision"), str) or not manifest["hardware_revision"]:
        return False, "manifest.hardware_revision must be a non-empty string"
    if manifest.get("mcu") != "ESP32-C3":
        return False, "manifest.mcu must be 'ESP32-C3'"

    fw_ver = manifest.get("firmware_version", "")
    min_ver = manifest.get("minimum_firmware_version", "")
    if not is_valid_semver(fw_ver):
        return False, f"invalid firmware_version: {fw_ver!r}"
    if not is_valid_semver(min_ver):
        return False, f"invalid minimum_firmware_version: {min_ver!r}"

    proto = manifest.get("protocol_version")
    if not isinstance(proto, int) or proto < 1:
        return False, "manifest.protocol_version must be an integer >= 1"

    display = manifest.get("display")
    if not isinstance(display, dict):
        return False, "manifest.display must be an object"
    for key in ("width", "height", "color_count"):
        if not isinstance(display.get(key), int) or display[key] <= 0:
            return False, f"manifest.display.{key} must be a positive integer"
    if not isinstance(display.get("driver"), str) or not display["driver"]:
        return False, "manifest.display.driver must be a non-empty string"

    fw = manifest.get("firmware")
    if not isinstance(fw, dict):
        return False, "manifest.firmware must be an object"
    if fw.get("file") != "firmware.bin":
        return False, "manifest.firmware.file must be 'firmware.bin'"
    if not isinstance(fw.get("size"), int) or fw["size"] <= 0:
        return False, "manifest.firmware.size must be a positive integer"
    if not isinstance(fw.get("sha256"), str) or not SHA256_RE.match(fw["sha256"]):
        return False, "manifest.firmware.sha256 must be 64 lowercase hex chars"

    sec = manifest.get("security")
    if not isinstance(sec, dict):
        return False, "manifest.security must be an object"
    if sec.get("signature_algorithm") != "ECDSA-P256-SHA256":
        return False, "manifest.security.signature_algorithm must be 'ECDSA-P256-SHA256'"
    if sec.get("signature_file") != "firmware.sig":
        return False, "manifest.security.signature_file must be 'firmware.sig'"
    if not isinstance(sec.get("key_id"), str) or not sec["key_id"]:
        return False, "manifest.security.key_id must be a non-empty string"

    return True, "ok"


def _find_openssl() -> str:
    exe = shutil.which("openssl")
    if not exe:
        raise RuntimeError("openssl CLI not found on PATH")
    return exe


def sign_bytes_ecdsa_p256(data: bytes, private_key_pem: Path) -> bytes:
    openssl = _find_openssl()
    with tempfile.TemporaryDirectory() as tmp:
        tmp_dir = Path(tmp)
        in_file = tmp_dir / "firmware.bin"
        sig_file = tmp_dir / "firmware.sig"
        in_file.write_bytes(data)
        res = subprocess.run(
            [openssl, "dgst", "-sha256", "-sign", str(private_key_pem), "-out", str(sig_file), str(in_file)],
            capture_output=True,
            text=True,
        )
        if res.returncode != 0:
            raise RuntimeError(f"openssl sign failed: {res.stderr.strip()}")
        return sig_file.read_bytes()


def verify_bytes_ecdsa_p256(data: bytes, signature: bytes, public_key_pem: Path) -> Tuple[bool, str]:
    openssl = _find_openssl()
    with tempfile.TemporaryDirectory() as tmp:
        tmp_dir = Path(tmp)
        in_file = tmp_dir / "firmware.bin"
        sig_file = tmp_dir / "firmware.sig"
        in_file.write_bytes(data)
        sig_file.write_bytes(signature)
        res = subprocess.run(
            [openssl, "dgst", "-sha256", "-verify", str(public_key_pem), "-signature", str(sig_file), str(in_file)],
            capture_output=True,
            text=True,
        )
        if res.returncode == 0:
            return True, res.stdout.strip() or "Verified OK"
        return False, res.stderr.strip() or res.stdout.strip() or "Signature verification failed"
