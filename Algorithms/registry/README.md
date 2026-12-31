# Registry V2

This release ships MATLAB P-code for all bundled Algorithms functions, including the 41 registry definitions. The source filenames below describe the developer workflow. Use the public catalog and spec functions to inspect the installed definitions. Keep edits in the source tree and rebuild before distribution.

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

The GUI view is derived from each spec by `seal_getAlgorithmRegistry`. The 41 registered IDs include the ten native methods below under Sparse and Bayesian Methods. `seal_getValidatedExtensionCatalog` is a compatibility view of these same specs. `seal_runValidatedExtension` still accepts the original positional calls.

## Native method inputs

Supply the fields in the table alongside `Data` and `Leadfield` in the `seal_runAlgorithm` context. Set `NumOrientations` to match the leadfield. Omit `NoiseCovariance` to use the native empty default in direct runner calls. GUI and batch execution apply the selected sensor preprocessing policy first. Vector, matrix and other advanced options are available through the parameter struct, including options hidden in the GUI. The two solvers with an `opts` argument receive the resolved options as one struct.

| ID | Required resources and orientation |
| --- | --- |
| MSWavelet_v43 | Fixed orientation. SourceSpaceInfo with Vertices and Faces or VertConn. |
| MSWavelet_v52 | SourceSpaceInfo with geometry. Use vertex-major Cartesian XYZ columns with 3 orientations, or set context.Leadfield to {L_n,L_t1,L_t2} with 1 signed output per vertex. |
| multiscale_esi | SourceSpaceInfo.VertConn. Supports 1 or 3 orientations. |
| GBF_SourceImaging | Basis, Eigenvalues. Basis rows correspond to leadfield columns. |
| GBF_SourceImaging_MultiRegion | RegionModels struct array with K, Basis and Eigenvalues per region. The concatenation [RegionModels.K] defines the leadfield and source order. A separate Leadfield is optional in the runner and must match when supplied. |
| LBO_StructuredARD | Basis, Eigenvalues. Each reference eigenvalue must be strictly between 0 and 1. |
| EB_GlobalCoarseLocal_Stage1 | Fixed orientation. Supply SourceSpaceInfo with cortical geometry. |
| VB_LBO_NonstationaryCov | Fixed orientation. Phi, Eigenvalues and SourceSpaceInfo. |
| VB_LBO_VisibilityCov | Fixed orientation. Phi, Eigenvalues and SourceSpaceInfo. Include VertConn unless supplying LocalMasks. |
| lbo_esi | SourceSpaceInfo with Vertices and Faces, or VertConn. Supports 1 or 3 orientations. For a covariance fit use a square Data matrix, InputIsCovariance=true and EffectiveSamples. This mode returns SolverInfo and an empty RawSource. |

In the GUI, **Load inputs (.mat)** reads the named variables `Basis` and `Eigenvalues`, `Phi` and `Eigenvalues`, or `RegionModels` for the five methods requiring external resources. The supplied basis and region order must match the active leadfield. No spectrum is synthesized or rescaled by the registry. In batch tasks put these resources in `Parameters`. For Monte Carlo use `cfg.algorithmOptions.ByAlgorithm.(id)` with resources matching the trial model. Existing experiment presets keep their algorithm selections.

```matlab
seal_setupValidatedAlgorithmLibrary();
ctx = struct('Data', Y, 'Leadfield', L, 'NumOrientations', 1, ...
    'Basis', basis, 'Eigenvalues', mu);
out = seal_runAlgorithm('GBF_SourceImaging', ctx, struct('Verbose', false));
results = runtests('test/TestRegisteredExtensions.m');
assertSuccess(results);
```
