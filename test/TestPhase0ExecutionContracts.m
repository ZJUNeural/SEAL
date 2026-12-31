classdef TestPhase0ExecutionContracts < matlab.unittest.TestCase
    %TESTPHASE0EXECUTIONCONTRACTS Characterize non-GUI execution boundaries.
    %
    % These tests document the Quick/API trial semantics and the current
    % ResultInfo persistence contract before the common execution and result
    % layers are introduced.

    properties (SetAccess = private)
        ProjectRoot
        Fixture
        TemporaryDirectory
    end

    methods (TestClassSetup)
        function configureProjectPaths(testCase)
            testFile = mfilename('fullpath');
            testCase.ProjectRoot = fileparts(fileparts(testFile));

            previousPath = path;
            addpath(genpath(fullfile(testCase.ProjectRoot, 'Algorithms')));
            addpath(genpath(fullfile(testCase.ProjectRoot, 'core')));
            addpath(fullfile(testCase.ProjectRoot, 'test', 'phase0'));
            testCase.addTeardown(@path, previousPath);

            testCase.Fixture = makePhase0Fixture();
        end
    end

    methods (TestMethodSetup)
        function createTemporaryDirectory(testCase)
            testCase.TemporaryDirectory = tempname;
            mkdir(testCase.TemporaryDirectory);
        end
    end

    methods (TestMethodTeardown)
        function removeTemporaryDirectory(testCase)
            target = testCase.TemporaryDirectory;
            if isempty(target) || ~isfolder(target)
                return;
            end
            tempRoot = [tempdir filesep];
            absoluteTarget = [char(java.io.File(target).getCanonicalPath()) ...
                filesep];
            absoluteTempRoot = [char(java.io.File(tempdir).getCanonicalPath()) ...
                filesep];
            testCase.assertTrue(startsWith( ...
                lower(absoluteTarget), lower(absoluteTempRoot)), ...
                ['Refusing to remove a test directory that is not below ' ...
                 'the operating-system temporary directory.']);
            testCase.assertTrue(startsWith(lower(absoluteTarget), ...
                lower(tempRoot)) || startsWith(lower(absoluteTarget), ...
                lower(absoluteTempRoot)));
            rmdir(target, 's');
        end
    end

    methods (Test)
        function testQuickApiFixedOrientationMatchesDirectSolver(testCase)
            f = testCase.Fixture;
            packagePath = fullfile( ...
                testCase.TemporaryDirectory, 'quick_fixed_input.mat');
            testCase.saveQuickPackage(packagePath, f.DataFixed);

            out = seal_runQuickSourceImaging(packagePath, ...
                'Algorithm', 'sLORETA', ...
                'Parameters', struct('RegularizationParameter', 0.2), ...
                'NoiseStrategy', 'identity', ...
                'SaveDir', testCase.TemporaryDirectory, ...
                'OpenFigure', false, ...
                'ResultPrefix', 'phase0_fixed');

            direct = seal_sLORETA( ...
                f.DataFixed, f.LeadfieldFixed, ...
                'RegularizationParameter', 0.2, ...
                'NoiseCovariance', f.NoiseCovariance, ...
                'NumOrientations', 1);

            testCase.verifyLessThanOrEqual( ...
                testCase.relativeError(out.SourceEstimate, direct), 1e-12);
            testCase.verifyEqual(out.Algorithm, 'sLORETA');
            testCase.verifyEqual( ...
                out.Parameters.RegularizationParameter, 0.2);
            testCase.verifyEqual(out.WhiteningInfo.strategy, 'identity');
            testCase.verifyTrue(isfile(out.ResultPath));

            persisted = load(out.ResultPath, '-mat');
            testCase.verifyEqual( ...
                persisted.QuickSourceInfo.Algorithm, 'sLORETA');
            testCase.verifyEqual( ...
                persisted.QuickSourceInfo.NumOrientations, 1);
            testCase.verifyEqual( ...
                persisted.QuickSourceInfo.SourceSize, ...
                size(out.SourceEstimate));
        end

        function testQuickApiRunsTrialsIndependently(testCase)
            f = testCase.Fixture;
            trialData = cat(3, f.DataFixed, 0.8 * f.DataFixed);
            packagePath = fullfile( ...
                testCase.TemporaryDirectory, 'quick_trials_input.mat');
            testCase.saveQuickPackage(packagePath, trialData);

            out = seal_runQuickSourceImaging(packagePath, ...
                'Algorithm', 'sLORETA', ...
                'Parameters', struct('RegularizationParameter', 0.2), ...
                'NoiseStrategy', 'identity', ...
                'SaveDir', testCase.TemporaryDirectory, ...
                'OpenFigure', false, ...
                'ResultPrefix', 'phase0_trials');

            expected = zeros(f.NLocations, f.NTimes, 2);
            for iTrial = 1:2
                expected(:, :, iTrial) = seal_sLORETA( ...
                    trialData(:, :, iTrial), f.LeadfieldFixed, ...
                    'RegularizationParameter', 0.2, ...
                    'NoiseCovariance', f.NoiseCovariance, ...
                    'NumOrientations', 1);
            end

            testCase.verifySize(out.SourceEstimate, ...
                [f.NLocations, f.NTimes, 2]);
            testCase.verifyLessThanOrEqual( ...
                testCase.relativeError(out.SourceEstimate, expected), 1e-12);
        end

        function testCurrentResultInfoRoundTripPreservesCoreFields(testCase)
            sourcePath = fullfile( ...
                testCase.TemporaryDirectory, 'legacy_source.mat');
            sourceEstimate = testCase.Fixture.SourceFixed;
            save(sourcePath, 'sourceEstimate', '-mat');

            legacyParameters = struct();
            legacyParameters.RegularizationParameter = 0.2;
            legacyParameters.NumOrientations = 1;
            legacyParameters.srate = 1000;
            legacyParameters.NoiseWhitening = ...
                struct('strategy', 'identity');

            info = ResultInfo( ...
                "legacy_result", "seal_MNE", ...
                sourcePath, legacyParameters);
            info.parentDataName = "legacy_data";
            info.isSimu = 1;
            info.SimuSourcePath = "legacy_simulation.mat";

            infoPath = fullfile( ...
                testCase.TemporaryDirectory, 'legacy_result_info.mat');
            info.save(infoPath);
            reopened = ResultInfo.openExisting(infoPath);

            testCase.verifyEqual(reopened.name, "legacy_result");
            testCase.verifyEqual(reopened.algorithm, "seal_MNE");
            testCase.verifyEqual(reopened.datapath, sourcePath);
            testCase.verifyEqual(reopened.parentDataName, "legacy_data");
            testCase.verifyEqual(reopened.isSimu, 1);
            testCase.verifyEqual( ...
                string(reopened.SimuSourcePath), "legacy_simulation.mat");
            testCase.verifyEqual( ...
                reopened.params.RegularizationParameter, 0.2);
            testCase.verifyEqual( ...
                reopened.params.NoiseWhitening.strategy, 'identity');
        end
    end

    methods (Access = private)
        function saveQuickPackage(testCase, packagePath, Data)
            f = testCase.Fixture;
            Cortex = f.Cortex;
            Leadfield = f.LeadfieldFixed;
            NoiseCovariance = f.NoiseCovariance;
            srate = 1000;
            save(packagePath, 'Data', 'Cortex', 'Leadfield', ...
                'NoiseCovariance', 'srate', '-mat');
        end
    end

    methods (Static, Access = private)
        function value = relativeError(actual, reference)
            denominator = max(norm(reference(:)), eps);
            value = norm(actual(:) - reference(:)) / denominator;
        end
    end
end
