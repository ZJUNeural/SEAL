function [isValid, report] = seal_validateAlgorithmCatalog(catalog, varargin)
%SEAL_VALIDATEALGORITHMCATALOG Validate registry-v2 catalog invariants.
%   [isValid, report] = seal_validateAlgorithmCatalog(catalog) checks the
%   catalog schema, parameter schema, and global case-insensitive uniqueness
%   of algorithm IDs and aliases.
%
%   seal_validateAlgorithmCatalog(catalog, 'ThrowOnError', true) throws one
%   summarized error when any invariant is violated.
%#ok<*AGROW>
%#ok<*MSNU>
%#ok<*NBRAK>
%#ok<*NBRAK2>

    parser = inputParser;
    parser.FunctionName = mfilename;
    parser.CaseSensitive = false;
    parser.PartialMatching = false;
    addParameter(parser, 'ThrowOnError', false, @localIsLogicalScalar);
    parse(parser, varargin{:});

    errors = {};
    warnings = {};

    categoryCount = 0;
    schemaVersion = '';
    if ~isstruct(catalog)
        errors{end + 1} = 'Catalog must be a struct array.'; %#ok<AGROW>
        algorithmCount = 0;
    else
        [algorithms, categories, sourceFiles, isWrapped, ...
            unwrapErrors, unwrapWarnings, schemaVersion] = ...
            localUnwrapCatalog(catalog);
        errors = [errors, unwrapErrors]; %#ok<AGROW>
        warnings = [warnings, unwrapWarnings]; %#ok<AGROW>
        algorithmCount = numel(algorithms);
        categoryCount = numel(categories);

        if isWrapped
            [errors, warnings] = localValidateCategories( ...
                categories, algorithms, sourceFiles, errors, warnings);
        end

        if isempty(algorithms)
            warnings{end + 1} = 'Catalog contains no algorithm specifications.'; %#ok<AGROW>
        else
            [errors, warnings] = localValidateSpecs( ...
                algorithms, errors, warnings);
        end
    end

    isValid = isempty(errors);
    report = struct();
    report.IsValid = isValid;
    report.AlgorithmCount = algorithmCount;
    report.CategoryCount = categoryCount;
    report.SchemaVersion = schemaVersion;
    report.Errors = reshape(errors, [], 1);
    report.Warnings = reshape(warnings, [], 1);

    shouldThrow = logical(parser.Results.ThrowOnError) || nargout == 0;
    if ~isValid && shouldThrow
        error('SEAL:AlgorithmCatalog:Invalid', ...
            'Algorithm catalog validation failed:\n- %s', ...
            strjoin(errors, '\n- '));
    end
end


function [algorithms, categories, sourceFiles, isWrapped, ...
        errors, warnings, schemaVersion] = localUnwrapCatalog(catalog)
    algorithms = repmat(struct(), 0, 1);
    categories = repmat(struct(), 0, 1);
    sourceFiles = {};
    errors = {};
    warnings = {};
    schemaVersion = '';
    isWrapped = isscalar(catalog) && isfield(catalog, 'SchemaVersion') && ...
        isfield(catalog, 'Algorithms');

    if ~isWrapped
        algorithms = catalog;
        warnings{end + 1} = [ ... %#ok<AGROW>
            'A bare specification array was supplied; scalar catalog ' ...
            'metadata was not validated.'];
        return;
    end

    requiredFields = {'SchemaVersion', 'Categories', ...
        'Algorithms', 'SourceFiles'};
    missing = setdiff(requiredFields, fieldnames(catalog));
    if ~isempty(missing)
        errors{end + 1} = sprintf( ... %#ok<AGROW>
            'Catalog is missing fields: %s.', strjoin(missing, ', '));
        return;
    end

    if localIsTextScalar(catalog.SchemaVersion)
        schemaVersion = char(catalog.SchemaVersion);
        if ~strcmp(schemaVersion, '2.0')
            errors{end + 1} = sprintf( ... %#ok<AGROW>
                'Unsupported catalog SchemaVersion "%s".', schemaVersion);
        end
    else
        errors{end + 1} = 'Catalog.SchemaVersion must be scalar text.'; %#ok<AGROW>
    end

    if isstruct(catalog.Algorithms)
        algorithms = catalog.Algorithms;
    else
        errors{end + 1} = 'Catalog.Algorithms must be a struct array.'; %#ok<AGROW>
    end
    if isstruct(catalog.Categories)
        categories = catalog.Categories;
    else
        errors{end + 1} = 'Catalog.Categories must be a struct array.'; %#ok<AGROW>
    end
    sourceFiles = catalog.SourceFiles;
end


function [errors, warnings] = localValidateCategories( ...
        categories, algorithms, sourceFiles, errors, warnings)
    requiredCategoryFields = {'ID', 'DisplayName', 'Order', 'SettingsTitle'};
    expectedCategoryIDs = {'minL2', 'beamformer', 'sparse', 'spatio'};

    if numel(categories) ~= 4
        errors{end + 1} = sprintf( ... %#ok<AGROW>
            'Catalog.Categories must contain exactly 4 entries, not %d.', ...
            numel(categories));
    end

    categoryIDs = {};
    categoryOrders = [];
    for categoryIndex = 1:numel(categories)
        category = categories(categoryIndex);
        prefix = sprintf('Category %d', categoryIndex);
        missing = setdiff(requiredCategoryFields, fieldnames(category));
        if ~isempty(missing)
            errors{end + 1} = sprintf( ... %#ok<AGROW>
                '%s is missing fields: %s.', ...
                prefix, strjoin(missing, ', '));
            continue;
        end

        textFields = {'ID', 'DisplayName', 'SettingsTitle'};
        for textIndex = 1:numel(textFields)
            fieldName = textFields{textIndex};
            if ~localIsTextScalar(category.(fieldName)) || ...
                    isempty(strtrim(char(category.(fieldName))))
                errors{end + 1} = sprintf( ... %#ok<AGROW>
                    '%s.%s must be nonempty scalar text.', ...
                    prefix, fieldName);
            end
        end

        if localIsTextScalar(category.ID)
            categoryIDs{end + 1} = lower(strtrim(char(category.ID))); %#ok<AGROW>
        end
        if ~(isnumeric(category.Order) && isreal(category.Order) && ...
                isscalar(category.Order) && isfinite(category.Order))
            errors{end + 1} = sprintf( ... %#ok<AGROW>
                '%s.Order must be a finite real scalar.', prefix);
        else
            categoryOrders(end + 1) = double(category.Order); %#ok<AGROW>
        end
    end

    if numel(unique(categoryIDs)) ~= numel(categoryIDs)
        errors{end + 1} = [ ... %#ok<AGROW>
            'Category IDs must be case-insensitively unique.'];
    end
    normalizedExpected = cellfun( ...
        @lower, expectedCategoryIDs, 'UniformOutput', false);
    if ~isequal(sort(categoryIDs), sort(normalizedExpected))
        errors{end + 1} = sprintf( ... %#ok<AGROW>
            'Category IDs must be exactly: %s.', ...
            strjoin(expectedCategoryIDs, ', '));
    end
    if numel(unique(categoryOrders)) ~= numel(categoryOrders)
        errors{end + 1} = 'Category Order values must be unique.'; %#ok<AGROW>
    end

    if ~(iscell(sourceFiles) && numel(sourceFiles) == numel(algorithms))
        errors{end + 1} = [ ... %#ok<AGROW>
            'Catalog.SourceFiles must be a cell array aligned with Algorithms.'];
    else
        for sourceIndex = 1:numel(sourceFiles)
            if ~localIsTextScalar(sourceFiles{sourceIndex}) || ...
                    isempty(sourceFiles{sourceIndex})
                errors{end + 1} = sprintf( ... %#ok<AGROW>
                    'Catalog.SourceFiles{%d} must be nonempty scalar text.', ...
                    sourceIndex);
            end
        end
    end

    if ~isempty(algorithms) && all(isfield(algorithms, 'CategoryID'))
        for algorithmIndex = 1:numel(algorithms)
            if localIsTextScalar(algorithms(algorithmIndex).CategoryID) && ...
                    ~any(strcmpi( ...
                    {categories.ID}, algorithms(algorithmIndex).CategoryID))
                errors{end + 1} = sprintf( ... %#ok<AGROW>
                    'Algorithm "%s" references unknown CategoryID "%s".', ...
                    algorithms(algorithmIndex).ID, ...
                    algorithms(algorithmIndex).CategoryID);
            end
        end
    end

end


function [errors, warnings] = localValidateSpecs(catalog, errors, warnings)
    requiredSpecFields = { ...
        'ID', 'DisplayName', 'Aliases', 'CategoryID', 'Order', ...
        'SettingsTitle', 'Description', 'CitationKey', 'Version', ...
        'Enabled', 'Execution', 'Parameters', 'Requirements', ...
        'Capabilities', 'Output', 'Migration', 'Legacy'};
    requiredExecutionFields = { ...
        'Solver', 'Mode', 'Invoker', 'PositionalInputs', ...
        'ContextNameValues', 'Prepare', 'OutputAdapter', ...
        'OutputCount', 'SourceOutputIndex', 'MetadataOutputIndex'};
    requiredOutputFields = { ...
        'Layout', 'LayoutResolver', 'OrientationReduction', ...
        'ValueType', 'Validator'};
    requiredParameterFields = { ...
        'Key', 'SolverName', 'Label', 'Type', 'Default', 'Choices', ...
        'Required', 'Visible', 'Persist', 'PassToSolver', 'UI', 'Legacy', ...
        'SolverDefault', 'MigrationStatus', 'Notes', 'Validation'};
    supportedTypes = {'logical', 'numeric', 'text', 'choice', 'cell', 'any'};

    identifiers = {};
    identifierOwners = {};
    orderValues = nan(numel(catalog), 1);

    for algorithmIndex = 1:numel(catalog)
        spec = catalog(algorithmIndex);
        prefix = sprintf('Algorithm %d', algorithmIndex);
        missing = setdiff(requiredSpecFields, fieldnames(spec));
        if ~isempty(missing)
            errors{end + 1} = sprintf('%s is missing fields: %s.', ... %#ok<AGROW>
                prefix, strjoin(missing, ', '));
            continue;
        end

        if ~localIsTextScalar(spec.ID) || isempty(strtrim(char(spec.ID)))
            errors{end + 1} = sprintf('%s has an empty or invalid ID.', prefix); %#ok<AGROW>
        else
            algorithmID = char(spec.ID);
            prefix = sprintf('Algorithm "%s"', algorithmID);
            identifiers{end + 1} = lower(strtrim(algorithmID)); %#ok<AGROW>
            identifierOwners{end + 1} = sprintf('%s ID', prefix); %#ok<AGROW>
        end

        textFields = {'DisplayName', 'CategoryID', 'SettingsTitle', ...
            'Description', 'CitationKey', 'Version'};
        for textIndex = 1:numel(textFields)
            fieldName = textFields{textIndex};
            if ~localIsTextScalar(spec.(fieldName))
                errors{end + 1} = sprintf( ... %#ok<AGROW>
                    '%s.%s must be scalar text.', prefix, fieldName);
            end
        end
        if localIsTextScalar(spec.CategoryID) && isempty(spec.CategoryID)
            errors{end + 1} = sprintf( ... %#ok<AGROW>
                '%s.CategoryID must not be empty.', prefix);
        end

        if ~localIsLogicalScalar(spec.Enabled)
            errors{end + 1} = sprintf( ... %#ok<AGROW>
                '%s.Enabled must be a scalar logical.', prefix);
        end

        if ~(isnumeric(spec.Order) && isreal(spec.Order) && ...
                isscalar(spec.Order) && ~isnan(spec.Order))
            errors{end + 1} = sprintf( ... %#ok<AGROW>
                '%s.Order must be a real scalar that is not NaN.', prefix);
        else
            orderValues(algorithmIndex) = double(spec.Order);
            if isinf(spec.Order)
                warnings{end + 1} = sprintf( ... %#ok<AGROW>
                    '%s uses the default infinite Order.', prefix);
            end
        end

        if ~iscell(spec.Aliases)
            errors{end + 1} = sprintf( ... %#ok<AGROW>
                '%s.Aliases must be a cell array of text.', prefix);
        else
            for aliasIndex = 1:numel(spec.Aliases)
                alias = spec.Aliases{aliasIndex};
                if ~localIsTextScalar(alias) || isempty(strtrim(char(alias)))
                    errors{end + 1} = sprintf( ... %#ok<AGROW>
                        '%s.Aliases{%d} must be nonempty scalar text.', ...
                        prefix, aliasIndex);
                else
                    identifiers{end + 1} = lower(strtrim(char(alias))); %#ok<AGROW>
                    identifierOwners{end + 1} = sprintf( ... %#ok<AGROW>
                        '%s alias "%s"', prefix, char(alias));
                end
            end
        end

        [errors, warnings] = localValidateExecution( ...
            spec.Execution, requiredExecutionFields, prefix, errors, warnings);
        [errors, warnings] = localValidateOutput( ...
            spec.Output, requiredOutputFields, prefix, errors, warnings);

        openStructFields = {'Requirements', 'Capabilities', 'Migration'};
        for structIndex = 1:numel(openStructFields)
            fieldName = openStructFields{structIndex};
            if ~(isstruct(spec.(fieldName)) && isscalar(spec.(fieldName)))
                errors{end + 1} = sprintf( ... %#ok<AGROW>
                    '%s.%s must be a scalar struct.', prefix, fieldName);
            end
        end

        if ~(isstruct(spec.Legacy) && isscalar(spec.Legacy) && ...
                all(isfield(spec.Legacy, {'Parent', 'Title', 'Params'})))
            errors{end + 1} = sprintf( ... %#ok<AGROW>
                '%s.Legacy must contain Parent, Title, and Params.', prefix);
        end

        [errors, warnings] = localValidateParameters( ...
            spec.Parameters, requiredParameterFields, supportedTypes, ...
            prefix, errors, warnings);
    end

    [errors, warnings] = localValidateIdentifierUniqueness( ...
        identifiers, identifierOwners, errors, warnings);

    categoryIDs = unique({catalog.CategoryID});
    for categoryIndex = 1:numel(categoryIDs)
        categoryMask = reshape( ...
            strcmp({catalog.CategoryID}, categoryIDs{categoryIndex}), [], 1);
        finiteOrders = orderValues(categoryMask & isfinite(orderValues));
        repeatedOrders = localRepeatedNumbers(finiteOrders);
        for index = 1:numel(repeatedOrders)
            warnings{end + 1} = sprintf( ... %#ok<AGROW>
                ['Order %g is used by multiple algorithms in category ' ...
                 '"%s"; ID provides the deterministic tie-break.'], ...
                repeatedOrders(index), categoryIDs{categoryIndex});
        end
    end
end


function [errors, warnings] = localValidateExecution( ...
        execution, requiredFields, prefix, errors, warnings)
    if ~(isstruct(execution) && isscalar(execution))
        errors{end + 1} = sprintf( ... %#ok<AGROW>
            '%s.Execution must be a scalar struct.', prefix);
        return;
    end

    missing = setdiff(requiredFields, fieldnames(execution));
    if ~isempty(missing)
        errors{end + 1} = sprintf( ... %#ok<AGROW>
            '%s.Execution is missing fields: %s.', ...
            prefix, strjoin(missing, ', '));
        return;
    end

    if ~localIsTextScalar(execution.Solver)
        errors{end + 1} = sprintf( ... %#ok<AGROW>
            '%s.Execution.Solver must be scalar text.', prefix);
    end

    if ~localIsTextScalar(execution.Mode)
        errors{end + 1} = sprintf( ... %#ok<AGROW>
            '%s.Execution.Mode must be scalar text.', prefix);
        executionMode = '';
    else
        executionMode = lower(strtrim(char(execution.Mode)));
        if ~any(strcmp(executionMode, {'standard', 'custom'}))
            errors{end + 1} = sprintf( ... %#ok<AGROW>
                '%s.Execution.Mode must be standard or custom.', prefix);
        end
    end

    if strcmp(executionMode, 'standard') && isempty(execution.Solver)
        errors{end + 1} = sprintf( ... %#ok<AGROW>
            '%s.Execution.Solver is required in standard mode.', prefix);
    elseif strcmp(executionMode, 'standard') && ~isempty(execution.Invoker)
        errors{end + 1} = sprintf( ... %#ok<AGROW>
            '%s.Execution.Invoker must be empty in standard mode.', prefix);
    elseif strcmp(executionMode, 'custom') && isempty(execution.Invoker)
        errors{end + 1} = sprintf( ... %#ok<AGROW>
            '%s.Execution.Invoker is required in custom mode.', prefix);
    elseif isempty(execution.Solver) && isempty(execution.Invoker)
        errors{end + 1} = sprintf( ... %#ok<AGROW>
            '%s.Execution must define Solver or Invoker.', prefix);
    end

    callableFields = {'Invoker', 'Prepare', 'OutputAdapter'};
    for index = 1:numel(callableFields)
        fieldName = callableFields{index};
        if ~localIsCallable(execution.(fieldName))
            errors{end + 1} = sprintf( ... %#ok<AGROW>
                '%s.Execution.%s must be empty, scalar text, or a function handle.', ...
                prefix, fieldName);
        end
    end

    cellFields = {'PositionalInputs', 'ContextNameValues'};
    for index = 1:numel(cellFields)
        fieldName = cellFields{index};
        if ~localIsTextCell(execution.(fieldName))
            errors{end + 1} = sprintf( ... %#ok<AGROW>
                '%s.Execution.%s must be a cell array of scalar text.', ...
                prefix, fieldName);
        end
    end

    if isempty(execution.PositionalInputs)
        warnings{end + 1} = sprintf( ... %#ok<AGROW>
            '%s declares no positional inputs.', prefix);
    end

    if ~localIsPositiveInteger(execution.OutputCount)
        errors{end + 1} = sprintf( ... %#ok<AGROW>
            '%s.Execution.OutputCount must be a finite positive integer.', ...
            prefix);
        return;
    end

    outputCount = double(execution.OutputCount);
    sourceIndexValid = localIsOutputIndex( ...
        execution.SourceOutputIndex, outputCount, false);
    metadataIndexValid = localIsOutputIndex( ...
        execution.MetadataOutputIndex, outputCount, true);
    if ~sourceIndexValid
        errors{end + 1} = sprintf( ... %#ok<AGROW>
            ['%s.Execution.SourceOutputIndex must be an integer ' ...
             'between 1 and OutputCount.'], prefix);
    end
    if ~metadataIndexValid
        errors{end + 1} = sprintf( ... %#ok<AGROW>
            ['%s.Execution.MetadataOutputIndex must be zero or an ' ...
             'integer between 1 and OutputCount.'], prefix);
    elseif sourceIndexValid && execution.MetadataOutputIndex ~= 0 && ...
            execution.MetadataOutputIndex == execution.SourceOutputIndex
        errors{end + 1} = sprintf( ... %#ok<AGROW>
            ['%s.Execution.MetadataOutputIndex must differ from ' ...
             'SourceOutputIndex when metadata is declared.'], prefix);
    end
end


function [errors, warnings] = localValidateOutput( ...
        output, requiredFields, prefix, errors, warnings)
    if ~(isstruct(output) && isscalar(output))
        errors{end + 1} = sprintf( ... %#ok<AGROW>
            '%s.Output must be a scalar struct.', prefix);
        return;
    end

    missing = setdiff(requiredFields, fieldnames(output));
    if ~isempty(missing)
        errors{end + 1} = sprintf( ... %#ok<AGROW>
            '%s.Output is missing fields: %s.', ...
            prefix, strjoin(missing, ', '));
        return;
    end

    textFields = {'Layout', 'OrientationReduction', 'ValueType'};
    for index = 1:numel(textFields)
        fieldName = textFields{index};
        if ~localIsTextScalar(output.(fieldName))
            errors{end + 1} = sprintf( ... %#ok<AGROW>
                '%s.Output.%s must be scalar text.', prefix, fieldName);
        end
    end

    callableFields = {'LayoutResolver', 'Validator'};
    for index = 1:numel(callableFields)
        fieldName = callableFields{index};
        if ~localIsCallable(output.(fieldName))
            errors{end + 1} = sprintf( ... %#ok<AGROW>
                '%s.Output.%s must be empty, scalar text, or a function handle.', ...
                prefix, fieldName);
        end
    end

    if isempty(output.Layout) && isempty(output.LayoutResolver)
        warnings{end + 1} = sprintf( ... %#ok<AGROW>
            '%s does not declare a static or dynamic output layout.', prefix);
    end
end


function [errors, warnings] = localValidateParameters( ...
        parameters, requiredFields, supportedTypes, prefix, errors, warnings)
    if ~isstruct(parameters)
        errors{end + 1} = sprintf( ... %#ok<AGROW>
            '%s.Parameters must be a struct array.', prefix);
        return;
    end

    keys = {};
    solverNames = {};
    for parameterIndex = 1:numel(parameters)
        parameter = parameters(parameterIndex);
        parameterPrefix = sprintf( ...
            '%s.Parameters(%d)', prefix, parameterIndex);
        missing = setdiff(requiredFields, fieldnames(parameter));
        if ~isempty(missing)
            errors{end + 1} = sprintf( ... %#ok<AGROW>
                '%s is missing fields: %s.', ...
                parameterPrefix, strjoin(missing, ', '));
            continue;
        end

        textFields = {'Key', 'SolverName', 'Label', 'Type', ...
            'MigrationStatus', 'Notes'};
        for textIndex = 1:numel(textFields)
            fieldName = textFields{textIndex};
            if ~localIsTextScalar(parameter.(fieldName))
                errors{end + 1} = sprintf( ... %#ok<AGROW>
                    '%s.%s must be scalar text.', ...
                    parameterPrefix, fieldName);
            end
        end

        if localIsTextScalar(parameter.Key)
            if isempty(strtrim(char(parameter.Key)))
                errors{end + 1} = sprintf( ... %#ok<AGROW>
                    '%s.Key must not be empty.', parameterPrefix);
            elseif ~isvarname(char(parameter.Key))
                errors{end + 1} = sprintf( ... %#ok<AGROW>
                    '%s.Key "%s" is not a valid MATLAB field name.', ...
                    parameterPrefix, char(parameter.Key));
            else
                keys{end + 1} = lower(strtrim(char(parameter.Key))); %#ok<AGROW>
            end
        end
        if localIsTextScalar(parameter.SolverName) && ...
                ~isempty(parameter.SolverName) && ...
                localIsLogicalScalar(parameter.PassToSolver) && ...
                logical(parameter.PassToSolver)
            if ~isvarname(char(parameter.SolverName))
                errors{end + 1} = sprintf( ... %#ok<AGROW>
                    '%s.SolverName "%s" is not a valid MATLAB field name.', ...
                    parameterPrefix, char(parameter.SolverName));
            else
                solverNames{end + 1} = lower(strtrim( ... %#ok<AGROW>
                    char(parameter.SolverName)));
            end
        end

        if localIsTextScalar(parameter.Type) && ...
                ~any(strcmpi(char(parameter.Type), supportedTypes))
            errors{end + 1} = sprintf( ... %#ok<AGROW>
                '%s.Type "%s" is unsupported.', ...
                parameterPrefix, char(parameter.Type));
        end

        if ~iscell(parameter.Choices)
            errors{end + 1} = sprintf( ... %#ok<AGROW>
                '%s.Choices must be a cell array.', parameterPrefix);
        elseif strcmpi(parameter.Type, 'choice') && ...
                isempty(parameter.Choices)
            errors{end + 1} = sprintf( ... %#ok<AGROW>
                '%s is a choice parameter but has no Choices.', parameterPrefix);
        end

        logicalFields = {'Required', 'Visible', 'Persist', 'PassToSolver'};
        for logicalIndex = 1:numel(logicalFields)
            fieldName = logicalFields{logicalIndex};
            if ~localIsLogicalScalar(parameter.(fieldName))
                errors{end + 1} = sprintf( ... %#ok<AGROW>
                    '%s.%s must be a scalar logical.', ...
                    parameterPrefix, fieldName);
            end
        end

        structFields = {'UI', 'Legacy', 'Validation'};
        for structIndex = 1:numel(structFields)
            fieldName = structFields{structIndex};
            if ~(isstruct(parameter.(fieldName)) && ...
                    isscalar(parameter.(fieldName)))
                errors{end + 1} = sprintf( ... %#ok<AGROW>
                    '%s.%s must be a scalar struct.', ...
                    parameterPrefix, fieldName);
            end
        end

        if isstruct(parameter.Legacy) && isscalar(parameter.Legacy) && ...
                isfield(parameter.Legacy, 'Include') && ...
                ~localIsLogicalScalar(parameter.Legacy.Include)
            errors{end + 1} = sprintf( ... %#ok<AGROW>
                '%s.Legacy.Include must be a scalar logical.', ...
                parameterPrefix);
        end

        if ~isempty(parameter.Default) && ...
                ~localDefaultHasCompatibleType( ...
                parameter.Default, parameter.Type, parameter.Choices)
            errors{end + 1} = sprintf( ... %#ok<AGROW>
                '%s.Default is incompatible with Type "%s".', ...
                parameterPrefix, char(parameter.Type));
        end
    end

    duplicateKeys = localRepeatedText(keys);
    for index = 1:numel(duplicateKeys)
        errors{end + 1} = sprintf( ... %#ok<AGROW>
            '%s has duplicate parameter Key "%s" (case-insensitive).', ...
            prefix, duplicateKeys{index});
    end

    duplicateSolverNames = localRepeatedText(solverNames);
    for index = 1:numel(duplicateSolverNames)
        errors{end + 1} = sprintf( ... %#ok<AGROW>
            '%s maps multiple parameters to SolverName "%s".', ...
            prefix, duplicateSolverNames{index});
    end
end


function [errors, warnings] = localValidateIdentifierUniqueness( ...
        identifiers, owners, errors, warnings)
    if isempty(identifiers)
        return;
    end

    [uniqueIdentifiers, ~, groups] = unique(identifiers);
    for index = 1:numel(uniqueIdentifiers)
        matches = find(groups == index);
        if numel(matches) > 1
            errors{end + 1} = sprintf( ... %#ok<AGROW>
                ['Algorithm identifier or alias "%s" is not globally ' ...
                 'unique: %s.'], ...
                uniqueIdentifiers{index}, strjoin(owners(matches), '; '));
        end
    end

end


function repeated = localRepeatedText(values)
    repeated = {};
    if isempty(values)
        return;
    end
    [uniqueValues, ~, groups] = unique(values);
    for index = 1:numel(uniqueValues)
        if sum(groups == index) > 1
            repeated{end + 1} = uniqueValues{index}; %#ok<AGROW>
        end
    end
end


function repeated = localRepeatedNumbers(values)
    repeated = [];
    if isempty(values)
        return;
    end
    [uniqueValues, ~, groups] = unique(values);
    for index = 1:numel(uniqueValues)
        if sum(groups == index) > 1
            repeated(end + 1) = uniqueValues(index); %#ok<AGROW>
        end
    end
end


function isCompatible = localDefaultHasCompatibleType(value, type, choices)
    if ~localIsTextScalar(type)
        isCompatible = false;
        return;
    end

    switch lower(char(type))
        case 'logical'
            isCompatible = localIsLogicalScalar(value) || ...
                (localIsTextScalar(value) && any(strcmpi( ...
                strtrim(char(value)), ...
                {'true', 'false', 'yes', 'no', 'on', 'off', '1', '0'})));
        case 'numeric'
            isCompatible = isnumeric(value) || islogical(value) || ...
                (localIsTextScalar(value) && ...
                ~isnan(str2double(strtrim(char(value)))));
        case 'text'
            isCompatible = localIsTextScalar(value);
        case 'choice'
            isCompatible = localMatchesChoice(value, choices);
        case 'cell'
            isCompatible = iscell(value);
        case 'any'
            isCompatible = true;
        otherwise
            isCompatible = false;
    end
end


function isMatch = localMatchesChoice(value, choices)
    isMatch = false;
    for index = 1:numel(choices)
        choice = choices{index};
        if localIsTextScalar(value) && localIsTextScalar(choice)
            if strcmpi(strtrim(char(value)), strtrim(char(choice)))
                isMatch = true;
                return;
            end
        elseif isequaln(value, choice)
            isMatch = true;
            return;
        end
    end
end


function result = localIsLogicalScalar(value)
    result = (islogical(value) && isscalar(value)) || ...
        (isnumeric(value) && isscalar(value) && isfinite(value) && ...
        any(value == [0, 1]));
end


function result = localIsTextScalar(value)
    result = (ischar(value) && (isrow(value) || isempty(value))) || ...
        (isstring(value) && isscalar(value));
end


function result = localIsTextCell(value)
    result = iscell(value);
    if ~result
        return;
    end
    for index = 1:numel(value)
        if ~localIsTextScalar(value{index})
            result = false;
            return;
        end
    end
end


function result = localIsCallable(value)
    result = isempty(value) || isa(value, 'function_handle') || ...
        localIsTextScalar(value);
end


function result = localIsPositiveInteger(value)
    result = isnumeric(value) && isreal(value) && isscalar(value) && ...
        isfinite(value) && value >= 1 && value == fix(value);
end


function result = localIsOutputIndex(value, outputCount, allowZero)
    minimum = 1;
    if allowZero
        minimum = 0;
    end
    result = isnumeric(value) && isreal(value) && isscalar(value) && ...
        isfinite(value) && value >= minimum && value <= outputCount && ...
        value == fix(value);
end
