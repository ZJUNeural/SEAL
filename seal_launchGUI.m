function app = seal_launchGUI()
%SEAL_LAUNCHGUI Load class dependencies before MATLAB resolves SEAL_GUI.
    root = fileparts(mfilename('fullpath'));
    addpath(fullfile(root, 'app'), fullfile(root, 'core', 'nodes'), ...
        fullfile(root, 'core', 'infos'), '-begin');

    % Preserve the existing single-window behavior.
    existing = findall(groot, 'Type', 'figure', 'Name', 'SEAL');
    if ~isempty(existing)
        figure(existing(1));
        app = [];
        disp('SEAL 已经在运行,已切换到前台。');
        return;
    end

    fprintf('Launching SEAL Toolbox...\n');
    app = SEAL_GUI();
end
