function guard = seal_mc_setup(cfg, stage)
%SEAL_MC_SETUP Scope the generators, metrics and Registry V2 to one call.
% Keep the returned guard in scope for the duration of the computation.
root = cfg.paths.sealRoot;
if ~isfolder(root)
    local = seal_mc_default_config();
    root = local.paths.sealRoot;
end
solvers = fullfile(root,'Algorithms');
runner = fullfile(root,'core','functional','algorithm_execution');
parts = {fullfile(root,'DataGeneration'),fullfile(root,'Validation','Metrics'),solvers,runner};
if nargin > 1
    switch stage
        case 'generation', parts = parts(1);
        case 'evaluation', parts = parts(2);
        case 'solver', parts = parts(3:4);
    end
end
for k = 1:numel(parts)
    if ~isfolder(parts{k}), error('seal_mc:MissingPath','Missing directory: %s',parts{k}); end
end
before = path;
guard = onCleanup(@() path(before));
useRegistry = any(strcmp(parts,solvers));
if useRegistry
    if ~strcmpi(cfg.paths.algorithmRoot,solvers)
        error('seal_mc:SolverPath','Use the Registry V2 in %s.',solvers);
    end
    parts{strcmp(parts,solvers)} = genpath(solvers);
end
addpath(parts{:},'-begin');
if useRegistry
    assert(strcmpi(which('seal_getAlgorithmCatalog'),fullfile(solvers,'seal_getAlgorithmCatalog.m')) && ...
        strcmpi(which('seal_runAlgorithm'),fullfile(runner,'seal_runAlgorithm.m')), ...
        'seal_mc:SolverPath','Unexpected Registry V2 or execution code on path.');
end
metrics = fullfile(root,'Validation','Metrics');
if any(strcmp(parts,metrics))
    for entry = {'seal_evaluate_spatial_metrics','calculate_emd_sinkhorn'}
        name = entry{1};
        assert(strcmpi(which(name),fullfile(metrics,[name '.m'])), ...
            'seal_mc:MetricPath','Unexpected metric on path: %s',which(name));
    end
end
if any(strcmp(parts,fullfile(root,'DataGeneration')))
    for entry = {'source_activity','sensor_activity','sensor_noise','waveform'}
        name = ['seal_generate_' entry{1}];
        assert(strcmpi(which(name),fullfile(root,'DataGeneration',[name '.m'])), ...
            'seal_mc:GeneratorPath','Unexpected generator on path: %s',which(name));
    end
end
end
