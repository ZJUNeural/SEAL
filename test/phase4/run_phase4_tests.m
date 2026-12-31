function results = run_phase4_tests()
%RUN_PHASE4_TESTS Run shared execution-policy contract tests.

phase4Directory = fileparts(mfilename('fullpath'));
testDirectory = fileparts(phase4Directory);
projectRoot = fileparts(testDirectory);

previousPath = path;
pathCleanup = onCleanup(@() path(previousPath));
addpath(projectRoot);
addpath(testDirectory);
addpath(phase4Directory);
addpath(fullfile(testDirectory, 'phase0'));
addpath(fullfile(testDirectory, 'phase2'));
addpath(genpath(fullfile(projectRoot, 'Algorithms')));
addpath(genpath(fullfile(projectRoot, 'core')));
addpath(genpath(fullfile(projectRoot, 'utilities')));

import matlab.unittest.TestSuite

suite = TestSuite.fromClass(?TestAlgorithmExecutionPolicy);
results = run(suite);
disp(table(results));

if any([results.Failed]) || any([results.Incomplete])
    error('SEAL:Phase4:TestsFailed', ...
        ['One or more Phase 4 execution-policy tests failed ' ...
         'or were incomplete.']);
end

clear pathCleanup;
end
