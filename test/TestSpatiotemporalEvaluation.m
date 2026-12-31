classdef TestSpatiotemporalEvaluation < matlab.unittest.TestCase
    % Regression coverage for separated multi-source evaluation.

    methods (TestClassSetup)
        function addFunctionalPath(testCase)
            testDirectory = fileparts(mfilename('fullpath'));
            projectRoot = fileparts(testDirectory);
            previousPath = path;
            addpath(fullfile(projectRoot, 'core', 'functional'));
            addpath(fullfile(projectRoot, 'Validation', 'Metrics'));
            testCase.addTeardown(@path, previousPath);
        end
    end

    methods (Test)
        function testWindowTruthAndEverySeedAreKept(testCase)
            [truth, simulation, sourceSpace] = testCase.fixture();
            evaluation = seal_prepare_spatiotemporal_evaluation( ...
                truth, simulation, 'TimeWindow', [0.10, 0.30]);

            testCase.verifyEqual(evaluation.ActiveSourceMask, ...
                [true; false]);
            testCase.verifyEqual(evaluation.TrueIndices, 2);
            testCase.verifyEqual(evaluation.ActiveSeedVertices, 2);

            metrics = seal_evaluate_spatial_metrics( ...
                evaluation.EstimatedMap, evaluation.TrueIndices, ...
                evaluation.ActiveSeedVertices, sourceSpace, ...
                'MetricsToCompute', {'PR_AUC'});
            testCase.verifyEqual(metrics.AveragePrecision, 1, ...
                'AbsTol', 1e-12);
            testCase.verifyEqual(metrics.AveragePrecisionBaseline, 1 / 8, ...
                'AbsTol', 1e-12);
            testCase.verifyEqual(metrics.AveragePrecisionLift, 8, ...
                'AbsTol', 1e-12);

            fullEvaluation = seal_prepare_spatiotemporal_evaluation( ...
                truth, simulation);
            testCase.verifyEqual(fullEvaluation.ActiveSeedVertices, [2; 7]);
            testCase.verifyEqual(fullEvaluation.TrueIndices, [2; 7]);
            testCase.verifyEqual(sum( ...
                fullEvaluation.DominantSourceTimeMasks, 2), [19; 19]);
        end

        function testMissedSecondSourceCannotHideBehindZeroDLE(testCase)
            [~, ~, sourceSpace] = testCase.fixture();
            estimate = zeros(8, 1);
            estimate(2) = 1;
            metrics = seal_evaluate_spatial_metrics( ...
                estimate, [2; 7], [2; 7], sourceSpace, ...
                'MetricsToCompute', {'DLE', 'Seed_DLE', 'PR_AUC'});

            testCase.verifyEqual(metrics.MeanDLE, 0, 'AbsTol', 1e-12);
            testCase.verifyEqual(metrics.DLEDetectedFraction, 0.5, ...
                'AbsTol', 1e-12);
            testCase.verifyFalse(metrics.DLEAllPartitionsDetected);
            testCase.verifyTrue(isnan(metrics.MeanSeedDLE));
            testCase.verifyFalse(metrics.SeedDLEAllPartitionsDetected);
            testCase.verifyEqual(metrics.AveragePrecision, 0.625, ...
                'AbsTol', 1e-12);
            testCase.verifyEqual(metrics.AveragePrecisionBaseline, 0.25, ...
                'AbsTol', 1e-12);
        end

        function testPerfectTemporalMetricsAreOneForSparseTruth(testCase)
            [truth, simulation, sourceSpace] = testCase.fixture();
            evaluation = seal_prepare_spatiotemporal_evaluation( ...
                truth, simulation);
            metrics = seal_evaluate_spatial_metrics( ...
                evaluation.EstimatedMap, evaluation.TrueIndices, ...
                evaluation.ActiveSeedVertices, sourceSpace, ...
                'MetricsToCompute', {'MSE'}, ...
                'EstimatedSourceTimeSeries', truth, ...
                'TrueSourceTimeSeries', truth, ...
                'TemporalRoiIndices', simulation.activeIndices);

            testCase.verifyEqual(metrics.NormalizedFrobeniusDistance, 0, ...
                'AbsTol', 1e-12);
            testCase.verifyEqual(metrics.CORRall, 1, 'AbsTol', 1e-12);
            testCase.verifyEqual(metrics.CORRroi, 1, 'AbsTol', 1e-12);
            testCase.verifyEqual(metrics.CORRavg, 1, 'AbsTol', 1e-12);
        end
    end

    methods (Static, Access = private)
        function [truth, simulation, sourceSpace] = fixture()
            numSources = 8;
            numTime = 100;
            truth = zeros(numSources, numTime);
            truth(2, 21:41) = sin(linspace(0, pi, 21));
            truth(7, 61:81) = sin(linspace(0, pi, 21));

            simulation = struct();
            simulation.s_real = truth;
            simulation.srate = 100;
            simulation.time_range = [0, 0.99];
            simulation.activeIndices = {2; 7};
            simulation.SourceData = repmat(struct('SeedVertices', []), 1, 2);
            simulation.SourceData(1).SeedVertices = 2;
            simulation.SourceData(2).SeedVertices = 7;

            sourceSpace = struct();
            sourceSpace.Vertices = [(0:numSources-1)', zeros(numSources, 2)];
        end
    end
end
