function results = run_phase3_tests()
%RUN_PHASE3_TESTS Run shared entry-point integration contract tests.

phase3Directory = fileparts(mfilename('fullpath'));
testDirectory = fileparts(phase3Directory);
projectRoot = fileparts(testDirectory);

previousPath = path;
pathCleanup = onCleanup(@() path(previousPath));
addpath(projectRoot);
addpath(testDirectory);
addpath(phase3Directory);
addpath(fullfile(testDirectory, 'phase0'));
addpath(fullfile(testDirectory, 'phase2'));
addpath(genpath(fullfile(projectRoot, 'Algorithms')));
addpath(genpath(fullfile(projectRoot, 'core')));

import matlab.unittest.TestSuite

suite = TestSuite.fromClass(?TestAlgorithmEntryPointIntegration);
results = run(suite);
disp(table(results));

if any([results.Failed]) || any([results.Incomplete])
    error('SEAL:Phase3:TestsFailed', ...
        ['One or more Phase 3 entry-point integration tests failed ' ...
         'or were incomplete.']);
end

clear pathCleanup;
end
