#!/usr/bin/env python3
"""Self-tests for the HwCollector golden capture comparison tooling."""

import contextlib
import copy
import io
import json
import os
import shutil
import sys
import tempfile
import unittest

TESTS_DIR = os.path.dirname(os.path.abspath(__file__))
ROOT_DIR = os.path.dirname(TESTS_DIR)
sys.path.insert(0, TESTS_DIR)

import anonymize_golden as ag  # noqa: E402
import compare_golden as cg  # noqa: E402

FIXTURE_DIR = os.path.join(TESTS_DIR, "fixtures", "golden", "sample")


def read_json(path):
    with open(path, "r", encoding="utf-8-sig") as handle:
        return json.load(handle)


def write_json(path, document):
    with open(path, "w", encoding="utf-8", newline="\n") as handle:
        json.dump(document, handle, ensure_ascii=False, separators=(",", ":"))


def run_cli(args):
    out = io.StringIO()
    err = io.StringIO()
    with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
        code = cg.main(args)
    return code, out.getvalue(), err.getvalue()


class GoldenComparatorTests(unittest.TestCase):
    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        self.tmp = self._tmp.name
        self.state_old = os.path.join(self.tmp, "old_state.json")
        self.state_new = os.path.join(self.tmp, "new_state.json")
        shutil.copyfile(os.path.join(FIXTURE_DIR, "state.json"), self.state_old)
        shutil.copyfile(self.state_old, self.state_new)

    def tearDown(self):
        self._tmp.cleanup()

    def test_fixture_compares_equal_to_itself(self):
        code, out, _ = run_cli([FIXTURE_DIR, FIXTURE_DIR])
        self.assertEqual(code, 0, out)
        self.assertIn("EQUIVALENT: 9 artifact(s)", out)

    def test_volatile_changes_pass(self):
        old_dir = os.path.join(self.tmp, "old")
        new_dir = os.path.join(self.tmp, "new")
        shutil.copytree(FIXTURE_DIR, old_dir)
        shutil.copytree(FIXTURE_DIR, new_dir)

        state_path = os.path.join(new_dir, "state.json")
        state = read_json(state_path)
        state["cpu"]["load_pct"] = float(state["cpu"]["load_pct"] or 0) + 12.5
        state["summary"]["cpu_temperature_c"] = 77
        state["memory"]["modules"][0]["temperature_c"] = None
        state["cooling"]["fan_map"]["cpu_fan"]["running"] = not state["cooling"]["fan_map"]["cpu_fan"]["running"]
        state["storage"]["disks"][0]["power_on_hours"] = 123456
        write_json(state_path, state)

        legacy_path = os.path.join(new_dir, "stdout.json")
        legacy = read_json(legacy_path)
        legacy["cpu"]["current_clock_mhz"] = int(legacy["cpu"]["current_clock_mhz"] or 0) + 100
        legacy["memory"]["used_gb"] = 1.25
        legacy["temperatures"]["vrm_c"] = 55.5
        legacy["voltages"]["rail_12v_v"] = 12.1
        legacy["cooling"]["case_fans_rpm"][0] = 777
        if legacy["storage"]["disks"] and legacy["storage"]["disks"][0]["smart"]["attributes"]:
            legacy["storage"]["disks"][0]["smart"]["attributes"][0]["raw"] = 99
            legacy["storage"]["disks"][0]["smart"]["attributes"][0]["raw_hex"] = "000000000063"
        write_json(legacy_path, legacy)

        code, out, _ = run_cli([old_dir, new_dir])
        self.assertEqual(code, 0, out)
        self.assertIn("EQUIVALENT: 9 artifact(s)", out)

    def test_structural_changes_fail(self):
        state = read_json(self.state_new)
        del state["cpu"]["cores"]
        state["cpu"]["threads"] = str(state["cpu"]["threads"])
        state["platform"]["kind"] = "laptop"
        state["cpu"]["unexpected_new"] = 1
        write_json(self.state_new, state)

        code, out, _ = run_cli([self.state_old, self.state_new, "--kind", "state"])
        self.assertEqual(code, 1, out)
        for kind in ("missing_field", "type_mismatch", "value_mismatch", "extra_field"):
            self.assertIn(kind, out)

    def test_state_leak_cannot_be_allowlisted(self):
        state = read_json(self.state_new)
        state["system"]["serial_number"] = "LEAK-TEST"
        state["inventory"] = {"config_hash": "0123456789abcdef"}
        write_json(self.state_new, state)

        expected = os.path.join(self.tmp, "expected.json")
        write_json(expected, [{"pattern": ".*(?:serial_number|inventory.*)", "reason": "must not hide leaks"}])
        code, out, _ = run_cli([
            self.state_old, self.state_new, "--kind", "state", "--expected", expected,
        ])
        self.assertEqual(code, 1, out)
        self.assertIn("state_leak", out)

    def test_expected_difference_allowlist_and_unused_warning(self):
        state = read_json(self.state_new)
        state["cpu"]["new_metric"] = 1
        write_json(self.state_new, state)

        code, out, _ = run_cli([self.state_old, self.state_new, "--kind", "state"])
        self.assertEqual(code, 1, out)
        self.assertIn("extra_field", out)

        expected = os.path.join(self.tmp, "expected.json")
        write_json(expected, [
            {"pattern": "cpu\\.new_metric", "reason": "intentional additive field"},
            {"pattern": "never\\.used", "reason": "stale rule"},
        ])
        report_path = os.path.join(self.tmp, "report.json")
        code, out, _ = run_cli([
            self.state_old, self.state_new, "--kind", "state",
            "--expected", expected, "--report", report_path,
        ])
        self.assertEqual(code, 0, out)
        self.assertIn("EXPECTED", out)
        self.assertIn("unused expected-differences rule: never\\.used", out)
        report = read_json(report_path)
        self.assertEqual(report["summary"]["errors"], 0)
        self.assertEqual(report["summary"]["expected"], 1)
        self.assertEqual(report["summary"]["unused_expected"], ["never\\.used"])

    def test_missing_artifact_fails(self):
        new_dir = os.path.join(self.tmp, "new")
        shutil.copytree(FIXTURE_DIR, new_dir)
        os.remove(os.path.join(new_dir, "inventory.json"))
        code, out, _ = run_cli([FIXTURE_DIR, new_dir])
        self.assertEqual(code, 1, out)
        self.assertIn("file_missing", out)

    def test_cache_miss_fallback_is_audited(self):
        new_dir = os.path.join(self.tmp, "new")
        shutil.copytree(FIXTURE_DIR, new_dir)
        path = os.path.join(new_dir, "get_state_missing.json")
        doc = read_json(path)
        doc["collected_at_unix"] = 123
        doc["error"] = ""
        write_json(path, doc)
        code, out, _ = run_cli([FIXTURE_DIR, new_dir])
        self.assertEqual(code, 1, out)
        self.assertIn("collected_at_unix", out)
        self.assertIn("error", out)


class GoldenAnonymizerTests(unittest.TestCase):
    def make_sensitive_document(self):
        return {
            "schema": 2,
            "collector": {
                "name": "HwCollector",
                "host": "SECRET-HOST",
                "fqdn": "SECRET-HOST.corp",
                "errors": [{"message": "failed 'C:\\Users\\secret\\state.json' at 10.0.0.5 after 42s"}],
            },
            "system": {
                "hostname": "SECRET-HOST",
                "serial_number": "SN-RAW-123",
                "uuid": "11111111-2222-3333-4444-555555555555",
                "model": "PUBLIC-MODEL",
            },
            "motherboard": {
                "part_number": "PN-RAW-123",
                "bios_version": "1.2.3",
                "bios_date": "2024-05-06",
            },
            "cpu": {"processor_id": "ABCDEF0123456789", "part_number": "CPU-PN"},
            "memory": {
                "modules": [{
                    "serial_number": "RAM-SN",
                    "part_number": "RAM-PN",
                    "temperature_c": 40.5,
                    "installed": True,
                }],
            },
            "gpus": {
                "gpus": [{
                    "uuid": "GPU-rawuuid",
                    "pn": "10DE:0000-1462:0000",
                    "pnp_device_id": "PCI\\VEN_10DE&DEV_0000",
                    "driver_version": "555.1",
                    "driver_version_windows": "32.0.1",
                    "driver_date": "2025-01-02",
                    "vbios_version": "95.0",
                }],
            },
            "storage": {
                "disks": [{"serial_number": "DISK-SN", "firmware": "FW1"}],
            },
            "inventory": {
                "config_hash": "0123456789abcdef",
                "windows_license": "AAAAA-BBBBB-CCCCC",
            },
        }

    def test_sensitive_values_are_masked_deterministically(self):
        raw = self.make_sensitive_document()
        masked = ag.transform(raw)
        again = ag.transform(copy.deepcopy(raw))
        self.assertEqual(masked, again)

        text = json.dumps(masked, ensure_ascii=False)
        for secret in (
            "SECRET-HOST", "SN-RAW-123", "11111111-2222-3333-4444-555555555555",
            "PN-RAW-123", "1.2.3", "2024-05-06", "ABCDEF0123456789", "CPU-PN",
            "RAM-SN", "RAM-PN", "GPU-rawuuid", "10DE:0000-1462:0000",
            "PCI\\\\VEN_10DE", "555.1", "32.0.1", "2025-01-02", "95.0",
            "DISK-SN", "FW1", "0123456789abcdef", "AAAAA-BBBBB-CCCCC",
            "C:\\\\Users\\\\secret", "10.0.0.5",
        ):
            self.assertNotIn(secret, text, "raw value leaked: " + secret)

        self.assertEqual(masked["system"]["model"], "PUBLIC-MODEL")
        self.assertEqual(masked["memory"]["modules"][0]["temperature_c"], 40.5)
        self.assertIs(masked["memory"]["modules"][0]["installed"], True)
        self.assertTrue(masked["system"]["serial_number"].startswith("SN-"))
        self.assertRegex(
            masked["system"]["uuid"],
            r"^[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12}$",
        )
        self.assertTrue(masked["gpus"]["gpus"][0]["uuid"].startswith("GPU-"))
        self.assertRegex(masked["inventory"]["config_hash"], r"^[0-9a-f]{16}$")
        self.assertTrue(masked["inventory"]["windows_license"].startswith("LIC-"))
        message = masked["collector"]["errors"][0]["message"]
        self.assertIn("<path>", message)
        self.assertIn("<ip>", message)
        self.assertIn("<n>", message)

    def test_fixture_inventory_hashes_are_self_consistent(self):
        document = read_json(os.path.join(FIXTURE_DIR, "inventory.json"))
        original = copy.deepcopy(document)
        ag.recompute_inventory_hashes(document)
        self.assertEqual(document["inventory"], original["inventory"])
        document["system"]["serial_number"] = "SN-MODIFIED"
        ag.recompute_inventory_hashes(document)
        self.assertNotEqual(document["inventory"]["system_hash"], original["inventory"]["system_hash"])
        self.assertNotEqual(document["inventory"]["config_hash"], original["inventory"]["config_hash"])

    def test_anonymized_capture_still_compares_equal(self):
        with tempfile.TemporaryDirectory() as tmp:
            first = os.path.join(tmp, "first")
            second = os.path.join(tmp, "second")
            self.assertEqual(ag.main([FIXTURE_DIR, first]), 0)
            self.assertEqual(ag.main([FIXTURE_DIR, second]), 0)
            code, out, _ = run_cli([first, second])
            self.assertEqual(code, 0, out)
            self.assertIn("EQUIVALENT: 9 artifact(s)", out)


if __name__ == "__main__":
    unittest.main(verbosity=2)
