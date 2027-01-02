function parameter = seal_solverParameter(key, value, varargin)
%SEAL_SOLVERPARAMETER Build a Registry V2 parameter with matching GUI defaults.
% The spec may override the inferred Type, Choices, SolverName, Visible
% and PassToSolver. Use seal_createParameterSpec for fully custom metadata.
    parser = inputParser;
    parser.PartialMatching = false;
    addParameter(parser, 'Type', '');
    addParameter(parser, 'Choices', {});
    addParameter(parser, 'SolverName', key);
    % The legacy binding flag describes the underlying control type.
    % Hiding a scalar setting affects Include, but preserves that binding.
    hasControl = ischar(value) || ...
        (isscalar(value) && (isnumeric(value) || islogical(value)));
    addParameter(parser, 'Visible', hasControl);
    addParameter(parser, 'PassToSolver', true);
    parse(parser, varargin{:});
    opts = parser.Results;

    type = opts.Type;
    if isempty(type)
        if ~isempty(opts.Choices)
            type = 'choice';
        elseif islogical(value) && isscalar(value)
            type = 'logical';
        elseif isnumeric(value) && ~isempty(value)
            type = 'numeric';
        elseif ischar(value)
            type = 'text';
        elseif iscell(value)
            type = 'cell';
        else
            type = 'any';
        end
    end

    legacy = struct('Include', opts.Visible, 'Key', key, ...
        'Label', key, 'PassedByGUI', hasControl);
    if strcmp(type, 'logical')
        legacy.ControlType = 'dropdown';
        legacy.Choices = {'true','false'};
        if value
            legacy.Default = 'true';
        else
            legacy.Default = 'false';
        end
    elseif strcmp(type, 'choice')
        legacy.ControlType = 'dropdown';
        legacy.Default = value;
        legacy.Choices = opts.Choices;
    elseif isnumeric(value) && isscalar(value)
        legacy.ControlType = 'numeric';
        legacy.Default = value;
    else
        legacy.ControlType = 'edit';
        legacy.Default = value;
    end

    parameter = seal_createParameterSpec( ...
        'Key', key, 'SolverName', opts.SolverName, 'Label', key, ...
        'Type', type, 'Default', value, 'Choices', opts.Choices, ...
        'Required', ~isempty(value), 'Visible', opts.Visible, ...
        'PassToSolver', opts.PassToSolver, 'Legacy', legacy, ...
        'SolverDefault', value, 'MigrationStatus', 'validated_snapshot', ...
        'Notes', 'Default from validated source.');
end
