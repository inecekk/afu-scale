#!/usr/bin/env python3
"""
沃莱 A1 (ICOMON FG2508WB) 数据包解析 + 身体成分估算的 Python 复刻验证。

与 App/ScalePacketParser.swift、App/BodyComposition.swift 的逻辑保持一致：

协议 A（awen.me 逆向文章）：
  - 包头 0xAC，至少 13 字节；类型 = data[2]（0x00 实时 / 0x80 已稳定未锁定 / 0x02 最终锁定）
  - 体重 = (bytes[10:13] 24 位大端整数 - 0x680000) / 1000.0 (kg)
  - 阻抗候选 = bytes[4:6]、bytes[6:8] 大端整数 (Ω)

协议 B（maoziban/smart-body-scale-IOS 公开说明）：
  - 包头 0xAC，至少 19 字节；操作码 = data[18]（0xD5 体重包 / 0xD6 阻抗包）
  - 体重包：体重 = ((data[3]-0x68)<<16 | data[4]<<8 | data[5]) / 1000.0，要求 data[3] >= 0x68；
    data[6] == 0x02 为已锁定；阻抗 = bytes[8:10] 大端，>=1500 时 ×0.88 校正
  - 阻抗包：阻抗 = bytes[2:4] 小端，>=1500 时 ×0.88 校正

判别顺序：先 B 后 A。A 的样例包 data[3]=0x00、data[18]=0x29，不会误入 B。

身体成分：公开 BIA 经验公式估算（与 BodyComposition.swift 一致），非阿福官方算法。
"""

import sys


def corrected_impedance(adc: int) -> int:
    return round(adc * 0.88) if adc >= 1500 else adc


def parse_wrapped(data: bytes):
    if len(data) < 19:
        return None
    opcode = data[18]
    if opcode == 0xD5:
        if len(data) < 10 or data[3] < 0x68:
            return None
        raw_value = ((data[3] - 0x68) << 16) | (data[4] << 8) | data[5]
        weight_kg = raw_value / 1000.0
        if not (2.0 <= weight_kg <= 300.0):
            return None
        adc = int.from_bytes(data[8:10], "big")
        return {
            "source": "wrapped",
            "kind": "locked" if data[6] == 0x02 else "realtime",
            "locked": data[6] == 0x02,
            "weight_kg": round(weight_kg, 2),
            "impedance1": corrected_impedance(adc),
            "impedance2": None,
        }
    if opcode == 0xD6:
        if len(data) < 4:
            return None
        adc = int.from_bytes(data[2:4], "little")
        return {
            "source": "wrapped",
            "kind": "impedance-only",
            "locked": False,
            "weight_kg": 0.0,
            "impedance1": corrected_impedance(adc),
            "impedance2": None,
        }
    return None


def parse_awen(data: bytes):
    if len(data) < 13 or data[0] != 0xAC:
        return None
    kind = {0x00: "realtime", 0x80: "stable-unlocked", 0x02: "locked"}.get(
        data[2], f"unknown(0x{data[2]:02x})"
    )
    weight_raw = int.from_bytes(data[10:13], "big")
    weight_kg = (weight_raw - 0x680000) / 1000.0
    if kind == "locked" and not (2.0 <= weight_kg <= 300.0):
        return None
    impedance1 = int.from_bytes(data[4:6], "big") if len(data) >= 8 else None
    impedance2 = int.from_bytes(data[6:8], "big") if len(data) >= 8 else None
    return {
        "source": "awen",
        "kind": kind,
        "locked": data[2] == 0x02,
        "weight_kg": round(weight_kg, 2),
        "impedance1": impedance1,
        "impedance2": impedance2,
    }


def parse(data: bytes):
    if not data or data[0] != 0xAC:
        return None
    return parse_wrapped(data) or parse_awen(data)


def clamp(value, low, high):
    return min(max(value, low), high)


def body_composition(weight_kg, impedance_ohms, sex, age, height_cm):
    """sex: 'male' / 'female'。与 BodyComposition.swift 一致。"""
    if weight_kg <= 0 or height_cm <= 0:
        return None
    height_m = height_cm / 100.0
    bmi = weight_kg / (height_m * height_m)
    is_male = sex == "male"
    if impedance_ohms and impedance_ohms > 0:
        fat = (0.18 * bmi + 0.012 * age + 0.018 * impedance_ohms - 3.2) if is_male \
            else (0.26 * bmi + 0.011 * age + 0.020 * impedance_ohms - 2.5)
    else:
        fat = 1.20 * bmi + 0.23 * age + (-10.8 if is_male else 0.0) - 5.4
    fat = clamp(fat, 5, 55)
    water = clamp(69.7 - fat * 0.55, 35, 75)
    bone = clamp(weight_kg * (0.047 if is_male else 0.040), 1.5, 5.5)
    protein = clamp(16.0 + (water - 50) * 0.12, 10, 24)
    muscle = max(weight_kg * (1 - fat / 100) - bone, 0)
    return {
        "bmi": bmi,
        "body_fat_percent": fat,
        "water_percent": water,
        "bone_kg": bone,
        "protein_percent": protein,
        "muscle_kg": muscle,
        "skeletal_muscle_kg": muscle * 0.526,
        "subcutaneous_fat_percent": fat * 0.72,
    }


def main() -> int:
    failures = 0

    def check(name, actual, expected):
        nonlocal failures
        ok = actual == expected
        print(f"  {'OK  ' if ok else 'FAIL'} {name}: got {actual!r}, expected {expected!r}")
        if not ok:
            failures += 1

    def check_close(name, actual, expected, tol=0.05):
        nonlocal failures
        ok = actual is not None and abs(actual - expected) <= tol
        print(f"  {'OK  ' if ok else 'FAIL'} {name}: got {actual!r}, expected ~{expected!r}")
        if not ok:
            failures += 1

    # --- 协议 A 样例 1：牛奶，bytes[10:13] = 68 35 b6 -> 13.75 kg ---
    print("A sample 1: milk, bytes[10:13] = 68 35 b6")
    milk = bytearray(20)
    milk[0] = 0xAC
    milk[2] = 0x02
    milk[10:13] = bytes.fromhex("6835b6")
    result = parse(bytes(milk))
    check("parsed", result is not None, True)
    if result:
        check("source", result["source"], "awen")
        check("weight_kg", result["weight_kg"], 13.75)

    # --- 协议 A 样例 2：完整的最终锁定包 -> locked, 67.25 kg, 阻抗 575 / 519 ---
    print("A sample 2: full final packet")
    packet = bytes.fromhex("ac290200023f020701806906b2000000000029d60d")
    result = parse(packet)
    check("parsed", result is not None, True)
    if result:
        check("source", result["source"], "awen")
        check("kind", result["kind"], "locked")
        check("weight_kg", result["weight_kg"], 67.25)
        check("impedance1", result["impedance1"], 575)
        check("impedance2", result["impedance2"], 519)

    # --- 协议 B 样例：README 示例包 AC 29 00 69 40 82 02 00 05 40 + opcode D5@18 ---
    # 体重 = (0x69-0x68)*65536 + 0x40*256 + 0x82 = 82050 -> 82.05 kg；data[6]=0x02 锁定；
    # 阻抗 = 0x0540 = 1344（<1500 不校正）。
    print("B sample: wrapped D5 packet -> 82.05 kg locked, impedance 1344")
    wrapped = bytearray(20)
    wrapped[0:10] = bytes.fromhex("ac290069408202000540")
    wrapped[18] = 0xD5
    result = parse(bytes(wrapped))
    check("parsed", result is not None, True)
    if result:
        check("source", result["source"], "wrapped")
        check("kind", result["kind"], "locked")
        check("weight_kg", result["weight_kg"], 82.05)
        check("impedance1", result["impedance1"], 1344)

    # --- 协议 B 阻抗包：0xD6，阻抗小端 bytes[2:4] = 0x02BC = 700 ---
    print("B sample: wrapped D6 impedance-only packet")
    d6 = bytearray(20)
    d6[0] = 0xAC
    d6[2:4] = (700).to_bytes(2, "little")
    d6[18] = 0xD6
    result = parse(bytes(d6))
    check("parsed", result is not None, True)
    if result:
        check("kind", result["kind"], "impedance-only")
        check("impedance1", result["impedance1"], 700)

    # --- 反例：非 AC 包头 / 太短的包必须被忽略 ---
    print("Negative cases")
    check("non-AC ignored", parse(bytes.fromhex("00290200023f020701806906b2")), None)
    check("short ignored", parse(bytes.fromhex("ac2902")), None)

    # --- 身体成分估算：82.05 kg / 1344 Ω / 男 / 30 岁 / 170 cm ---
    print("Body composition: 82.05 kg, 1344 ohm, male, 30, 170 cm")
    comp = body_composition(82.05, 1344, "male", 30, 170)
    check("computed", comp is not None, True)
    if comp:
        check_close("bmi", comp["bmi"], 28.39)
        check_close("body_fat_percent", comp["body_fat_percent"], 26.46)
        check_close("water_percent", comp["water_percent"], 55.15)
        check_close("bone_kg", comp["bone_kg"], 3.86)
        check_close("muscle_kg", comp["muscle_kg"], 56.48)
        check("fat in range", 5 <= comp["body_fat_percent"] <= 55, True)
        check("water in range", 35 <= comp["water_percent"] <= 75, True)

    # 无阻抗回退（Deurenberg）：67.25 kg / 女 / 30 岁 / 165 cm
    print("Body composition fallback (no impedance): 67.25 kg, female, 30, 165 cm")
    comp = body_composition(67.25, None, "female", 30, 165)
    check("computed", comp is not None, True)
    if comp:
        check_close("bmi", comp["bmi"], 24.71)
        check_close("body_fat_percent", comp["body_fat_percent"], 31.15)

    print("PASS" if failures == 0 else f"FAIL ({failures} check(s) failed)")
    return 0 if failures == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
