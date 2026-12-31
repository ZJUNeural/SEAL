# Algorithm execution-contract utilities

This directory contains pure, GUI-independent functions for normalizing
algorithm inputs, preparing solver-specific invocation state, and resolving
the row semantics of raw source estimates.

## Registry-driven runner

```matlab
plan = seal_planAlgorithmInvocation( ...
    algorithmID, context, parameterOverrides);

result = seal_runAlgorithm( ...
    algorithmID, context, parameterOverrides);
```

`seal_planAlgorithmInvocation` resolves one exact solver call without
executing it. The returned plan records ordered positional inputs, ordered
name-value inputs and their provenance, prepared solver parameters, the
normalized context, trial indices, and the resolved output contract.

`seal_runAlgorithm` supports `DryRun`, `ValidateOutput`,
`UnknownParameterPolicy`, and three explicit trial policies:

- `independent` (default): execute each trial separately;
- `concatenate`: execute one time-concatenated call and restore trial
  boundaries in the result;
- `reject`: reject three-dimensional data before solver invocation.

The result retains `RawSource`, `SolverInfo`, resolved parameters, invocation
plans, elapsed time, and output-layout metadata. The runner does not perform
orientation RSS or any other implicit source transformation.

## Entry-point integration

The GUI, Quick API, and folder-based Batch workflow all execute algorithms
through the shared execution-policy wrapper:

```matlab
[policy, resolution] = ...
    seal_resolveExecutionPolicy('canonical');

[preparedContext, preparation, transform] = ...
    seal_prepareExecutionContext(context, policy);

execution = seal_executeAlgorithmWithPolicy( ...
    algorithmID, context, parameterOverrides, policy);
```

The built-in profiles are:

- `canonical`: independent trials with Brainstorm-compatible whitening;
- `legacy_quick`: the historical Quick default path and common fallbacks;
- `legacy_batch`: unwhitened input with concatenated trials and legacy
  two-dimensional persistence.

`seal_prepareExecutionContext` applies one transform to data, leadfields,
noise-observation matrices, and microstate maps. MNE's depth leadfield is
kept in its original sensor coordinates because it is used to calculate
unwhitened depth weights. The compact preparation report can be persisted;
the separate `transform` output contains numerical diagnostic matrices.

Compatibility, projection, and persistence boundaries use these helpers:

```matlab
[context, overrides, adaptation] = ...
    seal_adaptLegacyAlgorithmInputs(algorithmID, context, legacyParameters);

[sourceEstimate, projection] = ...
    seal_projectSourceToLocations(rawSource, outputMetadata);

summary = seal_summarizeAlgorithmExecution(runResult, ...
    'ProjectionInfo', projection, ...
    'AdaptationInfo', adaptation);

batch = seal_executeBatchTask(task, context);
```

The legacy adapter separates framework resources from solver parameters.
The projection helper converts free-orientation component output to
location magnitudes exactly once and leaves fixed-orientation or already
location-level output unchanged. The summary helper stores compact
provenance without persisting full invocation plans or solver matrices.
Direct calls to `seal_executeBatchTask` retain `legacy_batch` by default for
compatibility. The public folder-based wrapper defaults to `canonical`, while
`ExecutionPolicy='legacy_batch'` restores the historical behavior. It also
creates collision-resistant result paths, finalizes source files atomically,
and returns a per-task completion report.

## Context normalization

```matlab
[context, report] = seal_normalizeAlgorithmContext(context, spec);
```

The normalizer maps legacy names such as `X`, `L`, `Cortex`, `R`, `Eye_N`,
`nO`, and `srate` to the canonical context vocabulary. Conflicting nonempty
canonical and alias values raise `SEAL:AlgorithmContext:AliasConflict`;
aliases are never resolved according to field order. It also:

- derives `VertConn` from `SourceSpaceInfo.VertConn`;
- derives `NumOrientations` from leadfield columns and source-space size;
- supplies identity noise matrices and the documented framework defaults;
- validates sensor, covariance, source-space, orientation, and resource
  dimensions;
- preserves unrelated fields, including `Options.TrialMode`.

`report.AliasesUsed`, `DefaultsApplied`, `DerivedFields`, `RemovedAliases`,
and `FieldSources` retain the provenance of normalized values.

## Prepare hooks

All prepare hooks use the same pure-function interface:

```matlab
[context, solverParameters, info] = hook( ...
    spec, context, solverParameters);
```

The registered hooks are:

- `seal_prepareMNE`: makes the `brainstorm_depth` leadfield fallback explicit;
- `seal_prepareBlockChampagne`: binds the noise-observation matrix and rejects
  free orientation combined with `LearnNoise=true`;
- `seal_prepareUSTAR`: preserves `MicrostateMaps` as a context resource and
  maps `uSTARRunAlgorithm` to `RunAlgorithm` when needed;
- `seal_prepareDSPN`: expands the scalar initial covariance to one value per
  leadfield component;
- `seal_prepareMCMV`: converts the logical `Verbose` value to solver numeric
  `0` or `1`.

## Public interfaces

```matlab
metadata = seal_resolveAlgorithmOutputLayout( ...
    spec, resolvedParameters, context, rawSource);

metadata = seal_validateAlgorithmOutput( ...
    spec, resolvedParameters, context, rawSource);
```

`context` must provide:

```matlab
context.NumOrientations
context.Leadfield
```

`Leadfield` may alternatively be named `L`, and values may be placed under
`context.Inputs` or `context.Framework`. The number of source locations is
derived as:

```matlab
nLocations = size(context.Leadfield, 2) / context.NumOrientations;
```

The generic resolver supports static `spec.Output.Layout` values and dynamic
`spec.Output.LayoutResolver` functions. The current dynamic resolvers are:

- `seal_resolvePickOriOutputLayout` for MxNE, irMxNE, and TFMxNE;
- `seal_resolveLCMVOutputLayout` for LCMV.

Both resolver functions accept the same four inputs as the generic resolver.
Resolved parameters may be supplied as a scalar struct, `containers.Map`, or
name-value cell array. A struct may also contain nested `SolverParameters`,
`ResolvedParameters`, or `Parameters`.

## No implicit orientation reduction

These functions never compute RSS, square source values, reshape component
rows into location rows, or alter the source estimate. Important metadata
fields are:

- `Layout`: `components` or `locations`;
- `ExpectedRows` and `ObservedRows`;
- `AlreadyOrientationReduced`;
- `NeedsOrientationReduction`;
- `MustNotReduceAgain`;
- `RawSourceModified`, which is always `false`.

When `AlreadyOrientationReduced` or `MustNotReduceAgain` is true, a caller
must not apply another free-orientation reduction. When component output
requires a location-level display, that later transformation must be
performed by a separate, explicit output-normalization step.

## Example

```matlab
context = struct( ...
    'NumOrientations', 3, ...
    'Leadfield', zeros(64, 300));

params = struct('ScalarBeamformer', true);
rawSource = zeros(100, 50);

metadata = seal_validateAlgorithmOutput( ...
    lcmvSpec, params, context, rawSource);

assert(strcmp(metadata.Layout, 'locations'));
assert(metadata.AlreadyOrientationReduced);
assert(metadata.ExpectedRows == 100);
```

Passing a `300 x 50` raw source matrix for the same LCMV configuration raises
`SEAL:AlgorithmOutput:RowCountMismatch`. No attempt is made to guess or repair
an inconsistent output.
