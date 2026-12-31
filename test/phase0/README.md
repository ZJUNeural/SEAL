# Phase-0 characterization assets

This directory contains the pre-refactor contract inventory, known-deviation
record, deterministic synthetic fixture, and focused test runner for the
registry-driven execution refactor.

`phase0_manifest.json` records the repository base commit, the fact that the
pre-existing working tree was dirty, hashes of the production files used by
the characterization suite, fixture dimensions, and verification results for
MATLAB R2021a and R2025a.

Phase 0 intentionally does **not** change the production registry, GUI,
batch-processing code, result model, or any solver implementation.

Run the focused suite from the repository root:

```matlab
addpath(fullfile(pwd, 'test', 'phase0'));
results = run_phase0_tests();
```

The suite separates:

- **preserve**: intended legacy behaviour that the new runner must reproduce;
- **correct**: known defects that must be fixed rather than frozen as golden
  behaviour;
- **investigate**: contracts that require an explicit design decision before
  migration.

`makePhase0Fixture` generates small deterministic fixed- and free-orientation
inverse problems, avoiding mutable files whose names contain `_current` or
`_latest`.
