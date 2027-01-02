function [resolved, report] = seal_resolveAlgorithmParameters( ...
        specOrIdentifier, overrides, varargin)
%SEAL_RESOLVEALGORITHMPARAMETERS Resolve defaults and user overrides.
%   resolved = seal_resolveAlgorithmParameters(specOrIdentifier, overrides)
%   returns a struct keyed by canonical parameter Key. specOrIdentifier may
%   be an algorithm specification or an algorithm ID/alias. overrides may be
%   a scalar struct, containers.Map, or a name-value cell array.
%
%   Name-value option:
%       UnknownParameterPolicy - error (default), ignore, warn, or preserve.
%
%   Matching of parameter keys is case-insensitive. SolverName is also
%   accepted as an input alias. report.SolverParameters contains the same
%   resolved values keyed by SolverName.

    if nargin < 1
        error('SEAL:AlgorithmParameters:MissingSpecification', ...
            'An algorithm specification or identifier is required.');
    end
    if nargin < 2 || isempty(overrides)
        overrides = struct();
    end

    parser = inputParser;
    parser.FunctionName = mfilename;
    parser.CaseSensitive = false;
    parser.PartialMatching = false;
    addParameter(parser, 'UnknownParameterPolicy', 'error');
    parse(parser, varargin{:});
    unknownPolicy = lower(localTextScalar( ...
        parser.Results.UnknownParameterPolicy, ...
        'UnknownParameterPolicy'));
    supportedPolicies = {'error', 'ignore', 'warn', 'preserve'};
    if ~any(strcmp(unknownPolicy, supportedPolicies))
        error('SEAL:AlgorithmParameters:InvalidUnknownPolicy', ...
            ['UnknownParameterPolicy must be error, ignore, warn, ' ...
             'or preserve.']);
    end

    spec = localResolveSpec(specOrIdentifier);
    if ~isfield(spec, 'Parameters') || ~isstruct(spec.Parameters)
        error('SEAL:AlgorithmParameters:InvalidSpecification', ...
            'Algorithm specification must contain a Parameters struct array.');
    end

    [overrideKeys, overrideValues] = localOverrides(overrides);
    localRejectDuplicateOverrideKeys(overrideKeys);

    [lookupTokens, lookupIndices] = localParameterLookup(spec.Parameters);
    providedValues = cell(1, numel(spec.Parameters));
    wasProvided = false(1, numel(spec.Parameters));
    providedSourceKeys = cell(1, numel(spec.Parameters));
    unknownKeys = {};
    unknownValues = {};

    for overrideIndex = 1:numel(overrideKeys)
        normalizedKey = strtrim(overrideKeys{overrideIndex});
        match = find(strcmpi(lookupTokens, normalizedKey));
        if isempty(match)
            unknownKeys{end + 1} = overrideKeys{overrideIndex}; %#ok<AGROW>
            unknownValues{end + 1} = overrideValues{overrideIndex}; %#ok<AGROW>
            continue;
        end

        parameterIndex = unique(lookupIndices(match));
        if numel(parameterIndex) ~= 1
            error('SEAL:AlgorithmParameters:AmbiguousKey', ...
                'Parameter key "%s" maps to multiple parameters.', ...
                overrideKeys{overrideIndex});
        end
        if wasProvided(parameterIndex)
            error('SEAL:AlgorithmParameters:DuplicateKey', ...
                ['Parameter "%s" was provided more than once through ' ...
                 'case-insensitive keys or aliases.'], ...
                spec.Parameters(parameterIndex).Key);
        end

        providedValues{parameterIndex} = overrideValues{overrideIndex};
        providedSourceKeys{parameterIndex} = overrideKeys{overrideIndex};
        wasProvided(parameterIndex) = true;
    end

    if ~isempty(unknownKeys) && strcmp(unknownPolicy, 'error')
        error('SEAL:AlgorithmParameters:UnknownParameter', ...
            'Unknown parameter(s) for algorithm "%s": %s.', ...
            localSpecID(spec), strjoin(unknownKeys, ', '));
    elseif ~isempty(unknownKeys) && strcmp(unknownPolicy, 'warn')
        warning('SEAL:AlgorithmParameters:UnknownParameter', ...
            'Ignoring unknown parameter(s) for algorithm "%s": %s.', ...
            localSpecID(spec), strjoin(unknownKeys, ', '));
    end

    resolved = struct();
    solverParameters = struct();
    usedDefaults = {};
    canonicalProvidedKeys = {};
    skippedSolverKeys = {};

    for parameterIndex = 1:numel(spec.Parameters)
        parameter = spec.Parameters(parameterIndex);
        if wasProvided(parameterIndex)
            rawValue = providedValues{parameterIndex};
            canonicalProvidedKeys{end + 1} = parameter.Key; %#ok<AGROW>
        else
            rawValue = parameter.Default;
            usedDefaults{end + 1} = parameter.Key; %#ok<AGROW>
        end

        value = localConvertValue(rawValue, parameter);
        localValidateValue(value, parameter);

        if ~isvarname(parameter.Key)
            error('SEAL:AlgorithmParameters:InvalidKey', ...
                'Parameter Key "%s" is not a valid MATLAB field name.', ...
                parameter.Key);
        end
        resolved.(parameter.Key) = value;

        solverName = parameter.SolverName;
        if isempty(solverName)
            solverName = parameter.Key;
        end
        if parameter.PassToSolver
            if ~isvarname(solverName)
                error('SEAL:AlgorithmParameters:InvalidSolverName', ...
                    'SolverName "%s" is not a valid MATLAB field name.', ...
                    solverName);
            end
            if isfield(solverParameters, solverName)
                error('SEAL:AlgorithmParameters:DuplicateSolverName', ...
                    'Multiple parameters map to SolverName "%s".', solverName);
            end
            solverParameters.(solverName) = value;
        else
            skippedSolverKeys{end + 1} = parameter.Key; %#ok<AGROW>
        end
    end

    if strcmp(unknownPolicy, 'preserve')
        for unknownIndex = 1:numel(unknownKeys)
            key = unknownKeys{unknownIndex};
            if ~isvarname(key)
                error('SEAL:AlgorithmParameters:InvalidPreservedKey', ...
                    ['Unknown parameter "%s" cannot be preserved because ' ...
                     'it is not a valid MATLAB field name.'], key);
            end
            resolved.(key) = unknownValues{unknownIndex};
            solverParameters.(key) = unknownValues{unknownIndex};
        end
    end

    report = struct();
    report.AlgorithmID = localSpecID(spec);
    report.UnknownParameterPolicy = unknownPolicy;
    report.ProvidedKeys = reshape(canonicalProvidedKeys, 1, []);
    report.ProvidedSourceKeys = reshape( ...
        providedSourceKeys(wasProvided), 1, []);
    report.UsedDefaults = reshape(usedDefaults, 1, []);
    report.UnknownKeys = reshape(unknownKeys, 1, []);
    report.SkippedSolverKeys = reshape(skippedSolverKeys, 1, []);
    report.SolverParameters = solverParameters;
end


function spec = localResolveSpec(value)
    if isstruct(value)
        if ~isscalar(value)
            error('SEAL:AlgorithmParameters:InvalidSpecification', ...
                'Algorithm specification must be a scalar struct.');
        end
        spec = value;
        return;
    end

    if localIsTextScalar(value)
        spec = seal_getAlgorithmSpec(value);
        return;
    end

    error('SEAL:AlgorithmParameters:InvalidSpecification', ...
        'First input must be a scalar specification struct or ID/alias.');
end


function identifier = localSpecID(spec)
    if isfield(spec, 'ID') && localIsTextScalar(spec.ID) && ...
            ~isempty(spec.ID)
        identifier = char(spec.ID);
    else
        identifier = '<unspecified>';
    end
end


function [keys, values] = localOverrides(overrides)
    if isstruct(overrides)
        if ~isscalar(overrides)
            error('SEAL:AlgorithmParameters:InvalidOverrides', ...
                'Override struct must be scalar.');
        end
        keys = fieldnames(overrides);
        keys = reshape(keys, 1, []);
        values = cell(1, numel(keys));
        for index = 1:numel(keys)
            values{index} = overrides.(keys{index});
        end
        return;
    end

    if isa(overrides, 'containers.Map')
        mapKeys = overrides.keys;
        keys = cell(1, numel(mapKeys));
        values = cell(1, numel(mapKeys));
        for index = 1:numel(mapKeys)
            keys{index} = localTextScalar(mapKeys{index}, ...
                sprintf('override key %d', index));
            values{index} = overrides(mapKeys{index});
        end
        return;
    end

    if iscell(overrides)
        if mod(numel(overrides), 2) ~= 0
            error('SEAL:AlgorithmParameters:InvalidOverrides', ...
                'Name-value override cell array must contain an even number of elements.');
        end
        keys = cell(1, numel(overrides) / 2);
        values = cell(1, numel(overrides) / 2);
        for index = 1:numel(keys)
            keys{index} = localTextScalar(overrides{2 * index - 1}, ...
                sprintf('override key %d', index));
            values{index} = overrides{2 * index};
        end
        return;
    end

    error('SEAL:AlgorithmParameters:InvalidOverrides', ...
        ['Overrides must be a scalar struct, containers.Map, or a ' ...
         'name-value cell array.']);
end


function localRejectDuplicateOverrideKeys(keys)
    normalized = cellfun( ...
        @(value) lower(strtrim(value)), keys, 'UniformOutput', false);
    if numel(unique(normalized)) ~= numel(normalized)
        error('SEAL:AlgorithmParameters:DuplicateKey', ...
            'Override keys must be unique under case-insensitive matching.');
    end
end


function [tokens, indices] = localParameterLookup(parameters)
    tokens = {};
    indices = [];
    for parameterIndex = 1:numel(parameters)
        candidates = {parameters(parameterIndex).Key};
        if ~isempty(parameters(parameterIndex).SolverName)
            candidates{end + 1} = parameters(parameterIndex).SolverName; %#ok<AGROW>
        end

        for candidateIndex = 1:numel(candidates)
            candidate = lower(strtrim(char(candidates{candidateIndex})));
            existing = find(strcmp(tokens, candidate), 1, 'first');
            if isempty(existing)
                tokens{end + 1} = candidate; %#ok<AGROW>
                indices(end + 1) = parameterIndex; %#ok<AGROW>
            elseif indices(existing) ~= parameterIndex
                error('SEAL:AlgorithmParameters:AmbiguousSpecification', ...
                    ['Parameter lookup token "%s" is declared by more ' ...
                     'than one parameter.'], candidate);
            end
        end
    end
end


function value = localConvertValue(value, parameter)
    if isempty(value)
        return;
    end

    type = lower(char(parameter.Type));
    switch type
        case 'logical'
            value = localLogicalValue(value, parameter.Key);

        case 'numeric'
            if islogical(value)
                value = double(value);
            elseif isnumeric(value)
                % Preserve numeric shape and class supplied by the caller.
            elseif localIsTextScalar(value)
                converted = str2double(strtrim(char(value)));
                if isnan(converted)
                    error('SEAL:AlgorithmParameters:InvalidNumeric', ...
                        'Parameter "%s" must be numeric.', parameter.Key);
                end
                value = converted;
            else
                error('SEAL:AlgorithmParameters:InvalidNumeric', ...
                    'Parameter "%s" must be numeric.', parameter.Key);
            end

        case 'text'
            if localValidationKindIs(parameter.Validation, 'textOrNumeric') && ...
                    isnumeric(value)
                % Some legacy edit controls accept either a named strategy
                % or an explicit numeric covariance object.
            else
                value = localTextScalar(value, parameter.Key);
            end

        case 'choice'
            value = localChoiceValue( ...
                value, parameter.Choices, parameter.Key);

        case 'cell'
            if ~iscell(value)
                error('SEAL:AlgorithmParameters:InvalidCell', ...
                    'Parameter "%s" must be a cell array.', parameter.Key);
            end

        case 'any'
            % No conversion.

        otherwise
            error('SEAL:AlgorithmParameters:UnsupportedType', ...
                'Parameter "%s" has unsupported Type "%s".', ...
                parameter.Key, parameter.Type);
    end
end


function value = localLogicalValue(value, key)
    if islogical(value) && isscalar(value)
        return;
    end
    if isnumeric(value) && isscalar(value) && isfinite(value) && ...
            any(value == [0, 1])
        value = logical(value);
        return;
    end
    if localIsTextScalar(value)
        text = lower(strtrim(char(value)));
        if any(strcmp(text, {'true', 'yes', 'on', '1'}))
            value = true;
            return;
        elseif any(strcmp(text, {'false', 'no', 'off', '0'}))
            value = false;
            return;
        end
    end

    error('SEAL:AlgorithmParameters:InvalidLogical', ...
        'Parameter "%s" must be a scalar logical value.', key);
end


function value = localChoiceValue(value, choices, key)
    for index = 1:numel(choices)
        choice = choices{index};
        if localIsTextScalar(value) && localIsTextScalar(choice)
            if strcmpi(strtrim(char(value)), strtrim(char(choice)))
                value = choice;
                return;
            end
        elseif isequaln(value, choice)
            value = choice;
            return;
        end
    end

    printableChoices = cell(1, numel(choices));
    for index = 1:numel(choices)
        printableChoices{index} = localValueText(choices{index});
    end
    error('SEAL:AlgorithmParameters:InvalidChoice', ...
        'Parameter "%s" must be one of: %s.', ...
        key, strjoin(printableChoices, ', '));
end


function localValidateValue(value, parameter)
    if parameter.Required && isempty(value)
        error('SEAL:AlgorithmParameters:RequiredParameterMissing', ...
            'Required parameter "%s" has no value.', parameter.Key);
    end

    validation = parameter.Validation;
    if isempty(fieldnames(validation))
        return;
    end

    localValidateKind(value, validation, parameter.Key);

    localValidateFlag(value, validation, ...
        {'Nonempty', 'NonEmpty'}, @() ~isempty(value), ...
        parameter.Key, 'must not be empty');
    localValidateFlag(value, validation, ...
        {'Scalar'}, @() isscalar(value), ...
        parameter.Key, 'must be scalar');
    localValidateFlag(value, validation, ...
        {'Finite'}, @() isnumeric(value) && all(isfinite(value(:))), ...
        parameter.Key, 'must contain only finite numeric values');
    localValidateFlag(value, validation, ...
        {'Integer'}, @() isnumeric(value) && ...
        all(isfinite(value(:))) && all(value(:) == fix(value(:))), ...
        parameter.Key, 'must contain integer values');
    localValidateFlag(value, validation, ...
        {'Positive'}, @() isnumeric(value) && all(value(:) > 0), ...
        parameter.Key, 'must contain positive values');
    localValidateFlag(value, validation, ...
        {'Nonnegative', 'NonNegative'}, ...
        @() isnumeric(value) && all(value(:) >= 0), ...
        parameter.Key, 'must contain nonnegative values');

    [hasMinimum, minimum] = localFirstField( ...
        validation, {'Minimum', 'Min'});
    if hasMinimum && ~(isnumeric(value) && all(value(:) >= minimum))
        localValidationError(parameter.Key, sprintf( ...
            'must be greater than or equal to %s', localValueText(minimum)));
    end

    [hasMaximum, maximum] = localFirstField( ...
        validation, {'Maximum', 'Max'});
    if hasMaximum && ~(isnumeric(value) && all(value(:) <= maximum))
        localValidationError(parameter.Key, sprintf( ...
            'must be less than or equal to %s', localValueText(maximum)));
    end

    [hasSize, requiredSize] = localFirstField(validation, {'Size'});
    if hasSize && ~isequal(size(value), requiredSize)
        localValidationError(parameter.Key, sprintf( ...
            'must have size %s', mat2str(requiredSize)));
    end

    [hasNumElements, requiredNumElements] = localFirstField( ...
        validation, {'NumElements', 'Numel'});
    if hasNumElements && numel(value) ~= requiredNumElements
        localValidationError(parameter.Key, sprintf( ...
            'must contain %g elements', requiredNumElements));
    end

    [hasValidator, validator] = localFirstField( ...
        validation, {'Function', 'Validator'});
    if hasValidator && ~isempty(validator)
        if localIsTextScalar(validator)
            validator = str2func(char(validator));
        end
        if ~isa(validator, 'function_handle')
            localValidationError(parameter.Key, ...
                'declares an invalid custom validator');
        end
        try
            result = validator(value);
        catch exception
            wrapped = MException( ...
                'SEAL:AlgorithmParameters:CustomValidationFailed', ...
                'Custom validation failed for parameter "%s".', parameter.Key);
            wrapped = addCause(wrapped, exception);
            throwAsCaller(wrapped);
        end
        if ~(islogical(result) && isscalar(result) && result)
            localValidationError(parameter.Key, ...
                'failed its custom validation function');
        end
    end
end


function localValidateKind(value, validation, key)
    [hasKind, kind] = localFirstField(validation, {'Kind'});
    if ~hasKind || isempty(kind)
        return;
    end
    kind = lower(localTextScalar(kind, 'Validation.Kind'));

    switch kind
        case 'nonnegativescalar'
            isValid = isnumeric(value) && isreal(value) && isscalar(value) && ...
                isfinite(value) && value >= 0;
            requirement = 'must be a finite nonnegative scalar';
        case 'positivescalar'
            isValid = isnumeric(value) && isreal(value) && isscalar(value) && ...
                isfinite(value) && value > 0;
            requirement = 'must be a finite positive scalar';
        case 'nonnegativeinteger'
            isValid = isnumeric(value) && isreal(value) && isscalar(value) && ...
                isfinite(value) && value >= 0 && value == fix(value);
            requirement = 'must be a finite nonnegative integer';
        case 'positiveinteger'
            isValid = isnumeric(value) && isreal(value) && isscalar(value) && ...
                isfinite(value) && value > 0 && value == fix(value);
            requirement = 'must be a finite positive integer';
        case 'logicalscalar'
            isValid = islogical(value) && isscalar(value);
            requirement = 'must be a scalar logical value';
        case 'openunitinterval'
            isValid = isnumeric(value) && isreal(value) && isscalar(value) && ...
                isfinite(value) && value > 0 && value < 1;
            requirement = 'must lie strictly between 0 and 1';
        case 'halfopenunitinterval'
            isValid = isnumeric(value) && isreal(value) && isscalar(value) && ...
                isfinite(value) && value >= 0 && value < 1;
            requirement = 'must lie in the interval [0, 1)';
        case 'unitinterval'
            isValid = isnumeric(value) && isreal(value) && isscalar(value) && ...
                isfinite(value) && value >= 0 && value <= 1;
            requirement = 'must lie in the interval [0, 1]';
        case 'closedunitinterval'
            isValid = isnumeric(value) && isreal(value) && isscalar(value) && ...
                isfinite(value) && value >= 0 && value <= 1;
            requirement = 'must lie in the interval [0, 1]';
        case 'closedrange'
            [hasMinimum, minimum] = localFirstField( ...
                validation, {'Minimum', 'Min'});
            [hasMaximum, maximum] = localFirstField( ...
                validation, {'Maximum', 'Max'});
            isValid = hasMinimum && hasMaximum && isnumeric(value) && ...
                isreal(value) && isscalar(value) && isfinite(value) && ...
                value >= minimum && value <= maximum;
            requirement = 'must lie in the declared closed range';
        case 'numericchoice'
            [hasValues, allowedValues] = localFirstField( ...
                validation, {'Values'});
            isValid = hasValues && isnumeric(value) && isscalar(value) && ...
                any(value == allowedValues);
            requirement = 'must match one of Validation.Values';
        case 'integerset'
            [hasValues, allowedValues] = localFirstField( ...
                validation, {'Allowed', 'Values'});
            isValid = hasValues && isnumeric(value) && isreal(value) && ...
                isscalar(value) && isfinite(value) && value == fix(value) && ...
                any(value == allowedValues);
            requirement = 'must match one of the declared integer values';
        case 'textornumeric'
            isValid = localIsTextScalar(value) || isnumeric(value);
            requirement = 'must be scalar text or numeric';
        case 'textscalar'
            isValid = localIsTextScalar(value);
            requirement = 'must be scalar text';
        case 'nonemptytext'
            isValid = localIsTextScalar(value) && ...
                ~isempty(strtrim(char(value)));
            requirement = 'must be nonempty scalar text';
        case 'cell'
            isValid = iscell(value);
            requirement = 'must be a cell array';
        case 'legacyinvalidatlasplaceholder'
            isValid = isnumeric(value) && isscalar(value) && value == 0;
            requirement = 'must remain the legacy numeric zero placeholder';
        case {'choice', 'noiseobservationresource'}
            % Type conversion has already enforced the declared Choices.
            isValid = true;
            requirement = '';
        otherwise
            % Validation is extensible metadata. Unknown named validators are
            % left for a future runner rather than rejected here.
            isValid = true;
            requirement = '';
    end

    if ~isValid
        localValidationError(key, requirement);
    end
end


function result = localValidationKindIs(validation, expected)
    [hasKind, kind] = localFirstField(validation, {'Kind'});
    result = hasKind && localIsTextScalar(kind) && ...
        strcmpi(char(kind), expected);
end


function localValidateFlag(~, validation, fieldNames, predicate, key, message)
    [exists, enabled] = localFirstField(validation, fieldNames);
    if exists && localLogicalValue(enabled, fieldNames{1}) && ~predicate()
        localValidationError(key, message);
    end
end


function [exists, value] = localFirstField(structure, candidates)
    names = fieldnames(structure);
    exists = false;
    value = [];
    for index = 1:numel(candidates)
        match = find(strcmpi(names, candidates{index}), 1, 'first');
        if ~isempty(match)
            exists = true;
            value = structure.(names{match});
            return;
        end
    end
end


function localValidationError(key, requirement)
    error('SEAL:AlgorithmParameters:ValidationFailed', ...
        'Parameter "%s" %s.', key, requirement);
end


function text = localValueText(value)
    if localIsTextScalar(value)
        text = char(value);
    elseif isnumeric(value) || islogical(value)
        text = mat2str(value);
    else
        text = class(value);
    end
end


function value = localTextScalar(value, fieldName)
    if isstring(value)
        if ~isscalar(value)
            error('SEAL:AlgorithmParameters:InvalidText', ...
                '%s must be a character vector or scalar string.', fieldName);
        end
        value = char(value);
    end

    if ~(ischar(value) && (isrow(value) || isempty(value)))
        error('SEAL:AlgorithmParameters:InvalidText', ...
            '%s must be a character vector or scalar string.', fieldName);
    end
end


function result = localIsTextScalar(value)
    result = (ischar(value) && (isrow(value) || isempty(value))) || ...
        (isstring(value) && isscalar(value));
end
