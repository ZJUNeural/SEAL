classdef TestBlockChampagneStabilityPhase5 < matlab.unittest.TestCase
    %TESTBLOCKCHAMPAGNESTABILITYPHASE5 Block Champagne Phase-5 contracts.

    properties (SetAccess = private)
        ProjectRoot
        Fixture
    end

    methods (TestClassSetup)
        function configureProjectPaths(testCase)
            testFile = mfilename('fullpath');
            phase5Directory = fileparts(testFile);
            testDirectory = fileparts(phase5Directory);
            testCase.ProjectRoot = fileparts(testDirectory);

            previousPath = path;
            addpath(genpath(fullfile(testCase.ProjectRoot, 'Algorithms')));
            addpath(genpath(fullfile(testCase.ProjectRoot, 'core')));
            testCase.addTeardown(@path, previousPath);
            testCase.Fixture = testCase.makeFixture();
        end
    end

    methods (Test)
        function testIndependentSpecExposesNativeControls(testCase)
            spec = seal_spec_BlockChampagne();
            keys = {spec.Parameters.Key};
            expectedKeys = { ...
                'MaxIterations', ...
                'Tolerance', ...
                'UpdateNoiseCovariance', ...
                'BlockCorrelation'};

            for index = 1:numel(expectedKeys)
                testCase.verifyTrue(any(strcmp(keys, expectedKeys{index})), ...
                    sprintf('Missing BlockChampagne parameter %s.', ...
                    expectedKeys{index}));
            end

            [resolved, report] = ...
                seal_resolveAlgorithmParameters(spec, struct());
            testCase.verifyEqual(resolved.MaxIterations, 50);
            testCase.verifyEqual(resolved.Tolerance, 1e-8, ...
                'AbsTol', 0);
            testCase.verifyEqual(resolved.UpdateNoiseCovariance, true);
            testCase.verifyEqual(resolved.BlockCorrelation, 0.99, ...
                'AbsTol', 0);
            testCase.verifyEqual(report.SolverParameters.MaxIterations, 50);
            testCase.verifyEqual(report.SolverParameters.Tolerance, 1e-8, ...
                'AbsTol', 0);
            testCase.verifyEqual( ...
                report.SolverParameters.UpdateNoiseCovariance, true);
            testCase.verifyEqual( ...
                report.SolverParameters.BlockCorrelation, 0.99, ...
                'AbsTol', 0);

            for index = 1:numel(expectedKeys)
                parameter = spec.Parameters( ...
                    strcmp(keys, expectedKeys{index}));
                testCase.verifyEqual(parameter.Default, ...
                    parameter.SolverDefault);
                testCase.verifyFalse(parameter.Legacy.Include);
            end
        end

        function testIterationLimitReturnsFiniteDiagnostics(testCase)
            fixture = testCase.Fixture;
            rng(31, 'twister');
            [source, parameters] = seal_BlockChampagne( ...
                fixture.Data, fixture.Leadfield, fixture.SourceSpace, ...
                'NoiseCovariance', fixture.NoiseCovariance, ...
                'LearnNoise', false, ...
                'UpdateNoiseCovariance', false, ...
                'MaxIterations', 1);

            testCase.verifySize(source, ...
                [fixture.NumSources, fixture.NumTimes]);
            testCase.verifyTrue(all(isfinite(source(:))));
            testCase.verifyFalse(parameters.Converged);
            testCase.verifyEqual(parameters.NumIterationsPerformed, 1);
            testCase.verifyEqual(numel(parameters.CostHistory), 1);
            testCase.verifyTrue(all(isfinite(parameters.CostHistory)));
            testCase.verifyTrue(all(isfinite( ...
                parameters.CostCovarianceLoadingHistory)));
            testCase.verifyEqual(parameters.TerminationReason, ...
                'maximum_iterations');
            testCase.verifyEqual(parameters.OptionsPassed.Tolerance, 1e-8, ...
                'AbsTol', 0);

            [converged, status] = ...
                seal_classifyBenchmarkSolverStatus(parameters);
            testCase.verifyEqual(converged, 0);
            testCase.verifyEqual(status, 'reported_nonconverged');
        end

        function testFiniteRelativeChangeCanReportConvergence(testCase)
            fixture = testCase.Fixture;
            rng(31, 'twister');
            [~, parameters] = seal_BlockChampagne( ...
                fixture.Data, fixture.Leadfield, fixture.SourceSpace, ...
                'NoiseCovariance', fixture.NoiseCovariance, ...
                'LearnNoise', false, ...
                'UpdateNoiseCovariance', false, ...
                'MaxIterations', 5, ...
                'Tolerance', 1e6);

            testCase.verifyTrue(parameters.Converged);
            testCase.verifyEqual(parameters.NumIterationsPerformed, 2);
            testCase.verifyEqual(numel(parameters.CostHistory), ...
                parameters.NumIterationsPerformed);
            testCase.verifyTrue(all(isfinite(parameters.CostHistory)));
            testCase.verifyTrue(isfinite(parameters.RelativeCostChange));
            testCase.verifyLessThanOrEqual( ...
                parameters.RelativeCostChange, ...
                parameters.OptionsPassed.Tolerance);
            testCase.verifyEqual(parameters.TerminationReason, ...
                'relative_cost_change');

            [converged, status] = ...
                seal_classifyBenchmarkSolverStatus(parameters);
            testCase.verifyEqual(converged, 1);
            testCase.verifyEqual(status, 'converged');
        end

        function testNonfiniteInputCannotBecomeFalseConvergence(testCase)
            fixture = testCase.Fixture;
            invalidData = fixture.Data;
            invalidData(1, 1) = NaN;

            invocation = @() seal_BlockChampagne( ...
                invalidData, fixture.Leadfield, fixture.SourceSpace, ...
                'NoiseCovariance', fixture.NoiseCovariance, ...
                'LearnNoise', false);
            testCase.verifyError(invocation, ...
                'seal_BlockChampagne:NonFiniteInput');
        end
    end

    methods (Static, Access = private)
        function fixture = makeFixture()
            previousState = rng;
            cleanup = onCleanup(@() rng(previousState));
            rng(17, 'twister');

            fixture.NumSources = 6;
            fixture.NumSensors = 4;
            fixture.NumTimes = 25;
            fixture.Leadfield = randn( ...
                fixture.NumSensors, fixture.NumSources);

            source = zeros(fixture.NumSources, fixture.NumTimes);
            source(2, :) = sin(linspace(0, 2*pi, fixture.NumTimes));
            fixture.Data = fixture.Leadfield * source + ...
                0.03 * randn(fixture.NumSensors, fixture.NumTimes);
            fixture.NoiseCovariance = 1e-3 * eye(fixture.NumSensors);

            adjacency = diag(ones(fixture.NumSources - 1, 1), 1) + ...
                diag(ones(fixture.NumSources - 1, 1), -1);
            fixture.SourceSpace = struct('VertConn', sparse(adjacency));
            clear cleanup;
        end
    end
end
