# Phase 4 execution-policy tests

Phase 4 makes trial handling and sensor-noise preparation explicit and shared
across GUI, Quick, and folder-based Batch execution. The tests target MATLAB
R2021a and do not require a newer MATLAB release.

Run the suite from the project root:

```matlab
addpath('test/phase4');
results = run_phase4_tests();
```

## Contracts covered

- The `canonical`, `legacy_batch`, and `legacy_quick` profiles resolve to
  documented, complete policies.
- Unknown fields and unsupported policy values fail under strict validation.
- `identity`, `pass_through`, and `unwhitened` have distinct, testable
  noise-covariance semantics, including explicit missing-noise fallbacks.
- Brainstorm-compatible whitening applies the same ridge-regularized
  transform to both sensor data and the leadfield.
- Covariance estimation for three-dimensional data uses the flattened trial
  sequence while returning data in its original `channel x time x trial`
  shape.
- `seal_executeAlgorithmWithPolicy` is numerically equivalent to the
  explicit prepare--run--project sequence.
- MNE depth weighting retains an unwhitened fallback leadfield even when
  the main data and leadfield are whitened for inversion.
- Quick and canonical Batch produce the same result for the same
  non-identity covariance and independent three-dimensional trials.
- A direct `seal_executeBatchTask` call preserves the historical
  `legacy_batch` concatenated two-dimensional output by default, including
  when context aliases are used.
- An explicitly supplied folder-level policy takes precedence over a task
  trial mode, and invalid covariance files remain classified as invalid.
- GUI, Quick, and Batch route algorithm execution through the shared policy
  executor and no longer maintain private whitening implementations.
- Quick result files persist compact execution-policy, whitening, and
  solver summaries without numerical whitening or inverse-operator
  matrices.
