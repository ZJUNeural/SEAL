# Phase 5 benchmark tests

Run the Phase 5 contracts with MATLAB R2021a:

```matlab
addpath('test/phase5');
results = run_phase5_tests();
```

The suite verifies deterministic seed derivation, separated simulation and
inverse forward models, explicit coordinate-unit conversion, patch-area units,
referenced sensor noise, independent noise repetitions, registry-based
algorithm execution, numerical-convergence classification, amplitude-invariant
spatial metrics, long-form metrics, robust median/IQR/MAD summaries, typed
paired-contrast output, failure accounting, provenance hashes, fresh output
directories, and atomic per-file checkpoints.

The suite also covers multi-source simulation. Each per-source patch-index
vector is reshaped before concatenation, preserving `ActiveIndices` as
per-source patches while storing their unique union in
`ActiveVertexIndices`. This makes patch-overlap checks, background-source
exclusion, and metric evaluation invariant to whether patch generation
returns row or column vectors.

The metric-v2 contracts additionally distinguish seed-based localization
(`SeedDLE`) from active-patch localization (`DLE`). They also verify that EMD
regularization is specified once in millimetres and converted consistently
for metre-, centimetre-, and millimetre-valued source coordinates. For the
debiased Sinkhorn divergence, convergence is accepted only after at least two
scaling sweeps and only when the row- and column-marginal residuals of the
cross-transport and both self-transport terms are all no greater than
`EMDTolerance`. `EMDSinkhornUpdateResidual` is retained as a diagnostic,
whereas `EMDSinkhornMarginalResidual` determines convergence. A finite value
that exhausts `EMDMaxIter` without satisfying this criterion is retained for
diagnosis but receives `MetricStatus="nonconverged"` and is excluded from
successful metric summaries.

Solver-status tests enforce a fixed evidence priority: nonfinite values in
the performed objective history override a reported success; an explicit
convergence flag takes precedence over the iteration-limit fallback; and
unused preallocated history entries are ignored.

Block Champagne tests verify that its registry spec exposes the native
iteration, tolerance, noise-update, and block-correlation controls, and that
the solver returns finite cost diagnostics with an explicit convergence
decision.

uSTAR tests replace determinant-based objective diagnostics with stable
Cholesky log-determinants, require finite comparisons before convergence is
reported, and verify that segmented u-STAR aggregates the diagnostics from
all segments.

`tools/run_phase5_numerical_stability_screen.m` implements a separate,
pre-specified three-dataset numerical-stability screen. Candidate selection
uses only execution status, finite-output diagnostics, and explicit solver
convergence; localization and detection scores are not inspected. Applying
these rules initially selected Block Champagne candidate B4
(`MaxIterations=100`, `Tolerance=1e-6`) and uSTAR candidate U0
(`CwkRegularization=1e-10`, `MaxIterations=50`, `Tolerance=1e-6`) on the
three screening datasets. All other solver settings were held fixed, and
matching dataset hashes verified paired data.

`tools/run_phase5_factor_pilot.m` then applies the complete formal temporal
configuration to one truth/noise repeat of all 12 factor levels. Its
acceptance rule does not inspect any localization or detection value. The
first run showed that B4 exhausted its budget for the two- and three-source
conditions. The pre-specified follow-up in
`tools/run_phase5_block_budget_screen.m` therefore screened only the remaining
iteration budget while retaining `Tolerance=1e-6` and all scientific
settings. Candidate B5 (200 iterations) still failed those two conditions;
candidate B6 (500 iterations) was the first to converge explicitly on all 12
conditions and is the formal Block Champagne budget.

With B6 and the 1000-iteration Sinkhorn budget, the final full-factor pilot
passed every pre-specified check: 48/48 executions and outputs were normal,
24/24 available solver convergence decisions were positive, all 576
long-form metric rows had `MetricStatus="ok"`, and all 48 EMD rows satisfied
the marginal-residual tolerance. Data hashes were identical across the four
algorithms within every dataset and were unchanged from the failed-budget
pilot, confirming that only the Block Champagne numerical budget changed.

The default Sinkhorn iteration budget is `EMDMaxIter=1000`, with early
stopping at `EMDTolerance=1e-5`. This is an evaluation-side numerical budget
rather than an inverse-solver hyperparameter. In a paired fixed-data budget
check, changing only the iteration budget from 500 to 1000 allowed the
slowest debiased Sinkhorn component for Block Champagne to satisfy the
marginal-residual criterion after 828 iterations. This check establishes the
budget for the pilot configuration but does not assume that every subsequent
condition must converge; any exhausted run remains explicitly marked as
nonconverged.

The resolved benchmark configuration uses
`phase5-simulation-benchmark-config-v2`. Its configuration report records the
requested EMD solver, regularization in millimetres, convergence settings,
exact-solver threshold, and deterministic source-selection policy.

The benchmark SNR condition is the target additive sensor-noise SNR relative
to the clean simulated data. Background-source noise is added separately, so
the realized total SNR is recorded as `ActualTotalSNRDB`. The default
`oracle_total_noise` covariance mode uses the known simulated total-noise
covariance; `baseline` and `identity` are available as sensitivity-analysis
conditions.

All input source coordinates must declare one unit through
`config.Models.CoordinateUnit` (`m`, `cm`, or `mm`). The runner converts both
the cortex and forward-model coordinates to metres before simulation,
correspondence checks, and metric evaluation.
