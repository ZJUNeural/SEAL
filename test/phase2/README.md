# Phase 2 runner-contract test design

This directory contains the fixture and acceptance-test design for the
registry-driven algorithm runner.  The production runner is intentionally not
assumed by the fixture, and `TestAlgorithmRunnerContract.m` should not be added
until the runner API and its dry-run/invocation-plan result are available.

## Deterministic context fixture

`makePhase2Context` reuses `test/phase0/makePhase0Fixture.m` and returns either
the complete bundle or one selected context:

```matlab
bundle = makePhase2Context();
fixed = makePhase2Context('fixed');
free = makePhase2Context('free');
trials = makePhase2Context('trials-independent');
```

The bundle contains:

| Field | Purpose |
|---|---|
| `Fixed` | 6 sensors, 8 fixed-orientation locations, 15 samples |
| `Free` | 6 sensors, 8 locations x 3 orientations, 15 samples |
| `TrialsIndependent` | three fixed-orientation trials; default policy |
| `TrialsConcatenate` | the same trials with explicit concatenate policy |
| `TrialsReject` | the same trials with explicit reject policy |
| `GroundTruth` | fixed- and free-orientation synthetic sources |
| `Expected` | dimensions and trial-policy assertions |

Every context exposes the union needed by the current registry:

```text
Data
Leadfield
SourceSpaceInfo
VertConn
NoiseCovariance
NoiseObservationMatrix
NumOrientations
SamplingRate
DepthWeightExp
DepthWeightLimit
DepthLeadfield
MicrostateMaps
CancelCheck
Logger
WhiteningInfo
Options.TrialMode
```

`SourceSpaceInfo` is canonical.  `Cortex` is deliberately included only as an
equal-valued legacy alias so that normalization tests can verify that the
runner does not create two competing source-space concepts.  `VertConn` is
also explicit, although the runner must be able to derive it from
`SourceSpaceInfo.VertConn`.  `TrialIndex` and `TrialCount` are not fixture
inputs; the runner creates them for each independent trial.

The fixture restores both the MATLAB random-number state and the MATLAB path.
Calling it twice must therefore produce equal numeric data without changing
the caller's state.

## Required test layers

The future `TestAlgorithmRunnerContract.m` should have two complementary
layers:

1. **Plan tests for every registered algorithm.** These build the exact
   invocation without entering numerical solver code.  They are mandatory for
   all 30 active algorithms.
2. **Small real-execution tests.** These execute the solvers that were shown to
   be lightweight and deterministic on the Phase 0 fixture.  They check
   routing, output shape, finiteness, and selected direct-call parity.

A dry run is not merely “validation passed.”  It must expose enough immutable
information to test:

- canonical algorithm ID and solver function;
- ordered positional arguments;
- ordered name-value arguments;
- resolved registry values and whether each came from a default or override;
- context-derived values and their provenance;
- keys skipped because `PassToSolver=false`;
- selected trial strategy and output-layout contract;
- prepare hook and output adapter, when present.

If the runner does not use a public `DryRun` option, it should provide an
equivalent injectable invoker or invocation-plan helper.  Tests must not infer
the plan by parsing source text.

## Planned `TestAlgorithmRunnerContract` inventory

### Fixture and context normalization

- `testFixtureIsDeterministicAndRestoresState`
- `testFixedAndFreeGeometryIsSelfConsistent`
- `testCanonicalSourceSpaceInfoIsUsed`
- `testCortexAliasNormalizesToSourceSpaceInfo`
- `testVertConnCanBeDerivedFromSourceSpaceInfo`
- `testExplicitVertConnTakesOneUnambiguousRoute`
- `testIdentityNoiseAndWhiteningDimensionsMatchSensors`
- `testRunnerDerivedTrialIndexAndCountAreNotRequiredInputs`

For conflicting `SourceSpaceInfo`, `Cortex`, or `VertConn` values, the runner
must fail before solver invocation.  Silently choosing one makes results
dependent on field order.

### Catalog-wide invocation plans

- `testEveryEnabledAlgorithmBuildsAnInvocationPlan`
- `testDataLeadfieldPositionalFamily`
- `testSourceSpaceInfoPositionalFamily`
- `testVertConnPositionalFamily`
- `testOptionalSourceSpaceInputsAreIncludedOnlyWhenDeclared`
- `testRequiredContextIsCheckedBeforePrepareAndInvocation`
- `testContextNameValuesAreInjectedExactlyOnce`
- `testOnlyPassToSolverParametersReachSolver`
- `testDefaultsAndOverridesRetainProvenance`
- `testLogicalTextOverridesBecomeLogicalScalars`
- `testUnknownAndDuplicateOverridesAreRejected`
- `testSolverNameAliasesRouteToCanonicalNames`

High-value routing assertions are:

- MNE receives prepared depth information through `DepthLeadfield`;
- dSPN expands `InitialSourceCovScale` to an `InitialSourceCov` vector with one
  value per leadfield component;
- uSTAR maps registry key `uSTARRunAlgorithm` to solver key `RunAlgorithm`;
- TS_Champagne routes `PeakThreshold`, `ExpansionHops_k`, and
  `BasisOrders_p`;
- BESTIES records legacy `NoiseObservationMatrix` as skipped when its registry
  entry has `PassToSolver=false`, and neither the override nor the context
  value appears in the solver invocation;
- BlockChampagne, by contrast, receives the context-derived
  `NoiseObservationMatrix` exactly once through
  `Execution.ContextNameValues`;
- BESTIES and STBFSI can derive `VertConn` from `SourceSpaceInfo`;
- context fields cannot be overridden accidentally through an unregistered
  parameter with the same spelling.

### Dynamic output contracts

- `testMxNEDefaultFreeOrientationOutputIsLocationLevel`
- `testIrMxNEDefaultFreeOrientationOutputIsLocationLevel`
- `testTFMxNEDefaultFreeOrientationOutputIsLocationLevel`
- `testPickOriVectorResolvesToComponentLayout`
- `testLCMVScalarOutputIsLocationLevel`
- `testLCMVVectorOutputIsComponentLevel`
- `testFixedOrientationDoesNotReceiveUnnecessaryRSSReduction`
- `testAlreadyReducedOutputIsNeverReducedTwice`
- `testObservedRowsMustMatchResolvedLayout`

`PickOri` is currently a hidden solver control rather than a registered public
parameter.  Consequently, the default runner test should exercise
`PickOri='none'`; the vector branch should be tested through the layout
resolver and an injected test specification unless the registry later exposes
that control.  In all cases, the runner validates row semantics but must not
silently reshape or apply a second root-sum-of-squares reduction.

### Real-execution and parity checks

The mandatory real-execution layer should check finite numeric output and the
registered row layout for each algorithm marked **execute** in the matrix
below.  A smaller representative set should additionally compare the runner
result to a direct solver call using identical resolved inputs:

- sLORETA for `Data + Leadfield`;
- LORETA for `Data + Leadfield + SourceSpaceInfo`;
- dMAP for `Data + Leadfield + VertConn`;
- MxNE for free-orientation dynamic location output;
- LCMV for the scalar/component output switch;
- dSPN for its prepare hook.

Parity assertions should report both absolute and relative error.  A useful
initial rule for this deterministic fixture is:

```matlab
absoluteError = norm(actual(:) - expected(:), inf);
relativeError = norm(actual(:) - expected(:)) / ...
    max(norm(expected(:)), eps);
```

The test must state its tolerances explicitly.  Exact equality should be used
only for invocation plans, dimensions, logical values, indices, and other
non-floating-point metadata.

### Error contract

- `testUnknownAlgorithmFailsBeforeInvocation`
- `testMissingDataOrLeadfieldReportsTheMissingField`
- `testMissingSourceSpaceInfoAndVertConnReportCanonicalNames`
- `testSensorDimensionMismatchFailsBeforeInvocation`
- `testLeadfieldOrientationMismatchFailsBeforeInvocation`
- `testInvalidParameterTypeRangeAndChoicePreserveParameterName`
- `testBlockChampagneRejectsFreeOrientationNoiseLearning`
- `testUnavailableSolverOrDependencyHasAStableIdentifier`
- `testSolverFailurePreservesCauseAndAlgorithmID`
- `testInvalidRowsAndNonfiniteOutputAreRejected`
- `testCancellationDoesNotReturnAPartialSuccess`
- `testValidationFailureNeverCallsSolver`

The exact runner identifiers should be finalized with the API, but they need a
stable family such as `SEAL:AlgorithmRunner:*`.  A wrapped solver exception
must keep the original exception as a cause and add the canonical algorithm ID
and solver name.  A failed call must not return or persist a normal result.
BlockChampagne must reject `NumOrientations > 1` together with
`LearnNoise=true` during preflight rather than entering the solver and failing
late.

### Three-dimensional trial policy

The accepted modes are `independent`, `concatenate`, and `reject`; the default
is `independent`.

- `testTwoDimensionalDataMakesOneSolverCall`
- `testIndependentModeCallsSolverOncePerTrial`
- `testIndependentModeEqualsAManualTrialLoop`
- `testIndependentModeReturnsSourceByTimeByTrial`
- `testIndependentModeProvidesTrialIndexAndTrialCount`
- `testConcatenateModeIsNeverSelectedImplicitly`
- `testConcatenateModeMakesOneCallWithTimeConcatenatedData`
- `testConcatenateModeRestoresTrialBoundariesInTheReturnedResult`
- `testRejectModeFailsBeforeSolverInvocation`
- `testUnknownOrUnsupportedTrialModeHasAStableError`
- `testFailureIdentifiesTheAffectedTrial`
- `testNoMutableSolverStateLeaksBetweenIndependentTrials`

For the fixture, independent execution must make three calls with
`Data(:,:,1)`, `Data(:,:,2)`, and `Data(:,:,3)`.  Concatenate mode must make
one call with `[Data(:,:,1), Data(:,:,2), Data(:,:,3)]`; the final result must
restore the three trial boundaries.  Concatenation is an explicit compatibility
policy, not the default scientific interpretation.

## Algorithm execution matrix

“Execute” means a real call is required in the fast unit suite.
“Plan” means the mandatory unit test stops at the invocation plan; a bounded
real call may be added to an opt-in/nightly suite.

| Algorithm | Positional family | Fast requirement | Reason or target |
|---|---|---:|---|
| MNE | Data + Leadfield | Execute | prepared depth/context route |
| dSPM | Data + Leadfield | Execute | simple linear inverse |
| sLORETA | Data + Leadfield | Execute | direct-call parity anchor |
| eLORETA | Data + Leadfield | Execute | bounded iterative linear inverse |
| LORETA | Data + Leadfield + SourceSpaceInfo | Execute | source-space route and parity |
| LAURA | Data + Leadfield + SourceSpaceInfo | Execute | geometry-derived prior |
| BlockChampagne | Data + Leadfield + SourceSpaceInfo | Plan | atlas/block learning path |
| Champagne | Data + Leadfield | Execute | bounded SBL iteration |
| TS_Champagne | Data + Leadfield + VertConn | Plan | nested Champagne stages and bases |
| SmoothChampagne | Data + Leadfield + SourceSpaceInfo | Plan | tiled smooth-kernel SBL |
| IRES | Data + Leadfield + SourceSpaceInfo | Plan | nested outer/ADMM iterations |
| FOCUSS | Data + Leadfield | Execute | bounded sparse iteration |
| Lq_ADMM | Data + Leadfield | Execute | bounded ADMM iteration |
| uSTAR | Data + Leadfield + SourceSpaceInfo | Plan | microstate/temporal-basis branch |
| STARTS | Data + Leadfield + SourceSpaceInfo | Plan | spatiotemporal SBL |
| BESTIES | Data + Leadfield + optional SourceSpaceInfo | Plan | variational loop and optional graph route |
| STBFSI | Data + Leadfield + optional SourceSpaceInfo | Plan | spatial/temporal basis construction |
| MxNE | Data + Leadfield | Execute | dynamic output layout |
| irMxNE | Data + Leadfield | Execute | bounded reweighting and dynamic layout |
| FASTIRES | Data + Leadfield + SourceSpaceInfo | Plan | multiple nested iterative loops |
| VSSI_Lp | Data + Leadfield + SourceSpaceInfo | Plan | graph ADMM path |
| VSSI_GGD | Data + Leadfield + SourceSpaceInfo | Plan | outer/ADMM/IRLS and stochastic probes |
| STOUT | Data + Leadfield | Plan | reference-spectrum and spectral constraints |
| dMAP | Data + Leadfield + VertConn | Execute | graph route and parity |
| dSPN | Data + Leadfield + VertConn | Execute | prepare hook and dynamic state model |
| debiased_GroupLasso | Data + Leadfield | Plan | group-lasso/debias workflow |
| SISSY_L21 | Data + Leadfield + SourceSpaceInfo | Plan | graph/group sparse optimization |
| TFMxNE | Data + Leadfield | Execute | time-frequency and dynamic layout |
| MCMV | Data + Leadfield | Execute | bounded iterative beamformer |
| LCMV | Data + Leadfield | Execute | conditional scalar/component layout |

The split is about keeping the mandatory suite deterministic and fast; it is
not a claim that plan-only algorithms are less important or non-executable.
Every plan-only algorithm still receives full positional, context, parameter,
prepare, trial, and output-contract coverage.

## Bounded options for real solver tests

Use registry keys, not solver-only aliases, when calling the runner.  The
following values were sufficient for lightweight Phase 0 probes and avoid
testing convergence quality in a contract suite:

| Algorithm(s) | Suggested overrides |
|---|---|
| MNE | `RegularizationParameter=0.2`, `sourceCovariance='none'` |
| dSPM, sLORETA | `RegularizationParameter=0.2` |
| eLORETA | `RegularizationParameter=1e-3`, `MaxIterations=2`, `Tolerance=1e-4` |
| LORETA | `RegularizationParameter=0.15`, `DepthWeightingExponent=0`, `LaplacianRegFactor=1e-2`, `sourceCovariance='none'` |
| LAURA | `RegularizationParameter=0.15`, `DepthWeightingExponent=0` |
| Champagne | `MaxIterations=2`, `Tolerance=1e-4`, `UpdateNoise=false` |
| FOCUSS | `MaxIterations=3`, `Tolerance=1e-3`, `Verbose=false` |
| Lq_ADMM | `MaxIterations=5`, `Tolerance=1e-3`, `ADMM_Rho=1` |
| MxNE | `SolverMaxIter=10`, `SolverTolerance=1e-3`, `Debias=false`, `PCAWhitening=false` |
| irMxNE | MxNE values plus `NumIRMXNEIter=2` |
| dMAP | `max_iter=2`, `tol=0` |
| dSPN | `max_iter=2`, `riccati_iter=5`, `smooth_pass=false` |
| TFMxNE | `TimeStep=2`, `WindowSize=8`, `MaxIterations=5`, `Tolerance=1e-3`, `Debias=false` |
| MCMV | `MaxIterations=2`, `Verbose=false` |
| LCMV | `RegularizationParameter=0.05`; test both `ScalarBeamformer` values |

These overrides belong in the test data, not in production defaults.

## Completion gate

Phase 2 runner work is complete only when:

1. all 30 active algorithm specifications produce an exact, inspectable invocation
   plan;
2. all 17 execute-class algorithms pass bounded real execution in MATLAB
   R2021a;
3. representative direct-call parity tests pass with explicit tolerances;
4. dynamic output and three-dimensional trial policies pass without implicit
   reshaping or double orientation reduction;
5. all preflight and solver failures satisfy the stable error contract; and
6. the existing Phase 0 and Phase 1 suites remain green.
