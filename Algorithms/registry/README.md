# Registry V2

This release includes 31 independent MATLAB source definitions and their solvers. Use a clean installation directory when upgrading from P-code. A stale .p file can shadow the new source or register a method that is no longer bundled.

Each registered solver owns one `seal_spec_<ID>.m` function. The function returns a complete `seal_createAlgorithmSpec` structure. The filename, function name and canonical ID must agree. Keep solver names, aliases, parameters, version, input bindings, hooks and output rules in that file.

## Adding or changing a solver

1. Place the solver on the SEAL algorithm path. For a standard call, start with `seal_spec_MNE.m`. For a custom invoker, see `seal_spec_BESTIES.m`. For a dynamic output layout, see `seal_spec_LCMV.m`.
2. Define the parameters in the order expected by the GUI and the runner. `private/seal_solverParameter.m` derives common GUI fields from the default value. Use `SolverName` to rename a key, `Choices` for a dropdown, `Visible` for hidden values and `PassToSolver` for settings consumed by an invoker. For custom validation or UI metadata, use `seal_createParameterSpec` directly.
3. Give `private/seal_solverContract.m` the solver name, positional input fields and context name-value fields. Review its defaults for orientations, noise handling and output dimensions. Override any differences locally. Set the version explicitly. The runner recognizes the `+validated.` version marker when handling optional defaults.
4. Call `seal_createAlgorithmSpec` with the completed metadata. No central list of algorithm IDs is required. Keep a single active implementation of each spec. A same-named P-code file takes precedence over MATLAB source.
5. From the project root, refresh the catalog and test the registration. When intentionally changing the public set of algorithms, update the expected IDs in `TestValidatedLibraryContracts.m`.

```matlab
seal_setupValidatedAlgorithmLibrary();
catalog = seal_getAlgorithmCatalog('refresh');
spec = seal_getAlgorithmSpec('DeESI');
results = runtests('test/TestIndependentAlgorithmRegistry.m');
assertSuccess(results);
```

The GUI derives its tree from the registered specs. The three methods below belong to Sparse and Bayesian Methods. `seal_getValidatedExtensionCatalog` lists their native interfaces, and `seal_runValidatedExtension` accepts their original positional calls.

## Native method inputs

In the `seal_runAlgorithm` context, supply `Data` and the resources listed below. Set `NumOrientations` to match the leadfield. Omit `NoiseCovariance` for the native empty default in direct calls. The GUI and batch runner apply the selected sensor preprocessing policy first.

| ID | Required resources and orientation |
| --- | --- |
| GBF_SourceImaging | Basis, Eigenvalues. Basis rows correspond to leadfield columns. |
| GBF_SourceImaging_MultiRegion | RegionModels struct array with K, Basis and Eigenvalues per region. The concatenation [RegionModels.K] defines the leadfield and source order. A separate Leadfield is optional in the runner and must match when supplied. |
| LBO_StructuredARD | Basis, Eigenvalues. Each reference eigenvalue must be strictly between 0 and 1. |

In the GUI, **Load inputs (.mat)** reads either `Basis` and `Eigenvalues` or `RegionModels`. The supplied basis and region order must match the active leadfield. No spectrum is synthesized or rescaled by the registry. In batch tasks put these resources in `Parameters`. For Monte Carlo use `cfg.algorithmOptions.ByAlgorithm.(id)` with resources matching the trial model. Existing experiment presets keep their algorithm selections.

```matlab
seal_setupValidatedAlgorithmLibrary();
ctx = struct('Data', Y, 'Leadfield', L, 'NumOrientations', 1, ...
    'Basis', basis, 'Eigenvalues', mu);
out = seal_runAlgorithm('GBF_SourceImaging', ctx, struct('Verbose', false));
results = runtests('test/TestRegisteredExtensions.m');
assertSuccess(results);
```
