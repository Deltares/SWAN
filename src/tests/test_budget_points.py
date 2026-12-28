"""Compare sparse budget output with a full-grid budget calculation."""

import argparse
import math
import os
from pathlib import Path
import re
import subprocess
import tempfile


REPORT = re.compile(r"The source-term budget is computed at (\d+) of (\d+)")
OUTPUTS = ("waves.blk", "points.tab", "curve.tab", "frame.blk")


def write_deck(folder, everywhere, current, curvilinear, nonstationary, test_point,
               generation="GEN3 KOMEN", friction="FRICTION JONSWAP CONSTANT 0.038"):
    folder.mkdir()
    nx, ny = 24, 16

    def rows(value):
        return "\n".join(
            " ".join("{:.3f}".format(value(i, j)) for i in range(nx + 1))
            for j in range(ny + 1)
        ) + "\n"

    (folder / "bottom.bot").write_text(rows(
        lambda i, j: 0.0 if 16 <= i <= 18 and 10 <= j <= 12
        else 4.0 + 14.0 * (1.0 - i / nx)
    ), encoding="ascii")
    if curvilinear:
        (folder / "grid.crd").write_text(
            rows(lambda i, j: 300 * i + 100 * math.sin(math.pi * j / ny))
            + rows(lambda i, j: 400 * j + 80 * math.sin(math.pi * i / nx)),
            encoding="ascii",
        )
        grid = ("CGRID CURVILINEAR 24 16 CIRCLE 36 0.04 1.0 24\n"
                "READGRID COORDINATES 1 'grid.crd' 3 0 0 FREE")
        boundaries = ("BOUNDSPEC SEGMENT IJ 0 0 0 16 CONSTANT PAR 2 8 250 25\n"
                      "BOUNDSPEC SEGMENT IJ 0 0 24 0 CONSTANT PAR 2 8 250 25")
    else:
        grid = "CGRID REGULAR 0 0 0 7200 6400 24 16 CIRCLE 36 0.04 1.0 24"
        boundaries = ("BOUNDSPEC SIDE WEST CONSTANT PAR 2 8 250 25\n"
                      "BOUNDSPEC SIDE SOUTH CONSTANT PAR 2 8 250 25")
    flow = ""
    if current:
        (folder / "current.dat").write_text(
            rows(lambda i, j: 0.4 * math.sin(math.pi * j / ny))
            + rows(lambda i, j: -0.2 + 0.2 * i / nx), encoding="ascii",
        )
        flow = ("INPGRID CURRENT REGULAR 0 0 0 24 16 300 400\n"
                "READINP CURRENT 1 'current.dat' 3 0 FREE")
    when = " OUTPUT 20260101.000000 10 MIN" if nonstationary else ""
    full_grid = ("BLOCK 'COMPGRID' NOHEADER 'all.blk' LAYOUT 3 DISS" + when
                 if everywhere else "")
    mode = "NONSTATIONARY" if nonstationary else "STATIONARY"
    initial = "INITIAL PAR 0.5 5 250 25" if nonstationary else ""
    numeric = "" if nonstationary else "NUMERIC STOPC NPNTS=101 STAT MXITST=8"
    compute = ("COMPUTE NONSTATIONARY 20260101.000000 2 MIN 20260101.002000"
               if nonstationary else "COMPUTE")
    test = "TEST 1 0 POINTS XY 1000 1000" if test_point else ""
    deck = """PROJECT 'BUDGET' '001'
SET LEVEL 0 NAUTICAL
MODE {mode} TWODIMENSIONAL
COORDINATES CARTESIAN
{grid}
INPGRID BOTTOM REGULAR 0 0 0 24 16 300 400
READINP BOTTOM 1 'bottom.bot' 1 0 FREE
{flow}
BOUND SHAPESPEC JONSWAP 3.3 PEAK DSPR DEGREES
{boundaries}
{initial}
{generation}
WIND 14 250
BREAKING CONSTANT 1 0.73
{friction}
TRIAD
OBSTACLE TRANS 0.4 REFL 0.2 LINE 3600 800 3600 3200
{numeric}
BLOCK 'COMPGRID' NOHEADER 'waves.blk' LAYOUT 3 HSIGN TM01{when}
POINTS 'P' 1000 1000 3550 2000 3650 2000 5400 4500 7150 6350 9000 9000 0 0
TABLE 'P' NOHEADER 'points.tab' XP YP DISS LEAK QB GENE REDI REDT PROPA RADS DISB DISSU DISW{when}
CURVE 'C' 500 5500 12 6500 600
TABLE 'C' NOHEADER 'curve.tab' DISS QB RADS{when}
FRAME 'F' 4000 2500 0 2000 1500 8 6
BLOCK 'F' NOHEADER 'frame.blk' LAYOUT 3 DISS GENE REDI{when}
{full_grid}
{test}
{compute}
STOP
""".format(grid=grid, flow=flow, boundaries=boundaries, full_grid=full_grid,
           mode=mode, initial=initial, numeric=numeric, when=when,
           test=test, compute=compute, generation=generation, friction=friction)
    (folder / "INPUT").write_text(deck, encoding="ascii")


def run_model(executable, folder):
    environment = os.environ.copy()
    environment.update(OMP_NUM_THREADS="4", OMP_DYNAMIC="FALSE")
    result = subprocess.run(
        [str(executable)], cwd=folder, env=environment,
        stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
        universal_newlines=True, timeout=120,
    )
    print_path = folder / "PRINT"
    diagnostics = print_path.read_text(encoding="utf-8", errors="replace") if print_path.exists() else ""
    normal_end = folder / "norm_end"
    if (result.returncode != 0 or not normal_end.is_file()
            or "Normal end of run" not in normal_end.read_text(encoding="ascii")
            or not re.search(r"Number of threads during execution of parallel region\s*=\s*4", result.stdout)
            or re.search(r"\*\*\s*(?:(?:severe|fatal)\s+)?error\b|no start of computation",
                         diagnostics, re.IGNORECASE)):
        raise AssertionError("{} failed:\n{}\n{}".format(
            folder.name, result.stdout, diagnostics[-4000:]))
    outputs = {}
    for name in OUTPUTS:
        path = folder / name
        if not path.is_file() or path.stat().st_size == 0:
            raise AssertionError("{} missing or empty in {}".format(name, folder))
        outputs[name] = path.read_bytes()
    return diagnostics, outputs


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("executable", type=Path)
    parser.add_argument("--baseline-fixture", action="store_true")
    parser.add_argument("--baseline", type=Path)
    args = parser.parse_args()
    executable = args.executable.resolve()
    with tempfile.TemporaryDirectory(prefix="swan-budget-points-") as temporary:
        root = Path(temporary)
        for case, current, curvilinear, nonstationary, test_point in (
                ("regular", False, False, False, False),
                ("current", True, False, False, False),
                ("curvilinear", False, True, False, False),
                ("nonstationary", False, False, True, False),
                ("testpoint", False, False, False, True)):
            sparse = root / (case + "-sparse")
            full = root / (case + "-full")
            write_deck(sparse, False, current, curvilinear, nonstationary, test_point)
            write_deck(full, True, current, curvilinear, nonstationary, test_point)
            report, sparse_outputs = run_model(executable, sparse)
            full_report, full_outputs = run_model(executable, full)
            if sparse_outputs != full_outputs:
                raise AssertionError("{} sparse and full outputs differ".format(case))
            if case == "regular":
                triad = [float(line.split()[7]) for line in
                         sparse_outputs["points.tab"].decode("ascii").splitlines()]
                if not any(value != 0.0 and value != -9.0 for value in triad):
                    raise AssertionError("regular case did not exercise triad output")
                bottom = [float(line.split()[10]) for line in
                          sparse_outputs["points.tab"].decode("ascii").splitlines()]
                if not any(value > 0.0 for value in bottom):
                    raise AssertionError("regular case did not exercise bottom dissipation")
            if not args.baseline_fixture:
                match = REPORT.search(report)
                if test_point and match:
                    raise AssertionError("{} did not use the safe fallback".format(case))
                if not test_point and (not match or not 0 < int(match.group(1)) < int(match.group(2))):
                    raise AssertionError("{} did not use a sparse budget".format(case))
                if REPORT.search(full_report):
                    raise AssertionError("{} full grid did not use every point".format(case))
            if args.baseline:
                baseline = root / (case + "-baseline")
                write_deck(baseline, False, current, curvilinear, nonstationary, test_point)
                _, baseline_outputs = run_model(args.baseline.resolve(), baseline)
                if sparse_outputs != baseline_outputs:
                    raise AssertionError("{} differs from baseline output".format(case))
        for case, current, generation, friction in (
                ("collins-current", True, "GEN3 KOMEN", "FRICTION COLLINS 0.015 0.01"),
                ("bj", False, "GEN3 KOMEN\nWCAP BJ", "FRICTION JONSWAP CONSTANT 0.038"),
                ("st6", False, "GEN3 ST6", "FRICTION JONSWAP CONSTANT 0.038")):
            options = dict(generation=generation, friction=friction)
            outputs = []
            for name, binary, everywhere in (
                    ("sparse", executable, False),
                    ("full", executable, True),
                    ("baseline", args.baseline.resolve() if args.baseline else executable, False)):
                folder = root / (case + "-" + name)
                write_deck(folder, everywhere, current, False, False, False, **options)
                _, result = run_model(binary, folder)
                outputs.append(result)
            if outputs[0] != outputs[1] or outputs[0] != outputs[2]:
                raise AssertionError("{} budget output differs".format(case))
    print("PASS budget point output")


if __name__ == "__main__":
    main()
