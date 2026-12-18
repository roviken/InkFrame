import argparse
import json
from pathlib import Path

from ifw_common import compute_sha256, validate_manifest_dict


def build_manifest(
    firmware_bin: Path,
    model: str,
    firmware_version: str,
    minimum_firmware_version: str,
    hardware_revision: str = "1.0",
    mcu: str = "ESP32-C3",
    protocol_version: int = 1,
    width: int = 400,
    height: int = 300,
    driver: str = "JD79668",
    color_count: int = 4,
    key_id: str = "inkframe-release-v1",
) -> dict:
    data = firmware_bin.read_bytes()
    manifest = {
        "format": "IFW",
        "format_version": 1,
        "product": "InkFrame",
        "model": model,
        "hardware_revision": hardware_revision,
        "mcu": mcu,
        "firmware_version": firmware_version,
        "minimum_firmware_version": minimum_firmware_version,
        "protocol_version": protocol_version,
        "display": {
            "width": width,
            "height": height,
            "driver": driver,
            "color_count": color_count,
        },
        "firmware": {
            "file": "firmware.bin",
            "size": len(data),
            "sha256": compute_sha256(data),
        },
        "security": {
            "signature_algorithm": "ECDSA-P256-SHA256",
            "signature_file": "firmware.sig",
            "key_id": key_id,
        },
    }
    ok, msg = validate_manifest_dict(manifest)
    if not ok:
        raise ValueError(f"Generated manifest invalid: {msg}")
    return manifest


def main() -> int:
    parser = argparse.ArgumentParser(description="Generate InkFrame IFW manifest.json")
    parser.add_argument("--firmware", required=True, type=Path, help="Path to firmware.bin")
    parser.add_argument("--output", required=True, type=Path, help="Output manifest.json path")
    parser.add_argument("--model", default="C4")
    parser.add_argument("--version", required=True, help="Firmware SemVer, e.g. 1.1.0")
    parser.add_argument("--min-version", default="1.0.0")
    parser.add_argument("--hw-rev", default="1.0")
    parser.add_argument("--protocol-version", type=int, default=1)
    parser.add_argument("--width", type=int, default=400)
    parser.add_argument("--height", type=int, default=300)
    parser.add_argument("--driver", default="JD79668")
    parser.add_argument("--color-count", type=int, default=4)
    parser.add_argument("--key-id", default="inkframe-release-v1")
    args = parser.parse_args()

    manifest = build_manifest(
        firmware_bin=args.firmware,
        model=args.model,
        firmware_version=args.version,
        minimum_firmware_version=args.min_version,
        hardware_revision=args.hw_rev,
        protocol_version=args.protocol_version,
        width=args.width,
        height=args.height,
        driver=args.driver,
        color_count=args.color_count,
        key_id=args.key_id,
    )
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    print(f"Generated manifest: {args.output} (size={manifest['firmware']['size']}, sha256={manifest['firmware']['sha256']})")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
