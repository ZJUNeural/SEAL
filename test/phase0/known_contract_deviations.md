# Phase 0 algorithm-contract deviations

## Scope and snapshot

This audit records the current working-tree behavior before the registry-v2
refactor. It is intentionally descriptive: no production code was changed.

The inventory covers all 32 entries in
`Algorithms/seal_getAlgorithmRegistry.m`, their hard-coded GUI dispatch in
`app/SEAL_selectAlgorithm.m`, and the public solver signatures and
`inputParser` declarations under `Algorithms/`.

The classification in `algorithm_contract_inventory.csv` has the following
meaning:

- `preserve`: the currently exposed registry defaults and GUI-to-solver
  mapping agree. Hidden solver options are recorded but are not automatically
  candidates for GUI exposure.
- `correct`: a value is demonstrably dropped, ignored, type-incompatible, or
  subjected to an incompatible output transformation. This behavior must not
  be frozen as a golden result.
- `investigate`: registry and solver behavior differ, but the correct
  scientific/default policy cannot be inferred from wiring alone. A domain
  decision is required before registry v2 is made authoritative.

At the audited Phase-0 snapshot, the inventory's `TrialMode` column
distinguished two routes: the GUI supplied one two-dimensional trial at a
time, whereas `seal_runFolderBasedBatch` concatenated a three-dimensional
trial array along time before invoking a solver. This was a framework-level
discrepancy, not a solver capability statement. The implementation resolution
is recorded in item 7 below.

## Confirmed deviations that require correction

### 1. eLORETA exposes two controls that do not control the computation

Registry defaults:

- `RegularizationParameter = 0.1`
- `sourceCovariance = 'depth_weighted'`

The GUI dispatcher passes `SourceCovariance`, but does not pass
`RegularizationParameter`
(`app/SEAL_selectAlgorithm.m`, eLORETA case beginning near line 1459).
`seal_eLORETA` does not declare `SourceCovariance`; because
`KeepUnmatched=true`, the value is silently placed in `Unmatched` and ignored.
The numerical computation therefore uses the solver's internal
`RegularizationParameter = 1e-4`, irrespective of the displayed 0.1.

Required phase-1 decision:

1. either implement and document SourceCovariance semantics in eLORETA, or
   remove the control;
2. explicitly pass the resolved regularization value;
3. add a test showing that changing the GUI value changes the resolved
   parameter and, for a non-degenerate fixture, the result.

### 2. TS-Champagne drops all three algorithm-specific registry parameters

The registry exposes `PeakThreshold`, `ExpansionHops_k`, and `BasisOrders_p`.
The dispatcher calls `seal_TS_Champagne` with only `NumOrientations`
(`app/SEAL_selectAlgorithm.m`, case near line 1511). Consequently, changing
any of the three displayed values has no computational effect.

Required phase-1 decision: all three values must be part of the registered
solver invocation, and a parameter-sensitivity test must fail if any field is
dropped.

### 3. BlockChampagne has an invalid and dropped AtlasConstraints contract

The registry gives `AtlasConstraints` the numeric default `0`; the solver
declares a cell default `{}` and validates with `@iscell`. The GUI dispatcher
does not pass the field. `NoiseObservationMatrix` is also not obtained from
the displayed registry value; the dispatcher always injects the framework
identity matrix `Eye_N`.

Required phase-1 decision:

- model `AtlasConstraints` as a resource/cell-valued parameter, not a numeric
  edit field;
- either define a genuine user-selectable noise-observation resource or mark
  it as framework context and remove it from solver parameters shown in the
  GUI.

### 4. LCMV has a conditional output layout that conflicts with GUI postprocessing

The registry default is `ScalarBeamformer=true`. When `NumOrientations>1`,
`seal_LCMV` then returns `nLocations x nTime`. The GUI subsequently calls
`postProcess(S,nO)`, which assumes any free-orientation result contains
`nOrientations*nLocations` rows and applies RSS again.

This can reshape incorrectly, reduce the number of locations by another
factor of three, or fail when `nLocations` is not divisible by three.

Required phase-1 decision: register LCMV's output layout as conditional on
`ScalarBeamformer` and execute orientation reduction exactly once. Raw
component output and location-level scalar output must have separate schema
labels.

### 5. MxNE-family defaults already return location-level free-orientation output

For MxNE, irMxNE, and TFMxNE, the hidden solver default is
`PickOri='none'`. When `NumOrientations>1`, this branch collapses the
orientation components inside the solver and returns
`nLocations x nTime`. The GUI then calls `postProcess(S,nO)`, which assumes
the rows are still orientation components.

Required phase-1 decision: make the output layout conditional on the
resolved `PickOri` value. The common output normalizer must accept
location-level results without another reduction and apply RSS only to
explicit component-level output.

### 6. Batch positional dispatch confuses Cortex and VertConn

`seal_runFolderBasedBatch` uses `abs(nargin(function))` to choose between
`(Data,L)` and `(Data,L,CortexModel)`. A third positional argument is not
semantically interchangeable:

- TS-Champagne requires numeric/logical `VertConn`, so a Cortex struct is
  invalid.
- dSPN requires numeric/logical `VertConn`, so a Cortex struct is invalid.
- dMAP explicitly accepts either a graph or a struct, so it happens to work.
- BESTIES and STBFSI use `varargin`; `abs(nargin)==3` causes Batch not to pass
  the Cortex object. BESTIES can then lack its required VertConn.

Required phase-1 decision: positional inputs must be declared by semantic
name in the algorithm specification; `nargin` must not be used as an
invocation contract.

### 7. GUI and Batch use different trial and orientation semantics (resolved in Phase 4)

- Historical GUI behavior: run each trial independently and create one result
  per trial.
- Historical Batch behavior: concatenate trials into one sensor-by-time
  matrix.
- Historical GUI free-orientation reduction:
  `sqrt(sum(component.^2,1))`.
- Historical Batch free-orientation reduction:
  `sum(component.^2,1)` without the square root.

Phase 4 resolves the implementation discrepancy through the following shared
path:

- `seal_resolveExecutionPolicy` validates the `canonical`, `legacy_quick`, and
  `legacy_batch` profiles and their explicit `TrialMode` and `NoiseStrategy`
  overrides.
- `seal_prepareExecutionContext` applies one policy-defined sensor-coordinate
  transform to both the data and leadfield and records compact provenance.
- `seal_executeAlgorithmWithPolicy` is the common GUI, Quick, and Batch
  execution entry point; it delegates trial handling to `seal_runAlgorithm`.
- `seal_projectSourceToLocations` is the common component-to-location output
  normalizer, so orientation reduction is no longer implemented separately by
  GUI and Batch.

The GUI, Quick API, and folder-based Batch entry point now request the
`canonical` profile by default. Historical Batch behavior remains available
only when `legacy_batch` is explicitly requested at the folder entry point
(the lower-level `seal_executeBatchTask` also retains that compatibility
default for direct callers). This paragraph records the implemented contract;
the shared policy, entry-point parity, compatibility, and provenance paths are
covered by `TestAlgorithmExecutionPolicy`.

## Default drift requiring scientific review

These values are all explicitly passed by the GUI, so they are not currently
dropped. They nevertheless make a direct solver call and a default GUI call
different experiments.

| Algorithm | Registry/GUI default | Direct solver default | Decision needed |
|---|---:|---:|---|
| eLORETA | regularization 0.1 | 1e-4 | Correct wiring, then choose canonical value |
| LORETA | LaplacianRegFactor 1e-4 | 1e-2 | Choose canonical spatial regularization |
| LOGURA | Exponent 2 | 4 | Verify intended formulation/reference |
| Champagne | Tolerance 1e-8; Prune 1e-6 | 1e-4; 1e-8 | Verify convergence/pruning policy |
| SmoothChampagne | Verbose false | true | Non-numerical; normalize policy |
| FOCUSS | Verbose false | true | Non-numerical; normalize policy |
| Lq_ADMM | ADMM_Rho 1 | empty/automatic | Decide fixed versus automatic rho |
| STARTS | PruneGammas 1e-4; PruneAlphas 1e-4 | 1e-6; 0.1 | Verify intended pruning thresholds |
| BESTIES | MaxIterations 200; Tolerance 1e-6 | 100; 1e-3 | Verify convergence policy |
| STBFSI | NumTBFs 4 | 10 | Verify intended temporal-basis default |
| STOUT | Verbose false | true | Non-numerical; normalize policy |
| MCMV | Reg 0.05; MaxIterations 30 | 1e-3; empty/automatic | Verify regularization and selection budget |
| LCMV | Reg 0.05; Scalar true | 1e-3; Scalar false | Resolve with conditional output contract |

No registry-v2 migration should silently choose one side. Each numerical
default needs a recorded `preserve`, `correct`, or evidence-backed policy
decision.

## Dynamic output contracts

The following solvers can change row semantics according to a parameter:

| Algorithm | Component-level condition | Location-level condition |
|---|---|---|
| MxNE | `PickOri='vector'` or one orientation | `PickOri='none'` with free orientation |
| irMxNE | `PickOri='vector'` or one orientation | `PickOri='none'` with free orientation |
| TFMxNE | `PickOri='vector'` or one orientation | `PickOri='none'` with free orientation |
| LCMV | scalar mode off or one orientation | `ScalarBeamformer=true` and free orientation |

The current GUI does not expose `PickOri`, so the three MxNE-family solvers
use their internal default `PickOri='none'`. With a free-orientation
leadfield, they therefore return location-level magnitudes before the GUI
calls its unconditional free-orientation postprocessor. This is a confirmed
double-reduction/output-shape defect, not behaviour to preserve. Registry v2
must resolve the output layout from the effective parameter values.

## Required phase-0 baseline tests

The next phase-0 test implementation should derive its cases from the CSV and
check at least:

1. exactly 32 registry IDs are present;
2. every registry ID has one GUI dispatch case and one resolvable solver;
3. every displayed parameter maps to a declared solver parameter or to an
   explicitly documented prepare/context transformation;
4. no displayed parameter is silently unmatched;
5. registry and solver defaults either agree or appear in the reviewed
   deviation allow-list;
6. logical-like dropdown values are resolved to scalar logical values before
   solver invocation;
7. each algorithm has an explicit positional-input and output-layout
   contract;
8. aliases (`Smooth-Cham`, `SI-STBF`) resolve to one canonical ID;
9. Batch never infers the meaning of a positional input from `nargin`;
10. orientation reduction is applied exactly once.

## Audit limitations

- This is a static contract audit. It does not certify numerical correctness
  or convergence of any inverse method.
- `SupportedOrientations` reports the parser/framework contract, not a
  completed numerical test for every orientation.
- `OutputLayout` is inferred from the solver's returned array construction
  and current default branch. Phase 2 tests should assert dimensions using
  small fixed- and free-orientation fixtures.
- The working tree contains user changes and untracked algorithms; this
  inventory deliberately describes that current state rather than a clean
  repository revision. The eventual experiment manifest must record the
  exact Git commit and hashes of uncommitted inputs.
