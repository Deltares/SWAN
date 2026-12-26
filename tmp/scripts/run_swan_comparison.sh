#!/usr/bin/env bash
set -euo pipefail

MODEL_DIR=${1:-/workspaces/SWAN/tmp/bigwave2}
IFX_EXE=${2:-/workspaces/wph_swan/build-ifx2/bin/swan.exe}
OMP_EXE=${3:-/workspaces/SWAN/build/install/bin/swan_omp.exe}
THREADS=${4:-1}
WORK_ROOT=${5:-/workspaces/SWAN/tmp/swan-comparison}

MODEL_DIR=$(cd "$MODEL_DIR" && pwd)
WORK_ROOT=$(mkdir -p "$WORK_ROOT" && cd "$WORK_ROOT" && pwd)
IFX_DIR="$WORK_ROOT/ifx"
OMP_DIR="$WORK_ROOT/omp"

rm -rf "$IFX_DIR" "$OMP_DIR"
mkdir -p "$IFX_DIR" "$OMP_DIR"
cp -a "$MODEL_DIR"/. "$IFX_DIR"/
cp -a "$MODEL_DIR"/. "$OMP_DIR"/

(
  cd "$IFX_DIR"
  OMP_NUM_THREADS="$THREADS" "$IFX_EXE" >run.stdout 2>run.stderr
)

(
  cd "$OMP_DIR"
  OMP_NUM_THREADS="$THREADS" "$OMP_EXE" >run.stdout 2>run.stderr
)

echo "$IFX_DIR"
echo "$OMP_DIR"
