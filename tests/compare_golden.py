#!/usr/bin/env python3
"""Compare HwCollector golden captures (1.0.3 vs 1.1 rewrite gate).

The comparison is schema/type/structure oriented. Volatile telemetry values
(timestamps, uptime, loads, temperatures, counters) are type-checked only,
while identity, platform, sensor layout, LLD ids/maps, hashes and summary
issues are compared strictly. Intentional changes must be listed in an
expected-differences JSON file and are then reported as expected instead of
failing the gate. Patterns must match the whole JSON path (for example
"cpu\\.new_metric" or "storage\\.disks\\[[^\\]]*\\]\\.new_field").
Schema/type mismatches, summary invariant errors and State/Inventory separation
leaks cannot be allowlisted.

Usage:
  python tests/compare_golden.py golden/old-1.0.3 golden/new-1.1
  python tests/compare_golden.py golden/old-1.0.3 golden/new-1.1 \
      --expected tests/golden_expected_differences.json --report build/golden-report.json
  python tests/compare_golden.py old/state.json new/state.json --kind state
"""

import argparse
import json
import os
import re
import sys
from collections import Counter
from decimal import Decimal, InvalidOperation

VOLATILE_PATTERNS = [
    r"^collector\.duration_ms$",
    r"^collector\.version$",  # version bump is expected; type-checked only
    r"^collected_at$",
    r"^collected_at_unix$",
    r"^uptime_seconds$",
    r"^system\.last_boot$",
    r"^cpu\.(?:current_clock_mhz|load_pct|temperature_c|temperature_max_core_c|power_w|voltage_v)$",
    r"^memory\.(?:used_gb|free_gb|used_pct|temperature_max_c)$",
    r"^memory\.(?:modules\[[^\]]*\]|slots\[[^\]]*\]|modules_map\.[^.]+)\.temperature_c$",
    r"^gpus\.(?:gpus\[[^\]]*\]|gpu_map\.[^.]+)\.(?:vram_used_mb|vram_used_pct|load_pct|temperature_c|hotspot_c|memory_temp_c|fan_speed_pct|fan_speed_rpm|power_w)$",
    r"^storage\.(?:disks\[[^\]]*\]|storage_map\.[^.]+)\.(?:temperature_c|power_on_hours|power_cycles|load_pct|read_bps|write_bps|queue_length|used_pct|free_gb|used_gb)$",
    r"^storage\.(?:disks\[[^\]]*\]|storage_map\.[^.]+)\.health\.percent$",
    r"^storage\.(?:disks\[[^\]]*\]|storage_map\.[^.]+)\.smart\.(?:temperature_c|power_on_hours|power_cycles|percentage_used|available_spare|media_errors|critical_warning|data_written_gb|data_read_gb|reallocated_sectors|pending_sectors|uncorrectable_sectors|crc_errors|reported_uncorrect)$",
    r"^storage\.(?:disks\[[^\]]*\]|storage_map\.[^.]+)\.smart\.attributes\[[^\]]*\]\.(?:value|worst|raw|raw_hex)$",
    r"^storage\.smart_summary\.(?:health_min_pct|smart_failed|temperature_max_c)$",
    r"^cooling\.(?:cpu_fan_rpm|pump_rpm|case_fans_running|case_fans_rpm\[\d+\])$",
    r"^cooling\.(?:fans\[[^\]]*\]|fan_map\.[^.]+)\.(?:rpm|raw_rpm|plausible|control_pct|running)$",
    r"^temperatures\.[^.]+$",
    r"^voltages\.(?!source$)[^.]+$",
    r"^summary\.(?:cpu_load_pct|cpu_temperature_c|gpu_load_pct|gpu_temperature_c|ram_used_pct|disk_load_pct|disk_temperature_max_c|disk_health_min_pct|fans_running|fans_implausible|cmos_battery_v|uptime_seconds)$",
]
VOLATILE_RES = [re.compile(p) for p in VOLATILE_PATTERNS]

MESSAGE_PATH_RES = [
    re.compile(r"^error$"),
    re.compile(r"^collector\.errors\[[^\]]*\]\.message$"),
]
NORMALIZED_SET_RES = [
    re.compile(r"^storage\.(?:disks\[[^\]]*\]|storage_map\.[^.]+)\.health\.reasons$"),
]
EXACT_SET_RES = [
    re.compile(r"^platform\.reasons$"),
    re.compile(r"^cpu\.source$"),
    re.compile(r"^cooling\.fans_implausible$"),
    re.compile(r"^cooling\.liquid_cooling_devices$"),
    re.compile(r"^storage\.(?:disks\[[^\]]*\]|storage_map\.[^.]+)\.volumes$"),
]

FORBIDDEN_STATE_KEYS = {
    "serial_number", "uuid", "part_number", "part_number_source", "pn",
    "pn_source", "processor_id", "firmware", "driver_version",
    "driver_version_windows", "driver_date", "vbios_version",
    "pnp_device_id", "config_hash", "system_hash", "motherboard_hash",
    "cpu_hash", "memory_hash", "gpu_hash", "storage_hash", "inventory",
    "license_key", "product_key",
}

FILE_KINDS = {
    "state.json": ("state", "State"),
    "inventory.json": ("inventory", "Inventory"),
    "get_state.json": ("state", "State"),
    "get_inventory.json": ("inventory", "Inventory"),
    "get_state_missing.json": ("state_missing", "State"),
    "get_inventory_missing.json": ("inventory_missing", "Inventory"),
    "stdout.json": ("legacy", "Stdout"),
    "file.json": ("legacy", "File"),
    # GetCached returns the cached document as-is; its collector.mode is the
    # mode that wrote OutputPath (File in capture_golden.ps1).
    "get_cached.json": ("legacy", None),
}
SINGLE_KINDS = {
    "state": ("state", "State"),
    "inventory": ("inventory", "Inventory"),
    "state_missing": ("state_missing", "State"),
    "inventory_missing": ("inventory_missing", "Inventory"),
    "legacy": ("legacy", None),
}
WINDOWS_PATH_RE = re.compile(r"[A-Za-z]:\\[^'\"\r\n]+")
NUMBER_RE = re.compile(r"\d+(?:[.,]\d+)?")
HASH_RE = re.compile(r"^[0-9a-f]{16}$")

# These failures describe contract/security invariants rather than an
# intentional new field or changed value, so the expected-differences
# allowlist must never hide them.
NON_OVERRIDABLE_KINDS = {
    "state_leak",
    "schema",
    "doc_shape",
    "mode",
    "invariant",
    "type_mismatch",
    "file_missing",
    "unsupported",
    "issue_shape",
}


def normalize_text(value):
    text = WINDOWS_PATH_RE.sub("<path>", value)
    return NUMBER_RE.sub("<n>", text)


def is_volatile(path):
    return any(pattern.search(path) for pattern in VOLATILE_RES)


def is_message_path(path):
    return any(pattern.search(path) for pattern in MESSAGE_PATH_RES)


def json_type(value):
    if value is None:
        return "null"
    if isinstance(value, bool):
        return "bool"
    if isinstance(value, (int, float)) and not isinstance(value, bool):
        return "number"
    if isinstance(value, str):
        return "string"
    if isinstance(value, list):
        return "array"
    if isinstance(value, dict):
        return "object"
    return type(value).__name__


def short(value, limit=180):
    text = repr(value)
    if len(text) > limit:
        return text[: limit - 3] + "..."
    return text


def numeric_decimal(value):
    try:
        return Decimal(str(value))
    except (InvalidOperation, ValueError):
        return None


class Report:
    def __init__(self, expected_rules=None):
        self.errors = []
        self.warnings = []
        self.expected = []
        self.volatile = 0
        self.leaves = 0
        self.expected_rules = expected_rules or []
        self.expected_used = set()

    def add(self, kind, path, old=None, new=None, message="", has_values=False, allow_expected=True):
        if allow_expected and kind not in NON_OVERRIDABLE_KINDS:
            for rule in self.expected_rules:
                if rule["regex"].fullmatch(path):
                    self.expected_used.add(rule["pattern"])
                    self.expected.append({
                        "kind": kind,
                        "path": path,
                        "reason": rule.get("reason", ""),
                        "old": short(old) if has_values else None,
                        "new": short(new) if has_values else None,
                    })
                    return
        entry = {
            "kind": kind,
            "path": path,
            "message": message,
            "old": short(old) if has_values else None,
            "new": short(new) if has_values else None,
        }
        if kind in ("array_order",):
            self.warnings.append(entry)
        else:
            self.errors.append(entry)


class Comparator:
    def __init__(self, report):
        self.r = report

    def compare_value(self, path, old, new):
        old_type = json_type(old)
        new_type = json_type(new)
        if old_type != new_type:
            if is_volatile(path) and old_type in ("null", "number") and new_type in ("null", "number"):
                self.r.leaves += 1
                self.r.volatile += 1
                return
            self.r.add("type_mismatch", path or "$", old, new,
                       "type changed: {} -> {}".format(old_type, new_type), True)
            return
        if old_type == "null":
            self.r.leaves += 1
            if is_volatile(path):
                self.r.volatile += 1
            return
        if old_type == "bool":
            self.r.leaves += 1
            if is_volatile(path):
                self.r.volatile += 1
                return
            if old != new:
                self.r.add("value_mismatch", path or "$", old, new,
                           "boolean value changed", True)
            return
        if old_type == "number":
            self.r.leaves += 1
            if is_volatile(path):
                self.r.volatile += 1
                return
            old_num = numeric_decimal(old)
            new_num = numeric_decimal(new)
            if old_num is None or new_num is None or old_num != new_num:
                self.r.add("value_mismatch", path or "$", old, new,
                           "numeric value changed", True)
            return
        if old_type == "string":
            self.r.leaves += 1
            if is_volatile(path):
                self.r.volatile += 1
                return
            if is_message_path(path):
                old_cmp = normalize_text(old)
                new_cmp = normalize_text(new)
                if old_cmp != new_cmp:
                    self.r.add("value_mismatch", path or "$", old, new,
                               "normalized text changed", True)
                return
            if old != new:
                self.r.add("value_mismatch", path or "$", old, new,
                           "string value changed", True)
            return
        if old_type == "array":
            self.compare_list(path, old, new)
            return
        if old_type == "object":
            self.compare_dict(path, old, new)
            return
        self.r.add("unsupported", path or "$", old, new,
                   "unsupported JSON value type", True)

    def compare_dict(self, path, old, new):
        old_keys = list(old.keys())
        new_keys = list(new.keys())
        old_set = set(old_keys)
        new_set = set(new_keys)
        for key in old_keys:
            child = key if not path else path + "." + key
            if key not in new_set:
                self.r.add("missing_field", child, old.get(key), None,
                           "field missing in new document", True)
        for key in new_keys:
            child = key if not path else path + "." + key
            if key not in old_set:
                self.r.add("extra_field", child, None, new.get(key),
                           "field added in new document", True)
        for key in old_keys:
            if key not in new_set:
                continue
            child = key if not path else path + "." + key
            self.compare_value(child, old[key], new[key])

    def compare_list(self, path, old, new):
        if path == "issues":
            self.compare_issues(old, new)
            return
        if any(pattern.search(path) for pattern in NORMALIZED_SET_RES):
            self.compare_scalar_set(path, old, new, normalize_text)
            return
        if any(pattern.search(path) for pattern in EXACT_SET_RES):
            self.compare_scalar_set(path, old, new, None)
            return
        if len(old) != len(new):
            self.r.add("array_length", path, old, new,
                       "array length changed: {} -> {}".format(len(old), len(new)), True)
        if old and new and all(isinstance(x, dict) for x in old) and all(isinstance(x, dict) for x in new):
            old_ids = [x.get("id") for x in old]
            new_ids = [x.get("id") for x in new]
            if (
                all(isinstance(x, str) and x for x in old_ids)
                and all(isinstance(x, str) and x for x in new_ids)
                and len(set(old_ids)) == len(old_ids)
                and len(set(new_ids)) == len(new_ids)
            ):
                self.compare_keyed_list(path, old, new, old_ids, new_ids)
                return
        for index in range(min(len(old), len(new))):
            self.compare_value("{}[{}]".format(path, index), old[index], new[index])

    def compare_keyed_list(self, path, old, new, old_ids, new_ids):
        old_map = {item_id: item for item_id, item in zip(old_ids, old)}
        new_map = {item_id: item for item_id, item in zip(new_ids, new)}
        for item_id in old_ids:
            if item_id not in new_map:
                self.r.add("missing_item", "{}[{}]".format(path, item_id),
                           old_map[item_id], None, "list item missing in new document", True)
        for item_id in new_ids:
            if item_id not in old_map:
                self.r.add("extra_item", "{}[{}]".format(path, item_id),
                           None, new_map[item_id], "list item added in new document", True)
        if old_ids != new_ids:
            common_old = [x for x in old_ids if x in new_map]
            common_new = [x for x in new_ids if x in old_map]
            if common_old != common_new:
                self.r.add("array_order", path, old_ids, new_ids,
                           "list order changed (items are aligned by id)", True)
        for item_id in old_ids:
            if item_id in new_map:
                self.compare_value("{}[{}]".format(path, item_id),
                                   old_map[item_id], new_map[item_id])

    def compare_scalar_set(self, path, old, new, normalizer):
        if not all(isinstance(x, str) for x in old) or not all(isinstance(x, str) for x in new):
            for index in range(min(len(old), len(new))):
                self.compare_value("{}[{}]".format(path, index), old[index], new[index])
            return
        def norm(items):
            values = [normalizer(x) if normalizer else x for x in items]
            return Counter(values)
        old_counts = norm(old)
        new_counts = norm(new)
        for value, count in old_counts.items():
            if new_counts[value] != count:
                self.r.add("set_mismatch", path, value, new_counts[value],
                           "set value/count changed: expected {} new".format(count), True)
        for value, count in new_counts.items():
            if old_counts[value] != count:
                self.r.add("set_mismatch", path, old_counts[value], value,
                           "set value/count changed: got {} new".format(count), True)

    def compare_issues(self, old, new):
        if not all(isinstance(x, dict) for x in old) or not all(isinstance(x, dict) for x in new):
            self.compare_list_generic("issues", old, new)
            return
        old_keys = {tuple(sorted(x.keys())) for x in old}
        new_keys = {tuple(sorted(x.keys())) for x in new}
        if old_keys != new_keys:
            self.r.add("issue_shape", "issues", old_keys, new_keys,
                       "issue object keys changed", True)
        def messages(items):
            result = {}
            for item in items:
                code = str(item.get("code"))
                severity = str(item.get("severity"))
                key = (code, severity)
                result.setdefault(key, Counter())[normalize_text(str(item.get("message", "")))] += 1
            return result
        old_map = messages(old)
        new_map = messages(new)
        for key in sorted(set(old_map) | set(new_map)):
            path = "issues[{}:{}]".format(key[0], key[1])
            old_msgs = old_map.get(key, Counter())
            new_msgs = new_map.get(key, Counter())
            if old_msgs != new_msgs:
                self.r.add("issue_mismatch", path, dict(old_msgs), dict(new_msgs),
                           "summary issue presence/message changed", True)
        old_order = [str(x.get("code")) for x in old]
        new_order = [str(x.get("code")) for x in new]
        if old_order != new_order and Counter(old_order) == Counter(new_order):
            self.r.add("array_order", "issues", old_order, new_order,
                       "issue order changed", True)

    def compare_list_generic(self, path, old, new):
        if len(old) != len(new):
            self.r.add("array_length", path, old, new,
                       "array length changed: {} -> {}".format(len(old), len(new)), True)
        for index in range(min(len(old), len(new))):
            self.compare_value("{}[{}]".format(path, index), old[index], new[index])


def walk_forbidden_keys(value, path, report, prefix):
    if isinstance(value, dict):
        for key, child in value.items():
            child_path = key if not path else path + "." + key
            if key in FORBIDDEN_STATE_KEYS:
                report.add("state_leak", prefix + child_path, child, None,
                           "sensitive/inventory field found in State document", True)
            if key == "smart" and isinstance(child, dict) and "attributes" in child:
                attr_path = child_path + ".attributes"
                report.add("state_leak", prefix + attr_path, child.get("attributes"), None,
                           "full SMART attributes found in State document", True)
            walk_forbidden_keys(child, child_path, report, prefix)
    elif isinstance(value, list):
        for index, child in enumerate(value):
            walk_forbidden_keys(child, "{}[{}]".format(path, index), report, prefix)


def audit_document(doc, kind, expected_mode, label, report):
    prefix = "[{}] ".format(label)
    def fail(kind_name, path, old, new, message):
        report.add(kind_name, prefix + path, old, new, message, True, allow_expected=False)

    if not isinstance(doc, dict):
        fail("doc_shape", "$", doc, None, "document root is not an object")
        return
    expected_schema = 1 if kind == "legacy" else 2
    if doc.get("schema") != expected_schema:
        fail("schema", "schema", doc.get("schema"), expected_schema,
             "schema must be {}".format(expected_schema))
    collector = doc.get("collector")
    if not isinstance(collector, dict):
        fail("doc_shape", "collector", collector, None, "collector block is missing")
    else:
        if expected_mode is not None and collector.get("mode") != expected_mode:
            fail("mode", "collector.mode", collector.get("mode"), expected_mode,
                 "collector.mode mismatch")
        if not isinstance(collector.get("version"), str) or not collector.get("version"):
            fail("value", "collector.version", collector.get("version"), None,
                 "collector.version must be a non-empty string")
        if not isinstance(collector.get("name"), str) or collector.get("name") != "HwCollector":
            fail("value", "collector.name", collector.get("name"), "HwCollector",
                 "collector.name mismatch")

    if kind in ("state", "inventory"):
        if doc.get("collected_at_unix") is None or not isinstance(doc.get("collected_at_unix"), int) or doc.get("collected_at_unix") <= 0:
            fail("value", "collected_at_unix", doc.get("collected_at_unix"), ">0",
                 "cached document must have collected_at_unix > 0")
        if "uptime_seconds" not in doc:
            fail("missing_field", "uptime_seconds", None, "present", "uptime_seconds missing")
    if kind in ("state_missing", "inventory_missing"):
        if doc.get("collected_at_unix") != 0:
            fail("value", "collected_at_unix", doc.get("collected_at_unix"), 0,
                 "cache-miss fallback must have collected_at_unix=0")
        if not isinstance(doc.get("error"), str) or not doc.get("error"):
            fail("value", "error", doc.get("error"), "non-empty string",
                 "cache-miss fallback must contain error")
        errors = collector.get("errors") if isinstance(collector, dict) else None
        if not isinstance(errors, list) or not errors:
            fail("value", "collector.errors", errors, "non-empty array",
                 "cache-miss fallback must contain collector.errors")

    if kind in ("state", "state_missing"):
        walk_forbidden_keys(doc, "", report, prefix)

    if kind == "inventory":
        inv = doc.get("inventory")
        if not isinstance(inv, dict):
            fail("doc_shape", "inventory", inv, None, "inventory block is missing")
        else:
            for key in ("config_hash", "system_hash", "motherboard_hash", "cpu_hash",
                        "memory_hash", "gpu_hash", "storage_hash"):
                value = inv.get(key)
                if not isinstance(value, str) or not HASH_RE.match(value):
                    fail("value", "inventory." + key, value, "16 lowercase hex chars",
                         "inventory hash format mismatch")

    summary = doc.get("summary")
    issues = doc.get("issues")
    if isinstance(summary, dict) and isinstance(issues, list):
        issue_codes = [x for x in issues if isinstance(x, dict)]
        critical = sum(1 for x in issue_codes if x.get("severity") == "critical")
        warning = sum(1 for x in issue_codes if x.get("severity") == "warning")
        expected_health = "critical" if critical else ("warning" if warning else "ok")
        checks = [
            ("summary.issues_total", summary.get("issues_total"), len(issue_codes)),
            ("summary.issues_critical", summary.get("issues_critical"), critical),
            ("summary.issues_warning", summary.get("issues_warning"), warning),
            ("summary.health_status", summary.get("health_status"), expected_health),
        ]
        for path, actual, expected in checks:
            if actual != expected:
                fail("invariant", path, actual, expected,
                     "summary value is inconsistent with issues array")


def load_expected(path):
    if not path:
        return []
    with open(path, "r", encoding="utf-8-sig") as handle:
        data = json.load(handle)
    if isinstance(data, dict):
        data = data.get("expected", data.get("differences", []))
    if not isinstance(data, list):
        raise ValueError("expected-differences file must contain a JSON list")
    rules = []
    for index, item in enumerate(data):
        if isinstance(item, str):
            pattern, reason = item, ""
        elif isinstance(item, dict) and isinstance(item.get("pattern"), str):
            pattern, reason = item["pattern"], str(item.get("reason", ""))
        else:
            raise ValueError("expected-differences entry {} is invalid".format(index))
        try:
            regex = re.compile(pattern)
        except re.error as exc:
            raise ValueError("expected-differences pattern {!r} is invalid: {}".format(pattern, exc))
        rules.append({"pattern": pattern, "regex": regex, "reason": reason})
    return rules


def compare_pair(old_path, new_path, kind, expected_mode, expected_rules, display_name):
    report = Report(expected_rules)
    old_doc = load_json(old_path)
    new_doc = load_json(new_path)
    audit_document(old_doc, kind, expected_mode, "old", report)
    audit_document(new_doc, kind, expected_mode, "new", report)
    Comparator(report).compare_value("", old_doc, new_doc)
    result = {
        "file": display_name,
        "passed": len(report.errors) == 0,
        "counts": {
            "leaves": report.leaves,
            "volatile": report.volatile,
            "errors": len(report.errors),
            "warnings": len(report.warnings),
            "expected": len(report.expected),
        },
        "errors": report.errors,
        "warnings": report.warnings,
        "expected": report.expected,
        "used_expected": sorted(report.expected_used),
    }
    return result, report


def load_json(path):
    with open(path, "r", encoding="utf-8-sig") as handle:
        return json.load(handle)


def run_directory(old_dir, new_dir, expected_rules):
    if not os.path.isdir(old_dir): raise ValueError("old directory not found: {}".format(old_dir))
    if not os.path.isdir(new_dir): raise ValueError("new directory not found: {}".format(new_dir))
    old_files = {f for f in os.listdir(old_dir) if f.endswith(".json") and f != "capture.json"}
    new_files = {f for f in os.listdir(new_dir) if f.endswith(".json") and f != "capture.json"}
    results = []
    for name in sorted(old_files | new_files):
        if name not in FILE_KINDS:
            continue
        old_path = os.path.join(old_dir, name)
        new_path = os.path.join(new_dir, name)
        if not os.path.isfile(old_path) or not os.path.isfile(new_path):
            report = Report(expected_rules)
            missing_side = "old" if not os.path.isfile(old_path) else "new"
            report.add("file_missing", name, old_path if missing_side == "old" else new_path, None,
                       "artifact missing in {} capture".format(missing_side), True)
            results.append({
                "file": name,
                "passed": False,
                "counts": {"leaves": 0, "volatile": 0, "errors": len(report.errors),
                           "warnings": len(report.warnings), "expected": len(report.expected)},
                "errors": report.errors,
                "warnings": report.warnings,
                "expected": report.expected,
                "used_expected": [],
            })
            continue
        kind, expected_mode = FILE_KINDS[name]
        result, _ = compare_pair(old_path, new_path, kind, expected_mode, expected_rules, name)
        results.append(result)
    if not results:
        raise ValueError("no comparable golden artifacts found in the directories")
    return results


def run_single(old_path, new_path, kind_name, expected_rules):
    if kind_name not in SINGLE_KINDS:
        raise ValueError("unknown --kind: {}".format(kind_name))
    kind, expected_mode = SINGLE_KINDS[kind_name]
    if expected_mode is None:
        new_doc = load_json(new_path)
        mode = None
        if isinstance(new_doc, dict) and isinstance(new_doc.get("collector"), dict):
            mode = new_doc["collector"].get("mode")
        expected_mode = mode
    result, _ = compare_pair(old_path, new_path, kind, expected_mode, expected_rules,
                             os.path.basename(new_path))
    return [result]


def main(argv=None):
    parser = argparse.ArgumentParser(description="Compare HwCollector golden JSON captures.")
    parser.add_argument("old", help="old capture directory or JSON file")
    parser.add_argument("new", help="new capture directory or JSON file")
    parser.add_argument("--kind", choices=sorted(SINGLE_KINDS.keys()),
                        help="document kind for single-file comparison")
    parser.add_argument("--expected", help="expected-differences JSON file")
    parser.add_argument("--report", help="write full JSON report to this path")
    parser.add_argument("--max-print", type=int, default=40,
                        help="max errors to print per artifact (default 40)")
    args = parser.parse_args(argv)

    try:
        expected_rules = load_expected(args.expected)
        if os.path.isdir(args.old) and os.path.isdir(args.new):
            if args.kind:
                raise ValueError("--kind cannot be used with directories")
            results = run_directory(args.old, args.new, expected_rules)
        elif os.path.isfile(args.old) and os.path.isfile(args.new):
            if not args.kind:
                raise ValueError("--kind is required for single-file comparison")
            results = run_single(args.old, args.new, args.kind, expected_rules)
        else:
            raise ValueError("old/new must both be directories or both be JSON files")
    except (ValueError, OSError, json.JSONDecodeError) as exc:
        print("ERROR: {}".format(exc), file=sys.stderr)
        return 2

    total_errors = 0
    total_expected = 0
    total_volatile = 0
    total_leaves = 0
    total_warnings = 0
    used_expected = set()
    for result in results:
        counts = result["counts"]
        total_errors += counts["errors"]
        total_expected += counts["expected"]
        total_volatile += counts["volatile"]
        total_leaves += counts["leaves"]
        total_warnings += counts["warnings"]
        used_expected.update(result.get("used_expected", []))
        status = "PASS" if result["passed"] else "FAIL"
        print("{} {:<26} leaves={} volatile={} errors={} warnings={} expected={}".format(
            status, result["file"], counts["leaves"], counts["volatile"],
            counts["errors"], counts["warnings"], counts["expected"]))
        for entry in result["errors"][: args.max_print]:
            print("  ERROR [{}] {}: {}".format(entry["kind"], entry["path"], entry.get("message", "")))
            if entry.get("old") is not None or entry.get("new") is not None:
                print("        old={} new={}".format(entry.get("old"), entry.get("new")))
        if len(result["errors"]) > args.max_print:
            print("  ... {} more error(s); use --report for the full list".format(
                len(result["errors"]) - args.max_print))
        for entry in result["warnings"][:10]:
            print("  WARN  [{}] {}: {}".format(entry["kind"], entry["path"], entry.get("message", "")))
        for entry in result["expected"][:10]:
            print("  EXPECTED [{}] {} ({})".format(entry["kind"], entry["path"], entry.get("reason", "")))

    unused_expected = [rule["pattern"] for rule in expected_rules if rule["pattern"] not in used_expected]
    for pattern in unused_expected:
        print("WARN  unused expected-differences rule: {}".format(pattern))

    if args.report:
        report_dir = os.path.dirname(os.path.abspath(args.report))
        if report_dir and not os.path.isdir(report_dir):
            os.makedirs(report_dir, exist_ok=True)
        payload = {
            "old": os.path.abspath(args.old),
            "new": os.path.abspath(args.new),
            "passed": total_errors == 0,
            "summary": {
                "artifacts": len(results),
                "leaves": total_leaves,
                "volatile": total_volatile,
                "errors": total_errors,
                "warnings": total_warnings,
                "expected": total_expected,
                "unused_expected": unused_expected,
            },
            "results": results,
        }
        with open(args.report, "w", encoding="utf-8") as handle:
            json.dump(payload, handle, ensure_ascii=False, indent=2)

    if total_errors:
        print("DIFFERENCES: {} error(s) across {} artifact(s)".format(total_errors, len(results)))
        return 1
    print("EQUIVALENT: {} artifact(s), {} leaf values ({} volatile), {} expected difference(s)".format(
        len(results), total_leaves, total_volatile, total_expected))
    return 0


if __name__ == "__main__":
    sys.exit(main())
