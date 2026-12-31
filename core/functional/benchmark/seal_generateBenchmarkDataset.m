function [dataset, record] = seal_generateBenchmarkDataset( ...
        dataCase, forwardPair, sourceSpaceInfo, config)
%SEAL_GENERATEBENCHMARKDATASET Generate one reproducible Phase 5 dataset.
%   [DATASET, RECORD] = SEAL_GENERATEBENCHMARKDATASET(CASE, PAIR, CORTEX,
%   CONFIG) generates source activity with patch area in mm^2, projects it
%   through PAIR.SimulationLeadfield, and adds independently seeded
%   background and sensor noise. The sensor noise is projected into the
%   same reference subspace as the leadfield and scaled to the exact target
%   SNR. PAIR.InverseLeadfield is never used to generate the data.
%
%   The same DataCase is shared by all inverse algorithms. Source, sensor
%   noise, and background seeds are explicit and calls restore the global
%   RNG state.

    % Phase 5 can run with only the core tree initially on the MATLAB path.
    root = fileparts(fileparts(fileparts(fileparts(mfilename('fullpath')))));
    generators = fullfile(root,'DataGeneration');
    previousPath = path;
    restorePath = onCleanup(@() path(previousPath)); %#ok<NASGU>
    addpath(generators,'-begin');
    localValidateInputs(dataCase, forwardPair, sourceSpaceInfo, config);
    cortex = localEnsureConnectivity(sourceSpaceInfo);

    if forwardPair.NumOrientations ~= 1
        error('SEAL:BenchmarkSimulation:FixedOrientationRequired', ...
            ['The Phase 5 benchmark currently generates scalar cortical ' ...
             'source activity and therefore requires a fixed-orientation ' ...
             'simulation model.']);
    end

    nLocations = size(cortex.Vertices, 1);
    if forwardPair.NumLocations ~= nLocations
        error('SEAL:BenchmarkSimulation:LocationCountMismatch', ...
            'Forward-model locations and cortex vertices must match.');
    end

    seedVertices = seal_callWithIsolatedRng( ...
        dataCase.TruthSeed, @localSelectSeedVertices, ...
        cortex.Vertices, dataCase.SourceCount, ...
        config.Design.MinimumSeedDistanceMM, ...
        dataCase.PatchAreaMM2, config.Design.AllowPatchOverlap);

    simulation = config.Simulation;
    time = simulation.TimeRange(1) : ...
        1 / simulation.SamplingRate : ...
        simulation.TimeRange(2) - 1 / simulation.SamplingRate;
    waveformParameters = localWaveformParameters(simulation);
    decayDistanceMM = sqrt(dataCase.PatchAreaMM2 / pi) * ...
        simulation.PowerDecayPercent / 100;

    roiTemplate = struct( ...
        'seedvox', [], ...
        'extent', [], ...
        'patch_area_mm2', [], ...
        'extent_type', 'area_mm2', ...
        'waveform_params', struct());
    rois = repmat(roiTemplate, 1, numel(seedVertices));
    for index = 1:numel(seedVertices)
        parameters = waveformParameters;
        parameters.decay_model = simulation.DecayModel;
        if ~strcmpi(simulation.DecayModel, 'flat')
            parameters.decay = decayDistanceMM;
        end
        rois(index).seedvox = seedVertices(index);
        rois(index).extent = dataCase.PatchAreaMM2;
        rois(index).patch_area_mm2 = dataCase.PatchAreaMM2;
        rois(index).waveform_params = parameters;
    end

    sourceOptions = struct('random_seed', dataCase.TruthSeed);
    [sourceActivity, activeIndices, sourceMetadata] = ...
        seal_callWithIsolatedRng( ...
            dataCase.TruthSeed, @seal_generate_source_activity, ...
            cortex, rois, time, [], sourceOptions);
    activeVertexIndices = localFlattenActiveIndices(activeIndices);
    if ~config.Design.AllowPatchOverlap
        localRejectPatchOverlap(activeIndices);
    end

    simulationLeadfield = double(forwardPair.SimulationLeadfield);
    cleanData = simulationLeadfield * sourceActivity;
    if norm(cleanData, 'fro') <= eps
        error('SEAL:BenchmarkSimulation:ZeroCleanData', ...
            'The simulated clean sensor data have zero energy.');
    end

    [backgroundData, backgroundInfo] = seal_callWithIsolatedRng( ...
        dataCase.BackgroundSeed, @localGenerateBackground, ...
        cleanData, simulationLeadfield, activeVertexIndices, ...
        dataCase.BackgroundSNRDB);
    [sensorNoise, sensorInfo] = seal_callWithIsolatedRng( ...
        dataCase.SensorNoiseSeed, @localGenerateSensorNoise, ...
        cleanData, dataCase.TargetSNRDB, forwardPair.ReferenceMode);

    totalNoise = backgroundData + sensorNoise;
    data = cleanData + totalNoise;
    actualTotalSNRDB = localActualSNR(cleanData, totalNoise);
    noiseCovariance = localNoiseCovariance(totalNoise);

    [vertexAreaMM2, coordinateScaleToMM] = ...
        localVertexAreaMM2(cortex);
    achievedPatchAreaMM2 = cellfun( ...
        @(indices) sum(vertexAreaMM2(indices)), activeIndices);

    sourceData = struct();
    sourceData.SeedVertices = seedVertices(:)';
    sourceData.PatchArea_mm2 = dataCase.PatchAreaMM2;
    sourceData.AchievedPatchArea_mm2 = achievedPatchAreaMM2(:)';
    sourceData.DecayDistance_mm = decayDistanceMM;
    sourceData.DecayModel = simulation.DecayModel;
    sourceData.PowerDecay_pct = simulation.PowerDecayPercent;
    sourceData.NumVertices = numel(seedVertices);
    sourceData.ParamList = {waveformParameters};

    dataset = struct();
    dataset.SchemaVersion = 'phase5-benchmark-dataset-v1';
    dataset.DatasetID = dataCase.DatasetID;
    dataset.TruthID = dataCase.TruthID;
    dataset.PairBlockID = dataCase.PairBlockID;
    dataset.Data = data;
    dataset.CleanData = cleanData;
    dataset.BackgroundData = backgroundData;
    dataset.SensorNoise = sensorNoise;
    dataset.TotalNoise = totalNoise;
    dataset.SourceActivity = sourceActivity;
    dataset.ActiveIndices = activeIndices;
    dataset.ActiveVertexIndices = activeVertexIndices;
    dataset.SeedVertices = seedVertices(:);
    dataset.SourceData = sourceData;
    dataset.SamplingRate = simulation.SamplingRate;
    dataset.Time = time;
    dataset.TimeRange = simulation.TimeRange;
    dataset.NoiseCovariance = noiseCovariance;
    dataset.NumChannels = size(data, 1);
    dataset.NumSources = nLocations;
    dataset.ReferenceMode = forwardPair.ReferenceMode;
    dataset.ReferenceRank = localReferenceRank( ...
        forwardPair.ReferenceMode, size(data, 1));
    dataset.TargetSensorSNRDB = dataCase.TargetSNRDB;
    dataset.ActualSensorSNRDB = sensorInfo.ActualSNRDB;
    dataset.TargetBackgroundSNRDB = dataCase.BackgroundSNRDB;
    dataset.ActualBackgroundSNRDB = backgroundInfo.ActualSNRDB;
    dataset.ActualTotalSNRDB = actualTotalSNRDB;
    dataset.SourceMetadata = sourceMetadata;
    dataset.CoordinateScaleToMM = coordinateScaleToMM;

    % Compatibility aliases for the existing simulation/evaluation code.
    dataset.clean_EEG = dataset.CleanData;
    dataset.background_EEG = dataset.BackgroundData;
    dataset.sensor_noise = dataset.SensorNoise;
    dataset.s_real = dataset.SourceActivity;
    dataset.srate = dataset.SamplingRate;
    dataset.time_range = dataset.TimeRange;

    dataset.Noise = struct( ...
        'Sensor', sensorInfo, ...
        'Background', backgroundInfo, ...
        'ActualTotalSNRDB', actualTotalSNRDB, ...
        'ReferenceMode', forwardPair.ReferenceMode, ...
        'ReferenceRank', dataset.ReferenceRank);

    record = struct();
    record.SchemaVersion = 'phase5-benchmark-dataset-record-v1';
    record.DatasetID = dataCase.DatasetID;
    record.TruthID = dataCase.TruthID;
    record.PairBlockID = dataCase.PairBlockID;
    record.TruthSeed = dataCase.TruthSeed;
    record.BackgroundSeed = dataCase.BackgroundSeed;
    record.SensorNoiseSeed = dataCase.SensorNoiseSeed;
    record.SeedVertices = seedVertices(:)';
    record.SourceCount = dataCase.SourceCount;
    record.RequestedPatchAreaMM2 = dataCase.PatchAreaMM2;
    record.AchievedPatchAreaMedianMM2 = ...
        median(achievedPatchAreaMM2);
    record.AchievedPatchAreaMinMM2 = min(achievedPatchAreaMM2);
    record.AchievedPatchAreaMaxMM2 = max(achievedPatchAreaMM2);
    record.DecayDistanceMM = decayDistanceMM;
    record.TargetSensorSNRDB = dataCase.TargetSNRDB;
    record.ActualSensorSNRDB = sensorInfo.ActualSNRDB;
    record.TargetBackgroundSNRDB = dataCase.BackgroundSNRDB;
    record.ActualBackgroundSNRDB = backgroundInfo.ActualSNRDB;
    record.ActualTotalSNRDB = actualTotalSNRDB;
    record.ReferenceMode = forwardPair.ReferenceMode;
    record.ReferenceRank = dataset.ReferenceRank;
    record.DataHash = seal_hashBenchmarkValue(data);
    record.TruthHash = seal_hashBenchmarkValue(sourceActivity);
    record.SensorNoiseHash = seal_hashBenchmarkValue(sensorNoise);
    record.BackgroundHash = seal_hashBenchmarkValue(backgroundData);
end


function localValidateInputs(dataCase, pair, sourceSpace, config)
    if ~(isstruct(dataCase) && isscalar(dataCase))
        error('SEAL:BenchmarkSimulation:InvalidDataCase', ...
            'dataCase must be one scalar struct.');
    end
    requiredCaseFields = { ...
        'DatasetID', 'TruthID', 'PairBlockID', ...
        'TruthSeed', 'BackgroundSeed', 'SensorNoiseSeed', ...
        'SourceCount', 'PatchAreaMM2', ...
        'TargetSNRDB', 'BackgroundSNRDB'};
    localRequireFields(dataCase, requiredCaseFields, 'dataCase');
    if ~(isstruct(pair) && isscalar(pair))
        error('SEAL:BenchmarkSimulation:InvalidForwardPair', ...
            'forwardPair must be one scalar struct.');
    end
    localRequireFields(pair, { ...
        'SimulationLeadfield', 'InverseLeadfield', ...
        'NumLocations', 'NumOrientations', 'ReferenceMode'}, ...
        'forwardPair');
    if isequal(pair.SimulationLeadfield, pair.InverseLeadfield)
        error('SEAL:BenchmarkSimulation:InverseCrime', ...
            'SimulationLeadfield and InverseLeadfield must differ.');
    end
    if ~(isstruct(sourceSpace) && isscalar(sourceSpace) && ...
            isfield(sourceSpace, 'Vertices') && ...
            isfield(sourceSpace, 'Faces'))
        error('SEAL:BenchmarkSimulation:InvalidSourceSpace', ...
            'sourceSpaceInfo must contain Vertices and Faces.');
    end
    if ~(isstruct(config) && isscalar(config))
        error('SEAL:BenchmarkSimulation:InvalidConfig', ...
            'config must be one resolved benchmark configuration.');
    end
    localRequireFields(config, {'Simulation', 'Design'}, 'config');
end


function localRequireFields(structure, required, label)
    missing = required(~isfield(structure, required));
    if ~isempty(missing)
        error('SEAL:BenchmarkSimulation:MissingField', ...
            '%s is missing: %s.', label, strjoin(missing, ', '));
    end
end


function cortex = localEnsureConnectivity(cortex)
    if isfield(cortex, 'VertConn') && ~isempty(cortex.VertConn)
        cortex.VertConn = sparse(cortex.VertConn);
        return;
    end
    faces = double(cortex.Faces);
    nVertices = size(cortex.Vertices, 1);
    rows = [faces(:, 1); faces(:, 2); ...
        faces(:, 2); faces(:, 3); ...
        faces(:, 3); faces(:, 1)];
    columns = [faces(:, 2); faces(:, 1); ...
        faces(:, 3); faces(:, 2); ...
        faces(:, 1); faces(:, 3)];
    cortex.VertConn = sparse( ...
        rows, columns, true, nVertices, nVertices);
end


function seeds = localSelectSeedVertices( ...
        vertices, sourceCount, minimumDistanceMM, ...
        patchAreaMM2, allowPatchOverlap)
    if sourceCount > size(vertices, 1)
        error('SEAL:BenchmarkSimulation:TooManySources', ...
            'SourceCount exceeds the number of cortex vertices.');
    end

    scaleToMM = localCoordinateScaleToMM(vertices);
    verticesMM = double(vertices) * scaleToMM;
    requiredDistance = double(minimumDistanceMM);
    if ~allowPatchOverlap
        equivalentRadiusMM = sqrt(double(patchAreaMM2) / pi);
        requiredDistance = max(requiredDistance, ...
            2 * equivalentRadiusMM);
    end

    candidates = randperm(size(verticesMM, 1));
    seeds = zeros(1, sourceCount);
    selected = 0;
    for index = 1:numel(candidates)
        candidate = candidates(index);
        if selected == 0
            accept = true;
        else
            offsets = bsxfun(@minus, ...
                verticesMM(seeds(1:selected), :), ...
                verticesMM(candidate, :));
            distances = sqrt(sum(offsets .^ 2, 2));
            accept = all(distances >= requiredDistance);
        end
        if accept
            selected = selected + 1;
            seeds(selected) = candidate;
            if selected == sourceCount
                return;
            end
        end
    end

    error('SEAL:BenchmarkSimulation:SeedSeparationUnavailable', ...
        ['Could not select %d vertices separated by at least %.6g mm. ' ...
         'Reduce MinimumSeedDistanceMM or permit patch overlap.'], ...
        sourceCount, requiredDistance);
end


function parameters = localWaveformParameters(simulation)
    parameters = struct();
    parameters.waveformtype = 'erp';
    parameters.samplingRate = simulation.SamplingRate;
    parameters.amplitude = simulation.ERPAmplitudeNAm * 1e-9;
    parameters.components = struct( ...
        'type', 'gaussian', ...
        'latency_s', simulation.ERPLatencyS, ...
        'amplitude_rel', 1, ...
        'width_s', simulation.ERPWidthS);
end


function indices = localFlattenActiveIndices(activeIndices)
    if isempty(activeIndices)
        error('SEAL:BenchmarkSimulation:EmptyActiveSet', ...
            'Source generation returned no active patch.');
    end
    normalized = cellfun( ...
        @(value) value(:), activeIndices, ...
        'UniformOutput', false);
    indices = unique(vertcat(normalized{:}));
    indices = indices(:);
end


function localRejectPatchOverlap(activeIndices)
    normalized = cellfun( ...
        @(value) value(:), activeIndices, ...
        'UniformOutput', false);
    allIndices = vertcat(normalized{:});
    if numel(unique(allIndices)) ~= numel(allIndices)
        error('SEAL:BenchmarkSimulation:PatchOverlap', ...
            ['Generated source patches overlap although ' ...
             'Design.AllowPatchOverlap is false.']);
    end
end


function [background, info] = localGenerateBackground( ...
        cleanData, simulationLeadfield, activeIndices, targetSNRDB)
    nLocations = size(simulationLeadfield, 2);
    available = setdiff(1:nLocations, unique(activeIndices(:)'));
    nBackground = min( ...
        max(round(0.2 * nLocations), 100), numel(available));
    if nBackground < 1
        error('SEAL:BenchmarkSimulation:NoBackgroundSources', ...
            'No inactive source locations are available for background.');
    end
    selected = available(randperm(numel(available), nBackground));

    nTimes = size(cleanData, 2);
    backgroundSources = zeros(nBackground, nTimes);
    for index = 1:nBackground
        backgroundSources(index, :) = ...
            seal_generate_pink_noise_channel(nTimes);
    end
    rowScale = std(backgroundSources, 0, 2);
    if any(rowScale <= eps)
        error('SEAL:BenchmarkSimulation:DegenerateBackground', ...
            'At least one generated background source is constant.');
    end
    backgroundSources = bsxfun(@rdivide, ...
        backgroundSources, rowScale);
    rawBackground = ...
        simulationLeadfield(:, selected) * backgroundSources;
    background = localScaleToSNR( ...
        cleanData, rawBackground, targetSNRDB);

    info = struct();
    info.TargetSNRDB = targetSNRDB;
    info.ActualSNRDB = localActualSNR(cleanData, background);
    info.NumBackgroundSources = nBackground;
    info.SourceIndices = selected(:);
end


function [noise, info] = localGenerateSensorNoise( ...
        cleanData, targetSNRDB, referenceMode)
    rawNoise = randn(size(cleanData));
    switch lower(char(referenceMode))
        case 'average'
            nChannels = size(rawNoise, 1);
            projector = eye(nChannels) - ...
                ones(nChannels) / nChannels;
            rawNoise = projector * rawNoise;
        case 'none'
            % No reference projection is required.
        otherwise
            error('SEAL:BenchmarkSimulation:UnknownReference', ...
                ['Sensor-noise generation requires ReferenceMode ' ...
                 '"average" or "none".']);
    end
    noise = localScaleToSNR(cleanData, rawNoise, targetSNRDB);

    info = struct();
    info.TargetSNRDB = targetSNRDB;
    info.ActualSNRDB = localActualSNR(cleanData, noise);
    info.ReferenceMode = char(referenceMode);
    info.ReferenceResidual = ...
        norm(mean(noise, 1), 2) / max(norm(noise, 'fro'), eps);
end


function scaled = localScaleToSNR(cleanData, noiseShape, targetSNRDB)
    signalNorm = norm(double(cleanData), 'fro');
    shapeNorm = norm(double(noiseShape), 'fro');
    if signalNorm <= eps || shapeNorm <= eps
        error('SEAL:BenchmarkSimulation:DegenerateSNRInput', ...
            'Signal and noise shape must both have nonzero energy.');
    end
    targetNoiseNorm = signalNorm / 10 ^ (targetSNRDB / 20);
    scaled = double(noiseShape) * (targetNoiseNorm / shapeNorm);
end


function value = localActualSNR(cleanData, noiseData)
    value = 20 * log10( ...
        norm(double(cleanData), 'fro') / ...
        max(norm(double(noiseData), 'fro'), eps));
end


function covariance = localNoiseCovariance(noiseData)
    centered = bsxfun(@minus, double(noiseData), ...
        mean(double(noiseData), 2));
    denominator = max(size(centered, 2) - 1, 1);
    covariance = (centered * centered') / denominator;
    covariance = (covariance + covariance') / 2;
end


function rankValue = localReferenceRank(referenceMode, nChannels)
    if strcmpi(referenceMode, 'average')
        rankValue = max(nChannels - 1, 0);
    else
        rankValue = nChannels;
    end
end


function [vertexAreaMM2, scaleToMM] = localVertexAreaMM2(cortex)
    vertices = double(cortex.Vertices);
    faces = double(cortex.Faces);
    first = vertices(faces(:, 1), :);
    edge12 = vertices(faces(:, 2), :) - first;
    edge13 = vertices(faces(:, 3), :) - first;
    faceArea = sqrt(sum(cross(edge12, edge13, 2) .^ 2, 2)) / 2;
    nVertices = size(vertices, 1);
    nFaces = size(faces, 1);
    rows = [faces(:, 1); faces(:, 2); faces(:, 3)];
    columns = repmat((1:nFaces)', 3, 1);
    values = repmat(faceArea, 3, 1);
    vertexArea = full(sum( ...
        sparse(rows, columns, values, nVertices, nFaces), 2)) / 3;
    scaleToMM = localCoordinateScaleToMM(vertices);
    vertexAreaMM2 = vertexArea * scaleToMM ^ 2;
end


function scale = localCoordinateScaleToMM(vertices)
    maximum = max(abs(double(vertices(:))));
    if maximum < 1
        scale = 1000;
    elseif maximum < 30
        scale = 10;
    else
        scale = 1;
    end
end
