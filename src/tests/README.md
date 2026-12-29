# Structured coordinate input regression tests

SWAN reads formatted and NetCDF structured-grid coordinates in double precision,
subtracts its double-precision origin, and then stores local coordinates in the
existing default-REAL solver arrays. The localization flag is reset by SWINIT
and prevents SWDIM from subtracting the origin or missing-value offsets twice.
Legacy unformatted coordinate records remain default REAL; scaling is applied
in double precision after reading those records.

Configure with BUILD_TESTING=ON, then build the executable and test program:

```text
cmake --build <build> --config Release --target swan_omp swan_coordinate_test
ctest --test-dir <build> -C Release -R "^swan_coordinate_" --output-on-failure
```

Use the normal SWAN runtime DLL or shared-library search paths when running.
The reader test covers all six layouts, free/fixed formatting, headers,
scaling, binary compatibility, NetCDF double metadata and missing values,
existing origins, invalid file units, missing-coordinate pairs, and resets.
SERIES coverage includes all layouts and free/fixed/binary input with zero,
equal, and unequal file and component header counts. File headers (`NHEDF`)
and per-array headers (`NHED`, derived from `NHEDVEC` for coordinates) are
distinct: a replacement file contains both, matching the legacy `INAR2D`
contract. Its file headers are consumed once, then its array headers once.
The Python integration test runs two small stationary curvilinear models
through the actual executable and compares translated-coordinate wave heights.
It also runs the original geometry through a SERIES coordinate input with
unequal file/component header counts, and compares the resulting wave heights.
Its input and output files are created in temporary directories and removed
after the test.

The `swan_philim` test exercises the action limiter's upper and lower bounds,
active-bin mask, breaking threshold, limiter counters, wrapped directional
sectors, diagnostic and non-diagnostic paths, and short spectra.
Build `swan_philim_test` and run `ctest --test-dir <build> -R "^swan_philim$"
to run it independently.

The `swan_dia_workspace` test checks that all three DIA variants produce the
same sources with cleared and poisoned work arrays. It covers sector sweeps
and full-circle sweeps with wrapped frequency-dependent direction windows.
For DIA2 it also checks the factored interactions and frequency tail against
direct expressions, grouped spectrum copies across the direction seam,
asymmetric and restricted interaction ranges, and the large-frequency fallback.
Build `swan_dia_workspace_test` and run
`ctest --test-dir <build> -R "^swan_dia_workspace$"` to run it independently.

The `swan_abrupt_underflow` tests run a model with one and four OpenMP
threads, check small source terms for subnormals, and verify that the
caller's thread underflow modes are restored. Run them with
`ctest --test-dir <build> -R "^swan_abrupt_underflow_"`.

The `swan_unstructured_openmp` integration test compares repeated two- and
four-thread unstructured runs with a one-thread run, including currents and
multiple-DIA interactions. Run it with
`ctest --test-dir <build> -R "^swan_unstructured_openmp$"`.

The `swan_structured_wavefront` integration test compares repeated four-thread
structured sweeps with the test-point row-pipeline fallback, for grids with
dry points and reflective obstacles. It also checks uniform-wind caching with
different drag formulations and consecutive computations with different winds.
It checks bottom-motion outputs for both BLOCK and TABLE, Collins friction,
ST6 swell dissipation, and GEN4 quasi-coherent sources against the
test-point fallback.
Wave-height, period, and bottom-motion outputs are compared exactly;
convergence fields allow an absolute difference of 1.1e-5. Repeated
four-thread sweep outputs must still be identical.
Pass `--baseline <executable>` for an additional pre-change comparison. Run it with
`ctest --test-dir <build> -R "^swan_structured_wavefront$"`.

The `swan_output_optimizations` test compares structured grid and off-grid
BLOCK and TABLE output, including dry points, forces, energy transport and
spectral partitions, with one and four threads and diagnostic and trace fallback.
Pass `--baseline <executable>` to compare against a pre-change executable.

The `swan_budget_points` integration test compares sparse budget requests with
a full-grid budget for regular, curvilinear, current-driven, and nonstationary
grids using four threads, and checks the test-point fallback. Run it with
`ctest --test-dir <build> -R "^swan_budget_points$"`.
Its optional `--baseline` comparison requires byte-identical output and can
fail when floating-point optimizations change the last printed digits.

The `swan_exchange_points` test checks the MPI exchange-point mapping,
including multiple neighbours, duplicate addresses, and an empty exchange.
Run it with `ctest --test-dir <build> -R "^swan_exchange_points$"`.

The `swan_exchange_action` MPI test checks batched spectral exchange on
three ranks, including overlapping receive points and empty messages.
The `swan_sweep_optimizations` test also checks cached dispersion against
direct calculation, including dry points and cache reset.
It covers both clear-water and variable-mud dispersion, cached bottom-motion
factors, wrapped rescaling windows, and Cartesian SORDUP against its diagnostic
path, including poisoned stencil velocities and direct-path eligibility
fallbacks. It also compares optimized wind, bottom friction, surf breaking,
whitecapping, refraction, solver preparation, and rescaling with reference
paths, including wrapped windows and budget output. Shared sweep-window
metadata is checked for wrapped, partial-frequency, empty, and varying
windows, including the no-current shortcut.
It compares the ADDDIS uniform-sector dissipation and leak path with the
general path, including wrapped sectors and fallbacks for varying windows,
partial frequency ranges, extra budgets, and vegetation.
It also checks output-spectrum interpolation at grid points, off-grid points,
obstacles, and dry points.

## Fortran coding profile and compatibility

The coordinate module uses named kinds, restricted imports, explicit legacy
interfaces, Doxygen argument documentation, and checked file operations. New
reader errors return through SWAN's diagnostic and layout-status conventions.
The Fortran test reports assertion failures and terminates only in its main
program. Exact comparisons in the regressions intentionally check representation
and translation invariance.

The source remains a `.ftn90` template because SWAN generates its compiled `.f90`
files with `switch.py`. Existing fixed-form templates and public legacy symbols
retain their formats and names. The existing NetCDF error handler is reused.
`SWAN_REAL_KIND = kind(0.0)` deliberately queries the compiler's default REAL
kind so the existing single/double build modes and binary records keep their ABI;
the unsuffixed literal is used only for that inquiry. `SWAN_COORD_KIND` is
`real64`. Reader and fixture units remain positive where SWAN's `FOR`/`INAR2D`
allocator contract requires it; unrelated file cleanup uses `newunit`.
