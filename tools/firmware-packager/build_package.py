import argparse
import json
import zipfile
from pathlib import Path
from typing import Optional

from ifw_common import compute_sha256, sign_bytes_ecdsa_p256, validate_manifest_dict


def build_ifw_package(
    firmware_bin: Path,
    manifest_json: Path,
    output_ifw: Path,
    release_notes: Path,
    signature_file: Optional[Path] = None,
    private_key_pem: Optional[Path] = None,
) -> Path:
    fw_bytes = firmware_bin.read_bytes()
    manifest = json.loads(manifest_json.read_text(encoding="utf-8"))
    ok, msg = validate_manifest_dict(manifest)
    if not ok:
        raise ValueError(f"Invalid manifest: {msg}")

    if manifest["firmware"]["size"] != len(fw_bytes):
        raise ValueError("manifest.firmware.size does not match firmware.bin length")
    if manifest["firmware"]["sha256"] != compute_sha256(fw_bytes):
        raise ValueError("manifest.firmware.sha256 does not match firmware.bin")

    if signature_file is not None:
        sig_bytes = signature_file.read_bytes()
    elif private_key_pem is not None:
        sig_bytes = sign_bytes_ecdsa_p256(fw_bytes, private_key_pem)
    else:
        raise ValueError("Either --signature or --sign-key must be provided")

    if not sig_bytes:
        raise ValueError("Signature cannot be empty")

    notes_bytes = release_notes.read_bytes()
    output_ifw.parent.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(output_ifw, "w", compression=zipfile.ZIP_DEFLATED) as zf:
        zf.writestr("manifest.json", json.dumps(manifest, indent=2) + "\n")
        zf.writestr("firmware.bin", fw_bytes)
        zf.writestr("firmware.sig", sig_bytes)
        zf.writestr("release-notes.md", notes_bytes)

    return output_ifw


def main() -> int:
    parser = argparse.ArgumentParser(description="Build InkFrame .ifw firmware package")
    parser.add_argument("--firmware", required=True, type=Path)
    parser.add_argument("--manifest", required=True, type=Path)
    parser.add_argument("--notes", required=True, type=Path, help="Path to release-notes.md")
    parser.add_argument("--signature", type=Path, help="Pre-generated firmware.sig")
    parser.add_argument("--sign-key", type=Path, help="ECDSA P-256 private key PEM (for CI/release signing)")
    parser.add_argument("--output", required=True, type=Path, help="Output .ifw file path")
    args = parser.parse_args()

    out = build_ifw_package(
        firmware_bin=args.firmware,
        manifest_json=args.manifest,
        output_ifw=args.output,
        release_notes=args.notes,
        signature_file=args.signature,
        private_key_pem=args.sign_key,
    )
    print(f"Built IFW package: {out} ({out.stat().st_size} bytes)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
