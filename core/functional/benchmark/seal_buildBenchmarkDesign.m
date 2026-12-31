function [design, report] = seal_buildBenchmarkDesign(request)
%SEAL_BUILDBENCHMARKDESIGN Build Phase 5 data cases and algorithm runs.
%   DESIGN = SEAL_BUILDBENCHMARKDESIGN(CONFIG) expands the configured
%   single-factor sweeps over TruthRepeat x NoiseRepeat. Data-generating
%   seeds never depend on algorithm order or identity. Every algorithm run
%   for one DataCaseID therefore receives the same paired data.
%
%   For the default SNR sweep, all SNR levels within one TruthRepeat and
%   NoiseRepeat share the same standard sensor/background noise shape.
%   Different NoiseRepeat values always derive different seeds.
%   ForwardMismatchSeed is fixed for the complete benchmark; model-mismatch
%   sensitivity must be represented as an explicit condition.

    if nargin < 1
        request = struct();
    end
    config = seal_resolveSimulationBenchmarkConfig(request);
    masterSeed = config.Random.MasterSeed;
    forwardMismatchSeed = seal_deriveBenchmarkSeed( ...
        masterSeed, 'forward_mismatch', 'benchmark_model');

    dataTemplate = localDataCaseTemplate();
    dataCases = repmat(dataTemplate, 0, 1);
    caseIndex = 0;

    for truthRepeat = 1:config.Design.NumTruthRepeats
        for noiseRepeat = 1:config.Design.NumNoiseRepeats
            for sweepIndex = 1:numel(config.Design.SweepOrder)
                sweep = config.Design.SweepOrder{sweepIndex};
                levels = localSweepLevels(config.Design, sweep);
                for levelIndex = 1:numel(levels)
                    level = levels(levelIndex);
                    caseIndex = caseIndex + 1;
                    dataCases(caseIndex) = localBuildDataCase( ...
                        config, masterSeed, caseIndex, sweep, ...
                        level, truthRepeat, noiseRepeat, ...
                        forwardMismatchSeed);
                end
            end
        end
    end

    runTemplate = localAlgorithmRunTemplate();
    numberOfRuns = numel(dataCases) * numel(config.Algorithms);
    algorithmRuns = repmat(runTemplate, 1, numberOfRuns);
    runIndex = 0;
    for caseIndex = 1:numel(dataCases)
        dataCase = dataCases(caseIndex);
        for algorithmIndex = 1:numel(config.Algorithms)
            runIndex = runIndex + 1;
            algorithmSpec = config.Algorithms(algorithmIndex);
            algorithmID = algorithmSpec.ID;
            algorithmSeed = seal_deriveBenchmarkSeed( ...
                masterSeed, 'algorithm', dataCase.DataCaseID, ...
                algorithmID);
            metricSeed = seal_deriveBenchmarkSeed( ...
                masterSeed, 'metric', dataCase.PairBlockID);

            algorithmRuns(runIndex).RunIndex = runIndex;
            algorithmRuns(runIndex).RunID = sprintf( ...
                '%s__%s', dataCase.DataCaseID, ...
                localIdentifierToken(algorithmID));
            algorithmRuns(runIndex).DataCaseIndex = caseIndex;
            algorithmRuns(runIndex).DatasetID = dataCase.DatasetID;
            algorithmRuns(runIndex).DataCaseID = ...
                dataCase.DataCaseID;
            algorithmRuns(runIndex).PairBlockID = ...
                dataCase.PairBlockID;
            algorithmRuns(runIndex).DataPairingID = ...
                dataCase.DataPairingID;
            algorithmRuns(runIndex).AlgorithmID = algorithmID;
            algorithmRuns(runIndex).AlgorithmSeed = algorithmSeed;
            algorithmRuns(runIndex).MetricSeed = metricSeed;
            algorithmRuns(runIndex).TruthSeed = dataCase.TruthSeed;
            algorithmRuns(runIndex).ForwardMismatchSeed = ...
                dataCase.ForwardMismatchSeed;
            algorithmRuns(runIndex).SensorNoiseSeed = ...
                dataCase.SensorNoiseSeed;
            algorithmRuns(runIndex).BackgroundSeed = ...
                dataCase.BackgroundSeed;
            algorithmRuns(runIndex).BackgroundNoiseSeed = ...
                dataCase.BackgroundNoiseSeed;
            algorithmRuns(runIndex).AlgorithmSpec = algorithmSpec;
        end
    end

    design = struct();
    design.SchemaVersion = 'phase5-benchmark-design-v1';
    design.Config = config;
    design.Units = config.Units;
    design.ForwardMismatchSeed = forwardMismatchSeed;
    design.DataCases = dataCases;
    design.AlgorithmRuns = algorithmRuns;
    design.designTable = struct2table(dataCases);
    design.algorithmRuns = algorithmRuns;
    design.algorithmRunTable = struct2table(algorithmRuns);
    design.Pairing = struct( ...
        'AcrossAlgorithms', true, ...
        'TruthAndNoiseStratified', true, ...
        'PairNoiseShapeAcrossSNR', ...
            config.Design.PairNoiseShapeAcrossSNR);

    report = struct();
    report.SchemaVersion = 'phase5-benchmark-design-report-v1';
    report.NumDataCases = numel(dataCases);
    report.NumAlgorithmRuns = numel(algorithmRuns);
    report.NumAlgorithms = numel(config.Algorithms);
    report.NumTruthRepeats = config.Design.NumTruthRepeats;
    report.NumNoiseRepeats = config.Design.NumNoiseRepeats;
    report.ForwardMismatchSeed = forwardMismatchSeed;
    report.DataPairedAcrossAlgorithms = true;
    report.PairNoiseShapeAcrossSNR = ...
        config.Design.PairNoiseShapeAcrossSNR;
    report.Units = config.Units;
end


function dataCase = localBuildDataCase( ...
        config, masterSeed, caseIndex, sweep, level, ...
        truthRepeat, noiseRepeat, forwardMismatchSeed)
    design = config.Design;
    [levelToken, levelUnit] = localLevelToken(sweep, level);
    conditionID = sprintf('%s_%s', lower(sweep), levelToken);
    pairBlockID = sprintf( ...
        '%s_T%03d_N%03d', lower(sweep), ...
        truthRepeat, noiseRepeat);
    datasetID = sprintf( ...
        '%s_T%03d_N%03d', conditionID, ...
        truthRepeat, noiseRepeat);

    truthID = sprintf('truth_T%03d', truthRepeat);
    truthSeed = seal_deriveBenchmarkSeed( ...
        masterSeed, 'truth', truthRepeat);

    pairNoise = strcmp(sweep, 'SNR') && ...
        design.PairNoiseShapeAcrossSNR;
    if pairNoise
        noiseShapeID = pairBlockID;
    else
        noiseShapeID = datasetID;
    end

    sensorNoiseSeed = seal_deriveBenchmarkSeed( ...
        masterSeed, 'sensor_noise', noiseShapeID);
    backgroundNoiseSeed = seal_deriveBenchmarkSeed( ...
        masterSeed, 'background_noise', noiseShapeID);
    caseSeed = seal_deriveBenchmarkSeed( ...
        masterSeed, 'data_case', datasetID);

    sensorSNRDB = design.DefaultSensorSNRDB;
    sourceCount = design.DefaultSourceCount;
    patchAreaMM2 = design.DefaultPatchAreaMM2;
    switch sweep
        case 'SNR'
            sensorSNRDB = level;
        case 'SourceCount'
            sourceCount = level;
        case 'PatchArea'
            patchAreaMM2 = level;
        otherwise
            error('SEAL:BenchmarkDesign:UnsupportedSweep', ...
                'Unsupported sweep "%s".', sweep);
    end

    dataCase = localDataCaseTemplate();
    dataCase.CaseIndex = caseIndex;
    dataCase.TruthID = truthID;
    dataCase.PairBlockID = pairBlockID;
    dataCase.DatasetID = datasetID;
    dataCase.DataCaseID = datasetID;
    dataCase.DataPairingID = datasetID;
    dataCase.Sweep = sweep;
    dataCase.ConditionID = conditionID;
    dataCase.Level = level;
    dataCase.LevelUnit = levelUnit;
    dataCase.TruthRepeat = truthRepeat;
    dataCase.NoiseRepeat = noiseRepeat;
    dataCase.NoiseShapeID = noiseShapeID;
    dataCase.TargetSNRDB = sensorSNRDB;
    dataCase.SensorSNRDB = sensorSNRDB;
    dataCase.SourceCount = sourceCount;
    dataCase.PatchAreaMM2 = patchAreaMM2;
    dataCase.BackgroundSNRDB = design.BackgroundSNRDB;
    dataCase.TruthSeed = truthSeed;
    dataCase.ForwardMismatchSeed = forwardMismatchSeed;
    dataCase.SensorNoiseSeed = sensorNoiseSeed;
    dataCase.BackgroundSeed = backgroundNoiseSeed;
    dataCase.BackgroundNoiseSeed = backgroundNoiseSeed;
    dataCase.CaseSeed = caseSeed;
    dataCase.PatchAreaUnit = config.Units.PatchArea;
    dataCase.DecayDistanceUnit = config.Units.DecayDistance;
    dataCase.SNRUnit = config.Units.SNR;
end


function template = localDataCaseTemplate()
    template = struct( ...
        'CaseIndex', 0, ...
        'TruthID', '', ...
        'PairBlockID', '', ...
        'DatasetID', '', ...
        'DataCaseID', '', ...
        'DataPairingID', '', ...
        'Sweep', '', ...
        'ConditionID', '', ...
        'Level', NaN, ...
        'LevelUnit', '', ...
        'TruthRepeat', 0, ...
        'NoiseRepeat', 0, ...
        'NoiseShapeID', '', ...
        'TargetSNRDB', NaN, ...
        'SensorSNRDB', NaN, ...
        'SourceCount', 0, ...
        'PatchAreaMM2', NaN, ...
        'BackgroundSNRDB', NaN, ...
        'TruthSeed', NaN, ...
        'ForwardMismatchSeed', NaN, ...
        'SensorNoiseSeed', NaN, ...
        'BackgroundSeed', NaN, ...
        'BackgroundNoiseSeed', NaN, ...
        'CaseSeed', NaN, ...
        'PatchAreaUnit', '', ...
        'DecayDistanceUnit', '', ...
        'SNRUnit', '');
end


function template = localAlgorithmRunTemplate()
    template = struct( ...
        'RunIndex', 0, ...
        'RunID', '', ...
        'DataCaseIndex', 0, ...
        'DatasetID', '', ...
        'DataCaseID', '', ...
        'PairBlockID', '', ...
        'DataPairingID', '', ...
        'AlgorithmID', '', ...
        'AlgorithmSeed', NaN, ...
        'MetricSeed', NaN, ...
        'TruthSeed', NaN, ...
        'ForwardMismatchSeed', NaN, ...
        'SensorNoiseSeed', NaN, ...
        'BackgroundSeed', NaN, ...
        'BackgroundNoiseSeed', NaN, ...
        'AlgorithmSpec', struct());
end


function levels = localSweepLevels(design, sweep)
    switch sweep
        case 'SNR'
            levels = design.SensorSNRLevelsDB;
        case 'SourceCount'
            levels = design.SourceCountLevels;
        case 'PatchArea'
            levels = design.PatchAreaLevelsMM2;
        otherwise
            error('SEAL:BenchmarkDesign:UnsupportedSweep', ...
                'Unsupported sweep "%s".', sweep);
    end
end


function [token, unit] = localLevelToken(sweep, level)
    numericToken = sprintf('%.15g', level);
    numericToken = strrep(numericToken, '-', 'm');
    numericToken = strrep(numericToken, '+', '');
    numericToken = strrep(numericToken, '.', 'p');

    switch sweep
        case 'SNR'
            token = sprintf('snr_%sdB', numericToken);
            unit = 'dB';
        case 'SourceCount'
            token = sprintf('sources_%s', numericToken);
            unit = 'count';
        case 'PatchArea'
            token = sprintf('patch_%smm2', numericToken);
            unit = 'mm^2';
        otherwise
            error('SEAL:BenchmarkDesign:UnsupportedSweep', ...
                'Unsupported sweep "%s".', sweep);
    end
end


function token = localIdentifierToken(identifier)
    token = lower(regexprep(identifier, '[^A-Za-z0-9]+', '_'));
    token = regexprep(token, '^_+|_+$', '');
    if isempty(token)
        error('SEAL:BenchmarkDesign:InvalidAlgorithmID', ...
            'Algorithm ID must contain an alphanumeric character.');
    end
end
