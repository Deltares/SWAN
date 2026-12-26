#!/usr/bin/env python3

import argparse
import hashlib
import math
from pathlib import Path


LAYOUTS = {
    "SWANOUT1": [
        "HSIGN", "DIR", "TM01", "DEPTH", "VELOC", "TRANSP",
        "DSPR", "DISSIP", "LEAK", "QB", "XP", "YP", "DIST",
        "UBOT", "STEEPW", "WLENGTH", "FORCES", "RTP", "PDIR",
        "WIND", "TPS", "TM02", "TMM10", "DHSIGN",
    ],
    "SWANOUT2": [
        "TPS", "TM02", "TMM10", "DHSIGN", "DRTM01", "SETUP",
        "DISSURF", "DISWCAP", "DISBOT", "DISVEG", "NPLANTS",
    ],
}


def sha256(path):
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def compare_tokens(ifx_path, omp_path):
    ifx_tokens = ifx_path.read_text().split()
    omp_tokens = omp_path.read_text().split()
    if len(ifx_tokens) != len(omp_tokens):
        return {
            "token_count_ifx": len(ifx_tokens),
            "token_count_omp": len(omp_tokens),
        }

    differences = []
    for ifx_text, omp_text in zip(ifx_tokens, omp_tokens):
        ifx_value = float(ifx_text.replace("D", "E"))
        omp_value = float(omp_text.replace("D", "E"))
        differences.append(abs(ifx_value - omp_value))

    equal = sum(difference == 0 for difference in differences)
    return {
        "tokens": len(differences),
        "equal": equal,
        "equal_percent": 100 * equal / len(differences),
        "max_abs": max(differences),
        "within_1e_3": sum(d <= 1e-3 for d in differences)
        / len(differences)
        * 100,
    }


def compare_fields(ifx_path, omp_path, fields):
    ifx_lines = ifx_path.read_text().splitlines()
    omp_lines = omp_path.read_text().splitlines()
    totals = [0] * len(fields)
    mismatches = [0] * len(fields)
    square_sums = [0.0] * len(fields)
    maxima = [0.0] * len(fields)

    for ifx_line, omp_line in zip(ifx_lines, omp_lines):
        ifx_values = ifx_line.split()
        omp_values = omp_line.split()
        if len(ifx_values) != len(fields) or len(omp_values) != len(fields):
            continue
        for index, (ifx_text, omp_text) in enumerate(
            zip(ifx_values, omp_values)
        ):
            ifx_value = float(ifx_text.replace("D", "E"))
            omp_value = float(omp_text.replace("D", "E"))
            if abs(ifx_value) == 999 or abs(omp_value) == 999:
                continue
            difference = abs(ifx_value - omp_value)
            totals[index] += 1
            mismatches[index] += difference != 0
            square_sums[index] += difference * difference
            maxima[index] = max(maxima[index], difference)

    print("  Field         Mismatch   RMS       MaxAbs")
    for index, field in enumerate(fields):
        if totals[index] == 0:
            continue
        mismatch_percent = 100 * mismatches[index] / totals[index]
        rms = math.sqrt(square_sums[index] / totals[index])
        print(
            f"  {field:<12} "
            f"{mismatch_percent:8.3f}% "
            f"{rms:9.6g} "
            f"{maxima[index]:9.6g}"
        )


def main():
    parser = argparse.ArgumentParser(
        description="Compare SWAN table and log outputs"
    )
    parser.add_argument("ifx_dir", type=Path)
    parser.add_argument("omp_dir", type=Path)
    args = parser.parse_args()

    for directory in (args.ifx_dir, args.omp_dir):
        if not directory.is_dir():
            parser.error(f"Directory does not exist: {directory}")

    print("IFX:", args.ifx_dir)
    print("OMP:", args.omp_dir)

    for name in ("SWANOUT1", "SWANOUT2", "SWANOUT3", "PRINT", "norm_end"):
        ifx_path = args.ifx_dir / name
        omp_path = args.omp_dir / name
        if not ifx_path.is_file() or not omp_path.is_file():
            print(f"{name}: missing")
            continue
        identical = ifx_path.read_bytes() == omp_path.read_bytes()
        print(f"{name}: {'identical' if identical else 'differs'}")
        print(f"  IFX SHA256 {sha256(ifx_path)}")
        print(f"  OMP SHA256 {sha256(omp_path)}")

        if name in LAYOUTS:
            token_stats = compare_tokens(ifx_path, omp_path)
            if "tokens" in token_stats:
                print(
                    "  tokens="
                    f"{token_stats['tokens']}, "
                    f"exact={token_stats['equal_percent']:.3f}%, "
                    f"within_1e-3={token_stats['within_1e_3']:.3f}%, "
                    f"max_abs={token_stats['max_abs']:.6g}"
                )
                compare_fields(ifx_path, omp_path, LAYOUTS[name])


if __name__ == "__main__":
    main()
