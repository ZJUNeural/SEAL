# Phase 1: independent algorithm specifications

Phase 1 introduces a registry-v2 catalog without changing the current GUI,
quick-execution, batch, or solver execution paths.

Each registered algorithm owns one file under `Algorithms/registry`:

```text
seal_spec_<CanonicalAlgorithmID>.m
```

The catalog loader discovers these files, validates their contracts, and
provides ID/alias lookup and parameter resolution. The legacy
`seal_getAlgorithmRegistry` function is now a compatibility view derived from
the independent specs.

Run the complete phase-0 and phase-1 suite from the project root:

```matlab
addpath(fullfile(pwd, 'test', 'phase1'));
results = run_phase1_tests();
```

The suite checks:

- exactly 31 active independent specs and one source file per canonical ID;
- catalog schema, categories, deterministic ordering, and aliases;
- agreement with the frozen phase-0 inventory and legacy registry snapshot;
- default and override parameter resolution;
- compatibility-only parameters excluded from future solver routing;
- explicit dynamic-output contracts for MxNE, irMxNE, TFMxNE, and LCMV;
- all phase-0 characterization and numerical parity tests.

The immutable Phase-0 inventory contains 32 historical entries. Catalog
coverage accounts for six retired identifiers and five additions. Only the
31 current definitions in Algorithms/registry are loaded at runtime.
