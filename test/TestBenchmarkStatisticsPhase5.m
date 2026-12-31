classdef TestBenchmarkStatisticsPhase5 < matlab.unittest.TestCase
    %TESTBENCHMARKSTATISTICSPHASE5 Tests robust Phase-5 benchmark statistics.

    methods (TestClassSetup)
        function addBenchmarkPaths(~)
            testDirectory = fileparts(mfilename('fullpath'));
            repositoryRoot = fileparts(testDirectory);
            addpath(genpath(fullfile(repositoryRoot, 'core')));
        end
    end

    methods (Test)
        function testSummaryRetainsFailuresAndUsesType7(testCase)
            [runTable, metricTable] = localSummaryFixture();

            [summary, diagnostics] = ...
                seal_summarizeBenchmarkResults(runTable, metricTable);

            testCase.verifyEqual(height(summary), 1);
            testCase.verifyEqual(summary.NPlanned, 5);
            testCase.verifyEqual(summary.NExecutionOK, 4);
            testCase.verifyEqual(summary.NMetricOK, 4);
            testCase.verifyEqual(summary.NTruth, 2);
            testCase.verifyEqual(summary.NNoise, 5);
            testCase.verifyEqual(summary.ExecutionSuccessRate, 0.8, ...
                'AbsTol', 1e-12);
            testCase.verifyEqual(summary.MetricSuccessRate, 0.8, ...
                'AbsTol', 1e-12);
            testCase.verifyEqual(summary.MetricAvailabilityRate, 0.8, ...
                'AbsTol', 1e-12);

            % Valid sorted values are [1, 2, 4, 100]. Type-7 quartiles are
            % Q1=1.75 and Q3=28.
            testCase.verifyEqual(summary.Median, 3, 'AbsTol', 1e-12);
            testCase.verifyEqual(summary.Q1, 1.75, 'AbsTol', 1e-12);
            testCase.verifyEqual(summary.Q3, 28, 'AbsTol', 1e-12);
            testCase.verifyEqual(summary.IQR, 26.25, 'AbsTol', 1e-12);
            testCase.verifyEqual(summary.MAD, 1.5, 'AbsTol', 1e-12);
            testCase.verifyEqual(summary.RobustSD, 1.4826 * 1.5, ...
                'AbsTol', 1e-12);
            testCase.verifyEqual(summary.Min, 1, 'AbsTol', 1e-12);
            testCase.verifyEqual(summary.Max, 100, 'AbsTol', 1e-12);
            testCase.verifyEqual(diagnostics.QuantileMethod, ...
                'Hyndman-Fan type 7');
        end

        function testSummaryOrderDoesNotChangeResult(testCase)
            [runTable, metricTable] = localSummaryFixture();
            first = seal_summarizeBenchmarkResults(runTable, metricTable);

            runOrder = [5 2 4 1 3];
            metricOrder = [3 5 1 4 2];
            second = seal_summarizeBenchmarkResults( ...
                runTable(runOrder, :), metricTable(metricOrder, :));

            numericNames = {'NPlanned', 'NExecutionOK', 'NMetricOK', ...
                'NTruth', 'NNoise', 'ExecutionSuccessRate', ...
                'MetricSuccessRate', 'Median', 'Q1', 'Q3', 'IQR', ...
                'MAD', 'RobustSD', 'Min', 'Max'};
            for iName = 1:numel(numericNames)
                name = numericNames{iName};
                testCase.verifyEqual(second.(name), first.(name), ...
                    'AbsTol', 1e-12);
            end
        end

        function testSummaryRecoversRunGroupingFromLongMetricRows(testCase)
            [runTable, metricTable] = localSummaryFixture();
            runTable.Sweep = [];
            runTable.ConditionID = [];
            runTable.Level = [];
            runTable.TargetSNRDB = [];
            truthID = runTable.TruthID;
            noiseID = runTable.NoiseID;
            runTable.TruthID = [];
            runTable.NoiseID = [];

            metricTable.Sweep = repmat("SNR", 5, 1);
            metricTable.ConditionID = ["low"; "low"; "high"; "high"; "high"];
            metricTable.Level = [-5; -5; 10; 10; 10];
            metricTable.TargetSNRDB = metricTable.Level;
            metricTable.TruthID = truthID;
            metricTable.NoiseID = noiseID;

            summary = seal_summarizeBenchmarkResults( ...
                runTable, metricTable);
            low = summary(summary.ConditionID == "low", :);
            high = summary(summary.ConditionID == "high", :);

            testCase.verifyEqual(low.NPlanned, 2);
            testCase.verifyEqual(low.NExecutionOK, 2);
            testCase.verifyEqual(low.NMetricOK, 2);
            testCase.verifyEqual(low.NTruth, 1);
            testCase.verifyEqual(low.NNoise, 2);
            testCase.verifyEqual(high.NPlanned, 3);
            testCase.verifyEqual(high.NExecutionOK, 2);
            testCase.verifyEqual(high.NMetricOK, 2);
            testCase.verifyEqual(high.NTruth, 1);
            testCase.verifyEqual(high.NNoise, 3);
        end

        function testRunIDAliasIsAccepted(testCase)
            [runTable, metricTable] = localSummaryFixture();
            runTable.Properties.VariableNames{'ObservationID'} = 'RunID';
            runTable.Properties.VariableNames{'ExecutionStatus'} = 'Status';
            metricTable.Properties.VariableNames{'ObservationID'} = 'RunID';

            summary = seal_summarizeBenchmarkResults( ...
                runTable, metricTable);

            testCase.verifyEqual(summary.NPlanned, 5);
            testCase.verifyEqual(summary.NMetricOK, 4);
        end

        function testSummaryWithNoValidMetricReturnsNaNStatistics(testCase)
            [runTable, metricTable] = localSummaryFixture();
            runTable.ExecutionStatus(:) = "failed";
            metricTable.MetricStatus(:) = "not_computed";
            metricTable.MetricValue(:) = NaN;

            summary = seal_summarizeBenchmarkResults( ...
                runTable, metricTable);

            testCase.verifyEqual(summary.NPlanned, 5);
            testCase.verifyEqual(summary.NExecutionOK, 0);
            testCase.verifyEqual(summary.NMetricOK, 0);
            testCase.verifyEqual(summary.ExecutionSuccessRate, 0);
            testCase.verifyEqual(summary.MetricSuccessRate, 0);
            testCase.verifyTrue(isnan(summary.Median));
            testCase.verifyTrue(isnan(summary.Q1));
            testCase.verifyTrue(isnan(summary.Q3));
            testCase.verifyTrue(isnan(summary.MAD));
            testCase.verifyTrue(isnan(summary.Min));
            testCase.verifyTrue(isnan(summary.Max));
        end

        function testNonconvergedRunIsNotCountedAsSuccessful(testCase)
            [runTable, metricTable] = localSummaryFixture();
            runTable.ExecutionStatus(1) = "nonconverged";
            metricTable.MetricStatus(1) = "ok";
            metricTable.MetricValue(1) = 1;

            summary = seal_summarizeBenchmarkResults( ...
                runTable, metricTable);

            testCase.verifyEqual(summary.NPlanned, 5);
            testCase.verifyEqual(summary.NExecutionOK, 3);
            testCase.verifyEqual(summary.NMetricOK, 3);
            testCase.verifyEqual( ...
                summary.ExecutionSuccessRate, 3 / 5, ...
                'AbsTol', 1e-12);
        end

        function testDuplicateObservationMetricIsRejected(testCase)
            [runTable, metricTable] = localSummaryFixture();
            metricTable = [metricTable; metricTable(1, :)];

            testCase.verifyError( ...
                @() seal_summarizeBenchmarkResults(runTable, metricTable), ...
                'SEAL:BenchmarkStatistics:DuplicateObservationMetric');
        end

        function testMixedDesignHashIsRejected(testCase)
            [runTable, metricTable] = localSummaryFixture();
            runTable.DesignHash(2) = "design-2";

            testCase.verifyError( ...
                @() seal_summarizeBenchmarkResults(runTable, metricTable), ...
                'SEAL:BenchmarkStatistics:MixedDesignHash');
        end

        function testMixedModelHashIsRejected(testCase)
            [runTable, metricTable] = localSummaryFixture();
            metricTable.ModelHash(3) = "model-2";

            testCase.verifyError( ...
                @() seal_summarizeBenchmarkResults(runTable, metricTable), ...
                'SEAL:BenchmarkStatistics:MixedModelHash');
        end

        function testPairwiseContrastIgnoresThirdAlgorithmFailure(testCase)
            runTable = localContrastRuns();
            metricTable = localContrastMetrics();

            contrasts = seal_computePairedBenchmarkContrasts( ...
                runTable, metricTable);
            row = contrasts(contrasts.AlgorithmA == "A" & ...
                contrasts.AlgorithmB == "B", :);

            testCase.verifyEqual(height(row), 1);
            testCase.verifyEqual(row.NPairPlanned, 4);
            testCase.verifyEqual(row.NPairValid, 3);
            testCase.verifyEqual(row.NOnlyAFailed, 0);
            testCase.verifyEqual(row.NOnlyBFailed, 1);
            testCase.verifyEqual(row.NBothFailed, 0);
            testCase.verifyEqual(row.PairValidityRate, 0.75, ...
                'AbsTol', 1e-12);

            % Paired A-B differences are [2, -5, 2].
            testCase.verifyEqual(row.MedianDifference, 2, ...
                'AbsTol', 1e-12);
            testCase.verifyEqual(row.Q1Difference, -1.5, ...
                'AbsTol', 1e-12);
            testCase.verifyEqual(row.Q3Difference, 2, ...
                'AbsTol', 1e-12);
            testCase.verifyEqual(row.IQRDifference, 3.5, ...
                'AbsTol', 1e-12);
            testCase.verifyEqual(row.MADDifference, 0, ...
                'AbsTol', 1e-12);
            testCase.verifyEqual(row.AWinRate, 2 / 3, ...
                'AbsTol', 1e-12);
            testCase.verifyEqual(row.TieRate, 0, ...
                'AbsTol', 1e-12);
            testCase.verifyEqual(row.BWinRate, 1 / 3, ...
                'AbsTol', 1e-12);

            % C fails in two pairs, but those failures must not remove A-vs-B
            % observations.
            testCase.verifyEqual(row.NPairPlanned, 4);
        end

        function testLowerIsBetterDifferenceIsOrientedTowardA(testCase)
            observationID = ["P1_A"; "P2_A"; "P1_B"; "P2_B"];
            datasetID = ["P1"; "P2"; "P1"; "P2"];
            algorithmID = ["A"; "A"; "B"; "B"];
            executionStatus = repmat("ok", 4, 1);
            designHash = repmat("design-1", 4, 1);
            modelHash = repmat("model-1", 4, 1);
            sweep = repmat("SNR", 4, 1);
            conditionID = repmat("base", 4, 1);
            level = zeros(4, 1);
            targetSNRDB = zeros(4, 1);
            runTable = table(observationID, datasetID, algorithmID, ...
                executionStatus, designHash, modelHash, sweep, ...
                conditionID, level, targetSNRDB, ...
                'VariableNames', {'ObservationID', 'DatasetID', ...
                'AlgorithmID', 'ExecutionStatus', 'DesignHash', ...
                'ModelHash', 'Sweep', 'ConditionID', 'Level', ...
                'TargetSNRDB'});

            metricName = repmat("DLE", 4, 1);
            metricValue = [1; 4; 3; 2];
            metricStatus = repmat("ok", 4, 1);
            metricUnit = repmat("mm", 4, 1);
            metricDirection = repmat("lower", 4, 1);
            metricTable = table(observationID, metricName, metricValue, ...
                metricStatus, designHash, modelHash, metricUnit, ...
                metricDirection, ...
                'VariableNames', {'ObservationID', 'MetricName', ...
                'MetricValue', 'MetricStatus', 'DesignHash', ...
                'ModelHash', 'MetricUnit', 'MetricDirection'});

            contrasts = seal_computePairedBenchmarkContrasts( ...
                runTable, metricTable);

            testCase.verifyEqual(contrasts.NPairValid, 2);
            testCase.verifyEqual(contrasts.MedianDifference, 0, ...
                'AbsTol', 1e-12);
            testCase.verifyEqual(contrasts.Q1Difference, -1, ...
                'AbsTol', 1e-12);
            testCase.verifyEqual(contrasts.Q3Difference, 1, ...
                'AbsTol', 1e-12);
            testCase.verifyEqual(contrasts.AWinRate, 0.5, ...
                'AbsTol', 1e-12);
            testCase.verifyEqual(contrasts.BWinRate, 0.5, ...
                'AbsTol', 1e-12);
            testCase.verifyEqual( ...
                contrasts.DifferenceOrientation, ...
                "B_minus_A_positive_favors_A");
        end

        function testContrastRecoversGroupingFromMetricRows(testCase)
            runTable = localContrastRuns();
            metricTable = localContrastMetrics();
            runTable.Sweep = [];
            runTable.ConditionID = [];
            runTable.Level = [];
            runTable.TargetSNRDB = [];

            [~, runLocation] = ismember( ...
                metricTable.ObservationID, runTable.ObservationID);
            datasetID = runTable.DatasetID(runLocation);
            isLow = datasetID == "P1" | datasetID == "P2";
            metricTable.Sweep = repmat("SNR", height(metricTable), 1);
            metricTable.ConditionID = repmat("high", height(metricTable), 1);
            metricTable.ConditionID(isLow) = "low";
            metricTable.Level = 10 * ones(height(metricTable), 1);
            metricTable.Level(isLow) = -5;
            metricTable.TargetSNRDB = metricTable.Level;

            contrasts = seal_computePairedBenchmarkContrasts( ...
                runTable, metricTable);
            ab = contrasts(contrasts.AlgorithmA == "A" & ...
                contrasts.AlgorithmB == "B", :);

            testCase.verifyEqual(height(ab), 2);
            testCase.verifyEqual(sort(ab.NPairPlanned), [2; 2]);
            testCase.verifyEqual( ...
                ab.NPairValid(ab.ConditionID == "low"), 2);
            testCase.verifyEqual( ...
                ab.NPairValid(ab.ConditionID == "high"), 1);
        end

        function testDuplicatePairAlgorithmWithinCellIsRejected(testCase)
            runTable = localContrastRuns();
            metricTable = localContrastMetrics();

            duplicate = runTable(1, :);
            duplicate.ObservationID = "P1_A_second";
            runTable = [runTable; duplicate];

            metricDuplicate = metricTable(1, :);
            metricDuplicate.ObservationID = "P1_A_second";
            metricTable = [metricTable; metricDuplicate];

            testCase.verifyError( ...
                @() seal_computePairedBenchmarkContrasts( ...
                    runTable, metricTable), ...
                'SEAL:BenchmarkStatistics:DuplicatePairAlgorithm');
        end

        function testContrastRejectsDuplicateObservationMetric(testCase)
            runTable = localContrastRuns();
            metricTable = localContrastMetrics();
            metricTable = [metricTable; metricTable(1, :)];

            testCase.verifyError( ...
                @() seal_computePairedBenchmarkContrasts( ...
                    runTable, metricTable), ...
                'SEAL:BenchmarkStatistics:DuplicateObservationMetric');
        end

        function testContrastRejectsMixedHashes(testCase)
            runTable = localContrastRuns();
            metricTable = localContrastMetrics();
            runMixedDesign = runTable;
            runMixedDesign.DesignHash(1) = "other-design";

            testCase.verifyError( ...
                @() seal_computePairedBenchmarkContrasts( ...
                    runMixedDesign, metricTable), ...
                'SEAL:BenchmarkStatistics:MixedDesignHash');

            metricMixedModel = metricTable;
            metricMixedModel.ModelHash(1) = "other-model";
            testCase.verifyError( ...
                @() seal_computePairedBenchmarkContrasts( ...
                    runTable, metricMixedModel), ...
                'SEAL:BenchmarkStatistics:MixedModelHash');
        end
    end
end

function [runTable, metricTable] = localSummaryFixture()
    observationID = ["O1"; "O2"; "O3"; "O4"; "O5"];
    algorithmID = repmat("A", 5, 1);
    executionStatus = ["ok"; "ok"; "failed"; "ok"; "ok"];
    truthID = ["T1"; "T1"; "T2"; "T2"; "T2"];
    noiseID = ["N1"; "N2"; "N3"; "N4"; "N5"];
    designHash = repmat("design-1", 5, 1);
    modelHash = repmat("model-1", 5, 1);
    sweep = repmat("SNR", 5, 1);
    conditionID = repmat("base", 5, 1);
    level = zeros(5, 1);
    targetSNRDB = zeros(5, 1);
    runTable = table(observationID, algorithmID, executionStatus, ...
        truthID, noiseID, designHash, modelHash, sweep, conditionID, ...
        level, targetSNRDB, ...
        'VariableNames', {'ObservationID', 'AlgorithmID', ...
        'ExecutionStatus', 'TruthID', 'NoiseID', 'DesignHash', ...
        'ModelHash', 'Sweep', 'ConditionID', 'Level', 'TargetSNRDB'});

    metricName = repmat("DLE", 5, 1);
    metricValue = [1; 2; NaN; 4; 100];
    metricStatus = ["ok"; "ok"; "not_computed"; "ok"; "ok"];
    metricUnit = repmat("mm", 5, 1);
    metricDirection = repmat("lower", 5, 1);
    metricTable = table(observationID, metricName, metricValue, ...
        metricStatus, designHash, modelHash, metricUnit, ...
        metricDirection, ...
        'VariableNames', {'ObservationID', 'MetricName', ...
        'MetricValue', 'MetricStatus', 'DesignHash', 'ModelHash', ...
        'MetricUnit', 'MetricDirection'});
end

function runTable = localContrastRuns()
    pairs = ["P1"; "P2"; "P3"; "P4"];
    algorithms = ["A"; "B"; "C"];
    nPairs = numel(pairs);
    nAlgorithms = numel(algorithms);
    observationID = strings(nPairs * nAlgorithms, 1);
    datasetID = strings(nPairs * nAlgorithms, 1);
    algorithmID = strings(nPairs * nAlgorithms, 1);
    executionStatus = repmat("ok", nPairs * nAlgorithms, 1);
    row = 0;
    for iAlgorithm = 1:nAlgorithms
        for iPair = 1:nPairs
            row = row + 1;
            observationID(row) = pairs(iPair) + "_" + algorithms(iAlgorithm);
            datasetID(row) = pairs(iPair);
            algorithmID(row) = algorithms(iAlgorithm);
        end
    end
    executionStatus(observationID == "P4_B") = "failed";
    executionStatus(observationID == "P1_C" | ...
        observationID == "P2_C") = "failed";

    designHash = repmat("design-1", numel(observationID), 1);
    modelHash = repmat("model-1", numel(observationID), 1);
    truthID = datasetID;
    noiseID = datasetID + "_noise";
    sweep = repmat("SNR", numel(observationID), 1);
    conditionID = repmat("base", numel(observationID), 1);
    level = zeros(numel(observationID), 1);
    targetSNRDB = zeros(numel(observationID), 1);
    runTable = table(observationID, datasetID, algorithmID, ...
        executionStatus, truthID, noiseID, designHash, modelHash, ...
        sweep, conditionID, level, targetSNRDB, ...
        'VariableNames', {'ObservationID', 'DatasetID', 'AlgorithmID', ...
        'ExecutionStatus', 'TruthID', 'NoiseID', 'DesignHash', ...
        'ModelHash', 'Sweep', 'ConditionID', 'Level', 'TargetSNRDB'});
end

function metricTable = localContrastMetrics()
    runTable = localContrastRuns();
    observationID = runTable.ObservationID;
    metricName = repmat("PRAUC", height(runTable), 1);
    metricValue = nan(height(runTable), 1);
    metricStatus = repmat("ok", height(runTable), 1);

    metricValue(runTable.AlgorithmID == "A") = [10; 20; 30; 40];
    metricValue(runTable.AlgorithmID == "B") = [8; 25; 28; NaN];
    metricValue(runTable.AlgorithmID == "C") = [NaN; NaN; 15; 35];
    metricStatus(~isfinite(metricValue)) = "not_computed";

    designHash = runTable.DesignHash;
    modelHash = runTable.ModelHash;
    metricUnit = repmat("proportion", height(runTable), 1);
    metricDirection = repmat("higher", height(runTable), 1);
    metricTable = table(observationID, metricName, metricValue, ...
        metricStatus, designHash, modelHash, metricUnit, ...
        metricDirection, ...
        'VariableNames', {'ObservationID', 'MetricName', ...
        'MetricValue', 'MetricStatus', 'DesignHash', 'ModelHash', ...
        'MetricUnit', 'MetricDirection'});
end
