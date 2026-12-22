import json
import shutil
import sys
import tempfile
import textwrap
import unittest
from pathlib import Path

FIRMWARE_DIR = Path(__file__).resolve().parent.parent
SCRIPTS_DIR = FIRMWARE_DIR / "scripts"
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

import build as fw_build  # noqa: E402
import validate_partitions as vp  # noqa: E402


class PartitionValidationTests(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = tempfile.TemporaryDirectory()
        self.dir = Path(self.tmp.name)

    def tearDown(self) -> None:
        self.tmp.cleanup()

    def _write_csv(self, name: str, content: str) -> Path:
        path = self.dir / name
        path.write_text(textwrap.dedent(content).lstrip(), encoding="utf-8")
        return path

    def _write_bin(self, rel: str, size: int, magic: int = 0xE9) -> Path:
        path = self.dir / rel
        path.parent.mkdir(parents=True, exist_ok=True)
        payload = bytes([magic]) + (b"\x00" * max(0, size - 1))
        path.write_bytes(payload[:size])
        return path

    def test_real_4mb_partition_table_is_valid(self) -> None:
        profile = vp.FLASH_PROFILES["4mb"]
        report = vp.validate_partitions(FIRMWARE_DIR / profile.partition_csv, profile)
        self.assertTrue(report.ok, report.errors)
        self.assertEqual(report.ota_slot_bytes, 0x1B0000)
        by_name = {p.name: p for p in report.partitions}
        self.assertEqual(by_name["ota_0"].offset, 0x20000)
        self.assertEqual(by_name["ota_1"].offset, 0x1D0000)
        self.assertEqual(by_name["reserved"].end, profile.flash_bytes)

    def test_real_8mb_partition_table_is_valid(self) -> None:
        profile = vp.FLASH_PROFILES["8mb"]
        report = vp.validate_partitions(FIRMWARE_DIR / profile.partition_csv, profile)
        self.assertTrue(report.ok, report.errors)
        self.assertEqual(report.ota_slot_bytes, 0x280000)
        by_name = {p.name: p for p in report.partitions}
        self.assertEqual(by_name["ota_0"].offset, 0x20000)
        self.assertEqual(by_name["ota_1"].offset, 0x2A0000)
        self.assertEqual(by_name["storage"].end, profile.flash_bytes)

    def test_8mb_table_rejected_for_4mb_flash(self) -> None:
        profile_4mb = vp.FLASH_PROFILES["4mb"]
        report = vp.validate_partitions(
            FIRMWARE_DIR / "partitions/partitions_8mb.csv", profile_4mb
        )
        self.assertFalse(report.ok)
        self.assertTrue(any("exceeds 4MB flash capacity" in e for e in report.errors))

    def test_overlapping_partitions_rejected(self) -> None:
        csv_path = self._write_csv(
            "overlap.csv",
            """
            nvs,      data, nvs,   0x9000,   0x6000,
            otadata,  data, ota,   0xF000,   0x2000,
            phy_init, data, phy,   0x11000,  0x1000,
            ota_0,    app,  ota_0, 0x20000,  0x1B0000,
            ota_1,    app,  ota_1, 0x1C0000, 0x1B0000,
            """,
        )
        report = vp.validate_partitions(csv_path, vp.FLASH_PROFILES["4mb"])
        self.assertFalse(report.ok)
        self.assertTrue(any("overlap" in e for e in report.errors))

    def test_unaligned_ota_offset_rejected(self) -> None:
        csv_path = self._write_csv(
            "unaligned.csv",
            """
            nvs,      data, nvs,   0x9000,   0x6000,
            otadata,  data, ota,   0xF000,   0x2000,
            phy_init, data, phy,   0x11000,  0x1000,
            ota_0,    app,  ota_0, 0x21000,  0x1B0000,
            ota_1,    app,  ota_1, 0x1E0000, 0x1B0000,
            """,
        )
        report = vp.validate_partitions(csv_path, vp.FLASH_PROFILES["4mb"])
        self.assertFalse(report.ok)
        self.assertTrue(any("not 64KB" in e for e in report.errors))

    def test_mismatched_ota_slot_sizes_rejected(self) -> None:
        csv_path = self._write_csv(
            "asym.csv",
            """
            nvs,      data, nvs,   0x9000,   0x6000,
            otadata,  data, ota,   0xF000,   0x2000,
            phy_init, data, phy,   0x11000,  0x1000,
            ota_0,    app,  ota_0, 0x20000,  0x1B0000,
            ota_1,    app,  ota_1, 0x1D0000, 0x1A0000,
            """,
        )
        report = vp.validate_partitions(csv_path, vp.FLASH_PROFILES["4mb"])
        self.assertFalse(report.ok)
        self.assertTrue(any("slot size mismatch" in e for e in report.errors))

    def test_bootloader_overlap_and_missing_required_rejected(self) -> None:
        csv_path = self._write_csv(
            "bad_boot.csv",
            """
            nvs,   data, nvs,   0x8000,  0x6000,
            ota_0, app,  ota_0, 0x20000, 0x1B0000,
            ota_1, app,  ota_1, 0x1D0000,0x1B0000,
            """,
        )
        report = vp.validate_partitions(csv_path, vp.FLASH_PROFILES["4mb"])
        self.assertFalse(report.ok)
        self.assertTrue(any("overlaps bootloader/partition table" in e for e in report.errors))
        self.assertTrue(any("data/ota" in e for e in report.errors))
        self.assertTrue(any("data/phy" in e for e in report.errors))

    def test_duplicate_name_rejected(self) -> None:
        csv_path = self._write_csv(
            "dup.csv",
            """
            nvs,      data, nvs,   0x9000,   0x6000,
            nvs,      data, ota,   0xF000,   0x2000,
            phy_init, data, phy,   0x11000,  0x1000,
            ota_0,    app,  ota_0, 0x20000,  0x1B0000,
            ota_1,    app,  ota_1, 0x1D0000, 0x1B0000,
            """,
        )
        report = vp.validate_partitions(csv_path, vp.FLASH_PROFILES["4mb"])
        self.assertFalse(report.ok)
        self.assertTrue(any("Duplicate partition name" in e for e in report.errors))

    def test_duplicate_data_ota_rejected_even_when_short_precedes_valid(self) -> None:
        csv_path = self._write_csv(
            "dup_otadata.csv",
            """
            nvs,      data, nvs,   0x9000,   0x6000,
            otadata1, data, ota,   0xF000,   0x1000,
            otadata2, data, ota,   0x10000,  0x2000,
            phy_init, data, phy,   0x12000,  0x1000,
            ota_0,    app,  ota_0, 0x20000,  0x1B0000,
            ota_1,    app,  ota_1, 0x1D0000, 0x1B0000,
            """,
        )
        report = vp.validate_partitions(csv_path, vp.FLASH_PROFILES["4mb"])
        self.assertFalse(report.ok)
        self.assertTrue(
            any("Duplicate unique OTA partition (data/ota)" in e for e in report.errors)
        )
        self.assertTrue(
            any("otadata1" in e and "smaller than required" in e for e in report.errors)
        )

    def test_duplicate_ota_0_rejected(self) -> None:
        csv_path = self._write_csv(
            "dup_ota0.csv",
            """
            nvs,      data, nvs,   0x9000,   0x6000,
            otadata,  data, ota,   0xF000,   0x2000,
            phy_init, data, phy,   0x11000,  0x1000,
            ota_0a,   app,  ota_0, 0x20000,  0x100000,
            ota_0b,   app,  ota_0, 0x120000, 0x120000,
            ota_1,    app,  ota_1, 0x240000, 0x120000,
            """,
        )
        report = vp.validate_partitions(csv_path, vp.FLASH_PROFILES["4mb"])
        self.assertFalse(report.ok)
        self.assertEqual(report.ota_slot_bytes, 0)
        self.assertTrue(
            any("Duplicate unique OTA partition (app/ota_0)" in e for e in report.errors)
        )

    def test_duplicate_ota_1_rejected(self) -> None:
        csv_path = self._write_csv(
            "dup_ota1.csv",
            """
            nvs,      data, nvs,   0x9000,   0x6000,
            otadata,  data, ota,   0xF000,   0x2000,
            phy_init, data, phy,   0x11000,  0x1000,
            ota_0,    app,  ota_0, 0x20000,  0x120000,
            ota_1a,   app,  ota_1, 0x140000, 0x100000,
            ota_1b,   app,  ota_1, 0x240000, 0x120000,
            """,
        )
        report = vp.validate_partitions(csv_path, vp.FLASH_PROFILES["4mb"])
        self.assertFalse(report.ok)
        self.assertEqual(report.ota_slot_bytes, 0)
        self.assertTrue(
            any("Duplicate unique OTA partition (app/ota_1)" in e for e in report.errors)
        )

    def test_short_otadata_rejected(self) -> None:
        csv_path = self._write_csv(
            "short_otadata.csv",
            """
            nvs,      data, nvs,   0x9000,   0x6000,
            otadata,  data, ota,   0xF000,   0x1000,
            phy_init, data, phy,   0x10000,  0x1000,
            ota_0,    app,  ota_0, 0x20000,  0x1B0000,
            ota_1,    app,  ota_1, 0x1D0000, 0x1B0000,
            """,
        )
        report = vp.validate_partitions(csv_path, vp.FLASH_PROFILES["4mb"])
        self.assertFalse(report.ok)
        self.assertTrue(
            any("otadata partition 'otadata'" in e and "smaller than required" in e for e in report.errors)
        )

    def test_multiple_nvs_partitions_allowed(self) -> None:
        csv_path = self._write_csv(
            "multi_nvs.csv",
            """
            nvs,       data, nvs,   0x9000,   0x6000,
            nvs_user,  data, nvs,   0x12000,  0x6000,
            otadata,   data, ota,   0xF000,   0x2000,
            phy_init,  data, phy,   0x11000,  0x1000,
            ota_0,     app,  ota_0, 0x20000,  0x1B0000,
            ota_1,     app,  ota_1, 0x1D0000, 0x1B0000,
            """,
        )
        report = vp.validate_partitions(csv_path, vp.FLASH_PROFILES["4mb"])
        self.assertTrue(report.ok, report.errors)
        self.assertEqual(report.ota_slot_bytes, 0x1B0000)

    def test_app_and_bootloader_size_limits(self) -> None:
        ok_app = self._write_bin("ok_app.bin", 0x1B0000)
        too_big_app = self._write_bin("big_app.bin", 0x1B0001)
        ok_bl = self._write_bin("ok_bl.bin", 0x8000)
        too_big_bl = self._write_bin("big_bl.bin", 0x8001)

        ok_report = vp.validate_all(
            "4mb", FIRMWARE_DIR, app_bin=ok_app, bootloader_bin=ok_bl
        )
        self.assertTrue(ok_report.ok, ok_report.errors)

        bad_app_report = vp.validate_all("4mb", FIRMWARE_DIR, app_bin=too_big_app)
        self.assertFalse(bad_app_report.ok)
        self.assertTrue(any("App image" in e and "exceeds limit" in e for e in bad_app_report.errors))

        bad_bl_report = vp.validate_all("4mb", FIRMWARE_DIR, bootloader_bin=too_big_bl)
        self.assertFalse(bad_bl_report.ok)
        self.assertTrue(
            any("Bootloader image" in e and "exceeds limit" in e for e in bad_bl_report.errors)
        )

        # Same 0x1B0001 image easily fits in 8MB slot (0x280000).
        fits_8mb_report = vp.validate_all("8mb", FIRMWARE_DIR, app_bin=too_big_app)
        self.assertTrue(fits_8mb_report.ok, fits_8mb_report.errors)


class ConfigCompositionTests(unittest.TestCase):
    def test_real_defaults_composition_4mb_and_8mb(self) -> None:
        for key in ("4mb", "8mb"):
            profile = vp.FLASH_PROFILES[key]
            defaults = [FIRMWARE_DIR / rel for rel in profile.defaults_files]
            report = vp.validate_all(key, FIRMWARE_DIR, defaults_files=defaults)
            self.assertTrue(report.ok, report.errors)

    def test_base_defaults_alone_fails_validation(self) -> None:
        base_only = [FIRMWARE_DIR / "sdkconfig.defaults"]
        report = vp.validate_all("4mb", FIRMWARE_DIR, defaults_files=base_only)
        self.assertFalse(report.ok)
        self.assertTrue(
            any("CONFIG_ESPTOOLPY_FLASHSIZE_4MB" in e for e in report.errors)
        )
        self.assertTrue(
            any("CONFIG_PARTITION_TABLE_CUSTOM_FILENAME" in e for e in report.errors)
        )

    def test_conflicting_flash_flags_rejected(self) -> None:
        values = vp.compose_sdkconfig_defaults(
            [
                FIRMWARE_DIR / "sdkconfig.defaults",
                FIRMWARE_DIR / "sdkconfig.defaults.4mb",
                FIRMWARE_DIR / "sdkconfig.defaults.8mb",
            ]
        )
        errors = vp.validate_sdkconfig_values(
            values, vp.FLASH_PROFILES["8mb"], "conflicting"
        )
        self.assertTrue(any("conflicting flash flag CONFIG_ESPTOOLPY_FLASHSIZE_4MB=y" in e for e in errors))

    def test_wrong_capacity_overlay_rejected(self) -> None:
        report = vp.validate_all(
            "4mb",
            FIRMWARE_DIR,
            defaults_files=[
                FIRMWARE_DIR / "sdkconfig.defaults",
                FIRMWARE_DIR / "sdkconfig.defaults.8mb",
            ],
        )
        self.assertFalse(report.ok)
        self.assertTrue(any("partitions_4mb.csv" in e for e in report.errors))


class IsolatedBuildScriptTests(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = tempfile.TemporaryDirectory()
        self.project_dir = Path(self.tmp.name) / "esp32c3"
        shutil.copytree(
            FIRMWARE_DIR,
            self.project_dir,
            ignore=shutil.ignore_patterns("build", "__pycache__", "sdkconfig", "sdkconfig.old"),
        )
        self.fake_idf = Path(self.tmp.name) / "fake_idf.py"
        self.fake_idf.write_text(
            textwrap.dedent(
                """
                import sys
                from pathlib import Path

                args = sys.argv[1:]
                build_dir = None
                sdkconfig = None
                defaults = None
                flash = None
                for i, arg in enumerate(args):
                    if arg == "-B" and i + 1 < len(args):
                        build_dir = Path(args[i + 1])
                    elif arg.startswith("-DSDKCONFIG="):
                        sdkconfig = Path(arg.split("=", 1)[1])
                    elif arg.startswith("-DSDKCONFIG_DEFAULTS="):
                        defaults = arg.split("=", 1)[1].split(";")
                    elif arg.startswith("-DINKFRAME_FLASH_SIZE="):
                        flash = arg.split("=", 1)[1]

                assert build_dir is not None and sdkconfig is not None and defaults and flash
                build_dir.mkdir(parents=True, exist_ok=True)
                sdkconfig.parent.mkdir(parents=True, exist_ok=True)
                merged = []
                for p in defaults:
                    merged.append(Path(p).read_text(encoding="utf-8"))
                sdkconfig.write_text("\\n".join(merged) + "\\n", encoding="utf-8")

                app_size = 0x100000 if flash == "4mb" else 0x1D0000
                (build_dir / "inkframe.bin").write_bytes(b"\\xE9" + b"\\x00" * (app_size - 1))
                bl_dir = build_dir / "bootloader"
                bl_dir.mkdir(parents=True, exist_ok=True)
                (bl_dir / "bootloader.bin").write_bytes(b"\\xE9" + b"\\x00" * 0x4FFF)
                pt_dir = build_dir / "partition_table"
                pt_dir.mkdir(parents=True, exist_ok=True)
                (pt_dir / "partition-table.bin").write_bytes(b"\\xAA\\x50" + b"\\x00" * 0xBFF)
                """
            ).lstrip(),
            encoding="utf-8",
        )

    def tearDown(self) -> None:
        self.tmp.cleanup()

    def test_dry_run_composes_defaults_and_isolates_paths(self) -> None:
        for key in ("4mb", "8mb"):
            rc = fw_build.build_profile(
                flash_key=key,
                project_dir=self.project_dir,
                dry_run=True,
                idf_cmd_prefix=[sys.executable, str(self.fake_idf)],
            )
            self.assertEqual(rc, 0)
            build_dir = fw_build.resolve_build_dir(self.project_dir, key, "disabled")
            cmd = fw_build.build_idf_command(
                ["idf.py"], self.project_dir, vp.FLASH_PROFILES[key], build_dir, "disabled"
            )
            self.assertIn(build_dir.as_posix(), cmd)
            self.assertTrue(
                any(arg == f"-DSDKCONFIG={(build_dir / 'sdkconfig').as_posix()}" for arg in cmd)
            )
            expected_defaults = (
                f"-DSDKCONFIG_DEFAULTS={(self.project_dir / 'sdkconfig.defaults').as_posix()};"
                f"{(self.project_dir / f'sdkconfig.defaults.{key}').as_posix()}"
            )
            self.assertIn(expected_defaults, cmd)

    def test_c3_build_preserves_c4_output(self) -> None:
        for model in ("C4", "C3"):
            self.assertEqual(fw_build.build_profile(
                flash_key="4mb", panel=model, project_dir=self.project_dir,
                idf_cmd_prefix=[sys.executable, str(self.fake_idf)]), 0)
        for folder, model in (("4mb", "C4"), ("4mb-c3", "C3")):
            meta = self.project_dir / "build" / folder / "build-info.json"
            self.assertEqual(json.loads(meta.read_text())["panel"], model)

    def test_panel_test_build_dir_is_isolated(self) -> None:
        default_dir = fw_build.resolve_build_dir(self.project_dir, "4mb", "disabled")
        bars_dir = fw_build.resolve_build_dir(self.project_dir, "4mb", "bars")
        clear_dir = fw_build.resolve_build_dir(self.project_dir, "4mb", "clear")
        self.assertEqual(len({default_dir, bars_dir, clear_dir}), 3)

    def test_dual_builds_are_isolated_and_do_not_create_root_sdkconfig(self) -> None:
        prefix = [sys.executable, str(self.fake_idf)]
        self.assertEqual(
            fw_build.build_profile("4mb", self.project_dir, idf_cmd_prefix=prefix), 0
        )
        self.assertEqual(
            fw_build.build_profile("8mb", self.project_dir, idf_cmd_prefix=prefix), 0
        )

        # No shared root sdkconfig may be created.
        self.assertFalse((self.project_dir / "sdkconfig").exists())

        meta4 = json.loads(
            (self.project_dir / "build/4mb/build-info.json").read_text(encoding="utf-8")
        )
        meta8 = json.loads(
            (self.project_dir / "build/8mb/build-info.json").read_text(encoding="utf-8")
        )
        self.assertEqual(meta4["flash_profile"], "4mb")
        self.assertEqual(meta4["app_bytes"], 0x100000)
        self.assertEqual(meta4["ota_slot_bytes"], 0x1B0000)
        self.assertEqual(meta8["flash_profile"], "8mb")
        self.assertEqual(meta8["app_bytes"], 0x1D0000)
        self.assertEqual(meta8["ota_slot_bytes"], 0x280000)

        # Clean 4mb only must leave 8mb intact.
        self.assertEqual(
            fw_build.build_profile("4mb", self.project_dir, clean=True, idf_cmd_prefix=prefix),
            0,
        )
        self.assertTrue((self.project_dir / "build/8mb/inkframe.bin").is_file())
        self.assertTrue((self.project_dir / "build/4mb/inkframe.bin").is_file())

    def test_stale_mismatched_sdkconfig_fails_fast(self) -> None:
        build_4mb = self.project_dir / "build/4mb"
        build_4mb.mkdir(parents=True, exist_ok=True)
        wrong_cfg = (
            (self.project_dir / "sdkconfig.defaults").read_text(encoding="utf-8")
            + "\n"
            + (self.project_dir / "sdkconfig.defaults.8mb").read_text(encoding="utf-8")
        )
        (build_4mb / "sdkconfig").write_text(wrong_cfg, encoding="utf-8")

        prefix = [sys.executable, str(self.fake_idf)]
        rc = fw_build.build_profile("4mb", self.project_dir, idf_cmd_prefix=prefix)
        self.assertEqual(rc, 1)

        # Running with --clean recovers cleanly.
        rc_clean = fw_build.build_profile(
            "4mb", self.project_dir, clean=True, idf_cmd_prefix=prefix
        )
        self.assertEqual(rc_clean, 0)


if __name__ == "__main__":
    unittest.main()
