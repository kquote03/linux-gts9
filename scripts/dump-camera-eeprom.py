#!/usr/bin/env python3
"""Dump and parse the rear camera module's calibration EEPROM (Samsung cal map).

The rear HI1337 module carries a Puya P24C256F (AT24-compatible, 32 KiB) at
7-bit 0x58 on CCI1 bus 0, exposed read-only by the at24 driver through the
device-tree node `rear_eeprom` (kernel/dts/sm8550-samsung-x716b.dts). Run on
the tablet as root, or offline on a saved dump:

    sudo scripts/dump-camera-eeprom.py --save rear-eeprom.bin
    scripts/dump-camera-eeprom.py --file rear-eeprom.bin [--json]

Reading powers rear_cam_vio (GPIO15) for the duration of the read; it does not
move the lens. The front module has no separate EEPROM (its calibration is in
the HI1337 sensor OTP), so this script handles the rear one only.

Layout source (offline, nothing here was read from a device yet): the
`customInfo` and EEPROM read map of the stock CamX module descriptor
work/camera-stock-2026-09-16/camera/camera/com.samsung.sensormodule.0_hynix_hi1337.bin
(ADDR_* names and values below), interpreted as stock cam_sec_eeprom_core.c
does: module ID at ADDR_M_MODULE_ID + 6 (10 bytes), cal-map version character
at ADDR_M_CALMAP_VER + 3, DLL version at ADDR_M_DLL_VER + 3, AF calibration as
little-endian u32 at ADDR_M_AF + 0x10 (near/macro) and + 0x04 (far/infinity),
section checksums as zlib CRC32 stored little-endian in the last 4 bytes of
each checksum region (cam_sec_eeprom_match_crc / verify_sum, rev_endian 0).
Fields this script cannot interpret are printed as hex.
"""

import argparse
import glob
import json
import os
import struct
import sys
import zlib

EEPROM_SIZE = 32 * 1024
I2C_ADDR = "0058"

# customInfo of the stock rear module descriptor (DEF_M_CORE_VER 'O').
ADDR = {
    "header": 0x0000,
    "fw_ver": 0x0050,
    "calmap_ver": 0x0070,
    "dll_ver": 0x007A,
    "module_id": 0x00A8,
    "sensor_id": 0x00B8,
    "sensor_ver": 0x00C0,
    "awb": 0x00FC,
    "lsc": 0x0124,
    "ae_m0": 0x0820,
    "ae_m1": 0x0850,
    "paf": 0x0580,
    "af": 0x15B0,
    "cal_ver_when_cal": 0x18F0,
}
# Stock read map: (data start, data length, checksum region start, length).
# The checksum is the last 4 bytes of the checksum region.
CRC_SECTIONS = [
    (0x0000, 0x00DC, 0x00FC, 4),
    (0x0100, 0x047C, 0x057C, 4),
    (0x0580, 0x102C, 0x15AC, 4),
    (0x15B0, 0x003C, 0x15EC, 4),
    (0x15F0, 0x003C, 0x162C, 4),
    (0x1630, 0x07BC, 0x1DEC, 4),
    (0x1DF0, 0x006C, 0x1E5C, 4),
    (0x1E60, 0x042C, 0x228C, 4),
]
STOCK_READ_LENGTH = 0x2B10
AF_NEAR_OFFSET = 0x10
AF_FAR_OFFSET = 0x04


def find_device():
    for path in sorted(glob.glob(f"/sys/bus/i2c/devices/*-{I2C_ADDR}")):
        eeprom = os.path.join(path, "eeprom")
        compatible = os.path.join(path, "of_node", "compatible")
        try:
            with open(compatible, "rb") as f:
                if b"atmel,24c256" not in f.read():
                    continue
        except OSError:
            continue
        if os.path.exists(eeprom):
            return eeprom
    return None


def ascii_field(data, offset, length):
    raw = data[offset:offset + length]
    text = "".join(chr(b) if 0x20 <= b < 0x7F else "." for b in raw)
    return {"offset": f"0x{offset:04x}", "ascii": text, "hex": raw.hex()}


def parse(data):
    if len(data) < STOCK_READ_LENGTH:
        raise ValueError(f"dump is {len(data)} bytes, need at least 0x{STOCK_READ_LENGTH:x}")
    out = {"size": len(data)}
    if all(b == 0xFF for b in data[:STOCK_READ_LENGTH]):
        out["warning"] = "map area is all 0xff (blank or unreadable EEPROM)"
    if all(b == 0x00 for b in data[:STOCK_READ_LENGTH]):
        out["warning"] = "map area is all zero (bus returned nothing?)"

    out["fw_version"] = ascii_field(data, ADDR["fw_ver"], 11)
    calmap = data[ADDR["calmap_ver"] + 3]
    out["calmap_version"] = chr(calmap) if 0x20 <= calmap < 0x7F else f"0x{calmap:02x}"
    dll = data[ADDR["dll_ver"] + 3]
    out["dll_version"] = chr(dll) if 0x20 <= dll < 0x7F else f"0x{dll:02x}"
    module_id = data[ADDR["module_id"] + 6:ADDR["module_id"] + 16]
    out["module_id"] = " ".join(f"{b:02X}" for b in module_id)
    out["sensor_id"] = data[ADDR["sensor_id"]:ADDR["sensor_id"] + 16].hex()
    out["sensor_version"] = f"0x{data[ADDR['sensor_ver']]:02x}"
    out["cal_version_when_calibrated"] = ascii_field(data, ADDR["cal_ver_when_cal"], 16)

    near, far = (struct.unpack_from("<I", data, ADDR["af"] + off)[0]
                 for off in (AF_NEAR_OFFSET, AF_FAR_OFFSET))
    out["af"] = {
        "offset": f"0x{ADDR['af']:04x}",
        "near_macro": near,
        "far_infinity": far,
        "raw": data[ADDR["af"]:ADDR["af"] + 0x3C].hex(),
        "note": "DW9808 codes are 10-bit (0-1023); if these exceed 1023 the "
                "map stores another scale -- do not use them unchecked",
    }
    # Layout inside these blocks is CamX-private; keep them as hex for now.
    out["awb_raw"] = data[ADDR["awb"]:ADDR["awb"] + 0x28].hex()
    out["ae_m0_raw"] = data[ADDR["ae_m0"]:ADDR["ae_m0"] + 0x30].hex()

    sections = []
    for start, length, crc_start, crc_len in CRC_SECTIONS:
        stored = struct.unpack_from("<I", data, crc_start + crc_len - 4)[0]
        computed = zlib.crc32(data[start:start + length]) & 0xFFFFFFFF
        sections.append({"start": f"0x{start:04x}", "length": f"0x{length:x}",
                         "stored": f"0x{stored:08x}", "computed": f"0x{computed:08x}",
                         "ok": stored == computed})
    out["crc_sections"] = sections
    out["crc_ok"] = all(s["ok"] for s in sections)
    return out


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--file", help="parse a saved dump instead of the device")
    ap.add_argument("--device", help="at24 sysfs 'eeprom' file (default: autodetect)")
    ap.add_argument("--save", help="write the raw dump to this file")
    ap.add_argument("--json", action="store_true", help="print JSON")
    args = ap.parse_args()

    if args.file:
        with open(args.file, "rb") as f:
            data = f.read(EEPROM_SIZE)
    else:
        device = args.device or find_device()
        if not device:
            sys.exit("no rear camera EEPROM found (at24 not bound at *-0058?); "
                     "check dmesg for at24 and the rear_eeprom DT node")
        with open(device, "rb") as f:
            data = f.read(EEPROM_SIZE)
    if args.save:
        with open(args.save, "wb") as f:
            f.write(data)

    try:
        result = parse(data)
    except ValueError as e:
        sys.exit(str(e))

    if args.json:
        print(json.dumps(result, indent=2))
        return
    print(f"size              {result['size']} bytes")
    if "warning" in result:
        print(f"WARNING           {result['warning']}")
    print(f"firmware version  {result['fw_version']['ascii']}")
    print(f"cal map version   {result['calmap_version']}   dll {result['dll_version']}")
    print(f"module id         {result['module_id']}")
    print(f"sensor id         {result['sensor_id']} (version {result['sensor_version']})")
    print(f"cal version       {result['cal_version_when_calibrated']['ascii']}")
    af = result["af"]
    print(f"AF near/macro     {af['near_macro']}")
    print(f"AF far/infinity   {af['far_infinity']}")
    for s in result["crc_sections"]:
        print(f"crc {s['start']}+{s['length']:>6}  stored {s['stored']} "
              f"computed {s['computed']}  {'ok' if s['ok'] else 'MISMATCH'}")
    print(f"all checksums     {'ok' if result['crc_ok'] else 'NOT ok (layout or read problem)'}")


if __name__ == "__main__":
    main()
