function model = seal_buildAlgorithmTreeModel(catalog)
%SEAL_BUILDALGORITHMTREEMODEL Project the active catalog into a GUI tree.
%   MODEL = SEAL_BUILDALGORITHMTREEMODEL() loads the authoritative
%   registry-v2 catalog and returns a GUI-independent tree model.
%
%   MODEL = SEAL_BUILDALGORITHMTREEMODEL(CATALOG) projects the supplied
%   catalog. Only enabled algorithms are included. Categories and algorithms
%   are ordered by their registry Order values, with canonical IDs used as a
%   deterministic tie-breaker for algorithms.

    if nargin < 1 || isempty(catalog)
        catalog = seal_getAlgorithmCatalog();
    end

    if ~(isstruct(catalog) && isscalar(catalog) && ...
            all(isfield(catalog, {'Categories', 'Algorithms'})))
        error('SEAL:AlgorithmTree:InvalidCatalog', ...
            'Catalog must contain Categories and Algorithms.');
    end

    categories = reshape(catalog.Categories, 1, []);
    algorithms = reshape(catalog.Algorithms, 1, []);

    childTemplate = struct( ...
        'ID', '', ...
        'NodeData', '', ...
        'Text', '', ...
        'Order', 0, ...
        'CategoryID', '');
    categoryTemplate = struct( ...
        'ID', '', ...
        'Text', '', ...
        'Order', 0, ...
        'Children', repmat(childTemplate, 0, 1));
    treeCategories = repmat(categoryTemplate, 0, 1);

    if isempty(categories)
        model = localBuildModel(treeCategories);
        return;
    end

    [~, categoryIndices] = sort([categories.Order]);
    categories = categories(categoryIndices);

    if isempty(algorithms)
        enabledMask = false(1, 0);
    else
        enabledMask = logical([algorithms.Enabled]);
    end

    for categoryIndex = 1:numel(categories)
        category = categories(categoryIndex);
        memberMask = enabledMask & strcmp( ...
            {algorithms.CategoryID}, category.ID);
        members = algorithms(memberMask);
        if isempty(members)
            continue;
        end

        members = localSortMembers(members);
        children = repmat(childTemplate, numel(members), 1);
        for memberIndex = 1:numel(members)
            spec = members(memberIndex);
            children(memberIndex) = struct( ...
                'ID', char(spec.ID), ...
                'NodeData', char(spec.ID), ...
                'Text', char(spec.DisplayName), ...
                'Order', double(spec.Order), ...
                'CategoryID', char(spec.CategoryID));
        end

        treeCategories(end + 1, 1) = struct( ...
            'ID', char(category.ID), ...
            'Text', char(category.DisplayName), ...
            'Order', double(category.Order), ...
            'Children', children); %#ok<AGROW>
    end

    model = localBuildModel(treeCategories);
end


function members = localSortMembers(members)
    if numel(members) < 2
        members = reshape(members, 1, []);
        return;
    end

    identifiers = {members.ID};
    lowerIdentifiers = cellfun( ...
        @lower, identifiers, 'UniformOutput', false);
    [~, alphabeticalIndices] = sort(lowerIdentifiers);
    alphabeticalRank = zeros(numel(members), 1);
    alphabeticalRank(alphabeticalIndices) = 1:numel(members);

    orders = reshape([members.Order], [], 1);
    [~, indices] = sortrows( ...
        [orders, alphabeticalRank], [1, 2]);
    members = reshape(members(indices), 1, []);
end


function model = localBuildModel(categories)
    model = struct();
    model.SchemaVersion = 'seal-algorithm-tree-model-v1';
    model.Categories = categories;
    model.CategoryCount = numel(categories);
    if isempty(categories)
        model.LeafCount = 0;
    else
        model.LeafCount = sum(arrayfun( ...
            @(category) numel(category.Children), categories));
    end
end
