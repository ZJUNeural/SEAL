function app = SEAL()
%SEAL Launch the toolbox from the repository root or the MATLAB path.
    instance = seal_launchGUI();
    if nargout > 0
        app = instance;
    end
end
