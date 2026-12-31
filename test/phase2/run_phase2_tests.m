function results = run_phase2_tests()
%RUN_PHASE2_TESTS Run the registry-driven algorithm runner contract suite.

phase2Directory = fileparts(mfilename('fullpath'));
testDirectory = fileparts(phase2Directory);
projectRoot = fileparts(testDirectory);

previousPath = path;
pathCleanup = onCleanup(@() path(previousPath));
addpath(projectRoot);
addpath(testDirectory);
addpath(phase2Directory);
addpath(fullfile(testDirectory, 'phase0'));
addpath(genpath(fullfile(projectRoot, 'Algorithms')));
addpath(genpath(fullfile(projectRoot, 'core')));

import matlab.unittest.TestSuite

suite = TestSuite.fromClass(?TestAlgorithmRunnerContract);
results = run(suite);
disp(table(results));

if any([results.Failed]) || any([results.Incomplete])
    error('SEAL:Phase2:TestsFailed', ...
        'One or more Phase 2 runner contract tests failed or were incomplete.');
end

clear pathCleanup;
end
