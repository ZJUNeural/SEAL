function model = seal_loadForwardModelDescriptor(filePath, varargin)
%SEAL_LOADFORWARDMODELDESCRIPTOR Load a leadfield and its correspondence data.
%   MODEL = SEAL_LOADFORWARDMODELDESCRIPTOR(FILEPATH) loads one leadfield
%   matrix together with the channel labels, source coordinates, source
%   orientations, orientation count, reference convention, and provenance
%   needed by a controlled source-imaging benchmark.
%
%   Name-value options:
%       VariableName       Explicit matrix variable. One level of dotted
%                          struct notation is supported, for example
%                          "LeadField.Gain".
%       PreferredOrientation
%                          "auto" (default), "fixed", or "free".
%       NumOrientations    Explicit value overriding metadata inference.
%       ReferenceMode      "auto" (default), "average", "none", or
%                          "unknown".
%       LeadfieldUnit      Unit label used for provenance (default
%                          "unknown").
%       AverageReferenceTolerance
%                          Relative channel-mean tolerance used to identify
%                          average-referenced matrices (default 1e-10).
%
%   The returned MODEL is a scalar struct. MODEL.Leadfield contains the
%   numerical matrix; all other fields are compact metadata. This loader
%   never normalizes leadfield rows or columns.

    parser = inputParser;
    parser.FunctionName = mfilename;
    parser.CaseSensitive = false;
    parser.PartialMatching = false;
    addRequired(parser, 'filePath', @localIsExistingMatFile);
    addParameter(parser, 'VariableName', '', @localIsTextScalar);
    addParameter(parser, 'PreferredOrientation', 'auto', @localIsTextScalar);
    addParameter(parser, 'NumOrientations', [], @localOrientationOption);
    addParameter(parser, 'ReferenceMode', 'auto', @localIsTextScalar);
    addParameter(parser, 'LeadfieldUnit', 'unknown', @localIsTextScalar);
    addParameter(parser, 'AverageReferenceTolerance', 1e-10, ...
        @localPositiveScalar);
    parse(parser, filePath, varargin{:});

    filePath = char(parser.Results.filePath);
    preferredOrientation = localChoice( ...
        parser.Results.PreferredOrientation, ...
        {'auto', 'fixed', 'free'}, ...
        'SEAL:ForwardModel:InvalidPreferredOrientation');
    requestedReference = localChoice( ...
        parser.Results.ReferenceMode, ...
        {'auto', 'average', 'none', 'unknown'}, ...
        'SEAL:ForwardModel:InvalidReferenceMode');
    referenceTolerance = ...
        double(parser.Results.AverageReferenceTolerance);

    loaded = load(filePath, '-mat');
    [leadfield, variableName, containerName, container] = ...
        localFindLeadfield(loaded, parser.Results.VariableName, ...
            preferredOrientation);
    leadfield = double(leadfield);
    if ~(ismatrix(leadfield) && ~isempty(leadfield) && ...
            all(isfinite(leadfield(:))))
        error('SEAL:ForwardModel:InvalidLeadfield', ...
            'The selected leadfield must be a finite, nonempty 2-D matrix.');
    end

    gridLoc = localMetadataValue( ...
        loaded, container, ...
        {'GridLoc', 'SourceCoordinates', 'SourceLocations', 'Vertices'});
    if ~isempty(gridLoc)
        gridLoc = double(gridLoc);
        if ~(ismatrix(gridLoc) && size(gridLoc, 2) == 3 && ...
                all(isfinite(gridLoc(:))))
            error('SEAL:ForwardModel:InvalidSourceCoordinates', ...
                'GridLoc/source coordinates must be a finite N-by-3 matrix.');
        end
    end

    gridOrient = localMetadataValue( ...
        loaded, container, ...
        {'GridOrient', 'SourceOrientations', 'Normals', ...
         'VertNormals', 'CorticalNormals'});
    if ~isempty(gridOrient)
        gridOrient = double(gridOrient);
        if ~(ismatrix(gridOrient) && size(gridOrient, 2) == 3 && ...
                all(isfinite(gridOrient(:))))
            error('SEAL:ForwardModel:InvalidSourceOrientations', ...
                ['GridOrient/source orientations must be a finite ' ...
                 'N-by-3 matrix.']);
        end
    end

    channelNames = localMetadataValue( ...
        loaded, container, ...
        {'ChannelNames', 'ChannelLabels', 'Channels', 'SensorNames'});
    channelNames = localNormalizeLabels(channelNames);
    if ~isempty(channelNames) && ...
            numel(channelNames) ~= size(leadfield, 1)
        error('SEAL:ForwardModel:ChannelLabelCountMismatch', ...
            ['The number of channel labels (%d) must equal the number ' ...
             'of leadfield rows (%d).'], ...
            numel(channelNames), size(leadfield, 1));
    end

    orientationLabel = localMetadataValue( ...
        loaded, container, {'Orientation', 'OrientationType'});
    orientationLabel = localScalarText(orientationLabel);
    headModelType = localMetadataValue( ...
        loaded, container, {'HeadModelType', 'ModelType'});
    headModelType = localScalarText(headModelType);

    metadataOrientations = localMetadataValue( ...
        loaded, container, ...
        {'NumOrientations', 'OrientationCount', 'nOrientations'});
    nOrientations = localInferOrientations( ...
        parser.Results.NumOrientations, metadataOrientations, ...
        orientationLabel, gridLoc, size(leadfield, 2));
    if ~isempty(gridLoc)
        expectedColumns = size(gridLoc, 1) * nOrientations;
        if size(leadfield, 2) ~= expectedColumns
            error('SEAL:ForwardModel:SourceDimensionMismatch', ...
                ['Leadfield columns (%d) do not equal source locations ' ...
                 '(%d) times NumOrientations (%d).'], ...
                size(leadfield, 2), size(gridLoc, 1), nOrientations);
        end
        nLocations = size(gridLoc, 1);
    else
        if mod(size(leadfield, 2), nOrientations) ~= 0
            error('SEAL:ForwardModel:OrientationDimensionMismatch', ...
                ['Leadfield columns (%d) must be divisible by ' ...
                 'NumOrientations (%d).'], ...
                size(leadfield, 2), nOrientations);
        end
        nLocations = size(leadfield, 2) / nOrientations;
    end
    if ~isempty(gridOrient) && size(gridOrient, 1) ~= nLocations
        error('SEAL:ForwardModel:OrientationLocationMismatch', ...
            ['Source orientations contain %d rows, but the model has ' ...
             '%d source locations.'], size(gridOrient, 1), nLocations);
    end

    referenceResidual = localReferenceResidual(leadfield);
    declaredAverage = contains(lower(variableName), 'avgref') || ...
        contains(lower(orientationLabel), 'avgref') || ...
        contains(lower(orientationLabel), 'average');
    if strcmp(requestedReference, 'auto')
        if referenceResidual <= referenceTolerance
            referenceMode = 'average';
        elseif declaredAverage
            error('SEAL:ForwardModel:AverageReferenceMetadataConflict', ...
                ['The selected variable is labelled average-referenced, ' ...
                 'but its relative channel mean is %.6g.'], ...
                referenceResidual);
        else
            referenceMode = 'unknown';
        end
    else
        referenceMode = requestedReference;
    end
    if strcmp(referenceMode, 'average') && ...
            referenceResidual > referenceTolerance
        error('SEAL:ForwardModel:AverageReferenceViolation', ...
            ['ReferenceMode="average" requires a relative channel mean ' ...
             'not exceeding %.6g; observed %.6g.'], ...
            referenceTolerance, referenceResidual);
    end

    unitValue = localMetadataValue( ...
        loaded, container, {'LeadfieldUnit', 'GainUnit'});
    if isempty(unitValue)
        unitValue = parser.Results.LeadfieldUnit;
    end
    unitValue = localScalarText(unitValue);
    if isempty(unitValue)
        unitValue = 'unknown';
    end

    model = struct();
    model.SchemaVersion = 'phase5-forward-model-descriptor-v1';
    model.Leadfield = leadfield;
    model.FilePath = filePath;
    model.VariableName = variableName;
    model.ContainerName = containerName;
    model.NumSensors = size(leadfield, 1);
    model.NumColumns = size(leadfield, 2);
    model.NumLocations = nLocations;
    model.NumOrientations = nOrientations;
    model.ChannelNames = reshape(channelNames, [], 1);
    model.GridLoc = gridLoc;
    model.GridOrient = gridOrient;
    model.ReferenceMode = referenceMode;
    model.ReferenceResidual = referenceResidual;
    model.LeadfieldUnit = unitValue;
    model.OrientationLabel = orientationLabel;
    model.HeadModelType = headModelType;
    model.FrobeniusNorm = norm(leadfield, 'fro');
end


function [leadfield, variableName, containerName, container] = ...
        localFindLeadfield(loaded, requestedName, preferredOrientation)
    requestedName = strtrim(char(requestedName));
    if ~isempty(requestedName)
        [leadfield, variableName, containerName, container, found] = ...
            localExplicitVariable(loaded, requestedName);
        if ~found
            error('SEAL:ForwardModel:VariableNotFound', ...
                'Leadfield variable "%s" was not found.', requestedName);
        end
        if ~isnumeric(leadfield)
            error('SEAL:ForwardModel:VariableNotNumeric', ...
                'Leadfield variable "%s" is not numeric.', requestedName);
        end
        return;
    end

    candidates = localLeadfieldCandidates(preferredOrientation);
    [leadfield, variableName, found] = ...
        localCandidateFromStruct(loaded, candidates);
    if found
        containerName = '';
        container = loaded;
        return;
    end

    outerNames = fieldnames(loaded);
    for index = 1:numel(outerNames)
        value = loaded.(outerNames{index});
        if ~(isstruct(value) && isscalar(value))
            continue;
        end
        [leadfield, nestedName, found] = ...
            localCandidateFromStruct(value, candidates);
        if found
            containerName = outerNames{index};
            variableName = [containerName '.' nestedName];
            container = value;
            return;
        end
    end

    error('SEAL:ForwardModel:LeadfieldNotFound', ...
        ['No recognized leadfield matrix was found. Supply the exact ' ...
         'variable using the VariableName option.']);
end


function candidates = localLeadfieldCandidates(preferredOrientation)
    fixed = { ...
        'Leadfield_fixed_avgref', 'Gain_fixed_avgref', ...
        'L_fixed_avgref', 'Leadfield_fixed', 'Gain_fixed', ...
        'L_fixed', 'LeadField_fix'};
    free = { ...
        'Leadfield_free_avgref', 'Gain_free_avgref', ...
        'L_free_avgref', 'L_avgref', 'Gain_raw', ...
        'Leadfield_free', 'Gain_free', 'L_free'};
    generic = {'Leadfield', 'LeadField', 'Gain', 'L', 'Forward', 'G'};
    switch preferredOrientation
        case 'fixed'
            candidates = [fixed, generic, free];
        case 'free'
            candidates = [free, generic, fixed];
        otherwise
            candidates = [fixed, free, generic];
    end
end


function [value, actualName, found] = ...
        localCandidateFromStruct(structure, candidates)
    value = [];
    actualName = '';
    found = false;
    names = fieldnames(structure);
    for index = 1:numel(candidates)
        match = find(strcmpi(names, candidates{index}), 1, 'first');
        if isempty(match)
            continue;
        end
        candidate = structure.(names{match});
        if isnumeric(candidate) && ismatrix(candidate) && ...
                ~isempty(candidate)
            value = candidate;
            actualName = names{match};
            found = true;
            return;
        end
    end
end


function [value, variableName, containerName, container, found] = ...
        localExplicitVariable(loaded, requestedName)
    value = [];
    variableName = '';
    containerName = '';
    container = loaded;
    found = false;
    parts = strsplit(requestedName, '.');
    if numel(parts) > 2
        error('SEAL:ForwardModel:VariablePathTooDeep', ...
            'VariableName supports at most one struct level.');
    end

    [actualOuter, hasOuter] = localActualField(loaded, parts{1});
    if ~hasOuter
        return;
    end
    if numel(parts) == 1
        value = loaded.(actualOuter);
        variableName = actualOuter;
        found = true;
        return;
    end

    outerValue = loaded.(actualOuter);
    if ~(isstruct(outerValue) && isscalar(outerValue))
        return;
    end
    [actualInner, hasInner] = localActualField(outerValue, parts{2});
    if ~hasInner
        return;
    end
    value = outerValue.(actualInner);
    containerName = actualOuter;
    container = outerValue;
    variableName = [actualOuter '.' actualInner];
    found = true;
end


function value = localMetadataValue(loaded, container, aliases)
    [value, found] = localAliasedValue(container, aliases);
    if found
        return;
    end
    if ~isequal(container, loaded)
        [value, found] = localAliasedValue(loaded, aliases);
        if found
            return;
        end
    end
    value = [];
end


function [value, found] = localAliasedValue(structure, aliases)
    value = [];
    found = false;
    if ~(isstruct(structure) && isscalar(structure))
        return;
    end
    names = fieldnames(structure);
    for index = 1:numel(aliases)
        match = find(strcmpi(names, aliases{index}), 1, 'first');
        if ~isempty(match)
            value = structure.(names{match});
            found = true;
            return;
        end
    end
end


function [actualName, found] = localActualField(structure, requestedName)
    names = fieldnames(structure);
    match = find(strcmpi(names, requestedName), 1, 'first');
    found = ~isempty(match);
    if found
        actualName = names{match};
    else
        actualName = '';
    end
end


function nOrientations = localInferOrientations( ...
        requested, metadata, orientationLabel, gridLoc, nColumns)
    if ~isempty(requested)
        nOrientations = double(requested);
    elseif isnumeric(metadata) && isscalar(metadata) && ...
            isfinite(metadata) && any(double(metadata) == [1, 3])
        nOrientations = double(metadata);
    elseif contains(lower(orientationLabel), 'free') || ...
            contains(lower(orientationLabel), 'unconstrained')
        nOrientations = 3;
    elseif contains(lower(orientationLabel), 'fixed') || ...
            contains(lower(orientationLabel), 'normal')
        nOrientations = 1;
    elseif ~isempty(gridLoc)
        ratio = nColumns / size(gridLoc, 1);
        if any(ratio == [1, 3])
            nOrientations = ratio;
        else
            error('SEAL:ForwardModel:CannotInferOrientations', ...
                ['Leadfield columns and GridLoc rows imply an unsupported ' ...
                 'orientation count of %.6g.'], ratio);
        end
    else
        error('SEAL:ForwardModel:CannotInferOrientations', ...
            ['NumOrientations could not be inferred. Supply it explicitly ' ...
             'or include GridLoc/NumOrientations metadata.']);
    end
end


function labels = localNormalizeLabels(value)
    if isempty(value)
        labels = {};
    elseif isstring(value)
        labels = cellstr(value(:));
    elseif iscell(value)
        labels = cell(size(value));
        for index = 1:numel(value)
            if localIsTextScalar(value{index})
                labels{index} = strtrim(char(value{index}));
            else
                error('SEAL:ForwardModel:InvalidChannelLabels', ...
                    'Every channel label must be text.');
            end
        end
        labels = labels(:);
    elseif ischar(value)
        if isrow(value)
            labels = {strtrim(value)};
        else
            labels = cellstr(value);
        end
        labels = labels(:);
    else
        error('SEAL:ForwardModel:InvalidChannelLabels', ...
            'Channel labels must be a string, character, or cellstr array.');
    end
end


function value = localScalarText(input)
    if isempty(input)
        value = '';
    elseif localIsTextScalar(input)
        value = strtrim(char(input));
    else
        error('SEAL:ForwardModel:InvalidTextMetadata', ...
            'Text metadata must be a character vector or string scalar.');
    end
end


function residual = localReferenceResidual(leadfield)
    residual = norm(mean(leadfield, 1), 2) / ...
        max(norm(leadfield, 'fro'), eps);
end


function value = localChoice(input, choices, errorID)
    value = lower(strtrim(char(input)));
    value = strrep(value, '-', '_');
    if ~any(strcmp(value, choices))
        error(errorID, 'Unsupported value "%s".', char(input));
    end
end


function result = localIsExistingMatFile(value)
    result = localIsTextScalar(value) && isfile(char(value)) && ...
        endsWith(lower(char(value)), '.mat');
end


function result = localIsTextScalar(value)
    result = (ischar(value) && (isrow(value) || isempty(value))) || ...
        (isstring(value) && isscalar(value));
end


function result = localOrientationOption(value)
    result = isempty(value) || ...
        (isnumeric(value) && isreal(value) && isscalar(value) && ...
         isfinite(value) && any(double(value) == [1, 3]));
end


function result = localPositiveScalar(value)
    result = isnumeric(value) && isreal(value) && isscalar(value) && ...
        isfinite(value) && value > 0;
end
