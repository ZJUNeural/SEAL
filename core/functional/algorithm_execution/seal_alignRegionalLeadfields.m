function regions = seal_alignRegionalLeadfields(regions, original, transformed)
% Preserve the native concatenation order across sensor-space transforms.
if ~isstruct(regions) || isempty(regions) || ...
        ~all(isfield(regions,{'K','Basis','Eigenvalues'}))
    error('SEAL:Extension:Regions','RegionModels requires K, Basis and Eigenvalues per region.');
end
offset = 0;
for k = 1:numel(regions)
    K = regions(k).K;
    cols = offset + (1:size(K,2));
    if isempty(cols) || cols(end)>size(original,2) || ...
            ~isequal(original(:,cols), K) || size(regions(k).Basis,1)~=numel(cols) || ...
            size(regions(k).Basis,2)~=numel(regions(k).Eigenvalues)
        error('SEAL:Extension:RegionOrder', ...
            'Region %d must match its leadfield columns, basis rows and eigenvalues.',k);
    end
    regions(k).K = transformed(:,cols);
    offset = cols(end);
end
if offset ~= size(original,2) || offset ~= size(transformed,2)
    error('SEAL:Extension:RegionOrder','RegionModels must cover all leadfield columns in order.');
end
end
