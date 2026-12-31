function [pair, report] = seal_prepareForwardModelPair( ...
        simulationModel, sourceSpaceInfo, varargin)
%SEAL_PREPAREFORWARDMODELPAIR Build a validated simulation/inverse model pair.
%   [PAIR, REPORT] = SEAL_PREPAREFORWARDMODELPAIR(SIMMODEL, CORTEX, ...)
%   separates the leadfield used to generate sensor data from the leadfield
%   supplied to inverse algorithms.
%
%   SIMMODEL and the optional InverseModel are scalar descriptor structs
%   returned by seal_loadForwardModelDescriptor, or equivalent structs with
%   the same fields.
%
%   Name-value options:
%       InverseModel        Required when MismatchMethod is "provided".
%       MismatchMethod      "provided" (default) or "sensor_gain".
%       RelativeMismatch   Requested ||L_inv-L_sim||_F/||L_sim||_F for
%                          sensor_gain (default 0.05).
%       MismatchSeed       Nonnegative integer seed (default 62001).
%       RequireDistinct    Reject L_sim == L_inv (default true).
%       StrictCorrespondence
%                          Require channel labels, source coordinates,
%                          source orientations, and known reference
%                          metadata (default true).
%       CoordinateToleranceMM
%                          Maximum same-index coordinate discrepancy in mm
%                          (default 0.1).
%       OrientationToleranceDegrees
%                          Maximum normal-vector angle discrepancy
%                          (default 0.1 degrees).
%       AverageReferenceTolerance
%                          Relative channel-mean tolerance (default 1e-10).
%       DistinctTolerance  Relative mismatch regarded as zero (default
%                          1e-12).
%       RequirePositiveSensorGains
%                          Reject perturbations that reverse a sensor
%                          polarity (default true).
%
%   sensor_gain uses one sensor-level gain perturbation for every source
%   component. For average-referenced input, it applies the perturbation
%   through the same average-reference projector. The requested relative
%   Frobenius difference is obtained by scaling the perturbation, never by
%   normalizing rows or columns of either leadfield.

    parser = inputParser;
    parser.FunctionName = mfilename;
    parser.CaseSensitive = false;
    parser.PartialMatching = false;
    addRequired(parser, 'simulationModel', @localIsScalarStruct);
    addRequired(parser, 'sourceSpaceInfo', @localIsScalarStruct);
    addParameter(parser, 'InverseModel', [], ...
        @(x) isempty(x) || localIsScalarStruct(x));
    addParameter(parser, 'MismatchMethod', 'provided', @localIsTextScalar);
    addParameter(parser, 'RelativeMismatch', 0.05, ...
        @localNonnegativeScalar);
    addParameter(parser, 'MismatchSeed', 62001, @localSeed);
    addParameter(parser, 'RequireDistinct', true, @localLogicalScalar);
    addParameter(parser, 'StrictCorrespondence', true, ...
        @localLogicalScalar);
    addParameter(parser, 'CoordinateToleranceMM', 0.1, ...
        @localNonnegativeScalar);
    addParameter(parser, 'OrientationToleranceDegrees', 0.1, ...
        @localNonnegativeScalar);
    addParameter(parser, 'AverageReferenceTolerance', 1e-10, ...
        @localPositiveScalar);
    addParameter(parser, 'DistinctTolerance', 1e-12, ...
        @localPositiveScalar);
    addParameter(parser, 'RequirePositiveSensorGains', true, ...
        @localLogicalScalar);
    parse(parser, simulationModel, sourceSpaceInfo, varargin{:});

    method = localChoice( ...
        parser.Results.MismatchMethod, ...
        {'provided', 'sensor_gain'}, ...
        'SEAL:ForwardModelPair:UnsupportedMismatchMethod');
    strict = logical(parser.Results.StrictCorrespondence);
    referenceTolerance = ...
        double(parser.Results.AverageReferenceTolerance);
    coordinateTolerance = ...
        double(parser.Results.CoordinateToleranceMM);
    orientationTolerance = ...
        double(parser.Results.OrientationToleranceDegrees);
    distinctTolerance = double(parser.Results.DistinctTolerance);

    sourceSpace = localNormalizeSourceSpace(sourceSpaceInfo);
    simulation = localNormalizeModel( ...
        simulationModel, referenceTolerance);
    simulationCompatibility = localValidateModelAgainstSourceSpace( ...
        simulation, sourceSpace, strict, coordinateTolerance, ...
        orientationTolerance, referenceTolerance, 'simulation');

    gainFactors = [];
    gainStandardDeviation = NaN;
    mismatchSeed = [];
    rngGenerator = '';
    switch method
        case 'provided'
            if isempty(parser.Results.InverseModel)
                error('SEAL:ForwardModelPair:MissingInverseModel', ...
                    ['InverseModel is required when ' ...
                     'MismatchMethod="provided".']);
            end
            inverse = localNormalizeModel( ...
                parser.Results.InverseModel, referenceTolerance);

        case 'sensor_gain'
            if ~isempty(parser.Results.InverseModel)
                error('SEAL:ForwardModelPair:UnexpectedInverseModel', ...
                    ['InverseModel must be empty when ' ...
                     'MismatchMethod="sensor_gain".']);
            end
            requestedMismatch = double(parser.Results.RelativeMismatch);
            mismatchSeed = double(parser.Results.MismatchSeed);
            [inverse, gainFactors, gainStandardDeviation] = ...
                localSensorGainPerturbation( ...
                    simulation, requestedMismatch, mismatchSeed, ...
                    referenceTolerance, ...
                    logical(parser.Results.RequirePositiveSensorGains));
            rngGenerator = 'mt19937ar';
    end

    inverseCompatibility = localValidateModelAgainstSourceSpace( ...
        inverse, sourceSpace, strict, coordinateTolerance, ...
        orientationTolerance, referenceTolerance, 'inverse');
    pairCompatibility = localValidatePairCompatibility( ...
        simulation, inverse, strict, coordinateTolerance, ...
        orientationTolerance, referenceTolerance);

    difference = inverse.Leadfield - simulation.Leadfield;
    simulationNorm = norm(simulation.Leadfield, 'fro');
    if simulationNorm <= eps
        error('SEAL:ForwardModelPair:ZeroSimulationLeadfield', ...
            'The simulation leadfield must have a nonzero Frobenius norm.');
    end
    relativeMismatch = norm(difference, 'fro') / simulationNorm;
    if logical(parser.Results.RequireDistinct) && ...
            relativeMismatch <= distinctTolerance
        error('SEAL:ForwardModelPair:ModelsNotDistinct', ...
            ['L_sim and L_inv have relative Frobenius difference %.6g, ' ...
             'which does not exceed the distinctness tolerance %.6g.'], ...
            relativeMismatch, distinctTolerance);
    end
    if strcmp(method, 'sensor_gain')
        requestedMismatch = double(parser.Results.RelativeMismatch);
        numericalTolerance = max(1e-12, ...
            1e-10 * max(requestedMismatch, 1));
        if abs(relativeMismatch - requestedMismatch) > numericalTolerance
            error('SEAL:ForwardModelPair:MismatchControlFailure', ...
                ['Requested relative mismatch %.12g, but the achieved ' ...
                 'value is %.12g.'], ...
                requestedMismatch, relativeMismatch);
        end
    else
        requestedMismatch = NaN;
    end

    locationErrors = localLocationRelativeErrors( ...
        simulation.Leadfield, inverse.Leadfield, ...
        simulation.NumLocations, simulation.NumOrientations);
    finiteLocationErrors = locationErrors(isfinite(locationErrors));
    if isempty(finiteLocationErrors)
        error('SEAL:ForwardModelPair:UndefinedLocationErrors', ...
            'No finite per-location mismatch values could be computed.');
    end
    locationQ1 = localPercentile(finiteLocationErrors, 25);
    locationQ3 = localPercentile(finiteLocationErrors, 75);

    report = struct();
    report.SchemaVersion = 'phase5-forward-model-pair-report-v1';
    report.MismatchMethod = method;
    report.RequireDistinct = logical(parser.Results.RequireDistinct);
    report.StrictCorrespondence = strict;
    report.RelativeFrobeniusMismatch = relativeMismatch;
    report.RequestedRelativeMismatch = requestedMismatch;
    report.LocationRelativeErrorMedian = median(finiteLocationErrors);
    report.LocationRelativeErrorQ1 = locationQ1;
    report.LocationRelativeErrorQ3 = locationQ3;
    report.LocationRelativeErrorIQR = locationQ3 - locationQ1;
    report.LocationRelativeErrorMaximum = max(finiteLocationErrors);
    report.LocationRelativeErrorCount = numel(finiteLocationErrors);
    report.MismatchSeed = mismatchSeed;
    report.RNGGenerator = rngGenerator;
    report.SensorGainStandardDeviation = gainStandardDeviation;
    report.SensorGainMinimum = localEmptyOrMinimum(gainFactors);
    report.SensorGainMaximum = localEmptyOrMaximum(gainFactors);
    report.ReferenceMode = simulation.ReferenceMode;
    report.ReferenceResidualSimulation = ...
        localReferenceResidual(simulation.Leadfield);
    report.ReferenceResidualInverse = ...
        localReferenceResidual(inverse.Leadfield);
    report.NumSensors = simulation.NumSensors;
    report.NumLocations = simulation.NumLocations;
    report.NumOrientations = simulation.NumOrientations;
    report.CoordinateToleranceMM = coordinateTolerance;
    report.OrientationToleranceDegrees = orientationTolerance;
    report.AverageReferenceTolerance = referenceTolerance;
    report.SimulationModel = localModelSummary(simulation);
    report.InverseModel = localModelSummary(inverse);
    report.SimulationCompatibility = simulationCompatibility;
    report.InverseCompatibility = inverseCompatibility;
    report.PairCompatibility = pairCompatibility;

    pair = struct();
    pair.SchemaVersion = 'phase5-forward-model-pair-v1';
    pair.SimulationLeadfield = simulation.Leadfield;
    pair.InverseLeadfield = inverse.Leadfield;
    pair.NumSensors = simulation.NumSensors;
    pair.NumLocations = simulation.NumLocations;
    pair.NumOrientations = simulation.NumOrientations;
    pair.ReferenceMode = simulation.ReferenceMode;
    pair.MismatchMethod = method;
    pair.SensorGainFactors = gainFactors;
    pair.SimulationModel = report.SimulationModel;
    pair.InverseModel = report.InverseModel;
    pair.Report = report;
end


function model = localNormalizeModel(model, referenceTolerance)
    if ~isfield(model, 'Leadfield')
        error('SEAL:ForwardModelPair:MissingLeadfield', ...
            'Each model descriptor must contain Leadfield.');
    end
    leadfield = model.Leadfield;
    if ~(isnumeric(leadfield) && ismatrix(leadfield) && ...
            ~isempty(leadfield) && all(isfinite(leadfield(:))))
        error('SEAL:ForwardModelPair:InvalidLeadfield', ...
            'Leadfield must be a finite, nonempty numeric matrix.');
    end
    model.Leadfield = double(leadfield);
    model.NumSensors = size(model.Leadfield, 1);
    model.NumColumns = size(model.Leadfield, 2);

    model = localDefaultField(model, 'FilePath', '');
    model = localDefaultField(model, 'VariableName', '');
    model = localDefaultField(model, 'ContainerName', '');
    model = localDefaultField(model, 'ChannelNames', {});
    model.ChannelNames = localNormalizeLabels(model.ChannelNames);
    if ~isempty(model.ChannelNames) && ...
            numel(model.ChannelNames) ~= model.NumSensors
        error('SEAL:ForwardModelPair:ChannelLabelCountMismatch', ...
            'Channel label count (%d) must equal leadfield rows (%d).', ...
            numel(model.ChannelNames), model.NumSensors);
    end

    model = localDefaultField(model, 'GridLoc', []);
    if ~isempty(model.GridLoc)
        model.GridLoc = double(model.GridLoc);
        if ~(ismatrix(model.GridLoc) && size(model.GridLoc, 2) == 3 && ...
                all(isfinite(model.GridLoc(:))))
            error('SEAL:ForwardModelPair:InvalidSourceCoordinates', ...
                'GridLoc must be a finite N-by-3 matrix.');
        end
    end
    model = localDefaultField(model, 'GridOrient', []);
    if ~isempty(model.GridOrient)
        model.GridOrient = double(model.GridOrient);
        if ~(ismatrix(model.GridOrient) && ...
                size(model.GridOrient, 2) == 3 && ...
                all(isfinite(model.GridOrient(:))))
            error('SEAL:ForwardModelPair:InvalidSourceOrientations', ...
                'GridOrient must be a finite N-by-3 matrix.');
        end
    end

    if ~isfield(model, 'NumOrientations') || ...
            isempty(model.NumOrientations)
        if isfield(model, 'NumLocations') && ...
                ~isempty(model.NumLocations)
            inferred = model.NumColumns / double(model.NumLocations);
        elseif ~isempty(model.GridLoc)
            inferred = model.NumColumns / size(model.GridLoc, 1);
        else
            error('SEAL:ForwardModelPair:MissingOrientationCount', ...
                'NumOrientations cannot be inferred from the descriptor.');
        end
        model.NumOrientations = inferred;
    end
    if ~(isnumeric(model.NumOrientations) && ...
            isscalar(model.NumOrientations) && ...
            any(double(model.NumOrientations) == [1, 3]))
        error('SEAL:ForwardModelPair:InvalidOrientationCount', ...
            'NumOrientations must be 1 or 3.');
    end
    model.NumOrientations = double(model.NumOrientations);
    if mod(model.NumColumns, model.NumOrientations) ~= 0
        error('SEAL:ForwardModelPair:OrientationDimensionMismatch', ...
            ['Leadfield columns (%d) must be divisible by ' ...
             'NumOrientations (%d).'], ...
            model.NumColumns, model.NumOrientations);
    end
    model.NumLocations = model.NumColumns / model.NumOrientations;
    for locationIndex = 1:model.NumLocations
        columns = (locationIndex - 1) * model.NumOrientations + ...
            (1:model.NumOrientations);
        if norm(model.Leadfield(:, columns), 'fro') <= eps
            error('SEAL:ForwardModelPair:ZeroLocationLeadfield', ...
                ['Leadfield location %d has zero sensitivity across all ' ...
                 'of its orientation components.'], locationIndex);
        end
    end
    if ~isempty(model.GridLoc) && ...
            size(model.GridLoc, 1) ~= model.NumLocations
        error('SEAL:ForwardModelPair:SourceCoordinateCountMismatch', ...
            'GridLoc rows must equal the source-location count.');
    end
    if ~isempty(model.GridOrient) && ...
            size(model.GridOrient, 1) ~= model.NumLocations
        error('SEAL:ForwardModelPair:SourceOrientationCountMismatch', ...
            'GridOrient rows must equal the source-location count.');
    end

    model = localDefaultField(model, 'ReferenceMode', '');
    referenceResidual = localReferenceResidual(model.Leadfield);
    if isempty(model.ReferenceMode)
        if referenceResidual <= referenceTolerance
            model.ReferenceMode = 'average';
        else
            model.ReferenceMode = 'unknown';
        end
    else
        model.ReferenceMode = localChoice( ...
            model.ReferenceMode, ...
            {'average', 'none', 'unknown'}, ...
            'SEAL:ForwardModelPair:InvalidReferenceMode');
    end
    if strcmp(model.ReferenceMode, 'average') && ...
            referenceResidual > referenceTolerance
        error('SEAL:ForwardModelPair:AverageReferenceViolation', ...
            ['An average-referenced model has relative channel mean %.6g, ' ...
             'exceeding %.6g.'], ...
            referenceResidual, referenceTolerance);
    end
    model.ReferenceResidual = referenceResidual;

    model = localDefaultField(model, 'LeadfieldUnit', 'unknown');
    model.LeadfieldUnit = localScalarText(model.LeadfieldUnit);
    if isempty(model.LeadfieldUnit)
        model.LeadfieldUnit = 'unknown';
    end
    model = localDefaultField(model, 'OrientationLabel', '');
    model.OrientationLabel = localScalarText(model.OrientationLabel);
    model = localDefaultField(model, 'HeadModelType', '');
    model.HeadModelType = localScalarText(model.HeadModelType);
    model.FrobeniusNorm = norm(model.Leadfield, 'fro');
end


function sourceSpace = localNormalizeSourceSpace(sourceSpace)
    if ~isfield(sourceSpace, 'Vertices') || ...
            ~(isnumeric(sourceSpace.Vertices) && ...
              ismatrix(sourceSpace.Vertices) && ...
              size(sourceSpace.Vertices, 2) == 3 && ...
              all(isfinite(sourceSpace.Vertices(:))))
        error('SEAL:ForwardModelPair:InvalidSourceSpace', ...
            'sourceSpaceInfo.Vertices must be a finite N-by-3 matrix.');
    end
    sourceSpace.Vertices = double(sourceSpace.Vertices);
    sourceSpace.NormalsForValidation = [];
    aliases = {'Normals', 'VertNormals', 'GridOrient'};
    for index = 1:numel(aliases)
        if isfield(sourceSpace, aliases{index}) && ...
                ~isempty(sourceSpace.(aliases{index}))
            sourceSpace.NormalsForValidation = ...
                double(sourceSpace.(aliases{index}));
            break;
        end
    end
    if ~isempty(sourceSpace.NormalsForValidation) && ...
            ~(ismatrix(sourceSpace.NormalsForValidation) && ...
              size(sourceSpace.NormalsForValidation, 2) == 3 && ...
              size(sourceSpace.NormalsForValidation, 1) == ...
                size(sourceSpace.Vertices, 1) && ...
              all(isfinite(sourceSpace.NormalsForValidation(:))))
        error('SEAL:ForwardModelPair:InvalidSourceSpaceNormals', ...
            'Source-space normals must be a finite N-by-3 matrix.');
    end
end


function compatibility = localValidateModelAgainstSourceSpace( ...
        model, sourceSpace, strict, coordinateTolerance, ...
        orientationTolerance, referenceTolerance, role)
    if model.NumLocations ~= size(sourceSpace.Vertices, 1)
        error('SEAL:ForwardModelPair:SourceCountMismatch', ...
            ['The %s model has %d locations, while the source space ' ...
             'has %d vertices.'], role, model.NumLocations, ...
            size(sourceSpace.Vertices, 1));
    end

    if isempty(model.ChannelNames)
        channelStatus = 'unverified_missing_labels';
        if strict
            error('SEAL:ForwardModelPair:MissingChannelLabels', ...
                'Strict correspondence requires channel labels.');
        end
    else
        channelStatus = 'available';
    end

    if isempty(model.GridLoc)
        coordinateStatus = 'unverified_missing_coordinates';
        coordinateMaximum = NaN;
        if strict
            error('SEAL:ForwardModelPair:MissingSourceCoordinates', ...
                'Strict correspondence requires GridLoc.');
        end
    else
        coordinateDifferences = localCoordinateDifferencesMM( ...
            model.GridLoc, sourceSpace.Vertices);
        coordinateMaximum = max(coordinateDifferences);
        if coordinateMaximum > coordinateTolerance
            error('SEAL:ForwardModelPair:SourceSpaceCoordinateMismatch', ...
                ['The %s model and source space differ by up to %.6g mm ' ...
                 'at corresponding indices; tolerance is %.6g mm.'], ...
                role, coordinateMaximum, coordinateTolerance);
        end
        coordinateStatus = 'verified_identity_order';
    end

    if isempty(model.GridOrient) || ...
            isempty(sourceSpace.NormalsForValidation)
        orientationStatus = 'unverified_missing_orientations';
        orientationMaximum = NaN;
        if strict
            error('SEAL:ForwardModelPair:MissingSourceOrientations', ...
                ['Strict correspondence requires GridOrient and ' ...
                 'source-space normals.']);
        end
    else
        orientationAngles = localOrientationAnglesDegrees( ...
            model.GridOrient, sourceSpace.NormalsForValidation);
        orientationMaximum = max(orientationAngles);
        if orientationMaximum > orientationTolerance
            error('SEAL:ForwardModelPair:SourceSpaceOrientationMismatch', ...
                ['The %s model and source-space normals differ by up to ' ...
                 '%.6g degrees; tolerance is %.6g degrees.'], ...
                role, orientationMaximum, orientationTolerance);
        end
        orientationStatus = 'verified_same_direction';
    end

    if strcmp(model.ReferenceMode, 'unknown')
        referenceStatus = 'unverified_unknown';
        if strict
            error('SEAL:ForwardModelPair:UnknownReference', ...
                'Strict correspondence requires a known ReferenceMode.');
        end
    elseif strcmp(model.ReferenceMode, 'average')
        if localReferenceResidual(model.Leadfield) > referenceTolerance
            error('SEAL:ForwardModelPair:AverageReferenceViolation', ...
                'Average-reference validation failed.');
        end
        referenceStatus = 'verified_average';
    else
        referenceStatus = 'declared_none';
    end

    compatibility = struct();
    compatibility.Role = role;
    compatibility.ChannelStatus = channelStatus;
    compatibility.SourceCoordinateStatus = coordinateStatus;
    compatibility.SourceCoordinateMaximumDifferenceMM = ...
        coordinateMaximum;
    compatibility.OrientationStatus = orientationStatus;
    compatibility.OrientationMaximumDifferenceDegrees = ...
        orientationMaximum;
    compatibility.ReferenceStatus = referenceStatus;
end


function compatibility = localValidatePairCompatibility( ...
        simulation, inverse, strict, coordinateTolerance, ...
        orientationTolerance, referenceTolerance)
    if simulation.NumSensors ~= inverse.NumSensors
        error('SEAL:ForwardModelPair:SensorCountMismatch', ...
            'Simulation and inverse models must have the same sensor count.');
    end
    if simulation.NumLocations ~= inverse.NumLocations
        error('SEAL:ForwardModelPair:LocationCountMismatch', ...
            ['Simulation and inverse models must have the same source-' ...
             'location count.']);
    end
    if simulation.NumOrientations ~= inverse.NumOrientations
        error('SEAL:ForwardModelPair:OrientationCountMismatch', ...
            ['Simulation and inverse models must have the same ' ...
             'NumOrientations.']);
    end
    if ~isempty(simulation.OrientationLabel) && ...
            ~isempty(inverse.OrientationLabel) && ...
            ~strcmpi(simulation.OrientationLabel, ...
                inverse.OrientationLabel)
        error('SEAL:ForwardModelPair:OrientationLabelMismatch', ...
            ['Simulation and inverse orientation labels ("%s" and "%s") ' ...
             'do not match.'], ...
            simulation.OrientationLabel, inverse.OrientationLabel);
    elseif isempty(simulation.OrientationLabel) || ...
            isempty(inverse.OrientationLabel)
        orientationLabelStatus = 'unverified_missing_label';
    else
        orientationLabelStatus = 'verified_same';
    end
    if ~isequal(size(simulation.Leadfield), size(inverse.Leadfield))
        error('SEAL:ForwardModelPair:LeadfieldSizeMismatch', ...
            'Simulation and inverse leadfields must have equal size.');
    end

    if isempty(simulation.ChannelNames) || isempty(inverse.ChannelNames)
        channelStatus = 'unverified_missing_labels';
        if strict
            error('SEAL:ForwardModelPair:MissingChannelLabels', ...
                'Strict pair validation requires channel labels.');
        end
    elseif ~isequal(simulation.ChannelNames(:), inverse.ChannelNames(:))
        error('SEAL:ForwardModelPair:ChannelOrderMismatch', ...
            ['Simulation and inverse channel labels must match in the ' ...
             'same order.']);
    else
        channelStatus = 'verified_same_order';
    end

    if isempty(simulation.GridLoc) || isempty(inverse.GridLoc)
        coordinateStatus = 'unverified_missing_coordinates';
        coordinateMaximum = NaN;
        if strict
            error('SEAL:ForwardModelPair:MissingSourceCoordinates', ...
                'Strict pair validation requires GridLoc in both models.');
        end
    else
        coordinateDifferences = localCoordinateDifferencesMM( ...
            simulation.GridLoc, inverse.GridLoc);
        coordinateMaximum = max(coordinateDifferences);
        if coordinateMaximum > coordinateTolerance
            error('SEAL:ForwardModelPair:SourceOrderMismatch', ...
                ['Simulation and inverse source coordinates differ by up ' ...
                 'to %.6g mm; tolerance is %.6g mm.'], ...
                coordinateMaximum, coordinateTolerance);
        end
        coordinateStatus = 'verified_same_order';
    end

    if isempty(simulation.GridOrient) || isempty(inverse.GridOrient)
        orientationStatus = 'unverified_missing_orientations';
        orientationMaximum = NaN;
        if strict
            error('SEAL:ForwardModelPair:MissingSourceOrientations', ...
                ['Strict pair validation requires GridOrient in both ' ...
                 'models.']);
        end
    else
        orientationAngles = localOrientationAnglesDegrees( ...
            simulation.GridOrient, inverse.GridOrient);
        orientationMaximum = max(orientationAngles);
        if orientationMaximum > orientationTolerance
            error('SEAL:ForwardModelPair:OrientationBasisMismatch', ...
                ['Simulation and inverse source orientations differ by ' ...
                 'up to %.6g degrees; tolerance is %.6g degrees.'], ...
                orientationMaximum, orientationTolerance);
        end
        orientationStatus = 'verified_same_direction';
    end

    if ~strcmp(simulation.ReferenceMode, inverse.ReferenceMode)
        error('SEAL:ForwardModelPair:ReferenceMismatch', ...
            ['Simulation and inverse models use different reference ' ...
             'conventions ("%s" and "%s").'], ...
            simulation.ReferenceMode, inverse.ReferenceMode);
    end
    if strcmp(simulation.ReferenceMode, 'unknown') && strict
        error('SEAL:ForwardModelPair:UnknownReference', ...
            'Strict pair validation requires a known reference convention.');
    end
    if strcmp(simulation.ReferenceMode, 'average') && ...
            (localReferenceResidual(simulation.Leadfield) > ...
                referenceTolerance || ...
             localReferenceResidual(inverse.Leadfield) > ...
                referenceTolerance)
        error('SEAL:ForwardModelPair:AverageReferenceViolation', ...
            'At least one model violates the average-reference constraint.');
    end

    unitSimulation = lower(strtrim(simulation.LeadfieldUnit));
    unitInverse = lower(strtrim(inverse.LeadfieldUnit));
    if ~strcmp(unitSimulation, 'unknown') && ...
            ~strcmp(unitInverse, 'unknown') && ...
            ~strcmp(unitSimulation, unitInverse)
        error('SEAL:ForwardModelPair:UnitMismatch', ...
            'Simulation and inverse leadfield units do not match.');
    elseif strcmp(unitSimulation, 'unknown') || ...
            strcmp(unitInverse, 'unknown')
        unitStatus = 'unverified_unknown';
    else
        unitStatus = 'verified_same';
    end

    compatibility = struct();
    compatibility.ChannelStatus = channelStatus;
    compatibility.SourceCoordinateStatus = coordinateStatus;
    compatibility.SourceCoordinateMaximumDifferenceMM = ...
        coordinateMaximum;
    compatibility.OrientationStatus = orientationStatus;
    compatibility.OrientationMaximumDifferenceDegrees = ...
        orientationMaximum;
    compatibility.OrientationLabelStatus = orientationLabelStatus;
    compatibility.ReferenceStatus = ...
        ['verified_' simulation.ReferenceMode];
    compatibility.UnitStatus = unitStatus;
end


function [inverse, gainFactors, gainStandardDeviation] = ...
        localSensorGainPerturbation( ...
            simulation, requestedMismatch, seed, ...
            referenceTolerance, requirePositive)
    if requestedMismatch < 0
        error('SEAL:ForwardModelPair:InvalidMismatchMagnitude', ...
            'RelativeMismatch must be nonnegative.');
    end
    if simulation.NumSensors < 2
        error('SEAL:ForwardModelPair:InsufficientSensors', ...
            'sensor_gain requires at least two sensors.');
    end

    % An explicit stream prevents this helper from advancing or resetting
    % MATLAB's global random-number generator.
    stream = RandStream('mt19937ar', 'Seed', seed);
    gainDirection = randn(stream, simulation.NumSensors, 1);
    gainDirection = gainDirection - mean(gainDirection);
    directionStandardDeviation = std(gainDirection, 0);
    if directionStandardDeviation <= eps
        error('SEAL:ForwardModelPair:DegenerateGainDirection', ...
            'The generated sensor-gain direction is degenerate.');
    end
    gainDirection = gainDirection / directionStandardDeviation;

    unreferencedPerturbation = bsxfun( ...
        @times, gainDirection, simulation.Leadfield);
    if strcmp(simulation.ReferenceMode, 'average')
        nSensors = simulation.NumSensors;
        projector = eye(nSensors) - ones(nSensors) / nSensors;
        basePerturbation = projector * unreferencedPerturbation;
    elseif strcmp(simulation.ReferenceMode, 'none')
        basePerturbation = unreferencedPerturbation;
    else
        error('SEAL:ForwardModelPair:UnknownReferenceForPerturbation', ...
            ['sensor_gain requires ReferenceMode="average" or "none"; ' ...
             'the simulation model is "unknown".']);
    end

    baseNorm = norm(basePerturbation, 'fro');
    simulationNorm = norm(simulation.Leadfield, 'fro');
    if baseNorm <= eps || simulationNorm <= eps
        error('SEAL:ForwardModelPair:DegeneratePerturbation', ...
            'A nonzero sensor-gain perturbation could not be constructed.');
    end
    gainStandardDeviation = ...
        requestedMismatch * simulationNorm / baseNorm;
    gainFactors = 1 + gainStandardDeviation * gainDirection;
    if requirePositive && any(gainFactors <= 0)
        error('SEAL:ForwardModelPair:NonpositiveSensorGain', ...
            ['The requested mismatch produces a nonpositive sensor gain. ' ...
             'Use a smaller RelativeMismatch.']);
    end

    inverseLeadfield = simulation.Leadfield + ...
        gainStandardDeviation * basePerturbation;
    if strcmp(simulation.ReferenceMode, 'average') && ...
            localReferenceResidual(inverseLeadfield) > referenceTolerance
        error('SEAL:ForwardModelPair:AverageReferenceNotPreserved', ...
            ['The generated inverse leadfield does not preserve the ' ...
             'average-reference subspace.']);
    end

    inverse = simulation;
    inverse.Leadfield = inverseLeadfield;
    inverse.FilePath = '';
    inverse.VariableName = 'generated:sensor_gain';
    inverse.ContainerName = '';
    inverse.ReferenceResidual = ...
        localReferenceResidual(inverseLeadfield);
    inverse.FrobeniusNorm = norm(inverseLeadfield, 'fro');
end


function errors = localLocationRelativeErrors( ...
        simulationLeadfield, inverseLeadfield, ...
        nLocations, nOrientations)
    errors = nan(nLocations, 1);
    for locationIndex = 1:nLocations
        columns = (locationIndex - 1) * nOrientations + ...
            (1:nOrientations);
        simulationBlock = simulationLeadfield(:, columns);
        differenceBlock = inverseLeadfield(:, columns) - simulationBlock;
        denominator = norm(simulationBlock, 'fro');
        numerator = norm(differenceBlock, 'fro');
        if denominator > eps
            errors(locationIndex) = numerator / denominator;
        elseif numerator <= eps
            errors(locationIndex) = 0;
        else
            errors(locationIndex) = Inf;
        end
    end
end


function summary = localModelSummary(model)
    summary = struct();
    summary.FilePath = model.FilePath;
    summary.VariableName = model.VariableName;
    summary.ContainerName = model.ContainerName;
    summary.NumSensors = model.NumSensors;
    summary.NumColumns = model.NumColumns;
    summary.NumLocations = model.NumLocations;
    summary.NumOrientations = model.NumOrientations;
    summary.ReferenceMode = model.ReferenceMode;
    summary.ReferenceResidual = localReferenceResidual(model.Leadfield);
    summary.LeadfieldUnit = model.LeadfieldUnit;
    summary.OrientationLabel = model.OrientationLabel;
    summary.HeadModelType = model.HeadModelType;
    summary.FrobeniusNorm = norm(model.Leadfield, 'fro');
end


function differences = localCoordinateDifferencesMM(first, second)
    if ~isequal(size(first), size(second))
        error('SEAL:ForwardModelPair:CoordinateSizeMismatch', ...
            'Coordinate arrays must have equal size.');
    end
    firstMM = double(first) * localCoordinateScaleToMM(first);
    secondMM = double(second) * localCoordinateScaleToMM(second);
    differences = sqrt(sum((firstMM - secondMM) .^ 2, 2));
end


function scale = localCoordinateScaleToMM(coordinates)
    maximum = max(abs(double(coordinates(:))));
    if maximum < 1
        scale = 1000;
    elseif maximum < 30
        scale = 10;
    else
        scale = 1;
    end
end


function angles = localOrientationAnglesDegrees(first, second)
    if ~isequal(size(first), size(second))
        error('SEAL:ForwardModelPair:OrientationSizeMismatch', ...
            'Orientation arrays must have equal size.');
    end
    firstNorm = sqrt(sum(double(first) .^ 2, 2));
    secondNorm = sqrt(sum(double(second) .^ 2, 2));
    if any(firstNorm <= eps) || any(secondNorm <= eps)
        error('SEAL:ForwardModelPair:ZeroSourceOrientation', ...
            'Source orientation vectors must be nonzero.');
    end
    firstUnit = bsxfun(@rdivide, double(first), firstNorm);
    secondUnit = bsxfun(@rdivide, double(second), secondNorm);
    cosines = sum(firstUnit .* secondUnit, 2);
    cosines = min(max(cosines, -1), 1);
    angles = acosd(cosines);
end


function residual = localReferenceResidual(leadfield)
    residual = norm(mean(double(leadfield), 1), 2) / ...
        max(norm(double(leadfield), 'fro'), eps);
end


function percentile = localPercentile(values, requestedPercent)
    sortedValues = sort(double(values(:)));
    if isempty(sortedValues)
        percentile = NaN;
        return;
    end
    if numel(sortedValues) == 1
        percentile = sortedValues(1);
        return;
    end
    position = 1 + ...
        (numel(sortedValues) - 1) * requestedPercent / 100;
    lowerIndex = floor(position);
    upperIndex = ceil(position);
    fraction = position - lowerIndex;
    percentile = (1 - fraction) * sortedValues(lowerIndex) + ...
        fraction * sortedValues(upperIndex);
end


function value = localEmptyOrMinimum(values)
    if isempty(values)
        value = NaN;
    else
        value = min(values);
    end
end


function value = localEmptyOrMaximum(values)
    if isempty(values)
        value = NaN;
    else
        value = max(values);
    end
end


function structure = localDefaultField(structure, name, value)
    if ~isfield(structure, name) || isempty(structure.(name))
        structure.(name) = value;
    end
end


function labels = localNormalizeLabels(value)
    if isempty(value)
        labels = {};
    elseif isstring(value)
        labels = cellstr(value(:));
    elseif iscell(value)
        labels = cell(numel(value), 1);
        for index = 1:numel(value)
            if ~localIsTextScalar(value{index})
                error('SEAL:ForwardModelPair:InvalidChannelLabels', ...
                    'Every channel label must be text.');
            end
            labels{index} = strtrim(char(value{index}));
        end
    elseif ischar(value)
        if isrow(value)
            labels = {strtrim(value)};
        else
            labels = cellstr(value);
        end
        labels = labels(:);
    else
        error('SEAL:ForwardModelPair:InvalidChannelLabels', ...
            'Channel labels must be a string, character, or cellstr array.');
    end
end


function value = localScalarText(input)
    if isempty(input)
        value = '';
    elseif localIsTextScalar(input)
        value = strtrim(char(input));
    else
        error('SEAL:ForwardModelPair:InvalidTextMetadata', ...
            'Text metadata must be a character vector or string scalar.');
    end
end


function value = localChoice(input, choices, errorID)
    value = lower(strtrim(char(input)));
    value = strrep(value, '-', '_');
    if ~any(strcmp(value, choices))
        error(errorID, 'Unsupported value "%s".', char(input));
    end
end


function result = localIsScalarStruct(value)
    result = isstruct(value) && isscalar(value);
end


function result = localIsTextScalar(value)
    result = (ischar(value) && (isrow(value) || isempty(value))) || ...
        (isstring(value) && isscalar(value));
end


function result = localNonnegativeScalar(value)
    result = isnumeric(value) && isreal(value) && isscalar(value) && ...
        isfinite(value) && value >= 0;
end


function result = localPositiveScalar(value)
    result = isnumeric(value) && isreal(value) && isscalar(value) && ...
        isfinite(value) && value > 0;
end


function result = localSeed(value)
    result = isnumeric(value) && isreal(value) && isscalar(value) && ...
        isfinite(value) && value >= 0 && value == fix(value) && ...
        value <= double(intmax('uint32'));
end


function result = localLogicalScalar(value)
    result = (islogical(value) && isscalar(value)) || ...
        (isnumeric(value) && isreal(value) && isscalar(value) && ...
         isfinite(value) && any(value == [0, 1]));
end
