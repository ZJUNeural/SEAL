function results = run_phase1_tests()
%RUN_PHASE1_TESTS Run phase-0 characterization and phase-1 catalog tests.

phase1Dir = fileparts(mfilename('fullpath'));
testDir = fileparts(phase1Dir);
projectRoot = fileparts(testDir);
phase0Dir = fullfile(testDir, 'phase0');

previousPath = path;
cleanup = onCleanup(@() path(previousPath));
addpath(projectRoot);
addpath(testDir);
addpath(phase0Dir);
addpath(phase1Dir);
addpath(genpath(fullfile(projectRoot, 'Algorithms')));

import matlab.unittest.TestSuite

suite = [ ...
    TestSuite.fromClass(?TestAlgorithmRegistryContract), ...
    TestSuite.fromClass(?TestRegisteredAlgorithmParity), ...
    TestSuite.fromClass(?TestPhase0ExecutionContracts), ...
    TestSuite.fromClass(?TestAlgorithmCatalogContract) ...
    ];

results = run(suite);
disp(table(results));

if any([results.Failed]) || any([results.Incomplete])
    error('SEAL:Phase1:TestsFailed', ...
        'One or more phase-1 tests failed or were incomplete.');
end

clear cleanup;
end
