"""Compare structured four-thread sweeps with and without test-point fallback."""

import argparse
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
GEN3 KOMEN
BREAKING CONSTANT 1.0 0.73
FRICTION JONSWAP CONSTANT 0.038
{obstacle}
NUMERIC STOPC NPNTS=101 STAT MXITST=8
BLOCK 'COMPGRID' NOHEADER 'height.blk' LAYOUT 3 HSIGN
BLOCK 'COMPGRID' NOHEADER 'period.blk' LAYOUT 3 TM01
{test_point}
COMPUTE
STOP
"""


def run_model(executable, folder, dry, obstacle, fallback):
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
    outputs = [folder / "height.blk", folder / "period.blk"]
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
    executable = parser.parse_args().executable.resolve()
    with tempfile.TemporaryDirectory(prefix="swan-structured-wavefront-") as temporary:
        root = Path(temporary)
        for dry, obstacle in ((False, False), (True, False), (False, True)):
            name = "{}-{}".format(dry, obstacle)
            expected = run_model(executable, root / ("fallback-" + name), dry, obstacle, True)
            for repetition in range(3):
                actual = run_model(executable, root / "sweep-{}-{}".format(name, repetition),
                                   dry, obstacle, False)
                if actual != expected:
                    raise AssertionError("structured output differs from row pipeline, dry={}, obstacle={}"
                                         .format(dry, obstacle))
    print("PASS structured OpenMP wavefront")


if __name__ == "__main__":
    main()
