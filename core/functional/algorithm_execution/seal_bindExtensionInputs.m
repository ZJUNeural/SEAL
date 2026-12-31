function c = seal_bindExtensionInputs(spec,c)
% Bind native resources before validating the generic sensor/source geometry.
% Never manufacture a spectrum or infer region boundaries from the mesh.
present = @(s,k) isfield(s,k) && ~isempty(s.(k));
if ~present(c,'SourceSpaceInfo') && present(c,'VertConn')
    c.SourceSpaceInfo = struct('VertConn',c.VertConn);
end
space = struct();
if present(c,'SourceSpaceInfo'), space = c.SourceSpaceInfo; end
fields = spec.Requirements.ResourceFields;
for k = 1:numel(fields)
    key = fields{k};
    if ~present(c,key) && present(space,key)
        c.(key) = space.(key);
    end
end
if ismember('Phi',fields) && ~present(c,'Phi')
    if present(c,'Basis'), c.Phi = c.Basis;
    elseif present(space,'Basis'), c.Phi = space.Basis;
    end
end
if ismember('RegionModels',fields) && present(c,'RegionModels')
    if ~present(c,'Leadfield') && isstruct(c.RegionModels) && isfield(c.RegionModels,'K')
        c.Leadfield = [c.RegionModels.K];
    end
    if ~present(c,'Leadfield')
        error('SEAL:Extension:Regions','Each RegionModels entry must supply K.');
    end
    c.RegionModels = seal_alignRegionalLeadfields(c.RegionModels,c.Leadfield,c.Leadfield);
end
if strcmp(spec.ID,'MSWavelet_v52') && present(c,'Leadfield')
    if iscell(c.Leadfield)
        c.LocalTriad = c.Leadfield;
        if numel(c.LocalTriad)~=3
            error('SEAL:Extension:Triad','Expected {L_n,L_t1,L_t2}.');
        end
        c.Leadfield = c.LocalTriad{1};
    end
    if present(c,'LocalTriad')
        t = c.LocalTriad;
        if ~iscell(t) || numel(t)~=3 || ~isequal(t{1},c.Leadfield) || ...
                ~all(cellfun(@(x) isnumeric(x) && isreal(x) && ...
                isequal(size(x),size(c.Leadfield)) && all(isfinite(x(:))),t))
            error('SEAL:Extension:Triad','Local leadfields must have matching finite dimensions.');
        end
        nd = 1;
    else
        nd = 3;
    end
    if present(c,'NumOrientations') && ~isequal(c.NumOrientations,nd)
        error('SEAL:Extension:Orientations', ...
            'MSWavelet_v52 needs XYZ triples or a cell of three local leadfields.');
    end
    c.NumOrientations = nd;
end
if ~present(c,'NumOrientations') && ~present(space,'Vertices') && ...
        ~present(space,'VertConn') && ~present(c,'VertConn')
    c.NumOrientations = 1;
end
if ~isfield(c,'NoiseCovariance'), c.NoiseCovariance = []; end
end
