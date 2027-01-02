function [spec, catalogIndex] = seal_getAlgorithmSpec(identifier, varargin)
%SEAL_GETALGORITHMSPEC Return one specification by ID or alias.
%   spec = seal_getAlgorithmSpec(identifier) resolves identifier
%   case-insensitively and returns the canonical catalog entry.
%
%   spec = seal_getAlgorithmSpec(identifier, 'refresh') refreshes the
%   catalog. The equivalent name-value form is:
%       seal_getAlgorithmSpec(identifier, 'Refresh', true)

    if nargin < 1
        error('SEAL:AlgorithmCatalog:MissingIdentifier', ...
            'An algorithm ID or alias is required.');
    end

    refreshRequested = localParseRefresh(varargin{:});
    if refreshRequested
        catalog = seal_getAlgorithmCatalog('refresh');
    else
        catalog = seal_getAlgorithmCatalog();
    end

    canonicalID = seal_normalizeAlgorithmID( ...
        identifier, 'Catalog', catalog);
    algorithms = catalog.Algorithms;
    catalogIndex = find(strcmp({algorithms.ID}, canonicalID), 1, 'first');
    spec = algorithms(catalogIndex);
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


function result = localIsLogicalScalar(value)
    result = (islogical(value) && isscalar(value)) || ...
        (isnumeric(value) && isscalar(value) && isfinite(value) && ...
        any(value == [0, 1]));
end


function result = localIsTextScalar(value)
    result = (ischar(value) && (isrow(value) || isempty(value))) || ...
        (isstring(value) && isscalar(value));
end
