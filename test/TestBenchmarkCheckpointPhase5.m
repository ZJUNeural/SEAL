classdef TestBenchmarkCheckpointPhase5 < matlab.unittest.TestCase
    %TESTBENCHMARKCHECKPOINTPHASE5 Checkpoint persistence and replacement.

    methods (TestClassSetup)
        function addBenchmarkPaths(~)
            testDirectory = fileparts(mfilename('fullpath'));
            repositoryRoot = fileparts(testDirectory);
            addpath(genpath(fullfile(repositoryRoot, 'core')));
        end
    end

    methods (Test)
        function testWritesAllFilesAndCompleteMatSnapshot(testCase)
            outputRoot = localTemporaryDirectory();
            cleanupObject = onCleanup( ...
                @() localRemoveDirectory(outputRoot));
            [manifest, design, runTable, metricTable, ...
                summaryTable, contrastTable] = localFixture("run-one");

            report = seal_writeBenchmarkCheckpoint( ...
                outputRoot, manifest, design, runTable, metricTable, ...
                summaryTable, contrastTable);

            expectedNames = {
                'benchmark_runs.csv'
                'benchmark_metrics_long.csv'
                'benchmark_summary.csv'
                'paired_contrasts.csv'
                'benchmark_results.mat'
            };
            for iName = 1:numel(expectedNames)
                testCase.verifyTrue(isfile( ...
                    fullfile(outputRoot, expectedNames{iName})));
            end
            testCase.verifyEqual(report.OutputRoot, outputRoot);
            testCase.verifyEqual(report.RunCSV, ...
                fullfile(outputRoot, expectedNames{1}));
            testCase.verifyEqual(report.MetricCSV, ...
                fullfile(outputRoot, expectedNames{2}));
            testCase.verifyEqual(report.SummaryCSV, ...
                fullfile(outputRoot, expectedNames{3}));
            testCase.verifyEqual(report.ContrastCSV, ...
                fullfile(outputRoot, expectedNames{4}));
            testCase.verifyEqual(report.MatFile, ...
                fullfile(outputRoot, expectedNames{5}));
            testCase.verifyFalse(report.MergedHistoricalResults);
            testCase.verifyEqual(report.RowCounts.Runs, height(runTable));
            testCase.verifyEqual(report.RowCounts.Metrics, ...
                height(metricTable));

            runsFromCSV = readtable(report.RunCSV, 'TextType', 'string');
            metricsFromCSV = readtable( ...
                report.MetricCSV, 'TextType', 'string');
            testCase.verifyEqual(runsFromCSV.ObservationID, ...
                runTable.ObservationID);
            testCase.verifyEqual(metricsFromCSV.MetricName, ...
                metricTable.MetricName);
            testCase.verifyEqual(metricsFromCSV.MetricValue, ...
                metricTable.MetricValue, 'AbsTol', 1e-12);

            loaded = load(report.MatFile);
            requiredVariables = {'manifest', 'design', 'seedPlan', ...
                'runTable', 'metricTable', 'summaryTable', ...
                'contrastTable', 'checkpointMetadata'};
            testCase.verifyTrue(all(isfield(loaded, requiredVariables)));
            testCase.verifyEqual(loaded.manifest, manifest);
            testCase.verifyEqual(loaded.design, design);
            testCase.verifyEqual(loaded.seedPlan, ...
                design.algorithmRunTable);
            testCase.verifyEqual(loaded.runTable, runTable);
            testCase.verifyEqual(loaded.metricTable, metricTable);
            testCase.verifyEqual(loaded.summaryTable, summaryTable);
            testCase.verifyEqual(loaded.contrastTable, contrastTable);
            testCase.verifyEqual( ...
                loaded.checkpointMetadata.RowCounts.Runs, ...
                height(runTable));
        end

        function testEmptyTablesArePersisted(testCase)
            outputRoot = localTemporaryDirectory();
            cleanupObject = onCleanup( ...
                @() localRemoveDirectory(outputRoot));
            manifest = struct('BenchmarkRunID', 'empty-run', ...
                'DesignHash', 'design-empty', ...
                'ModelHash', 'model-empty');
            seedPlan = table(zeros(0, 1), zeros(0, 1), ...
                'VariableNames', {'MasterSeed', 'AlgorithmSeed'});
            runTable = table(strings(0, 1), strings(0, 1), ...
                'VariableNames', {'ObservationID', 'ExecutionStatus'});
            metricTable = table(strings(0, 1), strings(0, 1), ...
                zeros(0, 1), ...
                'VariableNames', {'ObservationID', 'MetricName', ...
                'MetricValue'});
            summaryTable = table();
            contrastTable = table();

            report = seal_writeBenchmarkCheckpoint( ...
                outputRoot, manifest, seedPlan, runTable, metricTable, ...
                summaryTable, contrastTable);

            testCase.verifyTrue(isfile(report.RunCSV));
            testCase.verifyTrue(isfile(report.MetricCSV));
            testCase.verifyTrue(isfile(report.SummaryCSV));
            testCase.verifyTrue(isfile(report.ContrastCSV));
            testCase.verifyTrue(isfile(report.MatFile));

            runInfo = dir(report.RunCSV);
            metricInfo = dir(report.MetricCSV);
            summaryInfo = dir(report.SummaryCSV);
            contrastInfo = dir(report.ContrastCSV);
            testCase.verifyGreaterThan(runInfo.bytes, 0);
            testCase.verifyGreaterThan(metricInfo.bytes, 0);
            testCase.verifyEqual(summaryInfo.bytes, 0);
            testCase.verifyEqual(contrastInfo.bytes, 0);

            loaded = load(report.MatFile);
            testCase.verifyTrue(isempty(loaded.design));
            testCase.verifyEqual(loaded.seedPlan, seedPlan);
            testCase.verifyEqual(height(loaded.runTable), 0);
            testCase.verifyEqual(height(loaded.metricTable), 0);
            testCase.verifyEqual(width(loaded.summaryTable), 0);
            testCase.verifyEqual(width(loaded.contrastTable), 0);
        end

        function testSecondCheckpointReplacesRatherThanAppends(testCase)
            outputRoot = localTemporaryDirectory();
            cleanupObject = onCleanup( ...
                @() localRemoveDirectory(outputRoot));
            [manifest1, design1, runTable1, metricTable1, ...
                summaryTable1, contrastTable1] = localFixture("old-run");
            seal_writeBenchmarkCheckpoint( ...
                outputRoot, manifest1, design1, runTable1, metricTable1, ...
                summaryTable1, contrastTable1);

            [manifest2, design2, runTable2, metricTable2, ...
                summaryTable2, contrastTable2] = localFixture("new-run");
            runTable2 = runTable2(2, :);
            metricTable2 = metricTable2(2, :);
            summaryTable2.NPlanned(:) = 1;

            report = seal_writeBenchmarkCheckpoint( ...
                outputRoot, manifest2, design2, runTable2, metricTable2, ...
                summaryTable2, contrastTable2);

            testCase.verifyTrue(report.ReplacedExisting.RunCSV);
            testCase.verifyTrue(report.ReplacedExisting.MetricCSV);
            testCase.verifyTrue(report.ReplacedExisting.SummaryCSV);
            testCase.verifyTrue(report.ReplacedExisting.ContrastCSV);
            testCase.verifyTrue(report.ReplacedExisting.MatFile);

            runsFromCSV = readtable(report.RunCSV, 'TextType', 'string');
            metricsFromCSV = readtable( ...
                report.MetricCSV, 'TextType', 'string');
            testCase.verifyEqual(height(runsFromCSV), 1);
            testCase.verifyEqual(height(metricsFromCSV), 1);
            testCase.verifyEqual(runsFromCSV.ObservationID, ...
                runTable2.ObservationID);
            testCase.verifyFalse(any(contains( ...
                runsFromCSV.ObservationID, "old-run")));

            loaded = load(report.MatFile);
            testCase.verifyEqual(loaded.manifest.BenchmarkRunID, ...
                'new-run');
            testCase.verifyEqual(loaded.runTable, runTable2);
            testCase.verifyEqual(loaded.metricTable, metricTable2);

            entries = dir(outputRoot);
            files = entries(~[entries.isdir]);
            testCase.verifyEqual(numel(files), 5);
            testCase.verifyEqual(sort(string({files.name})), ...
                sort(["benchmark_runs.csv", ...
                "benchmark_metrics_long.csv", ...
                "benchmark_summary.csv", ...
                "paired_contrasts.csv", ...
                "benchmark_results.mat"]));
        end

        function testExplicitDesignAndSeedPlanAreBothSaved(testCase)
            outputRoot = localTemporaryDirectory();
            cleanupObject = onCleanup( ...
                @() localRemoveDirectory(outputRoot));
            [manifest, design, runTable, metricTable, ...
                summaryTable, contrastTable] = localFixture("explicit");
            explicitSeedPlan = table([11; 12], [21; 22], ...
                'VariableNames', {'TruthSeed', 'SensorNoiseSeed'});

            report = seal_writeBenchmarkCheckpoint( ...
                outputRoot, manifest, design, explicitSeedPlan, ...
                runTable, metricTable, summaryTable, contrastTable);
            loaded = load(report.MatFile);

            testCase.verifyEqual(loaded.design, design);
            testCase.verifyEqual(loaded.seedPlan, explicitSeedPlan);
        end
    end
end

function [manifest, design, runTable, metricTable, ...
        summaryTable, contrastTable] = localFixture(runID)
    runID = string(runID);
    manifest = struct();
    manifest.SchemaVersion = 'phase5-benchmark-manifest-v1';
    manifest.BenchmarkRunID = char(runID);
    manifest.DesignHash = 'design-one';
    manifest.ModelHash = 'model-one';

    seedPlan = table([101; 102], [201; 202], ...
        'VariableNames', {'TruthSeed', 'AlgorithmSeed'});
    design = struct();
    design.SchemaVersion = 'phase5-benchmark-design-v1';
    design.DataCases = struct('DatasetID', {'D1', 'D2'});
    design.algorithmRunTable = seedPlan;

    observationID = [runID + "_O1"; runID + "_O2"];
    algorithmID = ["A"; "B"];
    executionStatus = ["ok"; "failed"];
    designHash = repmat("design-one", 2, 1);
    modelHash = repmat("model-one", 2, 1);
    runTable = table(observationID, algorithmID, executionStatus, ...
        designHash, modelHash, ...
        'VariableNames', {'ObservationID', 'AlgorithmID', ...
        'ExecutionStatus', 'DesignHash', 'ModelHash'});

    metricName = repmat("DLE", 2, 1);
    metricValue = [1.25; NaN];
    metricStatus = ["ok"; "not_computed"];
    metricTable = table(observationID, metricName, metricValue, ...
        metricStatus, designHash, modelHash, ...
        'VariableNames', {'ObservationID', 'MetricName', ...
        'MetricValue', 'MetricStatus', 'DesignHash', 'ModelHash'});

    algorithmSummary = ["A"; "B"];
    nPlanned = [1; 1];
    nExecutionOK = [1; 0];
    medianValue = [1.25; NaN];
    summaryTable = table(algorithmSummary, nPlanned, ...
        nExecutionOK, medianValue, ...
        'VariableNames', {'AlgorithmID', 'NPlanned', ...
        'NExecutionOK', 'Median'});

    contrastID = "A_vs_B";
    nPairPlanned = 1;
    nPairValid = 0;
    medianDifference = NaN;
    contrastTable = table(contrastID, nPairPlanned, ...
        nPairValid, medianDifference, ...
        'VariableNames', {'ContrastID', 'NPairPlanned', ...
        'NPairValid', 'MedianDifference'});
end

function outputRoot = localTemporaryDirectory()
    outputRoot = [tempname, '_seal_checkpoint'];
    [created, message] = mkdir(outputRoot);
    if ~created
        error('SEAL:CheckpointTest:CreateTempFailed', ...
            'Could not create test directory: %s.', message);
    end
end

function localRemoveDirectory(outputRoot)
    if isfolder(outputRoot)
        try
            rmdir(outputRoot, 's');
        catch
            % Test cleanup should not hide the original assertion failure.
        end
    end
end
