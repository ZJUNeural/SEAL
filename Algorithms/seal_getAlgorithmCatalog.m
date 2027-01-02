function catalog = seal_getAlgorithmCatalog(varargin)
%SEAL_GETALGORITHMCATALOG Load the registry-v2 algorithm catalog.
%   catalog = seal_getAlgorithmCatalog() scans Algorithms/registry for
%   seal_spec_*.m and seal_spec_*.p functions, evaluates each
%   specification, validates the combined catalog, and returns a scalar
%   catalog struct. Algorithms are sorted by category order, algorithm
%   order, and canonical ID. When both formats are present for the same
%   function, the P-code file is used, matching MATLAB function precedence.
%
%   catalog = seal_getAlgorithmCatalog('refresh') bypasses the persistent
%   cache. The equivalent name-value form is:
%       seal_getAlgorithmCatalog('Refresh', true)

    persistent cachedCatalog cachedSignature cacheReady

    refreshRequested = localParseRefresh(varargin{:});
    registryFolder = fullfile(fileparts(mfilename('fullpath')), 'registry');
    if ~isfolder(registryFolder)
        error('SEAL:AlgorithmCatalog:RegistryFolderMissing', ...
            'Algorithm registry folder was not found: %s', registryFolder);
    end

    files = localFindRegistryFunctions(registryFolder, 'seal_spec_*');
    supportFiles = [ ...
        localFindRegistryFunctions(registryFolder, 'seal_createAlgorithmSpec')
        localFindRegistryFunctions(registryFolder, 'seal_createParameterSpec')
        localFindRegistryFunctions(fullfile(registryFolder, 'private'), 'seal_*')
        ];
    signatureFiles = localSortFiles([files; supportFiles]);
    signature = localFileSignature(signatureFiles);

    if ~refreshRequested && ~isempty(cacheReady) && cacheReady && ...
            isequal(signature, cachedSignature)
        catalog = cachedCatalog;
        return;
    end

    categories = localCategories();
    [algorithms, sourceFiles] = localLoadCatalog(files, registryFolder);
    [algorithms, sourceFiles] = localSortAlgorithms( ...
        algorithms, sourceFiles, categories);

    catalog = struct();
    catalog.SchemaVersion = '2.0';
    catalog.Categories = categories;
    catalog.Algorithms = algorithms;
    catalog.SourceFiles = sourceFiles;
    seal_validateAlgorithmCatalog(catalog, 'ThrowOnError', true);

    cachedCatalog = catalog;
    cachedSignature = signature;
    cacheReady = true;
end


function refreshRequested = localParseRefresh(varargin)
    if isscalar(varargin) && localIsTextScalar(varargin{1}) && ...
            strcmpi(strtrim(char(varargin{1})), 'refresh')
        refreshRequested = true;
        return;
    end

    parser = inputParser;
    parser.FunctionName = mfilename;
    parser.CaseSensitive = false;
    parser.PartialMatching = false;
    addParameter(parser, 'Refresh', false, @localIsLogicalScalar);
    parse(parser, varargin{:});
    refreshRequested = logical(parser.Results.Refresh);
end


function files = localSortFiles(files)
    if isempty(files)
        return;
    end

    names = {files.name};
    lowerNames = cellfun(@lower, names, 'UniformOutput', false);
    [~, indices] = sort(lowerNames);
    files = files(indices);
end


function files = localFindRegistryFunctions(registryFolder, namePattern)
%LOCALFINDREGISTRYFUNCTIONS Find one runnable file per registry function.
%   P-code is listed before source so a same-named .p/.m pair is loaded once
%   and the selected file mirrors MATLAB's resolver.

    pcodeFiles = dir(fullfile(registryFolder, [namePattern, '.p']));
    sourceFiles = dir(fullfile(registryFolder, [namePattern, '.m']));
    files = [pcodeFiles(~[pcodeFiles.isdir]); sourceFiles(~[sourceFiles.isdir])];
    if isempty(files)
        return;
    end

    baseNames = cell(1, numel(files));
    for index = 1:numel(files)
        [~, baseNames{index}] = fileparts(files(index).name);
        baseNames{index} = lower(baseNames{index});
    end
    [~, firstIndices] = unique(baseNames, 'stable');
    files = localSortFiles(files(firstIndices));
end


function signature = localFileSignature(files)
    pieces = cell(1, numel(files));
    for index = 1:numel(files)
        pieces{index} = sprintf('%s|%.15g|%d', ...
            lower(files(index).name), files(index).datenum, ...
            files(index).bytes);
    end
    signature = strjoin(pieces, ';');
end


function [algorithms, sourceFiles] = localLoadCatalog(files, registryFolder)
    wasOnPath = localFolderIsOnPath(registryFolder);
    if ~wasOnPath
        addpath(registryFolder);
        pathCleanup = onCleanup(@() rmpath(registryFolder));
    end
    rehash;

    if isempty(files)
        template = seal_createAlgorithmSpec();
        algorithms = repmat(template, 0, 1);
        sourceFiles = {};
        if ~wasOnPath
            delete(pathCleanup);
        end
        return;
    end

    specifications = cell(1, numel(files));
    for index = 1:numel(files)
        [~, functionName] = fileparts(files(index).name);
        try
            specification = feval(functionName);
        catch exception
            wrapped = MException( ...
                'SEAL:AlgorithmCatalog:SpecificationFailed', ...
                'Failed to load algorithm specification "%s".', ...
                functionName);
            wrapped = addCause(wrapped, exception);
            throwAsCaller(wrapped);
        end

        if ~(isstruct(specification) && isscalar(specification))
            error('SEAL:AlgorithmCatalog:InvalidSpecification', ...
                'Specification "%s" must return one scalar struct.', ...
                functionName);
        end
        specifications{index} = specification;
    end

    try
        algorithms = reshape([specifications{:}], 1, []);
    catch exception
        wrapped = MException( ...
            'SEAL:AlgorithmCatalog:InconsistentSpecifications', ...
            ['Algorithm specifications could not be concatenated. All ' ...
             'seal_spec_* functions must use seal_createAlgorithmSpec.']);
        wrapped = addCause(wrapped, exception);
        throwAsCaller(wrapped);
    end

    sourceFiles = cell(1, numel(files));
    for index = 1:numel(files)
        sourceFiles{index} = fullfile( ...
            'Algorithms', 'registry', files(index).name);
    end

    if ~wasOnPath
        delete(pathCleanup);
    end
end


function [algorithms, sourceFiles] = localSortAlgorithms( ...
        algorithms, sourceFiles, categories)
    if numel(algorithms) < 2
        algorithms = reshape(algorithms, 1, []);
        sourceFiles = reshape(sourceFiles, 1, []);
        return;
    end

    identifiers = {algorithms.ID};
    lowerIdentifiers = cellfun(@lower, identifiers, 'UniformOutput', false);
    [~, alphabeticalIndices] = sort(lowerIdentifiers);
    alphabeticalRank = zeros(numel(algorithms), 1);
    alphabeticalRank(alphabeticalIndices) = 1:numel(algorithms);

    categoryOrders = inf(numel(algorithms), 1);
    for algorithmIndex = 1:numel(algorithms)
        categoryIndex = find(strcmpi( ...
            {categories.ID}, algorithms(algorithmIndex).CategoryID), ...
            1, 'first');
        if ~isempty(categoryIndex)
            categoryOrders(algorithmIndex) = categories(categoryIndex).Order;
        end
    end
    algorithmOrders = reshape([algorithms.Order], [], 1);
    [~, indices] = sortrows( ...
        [categoryOrders, algorithmOrders, alphabeticalRank], [1, 2, 3]);
    algorithms = reshape(algorithms(indices), 1, []);
    sourceFiles = reshape(sourceFiles(indices), 1, []);
end


function categories = localCategories()
    categories = repmat(struct( ...
        'ID', '', ...
        'DisplayName', '', ...
        'Order', 0, ...
        'SettingsTitle', ''), 1, 4);

    categories(1) = struct( ...
        'ID', 'minL2', ...
        'DisplayName', 'Distributed Inverse Methods', ...
        'Order', 10, ...
        'SettingsTitle', 'Distributed Inverse Methods');
    categories(2) = struct( ...
        'ID', 'beamformer', ...
        'DisplayName', 'Beamforming Methods', ...
        'Order', 20, ...
        'SettingsTitle', 'Beamforming Methods');
    categories(3) = struct( ...
        'ID', 'sparse', ...
        'DisplayName', 'Sparse and Bayesian Methods', ...
        'Order', 30, ...
        'SettingsTitle', 'Sparse and Bayesian Methods');
    categories(4) = struct( ...
        'ID', 'spatio', ...
        'DisplayName', 'Spatiotemporal Methods', ...
        'Order', 40, ...
        'SettingsTitle', 'Spatiotemporal Methods');
end


function result = localFolderIsOnPath(folder)
    pathEntries = strsplit(path, pathsep);
    if ispc
        result = any(strcmpi(pathEntries, folder));
    else
        result = any(strcmp(pathEntries, folder));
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
