function spec = seal_createAlgorithmSpec(varargin)
%SEAL_CREATEALGORITHMSPEC Create one registry-v2 algorithm specification.
%   spec = seal_createAlgorithmSpec('ID', id, ...) creates a scalar struct
%   with stable top-level and nested fields. All inputs are name-value pairs.
%
%   The Legacy field is a derived compatibility view. New code should use
%   CategoryID, SettingsTitle, and Parameters.
%#ok<*AGROW>

    parser = inputParser;
    parser.FunctionName = mfilename;
    parser.CaseSensitive = false;
    parser.PartialMatching = false;

    addParameter(parser, 'ID', '');
    addParameter(parser, 'DisplayName', '');
    addParameter(parser, 'Aliases', {});
    addParameter(parser, 'CategoryID', '');
    addParameter(parser, 'Order', Inf);
    addParameter(parser, 'SettingsTitle', '');
    addParameter(parser, 'Description', '');
    addParameter(parser, 'CitationKey', '');
    addParameter(parser, 'Version', '1.0');
    addParameter(parser, 'Enabled', true);
    addParameter(parser, 'Execution', struct());
    addParameter(parser, 'Parameters', []);
    addParameter(parser, 'Requirements', struct());
    addParameter(parser, 'Capabilities', struct());
    addParameter(parser, 'Output', struct());
    addParameter(parser, 'Migration', struct());
    addParameter(parser, 'LegacyParameterOrientation', 'column');
    parse(parser, varargin{:});

    values = parser.Results;
    identifier = localTextScalar(values.ID, 'ID');
    displayName = localTextScalar(values.DisplayName, 'DisplayName');
    if isempty(displayName)
        displayName = identifier;
    end

    executionDefaults = struct( ...
        'Solver', '', ...
        'Mode', 'standard', ...
        'Invoker', [], ...
        'PositionalInputs', {{}}, ...
        'ContextNameValues', {{}}, ...
        'Prepare', [], ...
        'OutputAdapter', [], ...
        'OutputCount', 2, ...
        'SourceOutputIndex', 1, ...
        'MetadataOutputIndex', 2);
    execution = localMergeStruct( ...
        executionDefaults, values.Execution, 'Execution');
    execution.Solver = localTextScalar(execution.Solver, 'Execution.Solver');
    execution.Mode = lower(localTextScalar( ...
        execution.Mode, 'Execution.Mode'));
    if localIsLegacyInvokerMode(execution.Invoker)
        execution.Mode = 'standard';
        execution.Invoker = [];
    else
        execution.Invoker = localCallable( ...
            execution.Invoker, 'Execution.Invoker');
    end
    if ~any(strcmp(execution.Mode, {'standard', 'custom'}))
        error('SEAL:AlgorithmSpec:InvalidExecutionMode', ...
            'Execution.Mode must be standard or custom.');
    end
    if strcmp(execution.Mode, 'standard') && ~isempty(execution.Invoker)
        error('SEAL:AlgorithmSpec:UnexpectedStandardInvoker', ...
            'Execution.Invoker must be empty when Execution.Mode is standard.');
    end
    if strcmp(execution.Mode, 'custom') && isempty(execution.Invoker)
        error('SEAL:AlgorithmSpec:MissingCustomInvoker', ...
            'Execution.Invoker is required when Execution.Mode is custom.');
    end
    execution.PositionalInputs = localTextCell( ...
        execution.PositionalInputs, 'Execution.PositionalInputs');
    execution.ContextNameValues = localTextCell( ...
        execution.ContextNameValues, 'Execution.ContextNameValues');
    execution.Prepare = localCallable( ...
        execution.Prepare, 'Execution.Prepare');
    execution.OutputAdapter = localCallable( ...
        execution.OutputAdapter, 'Execution.OutputAdapter');
    execution.OutputCount = localPositiveInteger( ...
        execution.OutputCount, 'Execution.OutputCount');
    execution.SourceOutputIndex = localOutputIndex( ...
        execution.SourceOutputIndex, execution.OutputCount, ...
        'Execution.SourceOutputIndex', false);
    execution.MetadataOutputIndex = localOutputIndex( ...
        execution.MetadataOutputIndex, execution.OutputCount, ...
        'Execution.MetadataOutputIndex', true);
    if execution.MetadataOutputIndex ~= 0 && ...
            execution.MetadataOutputIndex == execution.SourceOutputIndex
        error('SEAL:AlgorithmSpec:DuplicateOutputIndex', ...
            ['Execution.MetadataOutputIndex must differ from ' ...
             'Execution.SourceOutputIndex when metadata is declared.']);
    end

    outputDefaults = struct( ...
        'Layout', '', ...
        'LayoutResolver', [], ...
        'OrientationReduction', 'none', ...
        'ValueType', 'real', ...
        'Validator', []);
    output = localMergeStruct(outputDefaults, values.Output, 'Output');
    output.Layout = localTextScalar(output.Layout, 'Output.Layout');
    output.LayoutResolver = localCallable( ...
        output.LayoutResolver, 'Output.LayoutResolver');
    output.OrientationReduction = localTextScalar( ...
        output.OrientationReduction, 'Output.OrientationReduction');
    output.ValueType = localTextScalar( ...
        output.ValueType, 'Output.ValueType');
    output.Validator = localCallable( ...
        output.Validator, 'Output.Validator');

    parameters = localParameters(values.Parameters);

    order = values.Order;
    if ~(isnumeric(order) && isreal(order) && isscalar(order) && ...
            ~isnan(order))
        error('SEAL:AlgorithmSpec:InvalidOrder', ...
            'Order must be a real numeric scalar that is not NaN.');
    end

    spec = struct();
    spec.ID = identifier;
    spec.DisplayName = displayName;
    spec.Aliases = localTextCell(values.Aliases, 'Aliases');
    spec.CategoryID = localTextScalar(values.CategoryID, 'CategoryID');
    spec.Order = double(order);
    spec.SettingsTitle = localTextScalar( ...
        values.SettingsTitle, 'SettingsTitle');
    spec.Description = localTextScalar(values.Description, 'Description');
    spec.CitationKey = localTextScalar(values.CitationKey, 'CitationKey');
    spec.Version = localTextScalar(values.Version, 'Version');
    spec.Enabled = localLogicalScalar(values.Enabled, 'Enabled');
    spec.Execution = execution;
    spec.Parameters = parameters;
    spec.Requirements = localScalarStruct( ...
        values.Requirements, 'Requirements');
    spec.Capabilities = localScalarStruct( ...
        values.Capabilities, 'Capabilities');
    spec.Output = output;
    spec.Migration = localScalarStruct(values.Migration, 'Migration');

    % The compatibility view is generated once from canonical metadata.
    legacyOrientation = lower(localTextScalar( ...
        values.LegacyParameterOrientation, ...
        'LegacyParameterOrientation'));
    if ~any(strcmp(legacyOrientation, {'row', 'column'}))
        error('SEAL:AlgorithmSpec:InvalidLegacyParameterOrientation', ...
            'LegacyParameterOrientation must be row or column.');
    end
    legacyParameters = localLegacyParameters(parameters);
    if strcmp(legacyOrientation, 'row')
        legacyParameters = reshape(legacyParameters, 1, []);
    else
        legacyParameters = reshape(legacyParameters, [], 1);
    end

    spec.Legacy = struct();
    spec.Legacy.Parent = spec.CategoryID;
    spec.Legacy.Title = spec.SettingsTitle;
    spec.Legacy.Params = legacyParameters;
    spec.Legacy.ParameterOrientation = legacyOrientation;
end


function value = localTextScalar(value, fieldName)
    if isstring(value)
        if ~isscalar(value)
            error('SEAL:AlgorithmSpec:InvalidText', ...
                '%s must be a character vector or scalar string.', fieldName);
        end
        value = char(value);
    end

    if ~(ischar(value) && (isrow(value) || isempty(value)))
        error('SEAL:AlgorithmSpec:InvalidText', ...
            '%s must be a character vector or scalar string.', fieldName);
    end
end


function values = localTextCell(values, fieldName)
    if isempty(values)
        values = {};
        return;
    end

    if ischar(values)
        values = {values};
    elseif isstring(values)
        values = cellstr(values);
    elseif ~iscell(values)
        error('SEAL:AlgorithmSpec:InvalidTextCell', ...
            '%s must be a cell array of text values.', fieldName);
    end

    values = reshape(values, 1, []);
    for index = 1:numel(values)
        values{index} = localTextScalar(values{index}, sprintf( ...
            '%s{%d}', fieldName, index));
    end
end


function value = localLogicalScalar(value, fieldName)
    if islogical(value) && isscalar(value)
        return;
    end

    if isnumeric(value) && isscalar(value) && isfinite(value) && ...
            any(value == [0, 1])
        value = logical(value);
        return;
    end

    error('SEAL:AlgorithmSpec:InvalidLogical', ...
        '%s must be a scalar logical value.', fieldName);
end


function value = localCallable(value, fieldName)
    if isempty(value) || isa(value, 'function_handle')
        return;
    end

    value = localTextScalar(value, fieldName);
end


function result = localIsLegacyInvokerMode(value)
    result = false;
    if isstring(value) && isscalar(value)
        value = char(value);
    end
    if ischar(value) && isrow(value)
        result = any(strcmpi(strtrim(value), {'standard', 'prepared'}));
    end
end


function value = localPositiveInteger(value, fieldName)
    if ~(isnumeric(value) && isreal(value) && isscalar(value) && ...
            isfinite(value) && value >= 1 && value == fix(value))
        error('SEAL:AlgorithmSpec:InvalidPositiveInteger', ...
            '%s must be a finite positive integer.', fieldName);
    end
    value = double(value);
end


function value = localOutputIndex( ...
        value, outputCount, fieldName, allowZero)
    minimum = 1;
    if allowZero
        minimum = 0;
    end
    if ~(isnumeric(value) && isreal(value) && isscalar(value) && ...
            isfinite(value) && value >= minimum && ...
            value <= outputCount && value == fix(value))
        error('SEAL:AlgorithmSpec:InvalidOutputIndex', ...
            '%s must be an integer between %d and %d.', ...
            fieldName, minimum, outputCount);
    end
    value = double(value);
end


function value = localScalarStruct(value, fieldName)
    if isempty(value)
        value = struct();
    end

    if ~(isstruct(value) && isscalar(value))
        error('SEAL:AlgorithmSpec:InvalidStruct', ...
            '%s must be a scalar struct.', fieldName);
    end
end


function merged = localMergeStruct(defaults, value, fieldName)
    value = localScalarStruct(value, fieldName);
    merged = defaults;
    names = fieldnames(value);
    for index = 1:numel(names)
        merged.(names{index}) = value.(names{index});
    end
end


function parameters = localParameters(value)
    template = seal_createParameterSpec();
    if isempty(value)
        parameters = repmat(template, 0, 1);
        return;
    end

    if ~isstruct(value)
        error('SEAL:AlgorithmSpec:InvalidParameters', ...
            'Parameters must be an array of parameter specification structs.');
    end

    requiredFields = fieldnames(template);
    for index = 1:numel(value)
        missing = setdiff(requiredFields, fieldnames(value(index)));
        if ~isempty(missing)
            error('SEAL:AlgorithmSpec:InvalidParameters', ...
                'Parameter %d is missing fields: %s.', ...
                index, strjoin(missing, ', '));
        end
    end
    parameters = reshape(value, 1, []);
end


function legacyParameters = localLegacyParameters(parameters)
    legacyParameters = {};

    for index = 1:numel(parameters)
        parameter = parameters(index);
        legacy = parameter.Legacy;
        if isfield(legacy, 'Include')
            include = localLogicalScalar( ...
                legacy.Include, sprintf('Parameters(%d).Legacy.Include', index));
        else
            include = isfield(legacy, 'Key') && ~isempty(legacy.Key);
        end
        if ~include
            continue;
        end

        key = localLegacyValue(legacy, 'Key', parameter.Key);
        label = localLegacyValue(legacy, 'Label', parameter.Label);
        controlType = localLegacyValue( ...
            legacy, 'ControlType', localLegacyControlType(parameter.Type));
        defaultValue = localLegacyValue( ...
            legacy, 'Default', localLegacyDefault(parameter));
        choices = localLegacyValue(legacy, 'Choices', parameter.Choices);

        if isempty(choices)
            legacyParameters{end + 1, 1} = { ... %#ok<AGROW>
                key, label, controlType, defaultValue};
        else
            legacyParameters{end + 1, 1} = { ... %#ok<AGROW>
                key, label, controlType, defaultValue, choices};
        end
    end
end


function value = localLegacyValue(legacy, fieldName, fallback)
    if isfield(legacy, fieldName)
        value = legacy.(fieldName);
    else
        value = fallback;
    end
end


function controlType = localLegacyControlType(type)
    switch type
        case 'numeric'
            controlType = 'numeric';
        case {'logical', 'choice'}
            controlType = 'dropdown';
        otherwise
            controlType = 'edit';
    end
end


function value = localLegacyDefault(parameter)
    value = parameter.Default;
    if strcmp(parameter.Type, 'logical') && islogical(value) && isscalar(value)
        if value
            value = 'true';
        else
            value = 'false';
        end
    end
end
