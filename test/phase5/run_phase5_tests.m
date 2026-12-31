function results = run_phase5_tests()
%RUN_PHASE5_TESTS Run all Phase 5 benchmark contract tests.

    phase5Directory = fileparts(mfilename('fullpath'));
    testDirectory = fileparts(phase5Directory);
    projectRoot = fileparts(testDirectory);

    previousPath = path;
    pathCleanup = onCleanup(@() path(previousPath));
    addpath(projectRoot);
    addpath(testDirectory);
    addpath(phase5Directory);
    addpath(genpath(fullfile(projectRoot, 'Algorithms')));
    addpath(genpath(fullfile(projectRoot, 'core')));
    addpath(genpath(fullfile(projectRoot, 'utilities')));

    import matlab.unittest.TestSuite

    classes = { ...
        ?TestBenchmarkDesignPhase5
        ?TestForwardModelPairPhase5
        ?TestBenchmarkMetricsPhase5
        ?TestBenchmarkMetricContractsV2Phase5
        ?TestBenchmarkSolverStatusPriorityPhase5
        ?TestBlockChampagneStabilityPhase5
        ?TestUSTARNumericalStabilityPhase5
        ?TestBenchmarkStatisticsPhase5
        ?TestBenchmarkCheckpointPhase5
        ?TestSimulationBenchmarkPhase5
        };
    suite = TestSuite.fromClass(classes{1});
    for index = 2:numel(classes)
        suite = [suite, ...
            TestSuite.fromClass(classes{index})]; %#ok<AGROW>
    end
    results = run(suite);
    disp(table(results));

    if any([results.Failed]) || any([results.Incomplete])
        error('SEAL:Phase5:TestsFailed', ...
            ['One or more Phase 5 benchmark tests failed ' ...
             'or were incomplete.']);
    end

    clear pathCleanup;
end
