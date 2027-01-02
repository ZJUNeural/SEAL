function [source,metadata]=seal_runValidatedExtension(identifier,varargin)
% Run any of the 10 specialized solver entry points by its catalog ID.
% VARARGIN must follow the documented native positional inputs/options.
% No generic framework preprocessing or orientation reduction is applied.
catalog=seal_getValidatedExtensionCatalog();
id=char(identifier);
index=find(strcmpi(id,{catalog.ID})|strcmpi(id,{catalog.Solver}),1);
if isempty(index)
    error('SEAL:ValidatedExtension:UnknownID','Unknown extension %s.',id);
end
entry=catalog(index);
if isempty(entry.Path)
    error('SEAL:ValidatedExtension:MissingSolver','Call seal_setupValidatedAlgorithmLibrary first.');
end
root=fileparts(mfilename('fullpath'));
if ~startsWith(entry.Path,[root filesep],'IgnoreCase',ispc)
    error('SEAL:ValidatedExtension:PathConflict','Resolved solver belongs to another checkout.');
end
[source,metadata]=feval(entry.Solver,varargin{:});
end
