function root = seal_setupValidatedAlgorithmLibrary()
% Load only this project's algorithm library and headless execution helpers.
root = fileparts(mfilename('fullpath'));
% A recursive addpath of the repository can expose obsolete solvers and
% their P-code. Only detach the nested checkout in this MATLAB session.
nested = fullfile(root,'SEAL_New_libaray');
entries = strsplit(path,pathsep);
other = startsWith(entries,[nested filesep],'IgnoreCase',ispc) | ...
    (ispc & strcmpi(entries,nested)) | strcmp(entries,nested);
if any(other)
    rmpath(entries{other});
end
folders = {'Algorithms',fullfile('core','functional'),'utilities','DataGeneration',fullfile('Validation','Metrics')};
for k = 1:numel(folders)
    addpath(genpath(fullfile(root,folders{k})),'-begin');
end
addpath(fullfile(root,'SEAL_MonteCarlo'),'-begin');
rehash;
catalog = seal_getAlgorithmCatalog('refresh');
solvers = arrayfun(@(s) s.Execution.Solver, ...
    catalog.Algorithms,'UniformOutput',false);
for k = 1:numel(solvers)
    resolved = which(solvers{k});
    if ~startsWith(resolved,[fullfile(root,'Algorithms') filesep],'IgnoreCase',ispc)
        error('SEAL:ValidatedLibrary:PathConflict', ...
            'Expected %s in this project. Found "%s".',solvers{k},resolved);
    end
end
end
