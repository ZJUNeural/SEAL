# Phase 3 entry-point integration tests

Phase 3 verifies that Quick, GUI, and folder-based Batch execution share the
registry runner introduced in Phase 2.  The suite is intentionally split
between executable helper/API tests and static checks for GUI code that is not
safe to instantiate in a headless test process.

Run the suite in MATLAB R2021a from the project root:

```matlab
addpath('test/phase3');
results = run_phase3_tests();
```

## Shared contracts

The suite covers four public helpers:

```matlab
[context, overrides, report] = seal_adaptLegacyAlgorithmInputs( ...
    algorithmID, context, legacyParameters);

[sourceLocations, projection] = seal_projectSourceToLocations( ...
    rawSource, outputMetadata);

summary = seal_summarizeAlgorithmExecution( ...
    runResult, ...
    'ProjectionInfo', projection, ...
    'AdaptationInfo', report);

batch = seal_executeBatchTask(task, context, options);
```

The projection helper is the only shared place that converts free-orientation
component output to location magnitudes.  It must:

- preserve fixed-orientation output;
- preserve output already declared as location-level;
- apply root-sum-of-squares exactly once to component-level free-orientation
  output;
- retain a leading singleton location dimension instead of using `squeeze`;
- preserve time and trial dimensions.

The legacy adapter separates framework resources from solver parameters.
Notably:

- `NoiseCovariance`, `NumOrientations`, sampling rate, depth resources,
  microstate maps, and cancellation callbacks belong to the context;
- BlockChampagne's legacy numeric `AtlasConstraints=0` is dropped so the
  canonical empty-cell default is used;
- BlockChampagne's legacy noise-observation token becomes a context identity
  matrix;
- BESTIES' compatibility-only noise-observation token is dropped and is not
  injected into either context or solver arguments.
- persistence-only fields written by GUI, Quick, and Batch results are
  removed explicitly, while genuinely unknown algorithm parameters still
  fail under the default strict policy.

## Batch trial compatibility

For three-dimensional data, `seal_executeBatchTask` retains the historical
Batch default of explicit concatenation.  With
`LegacyConcatenateOutput=true`, the projected result is returned as
`source x concatenated-time`.  Explicit `TrialMode='independent'` returns
`source x time x trial`; setting `LegacyConcatenateOutput=false` also restores
trial boundaries for concatenate mode.

This compatibility default is local to the legacy Batch entry point.  The
shared runner itself continues to default to independent trial execution.
Dry runs retain the planned output-layout contract in `OutputMetadata`.

The folder entry point additionally uses unique result paths and atomic
source-file finalization. It returns a structured execution report and no
longer reports unconditional success when every task failed. Result metadata
records the original data shape and trial boundaries so a concatenated
result remains interpretable. A temporary-directory smoke test exercises the
folder entry point with real `ProjectNode`, `ProtocolNode`, `DataNode`,
`CortexNode`, and `LeadfieldNode` instances in unattended mode. It runs the
same sLORETA task twice and verifies that both persisted result files remain
present at distinct paths. A second real-node test runs a
valid--invalid--valid recipe and verifies that the failed middle task is
reported without preventing the final task from running or persisting its
result.

## Quick persistence

The Quick test uses legacy MAT aliases (`F`, `Surface`, `Gain`, `fs`,
`AlgorithmName`, and `Params`) and verifies:

- numerical parity with a direct sLORETA call;
- preservation of the existing `sourceEstimate`, `displayVector`, `Cortex`,
  `QuickSourceInfo`, and `AlgorithmInfo` variables;
- persistence of resolved parameters, output metadata, and the compact runner
  execution summary inside `QuickSourceInfo`;
- dynamic MxNE location output is not reduced a second time.

## Static entry-point gate

The test reads source text only to enforce architectural boundaries:

- Quick calls the adapter, runner, projection helper, and summary helper;
- Batch calls `seal_executeBatchTask`;
- GUI calls the adapter, runner, projection helper, and summary helper;
- legacy algorithm dispatch based on solver `nargin`, algorithm `feval`, or
  the former `runAlgorithmCore` switch is absent.

`feval` used for GUI widget builders is outside this restriction because it
does not dispatch inverse algorithms.
