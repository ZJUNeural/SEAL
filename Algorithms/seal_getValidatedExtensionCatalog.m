function extensions = seal_getValidatedExtensionCatalog()
% Compatibility view of registered solvers with native positional interfaces.
catalog = seal_getAlgorithmCatalog();
extensions = struct('ID',{},'Solver',{},'Family',{},'PositionalInputs',{}, ...
    'OrientationModel',{},'RegistryStatus',{},'Path',{});
for spec = catalog.Algorithms
    ex = spec.Execution;
    if ~spec.Enabled || ~isfield(ex,'NativeInputs'), continue; end
    extensions(end+1) = struct('ID',spec.ID,'Solver',ex.Solver, ...
        'Family',ex.NativeFamily,'PositionalInputs',{ex.NativeInputs}, ...
        'OrientationModel',ex.OrientationModel,'RegistryStatus','Registered', ...
        'Path',which(ex.Solver)); %#ok<AGROW>
end
end
