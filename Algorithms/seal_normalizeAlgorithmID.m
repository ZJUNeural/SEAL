function canonicalID = seal_normalizeAlgorithmID(identifier, varargin)
%SEAL_NORMALIZEALGORITHMID Resolve an algorithm ID or alias.
%   canonicalID = seal_normalizeAlgorithmID(identifier) performs a trimmed,
%   case-insensitive lookup across canonical IDs and aliases.
%
%   Optional name-value inputs:
%       Catalog - An already loaded catalog.
%       Refresh - Refresh the catalog before lookup.

    if nargin < 1
        error('SEAL:AlgorithmCatalog:MissingIdentifier', ...
            'An algorithm ID or alias is required.');
    end

    identifier = localTextScalar(identifier, 'identifier');
    identifier = strtrim(identifier);
    if isempty(identifier)
        error('SEAL:AlgorithmCatalog:EmptyIdentifier', ...
            'Algorithm ID or alias must not be empty.');
    end

    parser = inputParser;
    parser.FunctionName = mfilename;
    parser.CaseSensitive = false;
    parser.PartialMatching = false;
    addParameter(parser, 'Catalog', []);
    addParameter(parser, 'Refresh', false, @localIsLogicalScalar);
    parse(parser, varargin{:});

    catalog = parser.Results.Catalog;
    if isempty(catalog)
        if logical(parser.Results.Refresh)
            catalog = seal_getAlgorithmCatalog('refresh');
        else
            catalog = seal_getAlgorithmCatalog();
        end
    elseif ~isstruct(catalog)
        error('SEAL:AlgorithmCatalog:InvalidCatalog', ...
            'Catalog must be a struct array.');
    end

    algorithms = localAlgorithms(catalog);
    lookup = identifier;
    matches = false(1, numel(algorithms));
    for index = 1:numel(algorithms)
        candidates = [{algorithms(index).ID}, algorithms(index).Aliases];
        for candidateIndex = 1:numel(candidates)
            candidate = candidates{candidateIndex};
            if localIsTextValue(candidate) && ...
                    strcmpi(strtrim(char(candidate)), lookup)
                matches(index) = true;
                break;
            end
        end
    end

    matchIndices = find(matches);
    if isempty(matchIndices)
        error('SEAL:AlgorithmCatalog:UnknownIdentifier', ...
            'Unknown algorithm ID or alias "%s".', identifier);
    end
    if numel(matchIndices) > 1
        matchedIDs = {algorithms(matchIndices).ID};
        error('SEAL:AlgorithmCatalog:AmbiguousIdentifier', ...
            'Algorithm identifier "%s" is ambiguous: %s.', ...
            identifier, strjoin(matchedIDs, ', '));
    end

    canonicalID = algorithms(matchIndices).ID;
end


function algorithms = localAlgorithms(catalog)
    if isscalar(catalog) && isfield(catalog, 'Algorithms') && ...
            isfield(catalog, 'SchemaVersion')
        algorithms = catalog.Algorithms;
    else
        algorithms = catalog;
    end

    if ~isstruct(algorithms)
        error('SEAL:AlgorithmCatalog:InvalidCatalog', ...
            'Catalog.Algorithms must be a struct array.');
    end
end


function value = localTextScalar(value, fieldName)
    if isstring(value)
        if ~isscalar(value)
            error('SEAL:AlgorithmCatalog:InvalidIdentifier', ...
                '%s must be a character vector or scalar string.', fieldName);
        end
        value = char(value);
    end

    if ~(ischar(value) && (isrow(value) || isempty(value)))
        error('SEAL:AlgorithmCatalog:InvalidIdentifier', ...
            '%s must be a character vector or scalar string.', fieldName);
    end
end


function result = localIsTextValue(value)
    result = (ischar(value) && (isrow(value) || isempty(value))) || ...
        (isstring(value) && isscalar(value));
end


function result = localIsLogicalScalar(value)
    result = (islogical(value) && isscalar(value)) || ...
        (isnumeric(value) && isscalar(value) && isfinite(value) && ...
        any(value == [0, 1]));
end
