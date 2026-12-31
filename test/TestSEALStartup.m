classdef TestSEALStartup < matlab.unittest.TestCase
    % Start via the public entry points without a preconfigured toolbox.
    methods (Test)
        function fromProjectRoot(tc)
            tc.checkLaunch('root');
        end
        function fromOtherWorkingDirectory(tc)
            tc.checkLaunch('path');
        end
        function fromLegacyAppPath(tc)
            tc.checkLaunch('app');
        end
    end

    methods (Access = private)
        function checkLaunch(tc, mode)
            tc.assumeEmpty(findall(groot,'Type','figure','Name','SEAL'));
            tc.assumeFalse(ispref('SEAL_Toolbox','ProjectPath'), ...
                'Run in a fresh session without a saved project.');
            root = fileparts(fileparts(mfilename('fullpath')));
            previous = path;
            tc.addTeardown(@path, previous);
            if strcmp(mode,'root')
                tc.applyFixture(matlab.unittest.fixtures.CurrentFolderFixture(root));
            else
                tmp = tc.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture);
                tc.applyFixture(matlab.unittest.fixtures.CurrentFolderFixture(tmp.Folder));
            end
            restoredefaultpath;
            folder = root;
            if strcmp(mode,'app')
                folder = fullfile(root,'app');
            end
            if ~strcmp(mode,'root')
                addpath(folder,'-begin');
            end
            here = pwd;
            tc.assertEqual(which('SEAL'),fullfile(folder,'SEAL.m'));
            main = SEAL();
            tc.addTeardown(@delete,main);
            tc.assertTrue(isvalid(main.UIFigure));
            tc.verifyEqual(main.UIFigure.Name,'SEAL');
            tc.verifyEqual(pwd,here);
            for key = {'ProjectNode','ProjectInfo','seal_getAlgorithmCatalog', ...
                    'seal_generate_source_activity','seal_evaluate_spatial_metrics', ...
                    'run_seal_monte_carlo','seal_runSimulationBenchmark','seal_applyRereference'}
                file = which(key{1});
                tc.verifyTrue(startsWith(file,[root filesep]),key{1});
                tc.verifyFalse(contains(file,'SEAL_New_libaray'),key{1});
            end
            tc.verifyEqual(which('background.jpg'),fullfile(root,'docImg','background.jpg'));
            tc.verifyEmpty(SEAL());
            tc.verifyNumElements(findall(groot,'Type','figure','Name','SEAL'),1);
        end
    end
end
