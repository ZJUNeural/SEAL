%RUN_SINGLE_FACTOR_SIMULATION_ESI_BATCH
% Reproducible Phase 5 simulation benchmark entry point.
%
% The scientific implementation is provided by
% seal_runSimulationBenchmark. This script only applies optional
% environment-variable overrides and selects a timestamped output folder.
%
% Supported environment variables:
%   SEAL_BATCH_QUICK=1
%       1 truth repeat x 2 independent noise repeats, two levels per sweep,
%       shorter signals, and no individual source-matrix files.
%   SEAL_BATCH_ALGORITHMS=sLORETA,LCMV
%       Comma-separated canonical IDs or registered aliases.
%   SEAL_BATCH_NUM_TRUTH=<positive integer>
%   SEAL_BATCH_NUM_NOISE=<positive integer>
%   SEAL_BATCH_NUM_REPEATS=<positive integer>
%       Backward-compatible alias for SEAL_BATCH_NUM_TRUTH.
%   SEAL_BATCH_SAVE_INDIVIDUAL=1
%       Save each simulation and reconstructed source matrix.

clear;
clc;

repositoryRoot = fileparts(fileparts(mfilename('fullpath')));
addpath(genpath(fullfile(repositoryRoot, 'Algorithms')));
addpath(genpath(fullfile(repositoryRoot, 'core')));
addpath(genpath(fullfile(repositoryRoot, 'utilities')));
addpath(genpath(fullfile(repositoryRoot, 'external')));

benchmarkConfig = seal_defaultSimulationBenchmarkConfig();
runStamp = char(datetime('now', 'Format', 'yyyyMMdd_HHmmss_SSS'));
benchmarkConfig.Output.Root = fullfile( ...
    repositoryRoot, 'test', 'simulation_benchmark_phase5', runStamp);

if strcmpi(strtrim(getenv('SEAL_BATCH_QUICK')), '1')
    benchmarkConfig.Design.NumTruthRepeats = 1;
    benchmarkConfig.Design.NumNoiseRepeats = 2;
    benchmarkConfig.Design.SensorSNRLevelsDB = [-5, 10];
    benchmarkConfig.Design.SourceCountLevels = [1, 2];
    benchmarkConfig.Design.PatchAreaLevelsMM2 = [100, 500];
    benchmarkConfig.Simulation.SamplingRate = 250;
    benchmarkConfig.Simulation.TimeRange = [-0.2, 0.8];
    benchmarkConfig.Output.SaveIndividualResults = false;
    benchmarkConfig.Output.CheckpointEvery = 2;
end

truthOverride = localPositiveIntegerEnvironment( ...
    'SEAL_BATCH_NUM_TRUTH');
if isempty(truthOverride)
    truthOverride = localPositiveIntegerEnvironment( ...
        'SEAL_BATCH_NUM_REPEATS');
end
if ~isempty(truthOverride)
    benchmarkConfig.Design.NumTruthRepeats = truthOverride;
end

noiseOverride = localPositiveIntegerEnvironment( ...
    'SEAL_BATCH_NUM_NOISE');
if ~isempty(noiseOverride)
    benchmarkConfig.Design.NumNoiseRepeats = noiseOverride;
end

if strcmpi(strtrim(getenv('SEAL_BATCH_SAVE_INDIVIDUAL')), '1')
    benchmarkConfig.Output.SaveIndividualResults = true;
end

requestedAlgorithms = strtrim(getenv('SEAL_BATCH_ALGORITHMS'));
if ~isempty(requestedAlgorithms)
    identifiers = strtrim(strsplit(requestedAlgorithms, ','));
    identifiers = identifiers(~cellfun(@isempty, identifiers));
    if isempty(identifiers)
        error('SEAL:BenchmarkScript:EmptyAlgorithmList', ...
            'SEAL_BATCH_ALGORITHMS did not contain an algorithm ID.');
    end
    algorithmSpecs = repmat(struct( ...
        'ID', '', ...
        'ParameterOverrides', struct(), ...
        'ExecutionPolicy', struct()), 1, numel(identifiers));
    defaults = benchmarkConfig.Algorithms;
    for index = 1:numel(identifiers)
        canonicalID = seal_normalizeAlgorithmID(identifiers{index});
        defaultMatch = find(strcmpi( ...
            {defaults.ID}, canonicalID), 1, 'first');
        if isempty(defaultMatch)
            algorithmSpecs(index).ID = canonicalID;
            algorithmSpecs(index).ParameterOverrides = struct();
            algorithmSpecs(index).ExecutionPolicy = struct( ...
                'Profile', 'canonical', ...
                'NoiseStrategy', 'brainstorm');
        else
            algorithmSpecs(index) = defaults(defaultMatch);
        end
    end
    benchmarkConfig.Algorithms = algorithmSpecs;
end

benchmarkResult = seal_runSimulationBenchmark(benchmarkConfig);
fprintf('\nPhase 5 benchmark completed.\n');
fprintf('Run table: %s\n', ...
    benchmarkResult.CheckpointReport.RunCSV);
fprintf('Metric table: %s\n', ...
    benchmarkResult.CheckpointReport.MetricCSV);
fprintf('Robust summary: %s\n', ...
    benchmarkResult.CheckpointReport.SummaryCSV);


function value = localPositiveIntegerEnvironment(name)
    textValue = strtrim(getenv(name));
    if isempty(textValue)
        value = [];
        return;
    end
    value = str2double(textValue);
    if ~(isfinite(value) && value >= 1 && value == fix(value))
        error('SEAL:BenchmarkScript:InvalidEnvironmentValue', ...
            '%s must be a positive integer.', name);
    end
end
