#!/usr/bin/env python3
"""Validate ESP32-C3 partition tables, sdkconfig composition, and build images."""

from __future__ import annotations

import argparse
import csv
import re
import sys
from dataclasses import dataclass
from pathlib import Path
from typing import Dict, List, Optional, Sequence, Tuple

APP_ALIGN = 0x10000  # 64 KB required for ESP-IDF app partitions
DATA_ALIGN = 0x1000  # 4 KB flash sector size
BOOTLOADER_OFFSET = 0x0
PARTITION_TABLE_OFFSET = 0x8000
PARTITION_TABLE_SIZE = 0x1000  # 0x8000..0x9000 reserved for partition table
FIRST_USABLE_OFFSET = PARTITION_TABLE_OFFSET + PARTITION_TABLE_SIZE  # 0x9000
MIN_OTADATA_SIZE = 0x2000  # 2 sectors required for safe OTA switching
ESP_IMAGE_MAGIC = 0xE9

VALID_TYPES = {"app", "data"}
VALID_APP_SUBTYPES = {"factory", "test"} | {f"ota_{i}" for i in range(16)}
VALID_DATA_SUBTYPES = {
    "ota",
    "phy",
    "nvs",
    "coredump",
    "nvs_keys",
    "efuse",
    "undefined",
    "esphttpd",
    "fat",
    "spiffs",
    "littlefs",
}
UNIQUE_OTA_SUBTYPES = {
    ("data", "ota"),
    ("app", "ota_0"),
    ("app", "ota_1"),
}


@dataclass(frozen=True)
class FlashProfile:
    key: str
    label: str
    flash_bytes: int
    defaults_files: Tuple[str, ...]
    partition_csv: str

    @property
    def other_labels(self) -> Tuple[str, ...]:
        return tuple(p.label for p in FLASH_PROFILES.values() if p.key != self.key)


FLASH_PROFILES: Dict[str, FlashProfile] = {
    "4mb": FlashProfile(
        key="4mb",
        label="4MB",
        flash_bytes=4 * 1024 * 1024,
        defaults_files=("sdkconfig.defaults", "sdkconfig.defaults.4mb"),
        partition_csv="partitions/partitions_4mb.csv",
    ),
    "8mb": FlashProfile(
        key="8mb",
        label="8MB",
        flash_bytes=8 * 1024 * 1024,
        defaults_files=("sdkconfig.defaults", "sdkconfig.defaults.8mb"),
        partition_csv="partitions/partitions_8mb.csv",
    ),
}

COMMON_REQUIRED_CONFIG: Dict[str, str] = {
    "CONFIG_IDF_TARGET": '"esp32c3"',
    "CONFIG_BOOTLOADER_APP_ROLLBACK_ENABLE": "y",
    "CONFIG_PARTITION_TABLE_CUSTOM": "y",
    "CONFIG_PARTITION_TABLE_MD5": "y",
    "CONFIG_BT_ENABLED": "y",
    "CONFIG_BT_NIMBLE_ENABLED": "y",
}

SIZE_SUFFIX_MULT = {
    "k": 1024,
    "m": 1024 * 1024,
}


@dataclass(frozen=True)
class Partition:
    name: str
    ptype: str
    subtype: str
    offset: int
    size: int
    flags: str
    line_no: int

    @property
    def end(self) -> int:
        return self.offset + self.size


@dataclass
class ValidationReport:
    errors: List[str]
    warnings: List[str]
    partitions: List[Partition]
    ota_slot_bytes: int = 0
    app_bytes: Optional[int] = None
    bootloader_bytes: Optional[int] = None

    @property
    def ok(self) -> bool:
        return not self.errors


def parse_int_value(raw: str) -> int:
    text = raw.strip()
    if not text:
        raise ValueError("empty integer value")
    if text[-1].lower() in SIZE_SUFFIX_MULT and not text.lower().startswith("0x"):
        mult = SIZE_SUFFIX_MULT[text[-1].lower()]
        return int(text[:-1], 0) * mult
    return int(text, 0)


def parse_partitions_csv(csv_path: Path) -> List[Partition]:
    partitions: List[Partition] = []
    text = csv_path.read_text(encoding="utf-8")
    for line_no, raw_line in enumerate(text.splitlines(), start=1):
        line = raw_line.strip()
        if not line or line.startswith("#"):
            continue
        row = [cell.strip() for cell in next(csv.reader([line]))]
        if len(row) < 5:
            raise ValueError(
                f"{csv_path}:{line_no}: expected at least 5 CSV columns, got {len(row)}: {raw_line!r}"
            )
        name, ptype, subtype, offset_raw, size_raw = row[:5]
        flags = row[5] if len(row) > 5 else ""
        if not name:
            raise ValueError(f"{csv_path}:{line_no}: partition name is empty")
        if not offset_raw:
            raise ValueError(
                f"{csv_path}:{line_no}: partition '{name}' must specify an explicit offset"
            )
        offset = parse_int_value(offset_raw)
        size = parse_int_value(size_raw)
        partitions.append(
            Partition(
                name=name,
                ptype=ptype.lower(),
                subtype=subtype.lower(),
                offset=offset,
                size=size,
                flags=flags,
                line_no=line_no,
            )
        )
    return partitions


def parse_sdkconfig_file(path: Path) -> Dict[str, str]:
    values: Dict[str, str] = {}
    for raw_line in path.read_text(encoding="utf-8").splitlines():
        line = raw_line.strip()
        if not line:
            continue
        if line.startswith("#"):
            m = re.match(r"^#\s*(CONFIG_[A-Za-z0-9_]+)\s+is not set$", line)
            if m:
                values[m.group(1)] = "n"
            continue
        if "=" not in line:
            continue
        key, val = line.split("=", 1)
        key = key.strip()
        if key.startswith("CONFIG_"):
            values[key] = val.strip()
    return values


def compose_sdkconfig_defaults(paths: Sequence[Path]) -> Dict[str, str]:
    merged: Dict[str, str] = {}
    for path in paths:
        merged.update(parse_sdkconfig_file(path))
    return merged


def validate_sdkconfig_values(
    values: Dict[str, str],
    profile: FlashProfile,
    source_name: str,
) -> List[str]:
    errors: List[str] = []

    for key, expected in COMMON_REQUIRED_CONFIG.items():
        actual = values.get(key)
        if actual != expected:
            errors.append(
                f"{source_name}: expected {key}={expected}, got {actual!r}"
            )

    expected_flag = f"CONFIG_ESPTOOLPY_FLASHSIZE_{profile.label}"
    if values.get(expected_flag) != "y":
        errors.append(
            f"{source_name}: expected {expected_flag}=y, got {values.get(expected_flag)!r}"
        )

    for other_label in profile.other_labels:
        other_flag = f"CONFIG_ESPTOOLPY_FLASHSIZE_{other_label}"
        if values.get(other_flag) == "y":
            errors.append(
                f"{source_name}: conflicting flash flag {other_flag}=y for profile {profile.key}"
            )
    if values.get("CONFIG_ESPTOOLPY_FLASHSIZE_2MB") == "y":
        errors.append(
            f"{source_name}: conflicting flash flag CONFIG_ESPTOOLPY_FLASHSIZE_2MB=y for profile {profile.key}"
        )

    expected_flash_str = f'"{profile.label}"'
    actual_flash_str = values.get("CONFIG_ESPTOOLPY_FLASHSIZE")
    if actual_flash_str != expected_flash_str:
        errors.append(
            f"{source_name}: expected CONFIG_ESPTOOLPY_FLASHSIZE={expected_flash_str}, got {actual_flash_str!r}"
        )

    expected_csv = f'"{profile.partition_csv}"'
    actual_csv = values.get("CONFIG_PARTITION_TABLE_CUSTOM_FILENAME")
    if actual_csv != expected_csv:
        errors.append(
            f"{source_name}: expected CONFIG_PARTITION_TABLE_CUSTOM_FILENAME={expected_csv}, got {actual_csv!r}"
        )

    return errors


def validate_partitions(
    csv_path: Path,
    profile: FlashProfile,
) -> ValidationReport:
    errors: List[str] = []
    warnings: List[str] = []
    partitions: List[Partition] = []

    try:
        partitions = parse_partitions_csv(csv_path)
    except (OSError, ValueError) as exc:
        return ValidationReport(errors=[str(exc)], warnings=[], partitions=[])

    if not partitions:
        return ValidationReport(
            errors=[f"{csv_path}: partition table is empty"],
            warnings=[],
            partitions=[],
        )

    seen_names: Dict[str, int] = {}
    by_subtype: Dict[Tuple[str, str], List[Partition]] = {}

    for part in partitions:
        if part.name in seen_names:
            errors.append(
                f"Duplicate partition name '{part.name}' (lines {seen_names[part.name]} and {part.line_no})"
            )
        seen_names[part.name] = part.line_no

        if part.ptype not in VALID_TYPES:
            errors.append(
                f"Partition '{part.name}': invalid type '{part.ptype}'"
            )
        elif part.ptype == "app" and part.subtype not in VALID_APP_SUBTYPES:
            errors.append(
                f"Partition '{part.name}': invalid app subtype '{part.subtype}'"
            )
        elif part.ptype == "data" and part.subtype not in VALID_DATA_SUBTYPES:
            errors.append(
                f"Partition '{part.name}': invalid data subtype '{part.subtype}'"
            )

        subtype_key = (part.ptype, part.subtype)
        subtype_entries = by_subtype.setdefault(subtype_key, [])
        subtype_entries.append(part)
        if subtype_key in UNIQUE_OTA_SUBTYPES and len(subtype_entries) > 1:
            first = subtype_entries[0]
            errors.append(
                f"Duplicate unique OTA partition ({part.ptype}/{part.subtype}): "
                f"'{first.name}' (line {first.line_no}) and '{part.name}' (line {part.line_no})"
            )

        if part.size <= 0:
            errors.append(
                f"Partition '{part.name}': size must be positive, got 0x{part.size:X}"
            )
            continue

        if part.offset < FIRST_USABLE_OFFSET:
            errors.append(
                f"Partition '{part.name}': offset 0x{part.offset:X} overlaps bootloader/partition table region (< 0x{FIRST_USABLE_OFFSET:X})"
            )

        if part.end > profile.flash_bytes:
            errors.append(
                f"Partition '{part.name}': range [0x{part.offset:X}, 0x{part.end:X}) exceeds {profile.label} flash capacity (0x{profile.flash_bytes:X})"
            )

        if part.ptype == "app":
            if part.offset % APP_ALIGN != 0:
                errors.append(
                    f"App partition '{part.name}': offset 0x{part.offset:X} is not 64KB (0x{APP_ALIGN:X}) aligned"
                )
            if part.size % APP_ALIGN != 0:
                errors.append(
                    f"App partition '{part.name}': size 0x{part.size:X} is not 64KB (0x{APP_ALIGN:X}) aligned"
                )
        elif part.ptype == "data":
            if part.offset % DATA_ALIGN != 0:
                errors.append(
                    f"Data partition '{part.name}': offset 0x{part.offset:X} is not 4KB (0x{DATA_ALIGN:X}) aligned"
                )
            if part.size % DATA_ALIGN != 0:
                errors.append(
                    f"Data partition '{part.name}': size 0x{part.size:X} is not 4KB (0x{DATA_ALIGN:X}) aligned"
                )

    # Check overlaps across all partitions sorted by offset.
    ordered = sorted(partitions, key=lambda p: (p.offset, p.end))
    for prev, curr in zip(ordered, ordered[1:]):
        if prev.end > curr.offset:
            errors.append(
                f"Partitions '{prev.name}' [0x{prev.offset:X}, 0x{prev.end:X}) and '{curr.name}' [0x{curr.offset:X}, 0x{curr.end:X}) overlap"
            )

    required_subtypes = [
        ("data", "nvs"),
        ("data", "ota"),
        ("data", "phy"),
        ("app", "ota_0"),
        ("app", "ota_1"),
    ]
    for key in required_subtypes:
        if not by_subtype.get(key):
            errors.append(f"Missing required partition ({key[0]}/{key[1]})")

    for otadata in by_subtype.get(("data", "ota"), []):
        if 0 < otadata.size < MIN_OTADATA_SIZE:
            errors.append(
                f"otadata partition '{otadata.name}' size 0x{otadata.size:X} is smaller than required 0x{MIN_OTADATA_SIZE:X}"
            )

    ota_slot_bytes = 0
    ota0_entries = by_subtype.get(("app", "ota_0"), [])
    ota1_entries = by_subtype.get(("app", "ota_1"), [])
    if len(ota0_entries) == 1 and len(ota1_entries) == 1:
        ota0 = ota0_entries[0]
        ota1 = ota1_entries[0]
        if ota0.size != ota1.size:
            errors.append(
                f"Dual-OTA slot size mismatch: ota_0=0x{ota0.size:X}, ota_1=0x{ota1.size:X}"
            )
        ota_slot_bytes = min(ota0.size, ota1.size)

    return ValidationReport(
        errors=errors,
        warnings=warnings,
        partitions=ordered,
        ota_slot_bytes=ota_slot_bytes,
    )


def validate_esp_image(
    bin_path: Path,
    max_bytes: int,
    label: str,
    check_magic: bool = True,
) -> Tuple[List[str], Optional[int]]:
    errors: List[str] = []
    if not bin_path.is_file():
        return [f"{label} image not found: {bin_path}"], None
    data = bin_path.read_bytes()
    size = len(data)
    if size == 0:
        return [f"{label} image is empty: {bin_path}"], 0
    if check_magic and data[0] != ESP_IMAGE_MAGIC:
        errors.append(
            f"{label} image '{bin_path}' does not start with ESP image magic 0x{ESP_IMAGE_MAGIC:02X} (got 0x{data[0]:02X})"
        )
    if size > max_bytes:
        errors.append(
            f"{label} image '{bin_path}' size {size} bytes (0x{size:X}) exceeds limit {max_bytes} bytes (0x{max_bytes:X})"
        )
    return errors, size


def validate_all(
    flash_key: str,
    project_dir: Path,
    partition_csv: Optional[Path] = None,
    defaults_files: Optional[Sequence[Path]] = None,
    sdkconfig_path: Optional[Path] = None,
    app_bin: Optional[Path] = None,
    bootloader_bin: Optional[Path] = None,
    partition_table_bin: Optional[Path] = None,
) -> ValidationReport:
    if flash_key not in FLASH_PROFILES:
        return ValidationReport(
            errors=[f"Unsupported flash profile '{flash_key}'. Expected one of: {', '.join(FLASH_PROFILES)}"],
            warnings=[],
            partitions=[],
        )
    profile = FLASH_PROFILES[flash_key]
    csv_path = partition_csv or (project_dir / profile.partition_csv)
    report = validate_partitions(csv_path, profile)

    if defaults_files is not None:
        missing = [str(p) for p in defaults_files if not p.is_file()]
        if missing:
            report.errors.append(f"Missing sdkconfig defaults file(s): {', '.join(missing)}")
        else:
            merged = compose_sdkconfig_defaults(defaults_files)
            report.errors.extend(
                validate_sdkconfig_values(merged, profile, "composed defaults")
            )

    if sdkconfig_path is not None:
        if not sdkconfig_path.is_file():
            report.errors.append(f"sdkconfig file not found: {sdkconfig_path}")
        else:
            values = parse_sdkconfig_file(sdkconfig_path)
            report.errors.extend(
                validate_sdkconfig_values(values, profile, str(sdkconfig_path))
            )

    if app_bin is not None:
        if report.ota_slot_bytes <= 0:
            report.errors.append("Cannot validate app image size without valid dual-OTA slots")
        else:
            errs, size = validate_esp_image(app_bin, report.ota_slot_bytes, "App")
            report.errors.extend(errs)
            report.app_bytes = size

    if bootloader_bin is not None:
        max_bootloader = PARTITION_TABLE_OFFSET - BOOTLOADER_OFFSET
        errs, size = validate_esp_image(bootloader_bin, max_bootloader, "Bootloader")
        report.errors.extend(errs)
        report.bootloader_bytes = size

    if partition_table_bin is not None:
        errs, _ = validate_esp_image(
            partition_table_bin,
            PARTITION_TABLE_SIZE,
            "Partition table",
            check_magic=False,
        )
        report.errors.extend(errs)

    return report


def format_report(profile: FlashProfile, report: ValidationReport) -> str:
    lines = [f"[{profile.label}] Flash capacity: {profile.flash_bytes} bytes (0x{profile.flash_bytes:X})"]
    for part in report.partitions:
        lines.append(
            f"  - {part.name:<10} {part.ptype:<4}/{part.subtype:<8} "
            f"0x{part.offset:06X}..0x{part.end:06X} ({part.size // 1024} KB)"
        )
    if report.ota_slot_bytes > 0:
        lines.append(
            f"  OTA slot limit: {report.ota_slot_bytes} bytes ({report.ota_slot_bytes // 1024} KB)"
        )
    if report.bootloader_bytes is not None:
        max_bl = PARTITION_TABLE_OFFSET - BOOTLOADER_OFFSET
        lines.append(
            f"  Bootloader: {report.bootloader_bytes} / {max_bl} bytes ({report.bootloader_bytes * 100.0 / max_bl:.1f}%)"
        )
    if report.app_bytes is not None and report.ota_slot_bytes > 0:
        headroom = report.ota_slot_bytes - report.app_bytes
        lines.append(
            f"  App image: {report.app_bytes} / {report.ota_slot_bytes} bytes "
            f"({report.app_bytes * 100.0 / report.ota_slot_bytes:.1f}%, headroom {headroom} bytes)"
        )
    for err in report.errors:
        lines.append(f"  ERROR: {err}")
    for warn in report.warnings:
        lines.append(f"  WARN: {warn}")
    return "\n".join(lines)


def main(argv: Optional[Sequence[str]] = None) -> int:
    default_project = Path(__file__).resolve().parent.parent
    parser = argparse.ArgumentParser(description="Validate InkFrame ESP32-C3 partition layout and build outputs")
    parser.add_argument("--flash", choices=sorted(FLASH_PROFILES), required=True)
    parser.add_argument("--project-dir", type=Path, default=default_project)
    parser.add_argument("--csv", type=Path, default=None)
    parser.add_argument("--check-defaults", action="store_true")
    parser.add_argument("--sdkconfig", type=Path, default=None)
    parser.add_argument("--app-bin", type=Path, default=None)
    parser.add_argument("--bootloader-bin", type=Path, default=None)
    parser.add_argument("--partition-table-bin", type=Path, default=None)
    args = parser.parse_args(argv)

    profile = FLASH_PROFILES[args.flash]
    defaults = (
        [args.project_dir / rel for rel in profile.defaults_files]
        if args.check_defaults
        else None
    )
    report = validate_all(
        flash_key=args.flash,
        project_dir=args.project_dir,
        partition_csv=args.csv,
        defaults_files=defaults,
        sdkconfig_path=args.sdkconfig,
        app_bin=args.app_bin,
        bootloader_bin=args.bootloader_bin,
        partition_table_bin=args.partition_table_bin,
    )
    print(format_report(profile, report))
    return 0 if report.ok else 1


if __name__ == "__main__":
    raise SystemExit(main())
