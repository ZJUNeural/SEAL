function app = SEAL()
%SEAL Compatibility entry point for callers that add only the app folder.
    root = fileparts(fileparts(mfilename('fullpath')));
    addpath(root, '-begin');
    instance = seal_launchGUI();
    if nargout > 0
        app = instance;
    end
end
