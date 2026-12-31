function [config, report] = seal_resolveSimulationBenchmarkConfig(request)
%SEAL_RESOLVESIMULATIONBENCHMARKCONFIG Resolve and validate Phase 5 config.
%   CONFIG = SEAL_RESOLVESIMULATIONBENCHMARKCONFIG(REQUEST) merges a
%   partial scalar REQUEST struct with documented defaults, rejects unknown
%   fields, canonicalizes algorithm IDs through the registry, and resolves
%   an independent execution policy for every algorithm run specification.

    defaults = seal_defaultSimulationBenchmarkConfig();
    if nargin < 1 || isempty(request)
        request = struct();
    end
    if ~(isstruct(request) && isscalar(request))
        error('SEAL:BenchmarkConfig:InvalidRequest', ...
            'Benchmark configuration must be one scalar struct.');
    end

    providedFields = fieldnames(request);
    config = localMergeKnownStruct(defaults, request, 'config');
    config = localValidateConfig(config);

    report = struct();
    report.SchemaVersion = 'phase5-benchmark-config-report-v2';
    report.ConfigSchemaVersion = config.SchemaVersion;
    report.ProvidedTopLevelFields = reshape(providedFields, 1, []);
    defaultNames = fieldnames(defaults);
    providedCanonical = cell(size(providedFields));
    for index = 1:numel(providedFields)
        match = find(strcmpi(providedFields{index}, defaultNames), ...
            1, 'first');
        providedCanonical{index} = defaultNames{match};
    end
    report.DefaultedTopLevelFields = reshape(setdiff( ...
        defaultNames, providedCanonical, 'stable'), 1, []);
    report.NumAlgorithms = numel(config.Algorithms);
    report.NumTruthRepeats = config.Design.NumTruthRepeats;
    report.NumNoiseRepeats = config.Design.NumNoiseRepeats;
    report.Units = config.Units;
    report.MismatchMethod = config.Models.MismatchMethod;
    report.RelativeMismatch = config.Models.RelativeMismatch;
    report.EMDContract = struct( ...
        'SolverPolicy', config.Evaluation.EMDSolverPolicy, ...
        'RegularizationMM', ...
            config.Evaluation.EMDRegularizationMM, ...
        'MaxIterations', config.Evaluation.EMDMaxIter, ...
        'Tolerance', config.Evaluation.EMDTolerance, ...
        'ExactMaxSources', ...
            config.Evaluation.EMDExactMaxSources, ...
        'SourceSelection', ...
            config.Evaluation.EMDSourceSelection, ...
        'MaxSources', config.Evaluation.EMDMaxSources);
    report.OutputRoot = config.Output.Root;
end


function merged = localMergeKnownStruct(defaults, request, pathName)
    if ~(isstruct(request) && isscalar(request))
        error('SEAL:BenchmarkConfig:InvalidStruct', ...
            '%s must be one scalar struct.', pathName);
    end

    merged = defaults;
    defaultNames = fieldnames(defaults);
    requestNames = fieldnames(request);
    for index = 1:numel(requestNames)
        matches = find(strcmpi(requestNames{index}, defaultNames));
        if isempty(matches)
            error('SEAL:BenchmarkConfig:UnknownField', ...
                'Unknown benchmark configuration field "%s.%s".', ...
                pathName, requestNames{index});
        end
        if numel(matches) ~= 1
            error('SEAL:BenchmarkConfig:AmbiguousField', ...
                'Ambiguous benchmark configuration field "%s.%s".', ...
                pathName, requestNames{index});
        end

        canonicalName = defaultNames{matches};
        requestedValue = request.(requestNames{index});
        defaultValue = defaults.(canonicalName);
        shouldMerge = isstruct(defaultValue) && isscalar(defaultValue) && ...
            isstruct(requestedValue) && isscalar(requestedValue) && ...
            ~strcmp(canonicalName, 'Algorithms');
        if shouldMerge
            merged.(canonicalName) = localMergeKnownStruct( ...
                defaultValue, requestedValue, ...
                sprintf('%s.%s', pathName, canonicalName));
        else
            merged.(canonicalName) = requestedValue;
        end
    end
end


function config = localValidateConfig(config)
    expectedSchema = 'phase5-simulation-benchmark-config-v2';
    config.SchemaVersion = localText( ...
        config.SchemaVersion, 'SchemaVersion');
    if ~strcmp(config.SchemaVersion, expectedSchema)
        error('SEAL:BenchmarkConfig:UnsupportedSchemaVersion', ...
            'SchemaVersion must be "%s".', expectedSchema);
    end

    config.Units = localValidateUnits(config.Units);
    config.Random = localValidateRandom(config.Random);
    config.Models = localValidateModels(config.Models);
    config.Simulation = localValidateSimulation(config.Simulation);
    config.Design = localValidateDesign(config.Design);
    config.Algorithms = localValidateAlgorithmSpecs(config.Algorithms);
    config.Evaluation = localValidateEvaluation(config.Evaluation);
    config.Output = localValidateOutput(config.Output);

    config = orderfields(config, {
        'SchemaVersion'
        'Units'
        'Random'
        'Models'
        'Simulation'
        'Design'
        'Algorithms'
        'Evaluation'
        'Output'
        });
end


function units = localValidateUnits(units)
    units.PatchArea = localText(units.PatchArea, 'Units.PatchArea');
    units.DecayDistance = localText( ...
        units.DecayDistance, 'Units.DecayDistance');
    units.SNR = localText(units.SNR, 'Units.SNR');
    units.EMDRegularization = localText( ...
        units.EMDRegularization, ...
        'Units.EMDRegularization');

    if ~strcmp(units.PatchArea, 'mm^2')
        error('SEAL:BenchmarkConfig:UnsupportedUnit', ...
            'Units.PatchArea must be "mm^2".');
    end
    if ~strcmp(units.DecayDistance, 'mm')
        error('SEAL:BenchmarkConfig:UnsupportedUnit', ...
            'Units.DecayDistance must be "mm".');
    end
    if ~strcmp(units.SNR, 'dB')
        error('SEAL:BenchmarkConfig:UnsupportedUnit', ...
            'Units.SNR must be "dB".');
    end
    if ~strcmp(units.EMDRegularization, 'mm')
        error('SEAL:BenchmarkConfig:UnsupportedUnit', ...
            'Units.EMDRegularization must be "mm".');
    end

    units = orderfields(units, {
        'PatchArea'
        'DecayDistance'
        'SNR'
        'EMDRegularization'
        });
end


function random = localValidateRandom(random)
    random.MasterSeed = localInteger( ...
        random.MasterSeed, 'Random.MasterSeed', 0, 2147483646);
    random.Generator = lower(localText( ...
        random.Generator, 'Random.Generator'));
    if ~strcmp(random.Generator, 'twister')
        error('SEAL:BenchmarkConfig:UnsupportedGenerator', ...
            'Random.Generator must be "twister" in Phase 5.');
    end

    random.SeedDerivationVersion = localText( ...
        random.SeedDerivationVersion, ...
        'Random.SeedDerivationVersion');
    if ~strcmp(random.SeedDerivationVersion, 'phase5-fnv1a32-v1')
        error('SEAL:BenchmarkConfig:UnsupportedSeedDerivation', ...
            ['Random.SeedDerivationVersion must be ' ...
             '"phase5-fnv1a32-v1".']);
    end

    random = orderfields(random, {
        'MasterSeed'
        'Generator'
        'SeedDerivationVersion'
        });
end


function models = localValidateModels(models)
    models.SimulationModelFile = localExistingFile( ...
        models.SimulationModelFile, ...
        'Models.SimulationModelFile');
    models.InverseModelFile = localOptionalText( ...
        models.InverseModelFile, 'Models.InverseModelFile');
    models.CortexFile = localExistingFile( ...
        models.CortexFile, 'Models.CortexFile');
    models.MismatchMethod = lower(localText( ...
        models.MismatchMethod, 'Models.MismatchMethod'));
    if ~any(strcmp(models.MismatchMethod, ...
            {'provided', 'sensor_gain'}))
        error('SEAL:BenchmarkConfig:UnsupportedMismatchMethod', ...
            ['Models.MismatchMethod must be "provided" or ' ...
             '"sensor_gain".']);
    end

    models.RelativeMismatch = localNonnegativeScalar( ...
        models.RelativeMismatch, 'Models.RelativeMismatch');
    models.RequireDistinct = localLogical( ...
        models.RequireDistinct, 'Models.RequireDistinct');
    models.ReferenceMode = lower(localText( ...
        models.ReferenceMode, 'Models.ReferenceMode'));
    if ~any(strcmp(models.ReferenceMode, ...
            {'auto', 'average', 'none', 'unknown'}))
        error('SEAL:BenchmarkConfig:UnsupportedReferenceMode', ...
            ['Models.ReferenceMode must be auto, average, none, ' ...
             'or unknown.']);
    end

    models.TargetOrientation = lower(localText( ...
        models.TargetOrientation, 'Models.TargetOrientation'));
    if ~any(strcmp(models.TargetOrientation, ...
            {'auto', 'fixed', 'free'}))
        error('SEAL:BenchmarkConfig:UnsupportedTargetOrientation', ...
            ['Models.TargetOrientation must be auto, fixed, ' ...
             'or free.']);
    end
    models.CoordinateUnit = lower(localText( ...
        models.CoordinateUnit, 'Models.CoordinateUnit'));
    if ~any(strcmp(models.CoordinateUnit, {'m', 'cm', 'mm'}))
        error('SEAL:BenchmarkConfig:UnsupportedCoordinateUnit', ...
            'Models.CoordinateUnit must be m, cm, or mm.');
    end
    models.StrictCorrespondence = localLogical( ...
        models.StrictCorrespondence, ...
        'Models.StrictCorrespondence');

    if strcmp(models.MismatchMethod, 'provided')
        if isempty(models.InverseModelFile)
            error('SEAL:BenchmarkConfig:MissingInverseModel', ...
                ['Models.InverseModelFile is required when ' ...
                 'MismatchMethod is "provided".']);
        end
        models.InverseModelFile = localExistingFile( ...
            models.InverseModelFile, ...
            'Models.InverseModelFile');
    elseif models.RequireDistinct && models.RelativeMismatch <= 0
        error('SEAL:BenchmarkConfig:ZeroModelMismatch', ...
            ['RelativeMismatch must be positive when sensor_gain ' ...
             'and RequireDistinct are selected.']);
    end

    models = orderfields(models, {
        'SimulationModelFile'
        'InverseModelFile'
        'CortexFile'
        'MismatchMethod'
        'RelativeMismatch'
        'RequireDistinct'
        'ReferenceMode'
        'TargetOrientation'
        'CoordinateUnit'
        'StrictCorrespondence'
        });
end


function simulation = localValidateSimulation(simulation)
    simulation.SamplingRate = localPositiveScalar( ...
        simulation.SamplingRate, 'Simulation.SamplingRate');
    timeRange = simulation.TimeRange;
    if ~(isnumeric(timeRange) && isreal(timeRange) && ...
            numel(timeRange) == 2 && all(isfinite(timeRange(:))) && ...
            timeRange(2) > timeRange(1))
        error('SEAL:BenchmarkConfig:InvalidTimeRange', ...
            ['Simulation.TimeRange must contain two finite increasing ' ...
             'time points in seconds.']);
    end
    simulation.TimeRange = reshape(double(timeRange), 1, 2);
    simulation.ERPLatencyS = localFiniteScalar( ...
        simulation.ERPLatencyS, 'Simulation.ERPLatencyS');
    if simulation.ERPLatencyS < simulation.TimeRange(1) || ...
            simulation.ERPLatencyS > simulation.TimeRange(2)
        error('SEAL:BenchmarkConfig:InvalidERPLatency', ...
            'Simulation.ERPLatencyS must lie within TimeRange.');
    end
    simulation.ERPWidthS = localPositiveScalar( ...
        simulation.ERPWidthS, 'Simulation.ERPWidthS');
    simulation.ERPAmplitudeNAm = localPositiveScalar( ...
        simulation.ERPAmplitudeNAm, ...
        'Simulation.ERPAmplitudeNAm');
    simulation.DecayModel = lower(localText( ...
        simulation.DecayModel, 'Simulation.DecayModel'));
    if ~any(strcmp(simulation.DecayModel, ...
            {'gaussian', 'linear', 'flat', 'exponential'}))
        error('SEAL:BenchmarkConfig:UnsupportedDecayModel', ...
            ['Simulation.DecayModel must be gaussian, linear, flat, ' ...
             'or exponential.']);
    end
    simulation.PowerDecayPercent = localBoundedScalar( ...
        simulation.PowerDecayPercent, ...
        'Simulation.PowerDecayPercent', 0, 100, false, true);
    simulation.NoiseCovarianceMode = lower(localText( ...
        simulation.NoiseCovarianceMode, ...
        'Simulation.NoiseCovarianceMode'));
    if ~any(strcmp(simulation.NoiseCovarianceMode, ...
            {'oracle_total_noise', 'baseline', 'identity'}))
        error('SEAL:BenchmarkConfig:UnsupportedNoiseCovarianceMode', ...
            ['Simulation.NoiseCovarianceMode must be ' ...
             'oracle_total_noise, baseline, or identity.']);
    end

    simulation = orderfields(simulation, {
        'SamplingRate'
        'TimeRange'
        'ERPLatencyS'
        'ERPWidthS'
        'ERPAmplitudeNAm'
        'DecayModel'
        'PowerDecayPercent'
        'NoiseCovarianceMode'
        });
end


function design = localValidateDesign(design)
    design.SweepOrder = localSweepOrder(design.SweepOrder);
    design.SensorSNRLevelsDB = localNumericVector( ...
        design.SensorSNRLevelsDB, ...
        'Design.SensorSNRLevelsDB', false, false);
    design.SourceCountLevels = localNumericVector( ...
        design.SourceCountLevels, ...
        'Design.SourceCountLevels', true, true);
    design.PatchAreaLevelsMM2 = localNumericVector( ...
        design.PatchAreaLevelsMM2, ...
        'Design.PatchAreaLevelsMM2', true, false);

    design.DefaultSensorSNRDB = localFiniteScalar( ...
        design.DefaultSensorSNRDB, ...
        'Design.DefaultSensorSNRDB');
    design.DefaultSourceCount = localInteger( ...
        design.DefaultSourceCount, ...
        'Design.DefaultSourceCount', 1, Inf);
    design.DefaultPatchAreaMM2 = localPositiveScalar( ...
        design.DefaultPatchAreaMM2, ...
        'Design.DefaultPatchAreaMM2');
    design.BackgroundSNRDB = localFiniteScalar( ...
        design.BackgroundSNRDB, 'Design.BackgroundSNRDB');
    design.NumTruthRepeats = localInteger( ...
        design.NumTruthRepeats, ...
        'Design.NumTruthRepeats', 1, Inf);
    design.NumNoiseRepeats = localInteger( ...
        design.NumNoiseRepeats, ...
        'Design.NumNoiseRepeats', 1, Inf);
    design.PairNoiseShapeAcrossSNR = localLogical( ...
        design.PairNoiseShapeAcrossSNR, ...
        'Design.PairNoiseShapeAcrossSNR');
    design.MinimumSeedDistanceMM = localNonnegativeScalar( ...
        design.MinimumSeedDistanceMM, ...
        'Design.MinimumSeedDistanceMM');
    design.AllowPatchOverlap = localLogical( ...
        design.AllowPatchOverlap, ...
        'Design.AllowPatchOverlap');

    design = orderfields(design, {
        'SweepOrder'
        'SensorSNRLevelsDB'
        'SourceCountLevels'
        'PatchAreaLevelsMM2'
        'DefaultSensorSNRDB'
        'DefaultSourceCount'
        'DefaultPatchAreaMM2'
        'BackgroundSNRDB'
        'NumTruthRepeats'
        'NumNoiseRepeats'
        'PairNoiseShapeAcrossSNR'
        'MinimumSeedDistanceMM'
        'AllowPatchOverlap'
        });
end


function algorithms = localValidateAlgorithmSpecs(algorithms)
    if ~isstruct(algorithms) || isempty(algorithms) || ~isvector(algorithms)
        error('SEAL:BenchmarkConfig:InvalidAlgorithms', ...
            'Algorithms must be a nonempty struct vector.');
    end

    allowedFields = {'ID', 'ParameterOverrides', 'ExecutionPolicy'};
    inputFields = fieldnames(algorithms);
    for fieldIndex = 1:numel(inputFields)
        if ~any(strcmpi(inputFields{fieldIndex}, allowedFields))
            error('SEAL:BenchmarkConfig:UnknownAlgorithmField', ...
                'Unknown algorithm-run field "%s".', ...
                inputFields{fieldIndex});
        end
    end

    template = struct( ...
        'ID', '', ...
        'ParameterOverrides', struct(), ...
        'ExecutionPolicy', struct());
    normalized = repmat(template, 1, numel(algorithms));
    canonicalIDs = cell(1, numel(algorithms));

    for index = 1:numel(algorithms)
        identifier = localAlgorithmField( ...
            algorithms(index), 'ID', '', true);
        identifier = localText( ...
            identifier, sprintf('Algorithms(%d).ID', index));
        registrySpec = seal_getAlgorithmSpec(identifier);
        canonicalIDs{index} = registrySpec.ID;

        overrides = localAlgorithmField( ...
            algorithms(index), ...
            'ParameterOverrides', struct(), false);
        if ~(isstruct(overrides) && isscalar(overrides))
            error('SEAL:BenchmarkConfig:InvalidParameterOverrides', ...
                ['Algorithms(%d).ParameterOverrides must be one ' ...
                 'scalar struct.'], index);
        end
        seal_resolveAlgorithmParameters( ...
            registrySpec, overrides, ...
            'UnknownParameterPolicy', 'error');

        policyRequest = localAlgorithmField( ...
            algorithms(index), 'ExecutionPolicy', ...
            struct('Profile', 'canonical'), false);
        if isempty(policyRequest)
            policyRequest = struct('Profile', 'canonical');
        end
        policy = seal_resolveExecutionPolicy(policyRequest);

        normalized(index).ID = registrySpec.ID;
        normalized(index).ParameterOverrides = overrides;
        normalized(index).ExecutionPolicy = policy;
    end

    lowerIDs = cellfun(@lower, canonicalIDs, ...
        'UniformOutput', false);
    if numel(unique(lowerIDs)) ~= numel(canonicalIDs)
        error('SEAL:BenchmarkConfig:DuplicateAlgorithm', ...
            'Algorithms must contain each canonical algorithm ID once.');
    end
    algorithms = normalized;
end


function evaluation = localValidateEvaluation(evaluation)
    evaluation.MetricsToCompute = localMetricList( ...
        evaluation.MetricsToCompute);

    threshold = evaluation.ThresholdBinary;
    if isstring(threshold)
        if ~isscalar(threshold)
            error('SEAL:BenchmarkConfig:InvalidThreshold', ...
                'Evaluation.ThresholdBinary must be scalar.');
        end
        threshold = char(threshold);
    end
    if ischar(threshold)
        threshold = lower(strtrim(threshold));
        if ~strcmp(threshold, 'otsu')
            error('SEAL:BenchmarkConfig:InvalidThreshold', ...
                ['Text Evaluation.ThresholdBinary must be ' ...
                 '"otsu".']);
        end
    elseif isnumeric(threshold) && isreal(threshold) && ...
            isscalar(threshold) && isfinite(threshold) && threshold >= 0
        threshold = double(threshold);
    else
        error('SEAL:BenchmarkConfig:InvalidThreshold', ...
            ['Evaluation.ThresholdBinary must be a nonnegative ' ...
             'finite scalar or "otsu".']);
    end
    evaluation.ThresholdBinary = threshold;

    evaluation.DistanceType = lower(localText( ...
        evaluation.DistanceType, 'Evaluation.DistanceType'));
    if ~any(strcmp(evaluation.DistanceType, ...
            {'euclidean', 'geodesic'}))
        error('SEAL:BenchmarkConfig:UnsupportedDistanceType', ...
            ['Evaluation.DistanceType must be euclidean ' ...
             'or geodesic.']);
    end

    evaluation.EMDSolverPolicy = lower(localText( ...
        evaluation.EMDSolverPolicy, ...
        'Evaluation.EMDSolverPolicy'));
    if ~any(strcmp(evaluation.EMDSolverPolicy, ...
            {'auto', 'exact', 'sinkhorn'}))
        error('SEAL:BenchmarkConfig:UnsupportedEMDSolverPolicy', ...
            ['Evaluation.EMDSolverPolicy must be auto, exact, ' ...
             'or sinkhorn.']);
    end

    evaluation.EMDRegularizationMM = localPositiveScalar( ...
        evaluation.EMDRegularizationMM, ...
        'Evaluation.EMDRegularizationMM');
    evaluation.EMDMaxIter = localInteger( ...
        evaluation.EMDMaxIter, ...
        'Evaluation.EMDMaxIter', 1, Inf);
    evaluation.EMDTolerance = localPositiveScalar( ...
        evaluation.EMDTolerance, ...
        'Evaluation.EMDTolerance');
    evaluation.EMDExactMaxSources = localInteger( ...
        evaluation.EMDExactMaxSources, ...
        'Evaluation.EMDExactMaxSources', 1, Inf);
    evaluation.EMDSourceSelection = lower(localText( ...
        evaluation.EMDSourceSelection, ...
        'Evaluation.EMDSourceSelection'));
    if ~strcmp(evaluation.EMDSourceSelection, ...
            'estimated_topk_plus_truth_union')
        error('SEAL:BenchmarkConfig:UnsupportedEMDSourceSelection', ...
            ['Evaluation.EMDSourceSelection must be ' ...
             'estimated_topk_plus_truth_union.']);
    end

    maxSources = evaluation.EMDMaxSources;
    validMaximum = isnumeric(maxSources) && isreal(maxSources) && ...
        isscalar(maxSources) && ...
        ((isfinite(maxSources) && maxSources >= 1 && ...
        maxSources == fix(maxSources)) || ...
        (isinf(maxSources) && maxSources > 0));
    if ~validMaximum
        error('SEAL:BenchmarkConfig:InvalidEMDMaxSources', ...
            ['Evaluation.EMDMaxSources must be a positive integer ' ...
             'or Inf.']);
    end
    evaluation.EMDMaxSources = double(maxSources);

    evaluation = orderfields(evaluation, {
        'MetricsToCompute'
        'ThresholdBinary'
        'DistanceType'
        'EMDSolverPolicy'
        'EMDRegularizationMM'
        'EMDMaxIter'
        'EMDTolerance'
        'EMDExactMaxSources'
        'EMDSourceSelection'
        'EMDMaxSources'
        });
end


function output = localValidateOutput(output)
    output.Root = localText(output.Root, 'Output.Root');
    output.SaveIndividualResults = localLogical( ...
        output.SaveIndividualResults, ...
        'Output.SaveIndividualResults');
    output.CheckpointEvery = localInteger( ...
        output.CheckpointEvery, ...
        'Output.CheckpointEvery', 1, Inf);
    output = orderfields(output, {
        'Root'
        'SaveIndividualResults'
        'CheckpointEvery'
        });
end


function metrics = localMetricList(value)
    if ischar(value)
        value = {value};
    elseif isstring(value)
        value = cellstr(value);
    end
    if ~(iscell(value) && ~isempty(value))
        error('SEAL:BenchmarkConfig:InvalidMetrics', ...
            'Evaluation.MetricsToCompute must be nonempty text values.');
    end

    supported = {
        'SeedDLE'
        'DLE'
        'SD'
        'EMD'
        'ROC_AUC'
        'PR_AUC'
        'F1'
        'Precision'
        'Recall'
        'APrime'
        'MSE'
        'NormalizedFrobeniusDistance'
        'RelativeRMSE'
        };
    metrics = cell(1, numel(value));
    for index = 1:numel(value)
        current = localText(value{index}, sprintf( ...
            'Evaluation.MetricsToCompute{%d}', index));
        match = find(strcmpi(current, supported), 1, 'first');
        if isempty(match)
            error('SEAL:BenchmarkConfig:UnsupportedMetric', ...
                'Unsupported evaluation metric "%s".', current);
        end
        metrics{index} = supported{match};
    end
    lowerMetrics = cellfun(@lower, metrics, ...
        'UniformOutput', false);
    if numel(unique(lowerMetrics)) ~= numel(metrics)
        error('SEAL:BenchmarkConfig:DuplicateMetric', ...
            'Evaluation.MetricsToCompute must not contain duplicates.');
    end
end


function value = localAlgorithmField(spec, fieldName, fallback, required)
    names = fieldnames(spec);
    matches = find(strcmpi(names, fieldName));
    if isempty(matches)
        if required
            error('SEAL:BenchmarkConfig:MissingAlgorithmField', ...
                'Every algorithm run specification requires %s.', ...
                fieldName);
        end
        value = fallback;
        return;
    end
    if numel(matches) ~= 1
        error('SEAL:BenchmarkConfig:DuplicateAlgorithmField', ...
            'Algorithm field %s was supplied more than once.', fieldName);
    end
    value = spec.(names{matches});
end


function sweeps = localSweepOrder(value)
    if ischar(value)
        value = {value};
    elseif isstring(value)
        value = cellstr(value);
    end
    if ~(iscell(value) && ~isempty(value))
        error('SEAL:BenchmarkConfig:InvalidSweepOrder', ...
            'Design.SweepOrder must be nonempty scalar text values.');
    end

    supported = {'SNR', 'SourceCount', 'PatchArea'};
    sweeps = cell(1, numel(value));
    for index = 1:numel(value)
        current = localText( ...
            value{index}, sprintf('Design.SweepOrder{%d}', index));
        match = find(strcmpi(current, supported), 1, 'first');
        if isempty(match)
            error('SEAL:BenchmarkConfig:UnsupportedSweep', ...
                'Unsupported benchmark sweep "%s".', current);
        end
        sweeps{index} = supported{match};
    end
    if numel(unique(sweeps)) ~= numel(sweeps)
        error('SEAL:BenchmarkConfig:DuplicateSweep', ...
            'Design.SweepOrder must not contain duplicate sweeps.');
    end
end


function value = localNumericVector( ...
        value, fieldName, mustBePositive, mustBeInteger)
    isValid = isnumeric(value) && isreal(value) && isvector(value) && ...
        ~isempty(value) && all(isfinite(value(:)));
    if mustBePositive
        isValid = isValid && all(value(:) > 0);
    end
    if mustBeInteger
        isValid = isValid && all(value(:) == fix(value(:)));
    end
    if ~isValid
        error('SEAL:BenchmarkConfig:InvalidNumericVector', ...
            '%s has invalid values.', fieldName);
    end

    value = reshape(double(value), 1, []);
    if numel(unique(value)) ~= numel(value)
        error('SEAL:BenchmarkConfig:DuplicateLevel', ...
            '%s must not contain duplicate levels.', fieldName);
    end
end


function value = localFiniteScalar(value, fieldName)
    if ~(isnumeric(value) && isreal(value) && isscalar(value) && ...
            isfinite(value))
        error('SEAL:BenchmarkConfig:InvalidNumericValue', ...
            '%s must be a finite real scalar.', fieldName);
    end
    value = double(value);
end


function value = localPositiveScalar(value, fieldName)
    value = localFiniteScalar(value, fieldName);
    if value <= 0
        error('SEAL:BenchmarkConfig:InvalidNumericValue', ...
            '%s must be positive.', fieldName);
    end
end


function value = localNonnegativeScalar(value, fieldName)
    value = localFiniteScalar(value, fieldName);
    if value < 0
        error('SEAL:BenchmarkConfig:InvalidNumericValue', ...
            '%s must be nonnegative.', fieldName);
    end
end


function value = localInteger(value, fieldName, minimum, maximum)
    value = localFiniteScalar(value, fieldName);
    if value < minimum || value > maximum || value ~= fix(value)
        error('SEAL:BenchmarkConfig:InvalidInteger', ...
            '%s must be an integer in its documented range.', fieldName);
    end
end


function value = localBoundedScalar( ...
        value, fieldName, lowerBound, upperBound, ...
        includeLower, includeUpper)
    value = localFiniteScalar(value, fieldName);
    validLower = value > lowerBound;
    if includeLower
        validLower = value >= lowerBound;
    end
    validUpper = value < upperBound;
    if includeUpper
        validUpper = value <= upperBound;
    end
    if ~(validLower && validUpper)
        error('SEAL:BenchmarkConfig:InvalidNumericValue', ...
            '%s is outside its documented range.', fieldName);
    end
end


function value = localLogical(value, fieldName)
    validLogical = islogical(value) && isscalar(value);
    validNumeric = isnumeric(value) && isreal(value) && ...
        isscalar(value) && isfinite(value) && any(value == [0, 1]);
    if ~(validLogical || validNumeric)
        error('SEAL:BenchmarkConfig:InvalidLogical', ...
            '%s must be a scalar logical value.', fieldName);
    end
    value = logical(value);
end


function value = localText(value, fieldName)
    if isstring(value)
        if ~isscalar(value)
            error('SEAL:BenchmarkConfig:InvalidText', ...
                '%s must be scalar text.', fieldName);
        end
        value = char(value);
    end
    if ~(ischar(value) && isrow(value))
        error('SEAL:BenchmarkConfig:InvalidText', ...
            '%s must be scalar text.', fieldName);
    end
    value = strtrim(value);
    if isempty(value)
        error('SEAL:BenchmarkConfig:InvalidText', ...
            '%s must not be empty.', fieldName);
    end
end


function value = localOptionalText(value, fieldName)
    if isempty(value)
        value = '';
        return;
    end
    value = localText(value, fieldName);
end


function value = localExistingFile(value, fieldName)
    value = localText(value, fieldName);
    if ~isfile(value)
        error('SEAL:BenchmarkConfig:MissingFile', ...
            '%s does not exist: %s', fieldName, value);
    end
end
