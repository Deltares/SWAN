"""Check unstructured results across repeated OpenMP runs."""

import argparse
import os
from pathlib import Path
import re
import subprocess
import tempfile


INPUT = """PROJECT 'THREADS' '001'
SET NAUTICAL
MODE NONSTATIONARY TWODIMENSIONAL
COORDINATES CARTESIAN
CGRID UNSTRUCTURED CIRCLE 24 0.05 1.0 32
READGRID UNSTRUCTURED TRIANGLE 'mesh'
INPGRID BOTTOM REGULAR 0.0 0.0 0.0 1 1 2000.0 1000.0
READINP BOTTOM 1.0 'bottom.bot' 3 0 FREE
INPGRID WIND REGULAR 0.0 0.0 0.0 1 1 2000.0 1000.0 &
        NONSTATIONARY 20260101.000000 30 MIN 20260101.010000
READINP WIND 1.0 'wind.wnd' 3 0 1 0 FREE
{current}
BOUND SHAPESPEC JONSWAP 3.3 PEAK DSPR DEGREES
BOUNDSPEC SIDE 1 CONSTANT PAR 1.0 6.0 270.0 20.0
INITIAL PAR 0.5 5.0 270.0 25.0
GEN3 KOMEN
QUADRUPL {quad}
BREAKING CONSTANT 1.0 0.73
FRICTION JONSWAP CONSTANT 0.038
FRAME 'MAP' 0.0 0.0 0.0 2000.0 1000.0 20 10
BLOCK 'MAP' NOHEADER 'height.blk' LAYOUT 3 HSIGN &
      OUTPUT 20260101.000000 10 MIN
POINTS 'CENTER' 1000.0 500.0
TABLE 'CENTER' NOHEADER 'center.tbl' TIME HSIGN TM01 GENW DISW PROPA &
      OUTPUT 20260101.000000 10 MIN
COMPUTE NONSTATIONARY 20260101.000000 10 MIN 20260101.010000
STOP
"""

CURRENT = """INPGRID CURRENT REGULAR 0.0 0.0 0.0 1 1 2000.0 1000.0
READINP CURRENT 1.0 'current.dat' 1 0 FREE"""

WIND = """20260101.000000
4.0 4.0
4.0 4.0
0.0 0.0
0.0 0.0
20260101.003000
12.0 12.0
12.0 12.0
0.0 0.0
0.0 0.0
20260101.010000
6.0 6.0
6.0 6.0
6.0 6.0
6.0 6.0
"""


def prepare_model(folder, quad, current):
    folder.mkdir()
    nodes = ["15 2 0 1"]
    for row in range(3):
        for column in range(5):
            marker = 1 if column == 0 else (2 if column == 4 or row in (0, 2) else 0)
            nodes.append("{} {} {} {}".format(
                row * 5 + column + 1, column * 500, row * 500, marker))
    elements = ["16 3 0"]
    for row in range(2):
        for column in range(4):
            lower_left = row * 5 + column + 1
            lower_right = lower_left + 1
            upper_left = lower_left + 5
            upper_right = upper_left + 1
            if (row + column) % 2:
                triangles = ((lower_left, lower_right, upper_left),
                             (lower_right, upper_right, upper_left))
            else:
                triangles = ((lower_left, lower_right, upper_right),
                             (lower_left, upper_right, upper_left))
            for triangle in triangles:
                elements.append("{} {} {} {}".format(len(elements), *triangle))
    (folder / "mesh.node").write_text("\n".join(nodes) + "\n", encoding="ascii")
    (folder / "mesh.ele").write_text("\n".join(elements) + "\n", encoding="ascii")
    (folder / "bottom.bot").write_text("20.0 20.0\n20.0 20.0\n", encoding="ascii")
    (folder / "wind.wnd").write_text(WIND, encoding="ascii")
    (folder / "current.dat").write_text(
        "0.6 0.6\n0.6 0.6\n-0.3 -0.3\n-0.3 -0.3\n", encoding="ascii")
    (folder / "INPUT").write_text(
        INPUT.format(quad=quad, current=CURRENT if current else ""), encoding="ascii")


def run_model(executable, folder, threads):
    environment = os.environ.copy()
    environment["OMP_NUM_THREADS"] = str(threads)
    environment["OMP_DYNAMIC"] = "FALSE"
    result = subprocess.run(
        [str(executable)], cwd=str(folder), env=environment,
        stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
        universal_newlines=True, timeout=30,
    )
    print_path = folder / "PRINT"
    diagnostics = print_path.read_text(encoding="utf-8", errors="replace") if print_path.exists() else ""
    thread_line = "Number of threads during execution of parallel region ="
    thread_lines = [line for line in result.stdout.splitlines() if thread_line in line]
    outputs = [folder / "height.blk", folder / "center.tbl"]
    normal_end = folder / "norm_end"
    if (result.returncode != 0 or not normal_end.is_file()
            or "Normal end of run" not in normal_end.read_text(encoding="ascii")
            or not thread_lines or int(thread_lines[0].split("=")[-1]) != threads
            or re.search(r"\*\*\s*(?:(?:severe|fatal)\s+)?error\b", diagnostics, re.IGNORECASE)
            or "No start of computation" in diagnostics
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
    with tempfile.TemporaryDirectory(prefix="swan-unstructured-openmp-") as temporary:
        root = Path(temporary)
        for quad, current in ((3, False), (3, True), (4, False)):
            expected = None
            for threads in (1, 2, 4):
                for repetition in range(1 if threads == 1 else 5):
                    folder = root / "q{}-current{}-t{}-{}".format(
                        quad, int(current), threads, repetition)
                    prepare_model(folder, quad, current)
                    output = run_model(executable, folder, threads)
                    if expected is None:
                        expected = output
                    elif output != expected:
                        raise AssertionError("{} differs from the one-thread output".format(folder.name))
        if args.baseline:
            outputs = []
            for name, binary in (("baseline", args.baseline.resolve()),
                                 ("candidate", executable)):
                folder = root / ("bottom-" + name)
                prepare_model(folder, 3, False)
                input_path = folder / "INPUT"
                deck = input_path.read_text(encoding="ascii")
                input_path.write_text(
                    deck.replace("TIME HSIGN TM01 GENW", "TIME HSIGN TM01 UBOT URMS TMBOT GENW"),
                    encoding="ascii",
                )
                outputs.append(run_model(binary, folder, 4))
            if outputs[0] != outputs[1]:
                raise AssertionError("unstructured bottom output differs from baseline")
    print("PASS unstructured OpenMP reproducibility")


if __name__ == "__main__":
    main()
