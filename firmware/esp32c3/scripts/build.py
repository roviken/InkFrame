#!/usr/bin/env python3
"""Unified isolated build entry point for InkFrame ESP32-C3 (4MB / 8MB)."""

from __future__ import annotations

import argparse
import json
import os
import shlex
import shutil
import subprocess
import sys
from pathlib import Path
from typing import List, Optional, Sequence

SCRIPT_DIR = Path(__file__).resolve().parent
if str(SCRIPT_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPT_DIR))

from validate_partitions import (  # noqa: E402
    FLASH_PROFILES,
    FlashProfile,
    format_report,
    parse_sdkconfig_file,
    validate_all,
    validate_sdkconfig_values,
)

PANEL_TEST_MODES = ("disabled", "bars", "clear")


def resolve_build_dir(project_dir: Path, flash_key: str, panel_test: str) -> Path:
    suffix = flash_key if panel_test == "disabled" else f"{flash_key}-{panel_test}"
    return project_dir / "build" / suffix


def resolve_defaults_paths(project_dir: Path, profile: FlashProfile) -> List[Path]:
    return [project_dir / rel for rel in profile.defaults_files]


def build_idf_command(
    idf_cmd_prefix: Sequence[str],
    project_dir: Path,
    profile: FlashProfile,
    build_dir: Path,
    panel_test: str,
) -> List[str]:
    defaults_paths = resolve_defaults_paths(project_dir, profile)
    sdkconfig_defaults = ";".join(p.as_posix() for p in defaults_paths)
    sdkconfig_out = (build_dir / "sdkconfig").as_posix()
    return [
        *idf_cmd_prefix,
        "-B",
        build_dir.as_posix(),
        f"-DSDKCONFIG={sdkconfig_out}",
        f"-DSDKCONFIG_DEFAULTS={sdkconfig_defaults}",
        f"-DINKFRAME_FLASH_SIZE={profile.key}",
        f"-DINKFRAME_PANEL_TEST={panel_test}",
        "build",
    ]


def find_idf_command_prefix() -> Optional[List[str]]:
    idf_path_env = os.environ.get("IDF_PATH")
    idf_py_from_env = (Path(idf_path_env) / "tools" / "idf.py") if idf_path_env else None
    py_env = os.environ.get("IDF_PYTHON_ENV_PATH")

    # Prefer the venv python when IDF_PYTHON_ENV_PATH is set (works on Windows & POSIX).
    if py_env and idf_py_from_env is not None and idf_py_from_env.is_file():
        candidates = (
            Path(py_env) / "Scripts" / "python.exe",
            Path(py_env) / "bin" / "python3",
            Path(py_env) / "bin" / "python",
        )
        for candidate in candidates:
            if candidate.is_file():
                return [str(candidate), str(idf_py_from_env)]

    # Next prefer idf.py on PATH (uses active ESP-IDF shell environment).
    which_idf = shutil.which("idf.py")
    if which_idf:
        if os.name == "nt" and idf_py_from_env is not None and idf_py_from_env.is_file():
            return [sys.executable, str(idf_py_from_env)]
        return [which_idf]

    # Finally fall back to sys.executable + IDF_PATH/tools/idf.py.
    if idf_py_from_env is not None and idf_py_from_env.is_file():
        return [sys.executable, str(idf_py_from_env)]
    return None


def check_existing_sdkconfig(build_dir: Path, profile: FlashProfile) -> Optional[str]:
    sdkconfig_path = build_dir / "sdkconfig"
    if not sdkconfig_path.is_file():
        return None
    values = parse_sdkconfig_file(sdkconfig_path)
    errors = validate_sdkconfig_values(values, profile, str(sdkconfig_path))
    if errors:
        return (
            f"Existing sdkconfig in '{build_dir}' does not match {profile.label} profile. "
            f"Re-run with --clean to prevent cross-capacity contamination.\n  - "
            + "\n  - ".join(errors)
        )
    return None


def build_profile(
    flash_key: str,
    project_dir: Path,
    panel_test: str = "disabled",
    clean: bool = False,
    dry_run: bool = False,
    skip_build: bool = False,
    idf_cmd_prefix: Optional[Sequence[str]] = None,
    panel: str = "C4",
) -> int:
    profile = FLASH_PROFILES[flash_key]
    defaults_paths = resolve_defaults_paths(project_dir, profile)
    build_dir = resolve_build_dir(project_dir, flash_key, panel_test)
    if panel == "C3":
        build_dir = build_dir.with_name(build_dir.name + "-c3")

    pre_report = validate_all(
        flash_key=flash_key,
        project_dir=project_dir,
        defaults_files=defaults_paths,
    )
    print(format_report(profile, pre_report))
    if not pre_report.ok:
        return 1

    if skip_build:
        return 0

    if clean and build_dir.exists():
        print(f"Cleaning isolated build directory: {build_dir}")
        shutil.rmtree(build_dir)

    if not dry_run:
        stale_error = check_existing_sdkconfig(build_dir, profile)
        if stale_error:
            print(f"ERROR: {stale_error}", file=sys.stderr)
            return 1

    prefix = list(idf_cmd_prefix) if idf_cmd_prefix is not None else find_idf_command_prefix()
    display_prefix = prefix if prefix is not None else ["idf.py"]
    cmd = build_idf_command(display_prefix, project_dir, profile, build_dir, panel_test)

    cmd.insert(-1, f"-DINKFRAME_PANEL={panel}")
    print(f"Isolated build dir: {build_dir}")
    print(f"Isolated sdkconfig: {build_dir / 'sdkconfig'}")
    print(f"Command: {shlex.join(cmd)}")

    if dry_run:
        return 0

    if prefix is None:
        print(
            "ERROR: ESP-IDF toolchain (idf.py / IDF_PATH) not found in environment. "
            "Source ESP-IDF export.sh (or export.ps1), or use --dry-run / --skip-build.",
            file=sys.stderr,
        )
        return 2

    build_dir.mkdir(parents=True, exist_ok=True)
    result = subprocess.run(cmd, cwd=str(project_dir))
    if result.returncode != 0:
        return result.returncode

    sdkconfig_path = build_dir / "sdkconfig"
    app_bin = build_dir / "inkframe.bin"
    bootloader_bin = build_dir / "bootloader" / "bootloader.bin"
    partition_table_bin = build_dir / "partition_table" / "partition-table.bin"

    post_report = validate_all(
        flash_key=flash_key,
        project_dir=project_dir,
        defaults_files=defaults_paths,
        sdkconfig_path=sdkconfig_path,
        app_bin=app_bin,
        bootloader_bin=bootloader_bin,
        partition_table_bin=partition_table_bin,
    )
    print(format_report(profile, post_report))
    if not post_report.ok:
        return 1

    meta = {
        "flash_profile": profile.key,
        "flash_label": profile.label,
        "flash_bytes": profile.flash_bytes,
        "panel_test": panel_test,
        "panel": panel,
        "defaults_files": list(profile.defaults_files),
        "partition_csv": profile.partition_csv,
        "build_dir": build_dir.relative_to(project_dir).as_posix(),
        "sdkconfig": sdkconfig_path.relative_to(project_dir).as_posix(),
        "app_bin": app_bin.relative_to(project_dir).as_posix(),
        "app_bytes": post_report.app_bytes,
        "bootloader_bytes": post_report.bootloader_bytes,
        "ota_slot_bytes": post_report.ota_slot_bytes,
    }
    meta_path = build_dir / "build-info.json"
    meta_path.write_text(json.dumps(meta, indent=2) + "\n", encoding="utf-8")
    print(f"Wrote build metadata: {meta_path}")
    return 0


def main(argv: Optional[Sequence[str]] = None) -> int:
    default_project = Path(__file__).resolve().parent.parent
    parser = argparse.ArgumentParser(
        description="Build InkFrame ESP32-C3 firmware with isolated 4MB/8MB configuration and verification"
    )
    parser.add_argument(
        "--flash",
        choices=("4mb", "8mb", "all"),
        required=True,
        help="Target Flash capacity profile (4mb, 8mb, or all)",
    )
    parser.add_argument("--panel", choices=("C3", "C4"), default="C4")
    parser.add_argument(
        "--panel-test",
        choices=PANEL_TEST_MODES,
        default="disabled",
        help="Panel test fixture mode (non-disabled builds isolate into build/<flash>-<mode>)",
    )
    parser.add_argument(
        "--project-dir",
        type=Path,
        default=default_project,
        help="Path to firmware/esp32c3",
    )
    parser.add_argument(
        "--clean",
        action="store_true",
        help="Clean only the target isolated build directory before building",
    )
    parser.add_argument(
        "--dry-run",
        action="store_true",
        help="Validate configs and partition table and print the idf.py command without building",
    )
    parser.add_argument(
        "--skip-build",
        action="store_true",
        help="Only validate config composition and partition tables",
    )
    args = parser.parse_args(argv)

    targets = ["4mb", "8mb"] if args.flash == "all" else [args.flash]
    project_dir = args.project_dir.resolve()

    for target in targets:
        rc = build_profile(
            flash_key=target,
            project_dir=project_dir,
            panel_test=args.panel_test,
            panel=args.panel,
            clean=args.clean,
            dry_run=args.dry_run,
            skip_build=args.skip_build,
        )
        if rc != 0:
            return rc
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
