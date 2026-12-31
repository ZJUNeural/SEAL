function results = run_phase0_tests()
%RUN_PHASE0_TESTS Run only the pre-refactor contract characterization suite.

phase0Dir = fileparts(mfilename('fullpath'));
testDir = fileparts(phase0Dir);
projectRoot = fileparts(testDir);

previousPath = path;
cleanup = onCleanup(@() path(previousPath));
addpath(projectRoot);
addpath(testDir);
addpath(phase0Dir);

import matlab.unittest.TestSuite

suite = [ ...
    TestSuite.fromClass(?TestAlgorithmRegistryContract), ...
    TestSuite.fromClass(?TestRegisteredAlgorithmParity), ...
    TestSuite.fromClass(?TestPhase0ExecutionContracts) ...
    ];

results = run(suite);
disp(table(results));

if any([results.Failed]) || any([results.Incomplete])
    error('SEAL:Phase0:TestsFailed', ...
        'One or more phase-0 characterization tests failed or were incomplete.');
end

clear cleanup;
end
