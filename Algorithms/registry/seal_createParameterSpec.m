function parameter = seal_createParameterSpec(varargin)
%SEAL_CREATEPARAMETERSPEC Create one registry-v2 parameter specification.
%   parameter = seal_createParameterSpec('Key', key, ...) creates a scalar
%   struct with a stable field set. All inputs are name-value pairs.
%
%   Supported parameter types are:
%       logical, numeric, text, choice, cell, and any.
%
%   The Legacy field may contain partial legacy GUI metadata. Missing legacy
%   values are derived by seal_createAlgorithmSpec when it constructs the
%   compatibility params table.

    parser = inputParser;
    parser.FunctionName = mfilename;
    parser.CaseSensitive = false;
    parser.PartialMatching = false;

    addParameter(parser, 'Key', '');
    addParameter(parser, 'SolverName', '');
    addParameter(parser, 'Label', '');
    addParameter(parser, 'Type', 'any');
    addParameter(parser, 'Default', []);
    addParameter(parser, 'Choices', {});
    addParameter(parser, 'Required', false);
    addParameter(parser, 'Visible', true);
    addParameter(parser, 'Persist', true);
    addParameter(parser, 'PassToSolver', true);
    addParameter(parser, 'UI', struct());
    addParameter(parser, 'Legacy', struct());
    addParameter(parser, 'SolverDefault', []);
    addParameter(parser, 'MigrationStatus', '');
    addParameter(parser, 'Notes', '');
    addParameter(parser, 'Validation', struct());
    parse(parser, varargin{:});

    values = parser.Results;
    key = localTextScalar(values.Key, 'Key');
    solverName = localTextScalar(values.SolverName, 'SolverName');
    label = localTextScalar(values.Label, 'Label');
    type = lower(localTextScalar(values.Type, 'Type'));

    supportedTypes = {'logical', 'numeric', 'text', 'choice', 'cell', 'any'};
    if ~any(strcmp(type, supportedTypes))
        error('SEAL:ParameterSpec:UnsupportedType', ...
            'Unsupported parameter type "%s".', type);
    end

    if isempty(solverName)
        solverName = key;
    end
    if isempty(label)
        label = key;
    end

    parameter = struct();
    parameter.Key = key;
    parameter.SolverName = solverName;
    parameter.Label = label;
    parameter.Type = type;
    parameter.Default = values.Default;
    parameter.Choices = localChoices(values.Choices);
    parameter.Required = localLogicalScalar(values.Required, 'Required');
    parameter.Visible = localLogicalScalar(values.Visible, 'Visible');
    parameter.Persist = localLogicalScalar(values.Persist, 'Persist');
    parameter.PassToSolver = localLogicalScalar( ...
        values.PassToSolver, 'PassToSolver');
    parameter.UI = localScalarStruct(values.UI, 'UI');
    parameter.Legacy = localScalarStruct(values.Legacy, 'Legacy');
    parameter.SolverDefault = values.SolverDefault;
    parameter.MigrationStatus = localTextScalar( ...
        values.MigrationStatus, 'MigrationStatus');
    parameter.Notes = localTextScalar(values.Notes, 'Notes');
    parameter.Validation = localScalarStruct( ...
        values.Validation, 'Validation');
end


function value = localTextScalar(value, fieldName)
    if isstring(value)
        if ~isscalar(value)
            error('SEAL:ParameterSpec:InvalidText', ...
                '%s must be a character vector or scalar string.', fieldName);
        end
        value = char(value);
    end

    if ~(ischar(value) && (isrow(value) || isempty(value)))
        error('SEAL:ParameterSpec:InvalidText', ...
            '%s must be a character vector or scalar string.', fieldName);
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

    error('SEAL:ParameterSpec:InvalidLogical', ...
        '%s must be a scalar logical value.', fieldName);
end


function value = localScalarStruct(value, fieldName)
    if isempty(value)
        value = struct();
    end

    if ~(isstruct(value) && isscalar(value))
        error('SEAL:ParameterSpec:InvalidStruct', ...
            '%s must be a scalar struct.', fieldName);
    end
end


function choices = localChoices(value)
    if isempty(value)
        choices = {};
    elseif iscell(value)
        choices = reshape(value, 1, []);
    elseif isstring(value)
        choices = reshape(cellstr(value), 1, []);
    elseif ischar(value)
        choices = {value};
    elseif isnumeric(value) || islogical(value)
        choices = reshape(num2cell(value), 1, []);
    else
        error('SEAL:ParameterSpec:InvalidChoices', ...
            ['Choices must be a cell array, string array, character ' ...
             'vector, or numeric/logical array.']);
    end
end
