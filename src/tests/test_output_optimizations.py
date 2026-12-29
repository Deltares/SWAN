"""Compare structured output interpolation and partitioning across threads."""

import argparse
import math
import os
from pathlib import Path
import re
import subprocess
import tempfile


INPUT = """PROJECT 'OUTPUT' '001'
SET NAUTICAL
MODE STATIONARY TWODIMENSIONAL
COORDINATES CARTESIAN
CGRID REGULAR 0 0 0 2400 1200 24 12 CIRCLE 24 0.05 1.0 24
INPGRID BOTTOM REGULAR 0 0 0 24 12 100 100
READINP BOTTOM 1 'bottom.bot' 1 0 FREE
WIND 12 270
BOUND SHAPESPEC JONSWAP 3.3 PEAK DSPR DEGREES
BOUNDSPEC SIDE WEST CONSTANT PAR 1.0 6.0 270.0 20.0
GEN3 KOMEN
BREAKING CONSTANT 1.0 0.73
FRICTION JONSWAP CONSTANT 0.038
NUMERIC STOPC NPNTS=101 STAT MXITST=8
FRAME 'OFFSET' 25 25 0 2200 1000 23 11
BLOCK 'COMPGRID' NOHEADER 'wave.blk' LAYOUT 3 HSIGN TM01 RTP DIR TRANSP FORCES UBOT
BLOCK 'COMPGRID' NOHEADER 'parts.blk' LAYOUT 3 PTHSIGN PTRTP PTWLEN PTDIR PTDSPR PTWFRAC
BLOCK 'OFFSET' NOHEADER 'offset.blk' LAYOUT 3 HSIGN TM01 RTP TRANSP FORCES
POINTS 'P' 125 175 500 500 925 625 1700 750
TABLE 'P' NOHEADER 'points.tab' HSIGN TM01 TRANSP FORCES PTHSIGN PTRTP
{diagnostics}
COMPUTE
STOP
"""

OUTPUTS = ("wave.blk", "parts.blk", "offset.blk", "points.tab")


def run_model(executable, folder, threads, diagnostics):
    folder.mkdir()
    rows = [
        " ".join("0" if 10 <= column <= 12 and 5 <= row <= 7 else "20"
                 for column in range(25))
        for row in range(13)
    ]
    (folder / "bottom.bot").write_text("\n".join(rows) + "\n", encoding="ascii")
    (folder / "INPUT").write_text(
        INPUT.format(diagnostics=diagnostics),
        encoding="ascii",
    )
    env = os.environ.copy()
    env.update(OMP_NUM_THREADS=str(threads), OMP_DYNAMIC="FALSE")
    result = subprocess.run(
        [str(executable)], cwd=folder, env=env, stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT, universal_newlines=True, timeout=90,
    )
    log_path = folder / "PRINT"
    log = log_path.read_text(encoding="utf-8", errors="replace") if log_path.exists() else ""
    normal = folder / "norm_end"
    if (result.returncode != 0 or not normal.is_file()
            or "Normal end of run" not in normal.read_text(encoding="ascii")
            or not re.search(r"Number of threads during execution of parallel region\s*=\s*"
                             + str(threads) + r"\b", result.stdout)
            or re.search(r"\*\*\s*(?:(?:severe|fatal)\s+)?error\b|no start of computation",
                         log, re.IGNORECASE)):
        raise AssertionError("{} failed:\n{}\n{}".format(folder, result.stdout, log[-5000:]))
    result_files = {}
    for name in OUTPUTS:
        path = folder / name
        if not path.is_file() or path.stat().st_size == 0:
            raise AssertionError("{} is missing or empty".format(path))
        result_files[name] = path.read_text(encoding="ascii")
    if not any(float(value) > 0 for value in result_files["parts.blk"].split()):
        raise AssertionError("partition output contains no positive values")
    return result_files


def compare(actual, expected):
    for name in OUTPUTS:
        left, right = actual[name].split(), expected[name].split()
        if len(left) != len(right):
            raise AssertionError("{} has a different number of values".format(name))
        for index, (a, b) in enumerate(zip(left, right)):
            av, bv = float(a), float(b)
            if not math.isfinite(av) or not math.isfinite(bv):
                raise AssertionError("{} contains a nonfinite value".format(name))
            if not math.isclose(av, bv, rel_tol=1e-5, abs_tol=1e-4):
                raise AssertionError("{} value {} differs: {} vs {}".format(name, index, a, b))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("executable", type=Path)
    parser.add_argument("--baseline", type=Path)
    args = parser.parse_args()
    executable = args.executable.resolve()
    with tempfile.TemporaryDirectory(prefix="swan-output-regression-") as temporary:
        root = Path(temporary)
        serial = run_model(executable, root / "serial", 1, "")
        parallel = None
        for diagnostic in ("", "TEST 10 0", "TEST 0 1"):
            for threads in (1, 4):
                name = "{}-{}".format(threads, diagnostic.replace(" ", "-") or "normal")
                actual = run_model(executable, root / ("candidate-" + name),
                                   threads, diagnostic)
                if threads == 4 and not diagnostic:
                    parallel = actual
                compare(actual, serial)
                if args.baseline:
                    expected = run_model(args.baseline.resolve(), root / ("baseline-" + name),
                                         threads, diagnostic)
                    compare(actual, expected)
        repeat = run_model(executable, root / "repeat", 4, "")
        if repeat != parallel:
            raise AssertionError("four-thread output is not byte reproducible")
    print("PASS structured output interpolation and partitioning")


if __name__ == "__main__":
    main()
