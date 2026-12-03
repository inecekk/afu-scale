#!/usr/bin/env python3
"""
沃莱 A1 (ICOMON FG2508WB) 数据包解析的 Python 复刻验证。

与 App/ScalePacketParser.swift 的逻辑保持一致：
  - 包头 0xAC，至少 13 字节，否则忽略
  - 类型 = data[2]（0x00 实时 / 0x80 已稳定未锁定 / 0x02 最终锁定）
  - 体重 = (bytes[10:13] 24 位大端整数 - 0x680000) / 1000.0  (kg)
  - 阻抗候选 = bytes[4:6]、bytes[6:8] 大端整数 (Ω)

样例来源：https://www.awen.me/post/bca6fedc.html
  - 牛奶样例：bytes[10:13] = 68 35 b6 -> 13.75 kg
  - 完整锁定包：ac 29 02 00 02 3f 02 07 01 80 69 06 b2 00 00 00 00 00 29 d6 0d
    -> locked, 67.25 kg, 阻抗 575 / 519
"""

import sys


def parse(data: bytes):
    if len(data) < 13 or data[0] != 0xAC:
        return None
    kind = {0x00: "realtime", 0x80: "stable-unlocked", 0x02: "locked"}.get(
        data[2], f"unknown(0x{data[2]:02x})"
    )
    weight_raw = int.from_bytes(data[10:13], "big")
    weight_kg = (weight_raw - 0x680000) / 1000.0
    impedance1 = int.from_bytes(data[4:6], "big") if len(data) >= 8 else None
    impedance2 = int.from_bytes(data[6:8], "big") if len(data) >= 8 else None
    return {
        "kind": kind,
        "locked": data[2] == 0x02,
        "weight_kg": round(weight_kg, 2),
        "impedance1": impedance1,
        "impedance2": impedance2,
    }


def main() -> int:
    failures = 0

    def check(name, actual, expected):
        nonlocal failures
        ok = actual == expected
        print(f"  {'OK  ' if ok else 'FAIL'} {name}: got {actual!r}, expected {expected!r}")
        if not ok:
            failures += 1

    # 样例 1：牛奶，只有 bytes[10:13] 被文档给出，构造一个最小 AC 包填入该段。
    print("Sample 1: milk, bytes[10:13] = 68 35 b6")
    milk = bytearray(20)
    milk[0] = 0xAC
    milk[2] = 0x02
    milk[10:13] = bytes.fromhex("6835b6")
    result = parse(bytes(milk))
    check("parsed", result is not None, True)
    if result:
        check("weight_kg", result["weight_kg"], 13.75)

    # 样例 2：完整的最终锁定包。
    print("Sample 2: full final packet")
    packet = bytes.fromhex("ac290200023f020701806906b2000000000029d60d")
    result = parse(packet)
    check("parsed", result is not None, True)
    if result:
        check("kind", result["kind"], "locked")
        check("locked", result["locked"], True)
        check("weight_kg", result["weight_kg"], 67.25)
        check("impedance1", result["impedance1"], 575)
        check("impedance2", result["impedance2"], 519)

    # 反例：非 AC 包头 / 太短的包必须被忽略。
    print("Negative cases")
    check("non-AC ignored", parse(bytes.fromhex("00290200023f020701806906b2")), None)
    check("short ignored", parse(bytes.fromhex("ac2902")), None)

    print("PASS" if failures == 0 else f"FAIL ({failures} check(s) failed)")
    return 0 if failures == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
