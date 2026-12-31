function [metricTable, diagnostics] = seal_evaluateBenchmarkMetrics( ...
        sourceEstimate, simulation, sourceSpaceInfo, metricSpec, metadata)
%SEAL_EVALUATEBENCHMARKMETRICS Evaluate one benchmark reconstruction.
%   [METRICS, DIAGNOSTICS] = SEAL_EVALUATEBENCHMARKMETRICS(ESTIMATE,
%   SIMULATION, SOURCESPACE, SPEC, METADATA) returns a long-form table with
%   one row for every metric requested in SPEC.MetricsToCompute.
%
%   SIMULATION accepts the Phase-5 dataset fields SourceActivity,
%   ActiveIndices (or ActiveVertexIndices), and SeedVertices. The legacy
%   aliases s_real, activeIndices, and SourceData.SeedVertices are retained.
%
%   The historical request name MSE is expanded to two unambiguous output
%   rows:
%       NormalizedFrobeniusDistance
%           norm(est/norm(est,'fro') - true/norm(true,'fro'),'fro')
%       RelativeRMSE
%           norm(est-true,'fro') / norm(true,'fro')
%
%   Spatial maps use energy SUM(ABS(ESTIMATE).^2, 2). SeedDLE measures
%   localization relative to the simulated patch seeds; DLE retains the
%   active-vertex definition for backward compatibility. SeedDLE, DLE, SD,
%   and EMD are reported in millimetres. EMDRegularizationMM is converted
%   to the native coordinate unit before Sinkhorn evaluation.
%
%   METADATA scalar fields are repeated as leading table columns. Complex
%   metadata values remain available in DIAGNOSTICS.Metadata but are not
%   inserted into the table. The metric seed is taken from SPEC.MetricSeed,
%   then METADATA.MetricSeed, and otherwise defaults to zero. The complete
%   caller RNG state is restored after metric evaluation.
%
%   This implementation is compatible with MATLAB R2021a.

    if nargin < 4 || isempty(metricSpec)
        metricSpec = struct();
    end
    if nargin < 5 || isempty(metadata)
        metadata = struct();
    end

    % Standalone benchmarks may start with only core on the MATLAB path.
    projectRoot = fileparts(fileparts(fileparts(fileparts(mfilename('fullpath')))));
    metricsDir = fullfile(projectRoot, 'Validation', 'Metrics');
    if ~strcmp(which('seal_evaluate_spatial_metrics'), fullfile(metricsDir, 'seal_evaluate_spatial_metrics.m')) || ...
            ~strcmp(which('calculate_emd_sinkhorn'), fullfile(metricsDir, 'calculate_emd_sinkhorn.m'))
        previousPath = path;
        restorePath = onCleanup(@() path(previousPath)); %#ok<NASGU>
        addpath(metricsDir, '-begin');
    end

    options = localResolveMetricSpec(metricSpec);
    metadata = localValidateMetadata(metadata);
    metricSeed = localResolveMetricSeed( ...
        options.MetricSeed, options.HasMetricSeed, metadata);

    [sourceEstimate, trueSource, activeIndices, activeRegions, ...
        seedVertices, sourceSpaceInfo, trueSourceField] = ...
            localValidateBenchmarkInputs( ...
                sourceEstimate, simulation, sourceSpaceInfo);

    % Use magnitude-squared energy so real and complex solver outputs follow
    % the same nonnegative spatial-map definition.
    sourceEnergy = sum(abs(sourceEstimate).^2, 2);
    trueEnergy = sum(abs(trueSource).^2, 2);
    sourceEnergyForMetrics = localNormalizeSpatialMass(sourceEnergy);
    trueEnergyForMetrics = localNormalizeSpatialMass(trueEnergy);

    [distanceScale, coordinateUnitResolved] = ...
        localDistanceScaleToMillimetres( ...
            sourceSpaceInfo.Vertices, options.CoordinateUnit);
    options = localResolveEMDUnitContract( ...
        options, distanceScale, coordinateUnitResolved);
    delegatedMetrics = localDelegatedMetricNames( ...
        options.MetricsToCompute);
    metricArguments = localMetricArguments( ...
        options, delegatedMetrics, sourceEstimate, trueSource, ...
        trueEnergyForMetrics, activeRegions);

    callerRngState = rng;
    spatialResults = struct();
    evaluatorStatus = 'ok';
    evaluatorErrorIdentifier = '';
    evaluatorErrorMessage = '';
    try
        spatialResults = seal_callWithIsolatedRng( ...
            metricSeed, @seal_evaluate_spatial_metrics, ...
            sourceEnergyForMetrics, activeIndices, seedVertices, ...
            sourceSpaceInfo, metricArguments{:});
    catch metricError
        evaluatorStatus = 'failed';
        evaluatorErrorIdentifier = metricError.identifier;
        evaluatorErrorMessage = metricError.message;
    end
    stateAfterEvaluation = rng;
    globalRngRestored = isequaln(stateAfterEvaluation, callerRngState);
    if ~globalRngRestored
        rng(callerRngState);
    end

    [relativeRMSE, relativeStatus] = ...
        localRelativeRMSE(sourceEstimate, trueSource);
    [metricValues, metricUnits, metricDirections, displayScales, ...
        metricStatuses, metricMethods] = localMetricRows( ...
            options.MetricsToCompute, spatialResults, ...
            strcmp(evaluatorStatus, 'failed'), relativeRMSE, ...
            relativeStatus, distanceScale);

    numberOfMetrics = numel(options.MetricsToCompute);
    metricNames = string(options.MetricsToCompute(:));
    metricVersions = repmat( ...
        string(options.MetricVersion), numberOfMetrics, 1);
    metricTable = table( ...
        metricNames, metricValues, metricUnits, metricDirections, ...
        displayScales, metricStatuses, metricMethods, metricVersions, ...
        'VariableNames', { ...
            'MetricName', 'MetricValue', 'MetricUnit', ...
            'MetricDirection', 'DisplayScale', 'MetricStatus', ...
            'MetricMethod', 'MetricVersion'});
    metricTable = localAttachEMDProvenance( ...
        metricTable, options.MetricsToCompute, ...
        spatialResults, options);

    metadataForTable = localMetadataWithResolvedSeed( ...
        metadata, metricSeed);
    [metadataTable, skippedMetadataFields] = ...
        localMetadataTable(metadataForTable, numberOfMetrics, ...
            metricTable.Properties.VariableNames);
    metricTable = [metadataTable, metricTable];
    metricTable.Properties.UserData = metadata;

    diagnostics = struct();
    diagnostics.SchemaVersion = ...
        'phase5-benchmark-metric-diagnostics-v1';
    diagnostics.MetricSeed = metricSeed;
    diagnostics.RNGGenerator = 'twister';
    diagnostics.GlobalRNGRestored = globalRngRestored;
    diagnostics.RequestedMetricNames = options.MetricsToCompute;
    diagnostics.DelegatedMetricNames = delegatedMetrics;
    diagnostics.SourceEnergyDefinition = ...
        'sum(abs(sourceEstimate).^2, 2)';
    diagnostics.SourceEnergyTotal = sum(sourceEnergy);
    diagnostics.SourceEnergyMaximum = max(sourceEnergy);
    diagnostics.SpatialMetricMassNormalization = ...
        'divide_by_total_energy_when_nonzero';
    diagnostics.TrueEnergyDefinition = ...
        'sum(abs(groundTruthSourceActivity).^2, 2)';
    diagnostics.GroundTruthSourceField = trueSourceField;
    diagnostics.TrueEnergyTotal = sum(trueEnergy);
    diagnostics.CoordinateUnitRequested = options.CoordinateUnit;
    diagnostics.CoordinateUnitResolved = coordinateUnitResolved;
    diagnostics.DistanceScaleToMM = distanceScale;
    diagnostics.EMDRegularizationContract = ...
        options.EMDRegularizationContract;
    diagnostics.EMDRegularizationMM = ...
        options.EMDRegularizationMMResolved;
    diagnostics.EMDLambdaCoordinateUnits = ...
        options.EMDLambdaCoordinateUnits;
    diagnostics.EMDMaxIter = options.EMDMaxIter;
    diagnostics.EMDTolerance = options.EMDTolerance;
    diagnostics.EMDSolverPolicy = options.EMDSolverPolicy;
    diagnostics.EMDExactMaxSources = ...
        options.EMDExactMaxSources;
    diagnostics.EMDSourceSelection = ...
        options.EMDSourceSelection;
    diagnostics.EMDMaxSources = options.EMDMaxSources;
    if isfield(spatialResults, 'EMD_Details')
        diagnostics.EMDDetails = spatialResults.EMD_Details;
    else
        diagnostics.EMDDetails = struct();
    end
    diagnostics.EvaluatorStatus = evaluatorStatus;
    diagnostics.EvaluatorErrorIdentifier = evaluatorErrorIdentifier;
    diagnostics.EvaluatorErrorMessage = evaluatorErrorMessage;
    diagnostics.EvaluatorOutputFields = fieldnames(spatialResults);
    diagnostics.NumMetricRows = height(metricTable);
    diagnostics.NumOK = sum(metricStatuses == "ok");
    diagnostics.NumUndefined = sum(metricStatuses == "undefined");
    diagnostics.NumFailed = sum(metricStatuses == "failed");
    diagnostics.NumNonconverged = ...
        sum(metricStatuses == "nonconverged");
    diagnostics.Metadata = metadata;
    diagnostics.MetadataFieldsNotTabulated = skippedMetadataFields;
end


function normalized = localNormalizeSpatialMass(values)
    total = sum(double(values(:)));
    if isfinite(total) && total > 0
        normalized = double(values) / total;
    else
        normalized = double(values);
    end
end


function options = localResolveMetricSpec(metricSpec)
    if ~(isstruct(metricSpec) && isscalar(metricSpec))
        error('SEAL:BenchmarkMetrics:InvalidMetricSpec', ...
            'metricSpec must be one scalar struct.');
    end

    allowedFields = { ...
        'MetricsToCompute', 'MetricNames', 'Metrics', 'MetricSeed', ...
        'DistanceType', 'ThresholdBinary', 'NumStepsROC', ...
        'NumStepsPR', 'RepsROC', 'OrderROC', ...
        'EMDRegularizationMM', 'EMDLambda', ...
        'EMDSolverPolicy', 'EMDMaxIter', 'EMDTolerance', ...
        'EMDExactMaxSources', 'EMDSourceSelection', ...
        'EMDMaxSources', ...
        'EMDCostMatrix', 'CoordinateUnit', 'MetricVersion'};
    inputFields = fieldnames(metricSpec);
    for fieldIndex = 1:numel(inputFields)
        if ~any(strcmpi(inputFields{fieldIndex}, allowedFields))
            error('SEAL:BenchmarkMetrics:UnknownMetricSpecField', ...
                'Unknown metric specification field "%s".', ...
                inputFields{fieldIndex});
        end
    end

    metricFieldCandidates = {'MetricsToCompute', 'MetricNames', 'Metrics'};
    suppliedMetricFields = {};
    for candidateIndex = 1:numel(metricFieldCandidates)
        [isPresent, ~] = localOptionalField( ...
            metricSpec, metricFieldCandidates{candidateIndex});
        if isPresent
            suppliedMetricFields{end + 1} = ...
                metricFieldCandidates{candidateIndex}; %#ok<AGROW>
        end
    end
    if numel(suppliedMetricFields) > 1
        error('SEAL:BenchmarkMetrics:DuplicateMetricList', ...
            ['Provide only one of MetricsToCompute, MetricNames, ' ...
             'or Metrics.']);
    end

    defaultMetrics = { ...
        'SeedDLE', 'DLE', 'SD', 'EMD', 'ROC_AUC', 'PR_AUC', ...
        'F1', 'Precision', 'Recall', 'APrime', 'MSE'};
    if isempty(suppliedMetricFields)
        requestedMetrics = defaultMetrics;
    else
        [~, requestedMetrics] = localOptionalField( ...
            metricSpec, suppliedMetricFields{1});
    end

    options = struct();
    options.MetricsToCompute = ...
        localCanonicalMetricNames(requestedMetrics);
    [options.HasMetricSeed, options.MetricSeed] = ...
        localOptionalField(metricSpec, 'MetricSeed');
    if options.HasMetricSeed
        options.MetricSeed = localSeed(options.MetricSeed, ...
            'metricSpec.MetricSeed');
    else
        options.MetricSeed = 0;
    end

    options.DistanceType = localOption( ...
        metricSpec, 'DistanceType', 'euclidean');
    options.DistanceType = lower(localScalarText( ...
        options.DistanceType, 'metricSpec.DistanceType'));
    if ~any(strcmp(options.DistanceType, {'euclidean', 'geodesic'}))
        error('SEAL:BenchmarkMetrics:InvalidDistanceType', ...
            'DistanceType must be euclidean or geodesic.');
    end

    options.ThresholdBinary = localOption( ...
        metricSpec, 'ThresholdBinary', 0.1);
    isNumericThreshold = isnumeric(options.ThresholdBinary) && ...
        isreal(options.ThresholdBinary) && ...
        isscalar(options.ThresholdBinary) && ...
        isfinite(options.ThresholdBinary) && ...
        options.ThresholdBinary >= 0;
    isOtsuThreshold = false;
    if ischar(options.ThresholdBinary) || ...
            (isstring(options.ThresholdBinary) && ...
             isscalar(options.ThresholdBinary))
        options.ThresholdBinary = lower(localScalarText( ...
            options.ThresholdBinary, ...
            'metricSpec.ThresholdBinary'));
        isOtsuThreshold = strcmp(options.ThresholdBinary, 'otsu');
    end
    if ~(isNumericThreshold || isOtsuThreshold)
        error('SEAL:BenchmarkMetrics:InvalidThreshold', ...
            'ThresholdBinary must be a nonnegative scalar or "otsu".');
    end

    options.NumStepsROC = localPositiveIntegerOption( ...
        metricSpec, 'NumStepsROC', 100, 2);
    options.NumStepsPR = localPositiveIntegerOption( ...
        metricSpec, 'NumStepsPR', 100, 2);
    options.RepsROC = localPositiveIntegerOption( ...
        metricSpec, 'RepsROC', 50, 1);
    options.OrderROC = localPositiveIntegerOption( ...
        metricSpec, 'OrderROC', 6, 0);
    [hasRegularizationMM, regularizationMM] = ...
        localOptionalField(metricSpec, 'EMDRegularizationMM');
    [hasLegacyLambda, legacyLambda] = ...
        localOptionalField(metricSpec, 'EMDLambda');
    if hasRegularizationMM && hasLegacyLambda
        error('SEAL:BenchmarkMetrics:ConflictingEMDRegularization', ...
            ['Provide EMDRegularizationMM or the legacy EMDLambda, ' ...
             'not both.']);
    end
    if hasRegularizationMM
        options.EMDRegularizationMM = ...
            localPositiveScalarValue( ...
                regularizationMM, ...
                'metricSpec.EMDRegularizationMM');
        options.EMDLambda = NaN;
        options.EMDRegularizationContract = ...
            'millimetres';
    elseif hasLegacyLambda
        options.EMDRegularizationMM = NaN;
        options.EMDLambda = localPositiveScalarValue( ...
            legacyLambda, 'metricSpec.EMDLambda');
        options.EMDRegularizationContract = ...
            'legacy_coordinate_units';
    else
        options.EMDRegularizationMM = 5;
        options.EMDLambda = NaN;
        options.EMDRegularizationContract = ...
            'millimetres';
    end
    options.EMDMaxIter = localPositiveIntegerOption( ...
        metricSpec, 'EMDMaxIter', 1000, 1);
    options.EMDTolerance = localPositiveScalarOption( ...
        metricSpec, 'EMDTolerance', 1e-5);
    options.EMDSolverPolicy = lower(localScalarText( ...
        localOption(metricSpec, 'EMDSolverPolicy', 'auto'), ...
        'metricSpec.EMDSolverPolicy'));
    if ~any(strcmp(options.EMDSolverPolicy, ...
            {'auto', 'exact', 'sinkhorn'}))
        error('SEAL:BenchmarkMetrics:InvalidEMDSolverPolicy', ...
            'EMDSolverPolicy must be auto, exact, or sinkhorn.');
    end
    options.EMDExactMaxSources = localPositiveIntegerOption( ...
        metricSpec, 'EMDExactMaxSources', 200, 1);
    options.EMDSourceSelection = lower(localScalarText( ...
        localOption(metricSpec, 'EMDSourceSelection', ...
            'estimated_topk_plus_truth_union'), ...
        'metricSpec.EMDSourceSelection'));
    if ~strcmp(options.EMDSourceSelection, ...
            'estimated_topk_plus_truth_union')
        error('SEAL:BenchmarkMetrics:InvalidEMDSourceSelection', ...
            ['EMDSourceSelection must be ' ...
             'estimated_topk_plus_truth_union.']);
    end

    options.EMDMaxSources = localOption( ...
        metricSpec, 'EMDMaxSources', 1000);
    validMaximum = isnumeric(options.EMDMaxSources) && ...
        isreal(options.EMDMaxSources) && ...
        isscalar(options.EMDMaxSources) && ...
        (isinf(options.EMDMaxSources) || ...
         (isfinite(options.EMDMaxSources) && ...
          options.EMDMaxSources >= 1 && ...
          options.EMDMaxSources == fix(options.EMDMaxSources)));
    if ~validMaximum
        error('SEAL:BenchmarkMetrics:InvalidEMDMaximum', ...
            'EMDMaxSources must be a positive integer or Inf.');
    end
    options.EMDMaxSources = double(options.EMDMaxSources);

    options.EMDCostMatrix = localOption( ...
        metricSpec, 'EMDCostMatrix', []);
    if ~isempty(options.EMDCostMatrix)
        validCost = isnumeric(options.EMDCostMatrix) && ...
            isreal(options.EMDCostMatrix) && ...
            ismatrix(options.EMDCostMatrix) && ...
            size(options.EMDCostMatrix, 1) == ...
                size(options.EMDCostMatrix, 2) && ...
            all(isfinite(options.EMDCostMatrix(:))) && ...
            all(options.EMDCostMatrix(:) >= 0);
        if ~validCost
            error('SEAL:BenchmarkMetrics:InvalidEMDCostMatrix', ...
                ['EMDCostMatrix must be an empty value or a finite, ' ...
                 'nonnegative square matrix.']);
        end
        options.EMDCostMatrix = double(options.EMDCostMatrix);
    end

    options.CoordinateUnit = lower(localScalarText( ...
        localOption(metricSpec, 'CoordinateUnit', 'auto'), ...
        'metricSpec.CoordinateUnit'));
    if ~any(strcmp(options.CoordinateUnit, ...
            {'auto', 'm', 'cm', 'mm'}))
        error('SEAL:BenchmarkMetrics:InvalidCoordinateUnit', ...
            'CoordinateUnit must be auto, m, cm, or mm.');
    end

    options.MetricVersion = localScalarText( ...
        localOption(metricSpec, 'MetricVersion', ...
            'phase5-benchmark-metrics-v2'), ...
        'metricSpec.MetricVersion');
end


function options = localResolveEMDUnitContract( ...
        options, distanceScale, coordinateUnitResolved)
    options.DistanceScaleToMM = distanceScale;
    options.CoordinateUnitResolved = coordinateUnitResolved;
    if strcmp(options.EMDRegularizationContract, 'millimetres')
        options.EMDRegularizationMMResolved = ...
            options.EMDRegularizationMM;
        options.EMDLambdaCoordinateUnits = ...
            options.EMDRegularizationMM / distanceScale;
    else
        options.EMDLambdaCoordinateUnits = options.EMDLambda;
        options.EMDRegularizationMMResolved = ...
            options.EMDLambda * distanceScale;
    end
end


function metadata = localValidateMetadata(metadata)
    if ~(isstruct(metadata) && isscalar(metadata))
        error('SEAL:BenchmarkMetrics:InvalidMetadata', ...
            'metadata must be one scalar struct.');
    end
end


function metricSeed = localResolveMetricSeed( ...
        specificationSeed, hasSpecificationSeed, metadata)
    [hasMetadataSeed, metadataSeed] = ...
        localOptionalField(metadata, 'MetricSeed');
    if hasMetadataSeed
        metadataSeed = localSeed( ...
            metadataSeed, 'metadata.MetricSeed');
    end

    if hasSpecificationSeed && hasMetadataSeed && ...
            specificationSeed ~= metadataSeed
        error('SEAL:BenchmarkMetrics:ConflictingMetricSeed', ...
            ['metricSpec.MetricSeed and metadata.MetricSeed must match ' ...
             'when both are supplied.']);
    elseif hasSpecificationSeed
        metricSeed = specificationSeed;
    elseif hasMetadataSeed
        metricSeed = metadataSeed;
    else
        metricSeed = 0;
    end
end


function [sourceEstimate, trueSource, activeIndices, activeRegions, ...
        seedVertices, sourceSpaceInfo, trueSourceField] = ...
        localValidateBenchmarkInputs( ...
            sourceEstimate, simulation, sourceSpaceInfo)
    if ~(isstruct(sourceSpaceInfo) && isscalar(sourceSpaceInfo) && ...
            isfield(sourceSpaceInfo, 'Vertices'))
        error('SEAL:BenchmarkMetrics:InvalidSourceSpace', ...
            'sourceSpaceInfo must be a scalar struct containing Vertices.');
    end
    vertices = sourceSpaceInfo.Vertices;
    validVertices = isnumeric(vertices) && isreal(vertices) && ...
        ismatrix(vertices) && size(vertices, 2) == 3 && ...
        ~isempty(vertices) && all(isfinite(vertices(:)));
    if ~validVertices
        error('SEAL:BenchmarkMetrics:InvalidVertices', ...
            'sourceSpaceInfo.Vertices must be a finite N-by-3 matrix.');
    end
    sourceSpaceInfo.Vertices = double(vertices);
    numberOfSources = size(vertices, 1);

    sourceEstimate = localSourceMatrix( ...
        sourceEstimate, numberOfSources, 'sourceEstimate');
    if ~(isstruct(simulation) && isscalar(simulation))
        error('SEAL:BenchmarkMetrics:InvalidSimulation', ...
            'simulation must be one scalar struct.');
    end
    [hasTrueSource, trueSource, trueSourceField] = ...
        localFirstOptionalField( ...
            simulation, {'SourceActivity', 's_real'});
    if ~hasTrueSource || isempty(trueSource)
        error('SEAL:BenchmarkMetrics:MissingTrueSource', ...
            ['simulation.SourceActivity (or legacy s_real) is required ' ...
             'for benchmark evaluation.']);
    end
    trueSource = localSourceMatrix( ...
        trueSource, numberOfSources, ...
        ['simulation.' trueSourceField]);
    if ~isequal(size(sourceEstimate), size(trueSource))
        error('SEAL:BenchmarkMetrics:SourceSizeMismatch', ...
            ['sourceEstimate and simulation.s_real must have identical ' ...
             'Nsource-by-Ntime dimensions.']);
    end

    [hasActiveIndices, activeValue] = ...
        localOptionalField(simulation, 'ActiveIndices');
    [hasFlatActiveIndices, flatActiveValue] = ...
        localOptionalField(simulation, 'ActiveVertexIndices');
    if ~hasActiveIndices && hasFlatActiveIndices
        hasActiveIndices = true;
        activeValue = flatActiveValue;
    end
    if ~hasActiveIndices
        error('SEAL:BenchmarkMetrics:MissingActiveIndices', ...
            ['simulation.ActiveIndices or ActiveVertexIndices ' ...
             '(legacy activeIndices) is required.']);
    end
    [activeIndices, activeRegions] = localActiveRegions( ...
        activeValue, numberOfSources);
    if hasFlatActiveIndices
        declaredFlatIndices = localIndexVector( ...
            flatActiveValue, numberOfSources, ...
            'simulation.ActiveVertexIndices');
        if ~isequal(activeIndices, declaredFlatIndices)
            error('SEAL:BenchmarkMetrics:InconsistentActiveIndices', ...
                ['ActiveVertexIndices must equal the union of ' ...
                 'ActiveIndices when both are supplied.']);
        end
    end

    seedVertices = localSeedVertices(simulation, numberOfSources);
    if ~all(ismember(seedVertices, activeIndices))
        error('SEAL:BenchmarkMetrics:SeedOutsideActiveSet', ...
            'Every seed vertex must belong to simulation.activeIndices.');
    end
end


function matrix = localSourceMatrix(matrix, numberOfSources, label)
    if ~(isnumeric(matrix) && ismatrix(matrix) && ~isempty(matrix) && ...
            all(isfinite(matrix(:))))
        error('SEAL:BenchmarkMetrics:InvalidSourceMatrix', ...
            '%s must be a finite nonempty numeric matrix.', label);
    end
    if size(matrix, 1) == numberOfSources
        matrix = double(matrix);
    elseif isvector(matrix) && numel(matrix) == numberOfSources
        matrix = double(matrix(:));
    else
        error('SEAL:BenchmarkMetrics:SourceCountMismatch', ...
            '%s must contain %d source rows.', label, numberOfSources);
    end
end


function [activeIndices, activeRegions] = ...
        localActiveRegions(value, numberOfSources)
    if isnumeric(value)
        activeRegions = {localIndexVector( ...
            value, numberOfSources, 'simulation.activeIndices')};
    elseif iscell(value) && ~isempty(value)
        activeRegions = cell(1, numel(value));
        for regionIndex = 1:numel(value)
            activeRegions{regionIndex} = localIndexVector( ...
                value{regionIndex}, numberOfSources, ...
                sprintf('simulation.activeIndices{%d}', regionIndex));
        end
        activeRegions = activeRegions( ...
            ~cellfun(@isempty, activeRegions));
        if isempty(activeRegions)
            error('SEAL:BenchmarkMetrics:EmptyActiveIndices', ...
                'simulation.activeIndices must contain active vertices.');
        end
    else
        error('SEAL:BenchmarkMetrics:InvalidActiveIndices', ...
            ['simulation.activeIndices must be a numeric vector or a ' ...
             'nonempty cell array of numeric vectors.']);
    end
    activeIndices = unique(vertcat(activeRegions{:}));
end


function seedVertices = localSeedVertices(simulation, numberOfSources)
    seedVertices = [];
    [hasTopLevelSeeds, topLevelSeeds] = ...
        localFirstOptionalField( ...
            simulation, {'SeedVertices', 'seedVox'});
    if hasTopLevelSeeds
        seedVertices = topLevelSeeds;
    end

    legacySeedVertices = [];
    [hasSourceData, sourceData] = ...
        localOptionalField(simulation, 'SourceData');
    if hasSourceData && isstruct(sourceData)
        for sourceIndex = 1:numel(sourceData)
            [hasSeeds, currentSeeds] = ...
                localOptionalField(sourceData(sourceIndex), ...
                    'SeedVertices');
            if hasSeeds
                legacySeedVertices = [ ...
                    legacySeedVertices; currentSeeds(:)]; %#ok<AGROW>
            end
        end
    end

    if isempty(seedVertices)
        seedVertices = legacySeedVertices;
    elseif ~isempty(legacySeedVertices)
        topLevelNormalized = localIndexVector( ...
            seedVertices, numberOfSources, ...
            'simulation.SeedVertices');
        legacyNormalized = localIndexVector( ...
            legacySeedVertices, numberOfSources, ...
            'simulation.SourceData.SeedVertices');
        if ~isequal(topLevelNormalized, legacyNormalized)
            error('SEAL:BenchmarkMetrics:InconsistentSeedVertices', ...
                ['Top-level SeedVertices must agree with legacy ' ...
                 'SourceData.SeedVertices when both are supplied.']);
        end
    end
    if isempty(seedVertices)
        error('SEAL:BenchmarkMetrics:MissingSeedVertices', ...
            ['Seed vertices are required in ' ...
             'simulation.SourceData.SeedVertices.']);
    end
    seedVertices = localIndexVector( ...
        seedVertices, numberOfSources, 'simulation seed vertices');
end


function indices = localIndexVector(value, numberOfSources, label)
    valid = isnumeric(value) && isreal(value) && isvector(value) && ...
        all(isfinite(value(:))) && ...
        all(value(:) == fix(value(:))) && ...
        all(value(:) >= 1) && all(value(:) <= numberOfSources);
    if ~valid
        error('SEAL:BenchmarkMetrics:InvalidSourceIndices', ...
            '%s contains invalid source indices.', label);
    end
    indices = unique(double(value(:)));
end


function [scale, unitResolved] = ...
        localDistanceScaleToMillimetres(vertices, unitRequested)
    switch unitRequested
        case 'm'
            scale = 1000;
            unitResolved = 'm';
        case 'cm'
            scale = 10;
            unitResolved = 'cm';
        case 'mm'
            scale = 1;
            unitResolved = 'mm';
        otherwise
            % Match the simulation module's established convention: small
            % cortical coordinates are interpreted as metres.
            if max(abs(vertices(:))) < 10
                scale = 1000;
                unitResolved = 'm';
            else
                scale = 1;
                unitResolved = 'mm';
            end
    end
end


function delegated = localDelegatedMetricNames(canonicalNames)
    delegated = {};
    for metricIndex = 1:numel(canonicalNames)
        switch canonicalNames{metricIndex}
            case 'SeedDLE'
                current = 'seed_dle';
            case 'DLE'
                current = 'DLE';
            case 'SD'
                current = 'SD';
            case 'EMD'
                current = 'EMD';
            case 'ROC_AUC'
                current = 'ROC_AUC';
            case 'PR_AUC'
                current = 'PR_AUC';
            case 'F1'
                current = 'F1';
            case 'Precision'
                current = 'Precision';
            case 'Recall'
                current = 'Recall';
            case 'APrime'
                current = 'APrime';
            case {'NormalizedFrobeniusDistance', 'RelativeRMSE'}
                current = 'MSE';
            otherwise
                error('SEAL:BenchmarkMetrics:InternalMetricName', ...
                    'Unexpected canonical metric "%s".', ...
                    canonicalNames{metricIndex});
        end
        if ~any(strcmp(delegated, current))
            delegated{end + 1} = current; %#ok<AGROW>
        end
    end
end


function metricArgs = localMetricArguments( ...
        options, delegatedMetrics, sourceEstimate, trueSource, ...
        trueEnergy, activeRegions)
    metricArgs = { ...
        'MetricsToCompute', delegatedMetrics, ...
        'DistanceType', options.DistanceType, ...
        'ThresholdBinary', options.ThresholdBinary, ...
        'NumStepsROC', options.NumStepsROC, ...
        'NumStepsPR', options.NumStepsPR, ...
        'RepsROC', options.RepsROC, ...
        'OrderROC', options.OrderROC, ...
        'EMDLambda', options.EMDLambdaCoordinateUnits, ...
        'EMDMaxIter', options.EMDMaxIter, ...
        'EMDTolerance', options.EMDTolerance, ...
        'EMDSolverPolicy', options.EMDSolverPolicy, ...
        'EMDExactMaxSources', options.EMDExactMaxSources, ...
        'EMDMaxSources', options.EMDMaxSources, ...
        'EMDCostMatrix', options.EMDCostMatrix};

    if any(strcmp(delegatedMetrics, 'EMD'))
        metricArgs = [metricArgs, { ...
            'EMDTrueDistribution', trueEnergy}];
    end
    if any(strcmp(delegatedMetrics, 'MSE'))
        metricArgs = [metricArgs, { ...
            'EstimatedSourceTimeSeries', sourceEstimate, ...
            'TrueSourceTimeSeries', trueSource, ...
            'TemporalRoiIndices', activeRegions}];
    end
end


function [value, status] = localRelativeRMSE(estimate, truth)
    truthNorm = norm(truth, 'fro');
    if ~(isfinite(truthNorm) && truthNorm > eps)
        value = NaN;
        status = "undefined";
        return;
    end
    value = norm(estimate - truth, 'fro') / truthNorm;
    if isreal(value) && isfinite(value)
        value = double(value);
        status = "ok";
    else
        value = NaN;
        status = "undefined";
    end
end


function [values, units, directions, displayScales, statuses, methods] = ...
        localMetricRows(canonicalNames, results, evaluatorFailed, ...
            relativeRMSE, relativeStatus, distanceScale)
    numberOfMetrics = numel(canonicalNames);
    values = nan(numberOfMetrics, 1);
    units = strings(numberOfMetrics, 1);
    directions = strings(numberOfMetrics, 1);
    displayScales = ones(numberOfMetrics, 1);
    statuses = strings(numberOfMetrics, 1);
    methods = strings(numberOfMetrics, 1);

    for metricIndex = 1:numberOfMetrics
        metricName = canonicalNames{metricIndex};
        [resultField, units(metricIndex), directions(metricIndex), ...
            methods(metricIndex), isDistanceMetric] = ...
                localMetricDescriptor(metricName);
        if strcmp(metricName, 'EMD')
            methods(metricIndex) = ...
                localEMDMethod(results);
        end

        if strcmp(metricName, 'RelativeRMSE')
            values(metricIndex) = relativeRMSE;
            statuses(metricIndex) = relativeStatus;
            continue;
        end
        if evaluatorFailed
            statuses(metricIndex) = "failed";
            continue;
        end
        if ~isfield(results, resultField)
            statuses(metricIndex) = "failed";
            continue;
        end

        currentValue = results.(resultField);
        validValue = isnumeric(currentValue) && isreal(currentValue) && ...
            isscalar(currentValue) && isfinite(currentValue);
        if validValue
            currentValue = double(currentValue);
            if isDistanceMetric
                currentValue = currentValue * distanceScale;
            end
            if isfinite(currentValue)
                values(metricIndex) = currentValue;
                if strcmp(metricName, 'EMD') && ...
                        localEMDSinkhornDidNotConverge(results)
                    statuses(metricIndex) = "nonconverged";
                else
                    statuses(metricIndex) = "ok";
                end
            else
                statuses(metricIndex) = "undefined";
            end
        else
            statuses(metricIndex) = "undefined";
        end
    end
end


function tf = localEMDSinkhornDidNotConverge(results)
    tf = false;
    if ~isfield(results, 'EMD_Details') || ...
            ~(isstruct(results.EMD_Details) && ...
              isscalar(results.EMD_Details))
        return;
    end
    details = results.EMD_Details;
    if ~isfield(details, 'TransportMethod') || ...
            ~strcmp(char(details.TransportMethod), ...
                'debiased_sinkhorn_divergence') || ...
            ~isfield(details, 'SinkhornConverged')
        return;
    end
    candidate = details.SinkhornConverged;
    validLogical = islogical(candidate) && isscalar(candidate);
    validNumeric = isnumeric(candidate) && isreal(candidate) && ...
        isscalar(candidate) && isfinite(candidate) && ...
        ismember(double(candidate), [0, 1]);
    if validLogical || validNumeric
        tf = ~logical(candidate);
    end
end


function [fieldName, unit, direction, method, isDistance] = ...
        localMetricDescriptor(metricName)
    isDistance = false;
    switch metricName
        case 'SeedDLE'
            fieldName = 'MeanSeedDLE';
            unit = "mm";
            direction = "lower_is_better";
            method = ...
                "seed_voronoi_partition_peak_localization";
            isDistance = true;
        case 'DLE'
            fieldName = 'MeanDLE';
            unit = "mm";
            direction = "lower_is_better";
            method = ...
                "active_vertex_voronoi_partition_peak_localization";
            isDistance = true;
        case 'SD'
            fieldName = 'SD';
            unit = "mm";
            direction = "lower_is_better";
            method = "energy_weighted_spatial_dispersion";
            isDistance = true;
        case 'EMD'
            fieldName = 'EMD';
            unit = "mm";
            direction = "lower_is_better";
            method = "earth_movers_distance_transport";
            isDistance = true;
        case 'ROC_AUC'
            fieldName = 'ROC_AUC';
            unit = "unitless";
            direction = "higher_is_better";
            method = "exact_all_vertices_roc_auc";
        case 'PR_AUC'
            fieldName = 'PR_AUC';
            unit = "unitless";
            direction = "higher_is_better";
            method = "ranked_score_average_precision";
        case 'F1'
            fieldName = 'F1_Score';
            unit = "unitless";
            direction = "higher_is_better";
            method = "thresholded_source_detection_f1";
        case 'Precision'
            fieldName = 'Precision';
            unit = "unitless";
            direction = "higher_is_better";
            method = "thresholded_source_detection_precision";
        case 'Recall'
            fieldName = 'Recall';
            unit = "unitless";
            direction = "higher_is_better";
            method = "thresholded_source_detection_recall";
        case 'APrime'
            fieldName = 'APrime';
            unit = "unitless";
            direction = "higher_is_better";
            method = "thresholded_nonparametric_aprime";
        case 'NormalizedFrobeniusDistance'
            fieldName = 'MSE_Values';
            unit = "unitless";
            direction = "lower_is_better";
            method = "normalized_frobenius_distance";
        case 'RelativeRMSE'
            fieldName = '';
            unit = "unitless";
            direction = "lower_is_better";
            method = "relative_frobenius_error";
        otherwise
            error('SEAL:BenchmarkMetrics:InternalMetricName', ...
                'Unexpected canonical metric name "%s".', metricName);
    end
end


function method = localEMDMethod(results)
    method = "earth_movers_distance_transport";
    if ~isfield(results, 'EMD_Details') || ...
            ~(isstruct(results.EMD_Details) && ...
              isscalar(results.EMD_Details)) || ...
            ~isfield(results.EMD_Details, 'TransportMethod')
        return;
    end
    details = results.EMD_Details;
    switch char(details.TransportMethod)
        case 'exact_linear_program'
            method = "exact_linear_program_optimal_transport";
        case 'debiased_sinkhorn_divergence'
            method = "debiased_sinkhorn_divergence";
        otherwise
            method = string(details.TransportMethod);
    end
    approximationFlag = localLogicalDiagnostic( ...
        details, 'IsApproximate');
    if isfinite(approximationFlag)
        if approximationFlag == 1
            method = method + "_topk_support";
        else
            method = method + "_full_support";
        end
    end
end


function metricTable = localAttachEMDProvenance( ...
        metricTable, canonicalNames, results, options)
    nRows = height(metricTable);
    transportMethod = strings(nRows, 1);
    isApproximate = nan(nRows, 1);
    numSourcesUsed = nan(nRows, 1);
    requestedMaxSources = nan(nRows, 1);
    sourceSelectionMethod = strings(nRows, 1);
    numSourcesTotal = nan(nRows, 1);
    estimatedMassRetained = nan(nRows, 1);
    costMatrixMethod = strings(nRows, 1);
    regularizationMM = nan(nRows, 1);
    lambdaCoordinateUnits = nan(nRows, 1);
    sinkhornIterations = nan(nRows, 1);
    sinkhornConverged = nan(nRows, 1);
    sinkhornUpdateResidual = nan(nRows, 1);
    sinkhornMarginalResidual = nan(nRows, 1);
    exactAttempted = nan(nRows, 1);
    regularizationApplied = nan(nRows, 1);
    requestedSolverPolicy = strings(nRows, 1);
    requestedSourceSelection = strings(nRows, 1);
    exactMaxSources = nan(nRows, 1);
    maxIterations = nan(nRows, 1);
    tolerance = nan(nRows, 1);
    regularizationContract = strings(nRows, 1);
    coordinateUnit = strings(nRows, 1);
    distanceScaleToMM = nan(nRows, 1);

    emdRow = find(strcmp(canonicalNames, 'EMD'), 1, 'first');
    if ~isempty(emdRow)
        requestedMaxSources(emdRow) = options.EMDMaxSources;
        regularizationMM(emdRow) = ...
            options.EMDRegularizationMMResolved;
        lambdaCoordinateUnits(emdRow) = ...
            options.EMDLambdaCoordinateUnits;
        requestedSolverPolicy(emdRow) = ...
            string(options.EMDSolverPolicy);
        requestedSourceSelection(emdRow) = ...
            string(options.EMDSourceSelection);
        exactMaxSources(emdRow) = options.EMDExactMaxSources;
        maxIterations(emdRow) = options.EMDMaxIter;
        tolerance(emdRow) = options.EMDTolerance;
        regularizationContract(emdRow) = ...
            string(options.EMDRegularizationContract);
        coordinateUnit(emdRow) = ...
            string(options.CoordinateUnitResolved);
        distanceScaleToMM(emdRow) = options.DistanceScaleToMM;
        if isfield(results, 'EMD_Details') && ...
                isstruct(results.EMD_Details) && ...
                isscalar(results.EMD_Details)
            details = results.EMD_Details;
            transportMethod(emdRow) = ...
                string(localStructField( ...
                    details, 'TransportMethod', ''));
            isApproximate(emdRow) = ...
                localLogicalDiagnostic( ...
                    details, 'IsApproximate');
            numSourcesUsed(emdRow) = ...
                localNumericDiagnostic( ...
                    details, 'NumSourcesUsed');
            sourceSelectionMethod(emdRow) = string( ...
                localStructField(details, ...
                    'SourceSelectionMethod', ''));
            numSourcesTotal(emdRow) = ...
                localNumericDiagnostic( ...
                    details, 'NumSourcesTotal');
            estimatedMassRetained(emdRow) = ...
                localNumericDiagnostic( ...
                    details, 'EstimatedMassRetained');
            costMatrixMethod(emdRow) = string( ...
                localStructField(details, ...
                    'CostMatrixMethod', ''));
            sinkhornIterations(emdRow) = ...
                localNumericDiagnostic( ...
                    details, 'SinkhornIterations');
            sinkhornConverged(emdRow) = ...
                localLogicalDiagnostic( ...
                    details, 'SinkhornConverged');
            sinkhornUpdateResidual(emdRow) = ...
                localNumericDiagnostic( ...
                    details, 'SinkhornFinalUpdateResidual');
            sinkhornMarginalResidual(emdRow) = ...
                localNumericDiagnostic( ...
                    details, 'SinkhornMarginalResidual');
            exactAttempted(emdRow) = ...
                localLogicalDiagnostic( ...
                    details, 'ExactAttempted');
            regularizationApplied(emdRow) = ...
                localLogicalDiagnostic( ...
                    details, 'RegularizationApplied');
        end
    end

    metricTable.EMDTransportMethod = transportMethod;
    metricTable.EMDIsApproximate = isApproximate;
    metricTable.EMDNumSourcesUsed = numSourcesUsed;
    metricTable.EMDSourceSelectionMethod = ...
        sourceSelectionMethod;
    metricTable.EMDNumSourcesTotal = numSourcesTotal;
    metricTable.EMDEstimatedMassRetained = ...
        estimatedMassRetained;
    metricTable.EMDCostMatrixMethod = costMatrixMethod;
    metricTable.EMDRequestedMaxSources = requestedMaxSources;
    metricTable.EMDRegularizationMM = regularizationMM;
    metricTable.EMDLambdaCoordinateUnits = ...
        lambdaCoordinateUnits;
    metricTable.EMDSinkhornIterations = sinkhornIterations;
    metricTable.EMDSinkhornConverged = sinkhornConverged;
    metricTable.EMDSinkhornUpdateResidual = ...
        sinkhornUpdateResidual;
    metricTable.EMDSinkhornMarginalResidual = ...
        sinkhornMarginalResidual;
    metricTable.EMDExactAttempted = exactAttempted;
    metricTable.EMDRegularizationApplied = ...
        regularizationApplied;
    metricTable.EMDRequestedSolverPolicy = ...
        requestedSolverPolicy;
    metricTable.EMDRequestedSourceSelection = ...
        requestedSourceSelection;
    metricTable.EMDExactMaxSources = exactMaxSources;
    metricTable.EMDMaxIter = maxIterations;
    metricTable.EMDTolerance = tolerance;
    metricTable.EMDRegularizationContract = ...
        regularizationContract;
    metricTable.EMDCoordinateUnit = coordinateUnit;
    metricTable.EMDDistanceScaleToMM = distanceScaleToMM;
end


function value = localStructField(structure, fieldName, defaultValue)
    if isfield(structure, fieldName)
        value = structure.(fieldName);
    else
        value = defaultValue;
    end
end


function value = localNumericDiagnostic(structure, fieldName)
    value = NaN;
    if ~isfield(structure, fieldName)
        return;
    end
    candidate = structure.(fieldName);
    if isnumeric(candidate) && isreal(candidate) && ...
            isscalar(candidate) && isfinite(candidate)
        value = double(candidate);
    end
end


function value = localLogicalDiagnostic(structure, fieldName)
    value = NaN;
    if ~isfield(structure, fieldName)
        return;
    end
    candidate = structure.(fieldName);
    validLogical = islogical(candidate) && isscalar(candidate);
    validNumeric = isnumeric(candidate) && isreal(candidate) && ...
        isscalar(candidate) && isfinite(candidate) && ...
        ismember(double(candidate), [0, 1]);
    if validLogical || validNumeric
        value = double(logical(candidate));
    end
end


function canonicalNames = localCanonicalMetricNames(value)
    if ischar(value)
        requested = {value};
    elseif isstring(value)
        requested = cellstr(value(:));
    elseif iscell(value)
        requested = value(:);
    else
        error('SEAL:BenchmarkMetrics:InvalidMetricList', ...
            'The requested metric list must contain text values.');
    end
    if isempty(requested)
        error('SEAL:BenchmarkMetrics:EmptyMetricList', ...
            'At least one metric must be requested.');
    end

    canonicalNames = {};
    for metricIndex = 1:numel(requested)
        name = localScalarText( ...
            requested{metricIndex}, ...
            sprintf('metric name %d', metricIndex));
        key = lower(regexprep(name, '[^a-zA-Z0-9]', ''));
        switch key
            case {'seeddle', 'dlseed'}
                additions = {'SeedDLE'};
            case {'dle', 'meandle'}
                additions = {'DLE'};
            case 'sd'
                additions = {'SD'};
            case 'emd'
                additions = {'EMD'};
            case 'rocauc'
                additions = {'ROC_AUC'};
            case {'prauc', 'averageprecision'}
                additions = {'PR_AUC'};
            case {'f1', 'f1score'}
                additions = {'F1'};
            case 'precision'
                additions = {'Precision'};
            case 'recall'
                additions = {'Recall'};
            case 'aprime'
                additions = {'APrime'};
            case {'mse', 'msevalues'}
                additions = { ...
                    'NormalizedFrobeniusDistance', 'RelativeRMSE'};
            case 'normalizedfrobeniusdistance'
                additions = {'NormalizedFrobeniusDistance'};
            case 'relativermse'
                additions = {'RelativeRMSE'};
            otherwise
                error('SEAL:BenchmarkMetrics:UnknownMetric', ...
                    'Unsupported benchmark metric "%s".', name);
        end

        for additionIndex = 1:numel(additions)
            if ~any(strcmp(canonicalNames, additions{additionIndex}))
                canonicalNames{end + 1} = ...
                    additions{additionIndex}; %#ok<AGROW>
            end
        end
    end
end


function metadata = localMetadataWithResolvedSeed(metadata, metricSeed)
    [hasSeed, ~, actualName] = ...
        localOptionalField(metadata, 'MetricSeed');
    if hasSeed && ~strcmp(actualName, 'MetricSeed')
        metadata = rmfield(metadata, actualName);
    end
    metadata.MetricSeed = metricSeed;
end


function [metadataTable, skippedFields] = ...
        localMetadataTable(metadata, rowCount, reservedNames)
    metadataTable = table();
    skippedFields = {};
    fields = fieldnames(metadata);
    for fieldIndex = 1:numel(fields)
        fieldName = fields{fieldIndex};
        if any(strcmpi(fieldName, reservedNames))
            error('SEAL:BenchmarkMetrics:MetadataNameConflict', ...
                ['metadata field "%s" conflicts with a required ' ...
                 'metric-table variable.'], fieldName);
        end

        value = metadata.(fieldName);
        [isTabular, column] = localMetadataColumn(value, rowCount);
        if isTabular
            metadataTable.(fieldName) = column;
        else
            skippedFields{end + 1} = fieldName; %#ok<AGROW>
        end
    end
end


function [isTabular, column] = localMetadataColumn(value, rowCount)
    isTabular = true;
    if (isnumeric(value) || islogical(value)) && isscalar(value)
        column = repmat(value, rowCount, 1);
    elseif ischar(value) && isrow(value)
        column = repmat(string(value), rowCount, 1);
    elseif isstring(value) && isscalar(value)
        column = repmat(value, rowCount, 1);
    elseif iscategorical(value) && isscalar(value)
        column = repmat(value, rowCount, 1);
    elseif isdatetime(value) && isscalar(value)
        column = repmat(value, rowCount, 1);
    elseif isduration(value) && isscalar(value)
        column = repmat(value, rowCount, 1);
    else
        isTabular = false;
        column = [];
    end
end


function value = localOption(inputStruct, fieldName, fallback)
    [isPresent, value] = localOptionalField(inputStruct, fieldName);
    if ~isPresent
        value = fallback;
    end
end


function [isPresent, value, actualName] = ...
        localOptionalField(inputStruct, fieldName)
    names = fieldnames(inputStruct);
    matches = find(strcmpi(names, fieldName));
    if numel(matches) > 1
        error('SEAL:BenchmarkMetrics:DuplicateField', ...
            'Field "%s" was supplied more than once.', fieldName);
    end
    isPresent = ~isempty(matches);
    if isPresent
        actualName = names{matches};
        value = inputStruct.(actualName);
    else
        actualName = '';
        value = [];
    end
end


function [isPresent, value, actualName] = ...
        localFirstOptionalField(inputStruct, candidates)
    isPresent = false;
    value = [];
    actualName = '';
    for candidateIndex = 1:numel(candidates)
        [currentPresent, currentValue, currentName] = ...
            localOptionalField(inputStruct, candidates{candidateIndex});
        if currentPresent
            isPresent = true;
            value = currentValue;
            actualName = currentName;
            return;
        end
    end
end


function value = localPositiveIntegerOption( ...
        inputStruct, fieldName, fallback, minimum)
    value = localOption(inputStruct, fieldName, fallback);
    valid = isnumeric(value) && isreal(value) && isscalar(value) && ...
        isfinite(value) && value >= minimum && value == fix(value);
    if ~valid
        error('SEAL:BenchmarkMetrics:InvalidIntegerOption', ...
            '%s must be an integer greater than or equal to %d.', ...
            fieldName, minimum);
    end
    value = double(value);
end


function value = localPositiveScalarOption( ...
        inputStruct, fieldName, fallback)
    value = localOption(inputStruct, fieldName, fallback);
    valid = isnumeric(value) && isreal(value) && isscalar(value) && ...
        isfinite(value) && value > 0;
    if ~valid
        error('SEAL:BenchmarkMetrics:InvalidPositiveOption', ...
            '%s must be a positive finite scalar.', fieldName);
    end
    value = double(value);
end


function value = localPositiveScalarValue(value, label)
    valid = isnumeric(value) && isreal(value) && isscalar(value) && ...
        isfinite(value) && value > 0;
    if ~valid
        error('SEAL:BenchmarkMetrics:InvalidPositiveOption', ...
            '%s must be a positive finite scalar.', label);
    end
    value = double(value);
end


function value = localSeed(value, label)
    valid = isnumeric(value) && isreal(value) && isscalar(value) && ...
        isfinite(value) && value >= 0 && value <= 2147483646 && ...
        value == fix(value);
    if ~valid
        error('SEAL:BenchmarkMetrics:InvalidMetricSeed', ...
            '%s must be an integer from 0 through 2147483646.', label);
    end
    value = double(value);
end


function value = localScalarText(value, label)
    if isstring(value)
        if ~isscalar(value)
            error('SEAL:BenchmarkMetrics:InvalidText', ...
                '%s must be scalar text.', label);
        end
        value = char(value);
    end
    if ~(ischar(value) && isrow(value))
        error('SEAL:BenchmarkMetrics:InvalidText', ...
            '%s must be scalar text.', label);
    end
    value = strtrim(value);
    if isempty(value)
        error('SEAL:BenchmarkMetrics:InvalidText', ...
            '%s must not be empty.', label);
    end
end
