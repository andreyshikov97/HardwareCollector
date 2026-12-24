#!/usr/bin/env python3
"""Create an anonymized golden fixture from a local HwCollector capture.

Raw golden captures contain real S/N, UUID, P/N, host names, local paths,
firmware/driver versions and license data and must not be committed. This tool
keeps types, nullability and the full JSON structure, but replaces identifiers
with deterministic synthetic values (the same input value maps to the same
synthetic value in old and new captures, so the fixture can still be compared
with compare_golden.py). Pass a raw capture, not an already anonymized
fixture: running it twice would hash the synthetic values again.

Usage:
  python tests/anonymize_golden.py golden/baseline-1.0.3 tests/fixtures/golden/sample
  python tests/anonymize_golden.py golden/baseline-1.0.3 build/anonymized --force
"""

import argparse
import hashlib
import json
import os
import re
import shutil
import sys

ARTIFACTS = [
    "state.json",
    "inventory.json",
    "get_state.json",
    "get_inventory.json",
    "stdout.json",
    "file.json",
    "get_cached.json",
    "get_state_missing.json",
    "get_inventory_missing.json",
]

HASH_KEYS = {
    "config_hash", "system_hash", "motherboard_hash", "cpu_hash",
    "memory_hash", "gpu_hash", "storage_hash",
}
IDENTITY_KEYS = {"serial_number", "uuid", "pn", "part_number", "processor_id", "pnp_device_id"}
HOST_KEYS = {"host", "fqdn", "hostname", "computer_name"}
FIRMWARE_KEYS = {
    "firmware", "bios_version", "bios_date", "vbios_version",
    "driver_version", "driver_version_windows", "driver_date",
}
MESSAGE_KEYS = {"message", "error"}
WINDOWS_PATH_RE = re.compile(r"[A-Za-z]:\\[^'\"\r\n]+")
NUMBER_RE = re.compile(r"\d+(?:[.,]\d+)?")
IPV4_RE = re.compile(r"\b(?:\d{1,3}\.){3}\d{1,3}\b")


def digest(category, value):
    return hashlib.sha256(("hwcollector-fixture|" + category + "|" + value).encode("utf-8")).hexdigest()


def fake_uuid(value, prefix=""):
    hex_value = digest("uuid", value)
    body = "{}-{}-{}-{}-{}".format(
        hex_value[0:8], hex_value[8:12], hex_value[12:16], hex_value[16:20], hex_value[20:32]
    )
    if prefix:
        return prefix + body.lower()
    return body.upper()


def fake_date(value):
    hex_value = digest("date", value)
    year = 2020 + (int(hex_value[0:4], 16) % 7)
    month = 1 + (int(hex_value[4:6], 16) % 12)
    day = 1 + (int(hex_value[6:8], 16) % 28)
    return "{:04d}-{:02d}-{:02d}".format(year, month, day)


def mask_string(key, value):
    if not isinstance(value, str) or value == "":
        return value
    lower = key.lower()
    if lower == "serial_number" or lower.endswith("_serial") or lower == "serial":
        return "SN-" + digest("serial", value)[:12].upper()
    if lower == "uuid" or lower.endswith("_uuid"):
        prefix = "GPU-" if value.upper().startswith("GPU-") else ""
        return fake_uuid(value, prefix)
    if lower == "pn":
        return "PN-" + digest("pn", value)[:12].upper()
    if lower == "part_number":
        return "PN-" + digest("part-number", value)[:12].upper()
    if lower == "processor_id":
        return digest("processor-id", value)[:16].upper()
    if lower == "pnp_device_id":
        hex_value = digest("pnp-device-id", value).upper()
        return "PCI\\VEN_{}&DEV_{}&SUBSYS_{}&REV_{}\\{}".format(
            hex_value[0:4], hex_value[4:8], hex_value[8:16], hex_value[16:18], hex_value[18:28]
        )
    if lower in HOST_KEYS:
        return "host-" + digest("host", value)[:8]
    if "license" in lower or lower in ("product_key", "product_key_id"):
        return "LIC-" + digest("license", value)[:20].upper()
    if lower in HASH_KEYS or lower.endswith("_hash"):
        return digest("hash:" + lower, value)[:16]
    if lower in FIRMWARE_KEYS:
        if lower.endswith("_date"):
            return fake_date(value)
        return "FW-" + digest("firmware:" + lower, value)[:12].upper()
    if lower in MESSAGE_KEYS:
        masked = WINDOWS_PATH_RE.sub("<path>", value)
        masked = IPV4_RE.sub("<ip>", masked)
        return NUMBER_RE.sub("<n>", masked)
    return value


def should_mask_key(key):
    lower = key.lower()
    return (
        lower in IDENTITY_KEYS
        or lower in HOST_KEYS
        or lower in HASH_KEYS
        or lower in FIRMWARE_KEYS
        or lower in MESSAGE_KEYS
        or lower.endswith("_serial")
        or lower == "serial"
        or lower.endswith("_uuid")
        or lower.endswith("_hash")
        or "license" in lower
        or lower in ("product_key", "product_key_id")
    )


def transform(value, key=None):
    if isinstance(value, dict):
        return {k: transform(v, k) for k, v in value.items()}
    if isinstance(value, list):
        return [transform(item, key) for item in value]
    if isinstance(value, str) and key is not None and should_mask_key(key):
        return mask_string(key, value)
    return value


def hash_part(value):
    if value is None:
        return ""
    if isinstance(value, bool):
        return "1" if value else "0"
    if isinstance(value, (int, float)):
        return format(value, ".15g").upper()
    return str(value).strip().upper()


def short_hash(text):
    return hashlib.sha256(text.encode("utf-8")).hexdigest()[:16]


def hash_lines(items, keys):
    lines = []
    for item in items:
        if not isinstance(item, dict):
            continue
        lines.append("|".join(hash_part(item.get(key)) for key in keys))
    return ";".join(lines)


def recompute_inventory_hashes(document):
    """Recompute derived configuration hashes from masked identifiers.

    Masking real S/N, P/N and UUID values invalidates the hashes captured from
    1.0.3. Keeping the old values would leak real fingerprints; leaving masked
    hash strings would make the fixture internally inconsistent. The hashes
    are deterministic derivations, so recomputing them keeps the fixture both
    anonymous and a useful projection/self-consistency fixture.
    """
    if not isinstance(document, dict):
        return
    inventory = document.get("inventory")
    if not isinstance(inventory, dict) or "config_hash" not in inventory:
        return
    system = document.get("system") or {}
    board = document.get("motherboard") or {}
    cpu = document.get("cpu") or {}
    memory = document.get("memory") or {}
    gpus = document.get("gpus") or {}
    storage = document.get("storage") or {}

    system_hash = short_hash("|".join(
        hash_part(system.get(name)) for name in ("manufacturer", "model", "serial_number", "uuid")
    ))
    board_hash = short_hash("|".join(
        hash_part(board.get(name))
        for name in ("manufacturer", "product", "serial_number", "part_number", "version")
    ))
    cpu_hash = short_hash("|".join(
        hash_part(cpu.get(name))
        for name in ("name", "manufacturer", "part_number", "serial_number", "processor_id", "socket")
    ))
    modules = sorted(
        [item for item in memory.get("modules", []) if isinstance(item, dict)],
        key=lambda item: "" if item.get("id") is None else str(item.get("id")),
    )
    memory_hash = short_hash(hash_lines(modules, (
        "id", "slot", "size_gb", "type", "form_factor", "manufacturer", "part_number", "serial_number",
    )))
    gpu_list = [item for item in gpus.get("gpus", []) if isinstance(item, dict)]
    gpu_list.sort(key=lambda item: int(item.get("index") or 0))
    gpu_hash = short_hash(hash_lines(gpu_list, (
        "index", "name", "vendor", "board_partner", "pn", "serial_number", "uuid",
        "vram_total_mb", "vram_type",
    )))
    disk_list = [item for item in storage.get("disks", []) if isinstance(item, dict)]
    disk_list.sort(key=lambda item: int(item.get("index") or 0))
    storage_hash = short_hash(hash_lines(disk_list, (
        "index", "model", "part_number", "serial_number", "capacity_gb", "media_type", "bus_type",
    )))
    config_hash = short_hash("|".join((
        system_hash, board_hash, cpu_hash, memory_hash, gpu_hash, storage_hash,
    )))
    inventory.update({
        "system_hash": system_hash,
        "motherboard_hash": board_hash,
        "cpu_hash": cpu_hash,
        "memory_hash": memory_hash,
        "gpu_hash": gpu_hash,
        "storage_hash": storage_hash,
        "config_hash": config_hash,
    })


def main(argv=None):
    parser = argparse.ArgumentParser(description="Anonymize a HwCollector golden capture.")
    parser.add_argument("input_dir")
    parser.add_argument("output_dir")
    parser.add_argument("--force", action="store_true")
    args = parser.parse_args(argv)

    if not os.path.isdir(args.input_dir):
        print("ERROR: input directory not found: {}".format(args.input_dir), file=sys.stderr)
        return 2
    if os.path.exists(args.output_dir):
        if not args.force:
            print("ERROR: output directory exists (use --force): {}".format(args.output_dir), file=sys.stderr)
            return 2
        shutil.rmtree(args.output_dir)
    os.makedirs(args.output_dir)

    files = {}
    copied = 0
    for name in ARTIFACTS:
        source = os.path.join(args.input_dir, name)
        if not os.path.isfile(source):
            continue
        with open(source, "r", encoding="utf-8-sig") as handle:
            document = json.load(handle)
        masked = transform(document)
        recompute_inventory_hashes(masked)
        target = os.path.join(args.output_dir, name)
        with open(target, "w", encoding="utf-8", newline="\n") as handle:
            json.dump(masked, handle, ensure_ascii=False, separators=(",", ":"))
        files[name] = os.path.getsize(target)
        copied += 1
    if copied == 0:
        print("ERROR: no golden artifacts found in {}".format(args.input_dir), file=sys.stderr)
        return 2
    manifest = {
        "label": os.path.basename(os.path.abspath(args.output_dir)),
        "anonymized": True,
        "files": files,
    }
    with open(os.path.join(args.output_dir, "capture.json"), "w", encoding="utf-8", newline="\n") as handle:
        json.dump(manifest, handle, ensure_ascii=False, indent=2)
    print("Anonymized fixture written to {} ({} artifacts)".format(args.output_dir, copied))
    return 0


if __name__ == "__main__":
    sys.exit(main())
