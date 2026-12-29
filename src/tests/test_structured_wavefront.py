"""Compare structured four-thread sweeps with and without test-point fallback."""

import argparse
import math
import os
from pathlib import Path
import re
import subprocess
import tempfile


INPUT = """PROJECT 'WAVEFRONT' '001'
SET NAUTICAL
MODE STATIONARY TWODIMENSIONAL
COORDINATES CARTESIAN
CGRID REGULAR 0 0 0 2000 1000 20 10 CIRCLE 24 0.05 1.0 24
INPGRID BOTTOM REGULAR 0 0 0 20 10 100 100
READINP BOTTOM 1 'bottom.bot' 1 0 FREE
WIND 12 270
BOUND SHAPESPEC JONSWAP 3.3 PEAK DSPR DEGREES
BOUNDSPEC SIDE WEST CONSTANT PAR 1.0 6.0 270.0 20.0
{generation}
BREAKING CONSTANT 1.0 0.73
{friction}
{obstacle}
NUMERIC STOPC NPNTS=101 STAT MXITST=8
BLOCK 'COMPGRID' NOHEADER 'height.blk' LAYOUT 3 HSIGN
BLOCK 'COMPGRID' NOHEADER 'period.blk' LAYOUT 3 TM01
BLOCK 'COMPGRID' NOHEADER 'convergence.blk' LAYOUT 3 DHSIGN DRTM01
{bottom_output}
{test_point}
{compute}
STOP
"""

CONVERGENCE_ABS_TOLERANCE = 1.1e-5


def outputs_match(actual, expected):
    if len(actual) != len(expected):
        return False
    for index, (left, right) in enumerate(zip(actual, expected)):
        if left == right:
            continue
        if index != 2:
            return False
        left_values, right_values = left.split(), right.split()
        if len(left_values) != len(right_values):
            return False
        for left_value, right_value in zip(left_values, right_values):
            left_number, right_number = float(left_value), float(right_value)
            if not math.isfinite(left_number) or not math.isfinite(right_number):
                return False
            if abs(left_number - right_number) > CONVERGENCE_ABS_TOLERANCE:
                return False
    return True


def run_model(executable, folder, dry, obstacle, fallback,
              generation="GEN3 KOMEN", second_wind=False,
              friction="FRICTION JONSWAP CONSTANT 0.038",
              bottom_quantity=None, table=False):
    folder.mkdir()
    rows = []
    for row in range(11):
        rows.append(" ".join(
            "0" if dry and 9 <= column <= 11 and 4 <= row <= 6 else "20"
            for column in range(21)
        ))
    (folder / "bottom.bot").write_text("\n".join(rows) + "\n", encoding="ascii")
    (folder / "INPUT").write_text(INPUT.format(
        test_point="TEST 1 0 POINTS XY 500 500" if fallback else "",
        obstacle="OBSTACLE TRANS 0.4 REFL 0.3 LINE 950 200 950 800" if obstacle else "",
        generation=generation,
        compute="COMPUTE\nWIND 18 250\nCOMPUTE" if second_wind else "COMPUTE",
        friction=friction,
        bottom_output=(
            "POINTS 'P' 500 500\nTABLE 'P' NOHEADER 'bottom.out' " + bottom_quantity
            if bottom_quantity and table else
            "BLOCK 'COMPGRID' NOHEADER 'bottom.out' LAYOUT 3 " + bottom_quantity
            if bottom_quantity else ""
        ),
    ), encoding="ascii")
    environment = os.environ.copy()
    environment.update(OMP_NUM_THREADS="4", OMP_DYNAMIC="FALSE")
    result = subprocess.run(
        [str(executable)], cwd=folder, env=environment,
        stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
        universal_newlines=True, timeout=60,
    )
    print_path = folder / "PRINT"
    diagnostics = print_path.read_text(encoding="utf-8", errors="replace") if print_path.exists() else ""
    normal_end = folder / "norm_end"
    outputs = [folder / "height.blk", folder / "period.blk", folder / "convergence.blk"]
    if bottom_quantity:
        outputs.append(folder / "bottom.out")
    if (result.returncode != 0 or not normal_end.is_file()
            or "Normal end of run" not in normal_end.read_text(encoding="ascii")
            or not re.search(r"Number of threads during execution of parallel region\s*=\s*4", result.stdout)
            or re.search(r"\*\*\s*(?:(?:severe|fatal)\s+)?error\b|no start of computation",
                         diagnostics, re.IGNORECASE)
            or any(not path.is_file() or path.stat().st_size == 0 for path in outputs)):
        raise AssertionError("{} failed:\n{}\n{}".format(
            folder.name, result.stdout, diagnostics[-4000:]))
    return tuple(path.read_bytes() for path in outputs)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("executable", type=Path)
    parser.add_argument("--baseline", type=Path)
    args = parser.parse_args()
    executable = args.executable.resolve()
    with tempfile.TemporaryDirectory(prefix="swan-structured-wavefront-") as temporary:
        root = Path(temporary)
        for dry, obstacle in ((False, False), (True, False), (False, True)):
            name = "{}-{}".format(dry, obstacle)
            expected = run_model(executable, root / ("fallback-" + name), dry, obstacle, True)
            first_actual = None
            for repetition in range(3):
                actual = run_model(executable, root / "sweep-{}-{}".format(name, repetition),
                                   dry, obstacle, False)
                if not outputs_match(actual, expected):
                    raise AssertionError("structured output differs from row pipeline, dry={}, obstacle={}"
                                         .format(dry, obstacle))
                if first_actual is not None and actual != first_actual:
                    raise AssertionError("structured sweep output is not reproducible")
                first_actual = actual
        for name, generation, second_wind in (
                ("wu", "GEN3 KOMEN DRAG WU", False),
                ("fit", "GEN3 KOMEN DRAG FIT", True),
                ("swell", "GEN3 KOMEN DRAG SWELL", False)):
            expected = run_model(executable, root / (name + "-fallback"),
                                 False, False, True, generation, second_wind)
            actual = run_model(executable, root / (name + "-sweep"),
                               False, False, False, generation, second_wind)
            if not outputs_match(actual, expected):
                raise AssertionError("{} wind output differs from fallback".format(name))
            if second_wind:
                first = run_model(executable, root / (name + "-first-wind"),
                                  False, False, False, generation, False)
                if actual == first:
                    raise AssertionError("changing the wind did not change the output")
            if args.baseline:
                baseline = run_model(args.baseline.resolve(), root / (name + "-baseline"),
                                     False, False, False, generation, second_wind)
                if not outputs_match(actual, baseline):
                    raise AssertionError("{} wind output differs from baseline".format(name))
        for quantity in ("UBOT", "URMS", "TMBOT"):
            for table in (False, True):
                name = "{}-{}".format(quantity, "table" if table else "block")
                options = dict(friction="", bottom_quantity=quantity, table=table)
                expected = run_model(executable, root / (name + "-fallback"),
                                     False, False, True, **options)
                actual = run_model(executable, root / (name + "-sweep"),
                                   False, False, False, **options)
                if not outputs_match(actual, expected):
                    raise AssertionError("{} bottom output differs from fallback".format(name))
                if not any(float(value) > 0 for value in actual[-1].split()):
                    raise AssertionError("{} bottom output is not positive".format(name))
                if args.baseline:
                    baseline = run_model(args.baseline.resolve(), root / (name + "-baseline"),
                                         False, False, False, **options)
                    if not outputs_match(actual, baseline):
                        raise AssertionError("{} bottom output differs from baseline".format(name))
        for name, options in (
                ("collins", dict(friction="FRICTION COLLINS 0.015")),
                ("st6", dict(friction="", generation="GEN3 ST6")),
                ("gen4", dict(generation="GEN4"))):
            expected = run_model(executable, root / (name + "-fallback"),
                                 False, False, True, **options)
            actual = run_model(executable, root / (name + "-sweep"),
                               False, False, False, **options)
            if not outputs_match(actual, expected):
                raise AssertionError("{} physics differs from fallback".format(name))
            if args.baseline:
                baseline = run_model(args.baseline.resolve(), root / (name + "-baseline"),
                                     False, False, False, **options)
                if not outputs_match(actual, baseline):
                    raise AssertionError("{} physics differs from baseline".format(name))
    print("PASS structured OpenMP wavefront")


if __name__ == "__main__":
    main()
