import argparse
import json
import zipfile
from pathlib import Path
from typing import Optional, Tuple

from ifw_common import (
    REQUIRED_IFW_ENTRIES,
    compute_sha256,
    validate_manifest_dict,
    verify_bytes_ecdsa_p256,
)


def verify_ifw_package(
    ifw_path: Path,
    public_key_pem: Optional[Path] = None,
    max_partition_bytes: Optional[int] = None,
    expected_model: Optional[str] = None,
) -> Tuple[bool, str, Optional[dict]]:
    if not ifw_path.is_file():
        return False, f"File not found: {ifw_path}", None

    try:
        with zipfile.ZipFile(ifw_path, "r") as zf:
            names = set(zf.namelist())
            missing = [e for e in REQUIRED_IFW_ENTRIES if e not in names]
            if missing:
                return False, f"Missing required IFW entries: {missing}", None

            manifest = json.loads(zf.read("manifest.json").decode("utf-8"))
            ok, msg = validate_manifest_dict(manifest)
            if not ok:
                return False, f"Invalid manifest: {msg}", None

            if expected_model and manifest["model"] != expected_model:
                return False, f"Model mismatch: expected {expected_model}, got {manifest['model']}", manifest

            fw_bytes = zf.read("firmware.bin")
            sig_bytes = zf.read("firmware.sig")

            if len(fw_bytes) != manifest["firmware"]["size"]:
                return False, f"Size mismatch: manifest={manifest['firmware']['size']}, actual={len(fw_bytes)}", manifest

            if max_partition_bytes is not None and len(fw_bytes) > max_partition_bytes:
                return False, f"Firmware ({len(fw_bytes)} B) exceeds partition limit ({max_partition_bytes} B)", manifest

            actual_sha = compute_sha256(fw_bytes)
            if actual_sha != manifest["firmware"]["sha256"]:
                return False, f"SHA-256 mismatch: expected {manifest['firmware']['sha256']}, got {actual_sha}", manifest

            if not sig_bytes:
                return False, "Empty firmware.sig", manifest

            if public_key_pem is not None:
                sig_ok, sig_msg = verify_bytes_ecdsa_p256(fw_bytes, sig_bytes, public_key_pem)
                if not sig_ok:
                    return False, f"Signature verification failed: {sig_msg}", manifest

            return True, "IFW package verified OK", manifest
    except (zipfile.BadZipFile, UnicodeDecodeError, json.JSONDecodeError) as exc:
        return False, f"Corrupt IFW archive: {exc}", None


def main() -> int:
    parser = argparse.ArgumentParser(description="Verify InkFrame .ifw firmware package")
    parser.add_argument("package", type=Path, help="Path to .ifw file")
    parser.add_argument("--public-key", type=Path, help="ECDSA P-256 public key PEM")
    parser.add_argument("--max-partition-bytes", type=int, help="Max OTA partition capacity in bytes")
    parser.add_argument("--model", help="Expected device model, e.g. C4")
    args = parser.parse_args()

    ok, msg, _ = verify_ifw_package(
        args.package,
        public_key_pem=args.public_key,
        max_partition_bytes=args.max_partition_bytes,
        expected_model=args.model,
    )
    print(msg)
    return 0 if ok else 1


if __name__ == "__main__":
    raise SystemExit(main())
