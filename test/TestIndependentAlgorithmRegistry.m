function tests = TestIndependentAlgorithmRegistry
% Verify that each Registry V2 definition can be loaded directly.
    tests = functiontests(localfunctions);
end

function setupOnce(testCase)
    root = fileparts(fileparts(mfilename('fullpath')));
    originalPath = path;
    testCase.addTeardown(@path, originalPath);
    addpath(genpath(fullfile(root, 'Algorithms')), '-begin');
    testCase.TestData.registry = fullfile(root, 'Algorithms', 'registry');
end

function testIndividualSpecsMatchCatalog(testCase)
    registry = testCase.TestData.registry;
    files = dir(fullfile(registry, 'seal_spec_*.m'));
    catalog = seal_getAlgorithmCatalog('refresh');
    testCase.verifyNumElements(files, numel(catalog.Algorithms));
    testCase.verifyEqual(sort({files.name}), ...
        sort(strcat('seal_spec_', {catalog.Algorithms.ID}, '.m')));

    for k = 1:numel(files)
        file = fullfile(registry, files(k).name);
        [~, name] = fileparts(file);
        testCase.assertEqual(which(name), file);
        spec = feval(name);
        testCase.verifyEqual(name, ['seal_spec_' spec.ID]);
        testCase.verifyEqual(spec, seal_getAlgorithmSpec(spec.ID));
        testCase.verifyNotEmpty(which(spec.Execution.Solver));
    end
end

function testSingleSpecWithoutOtherAlgorithms(testCase)
    % Copy one spec plus generic builders only. This also catches hidden
    % dependencies on global catalog data or another solver's registration.
    registry = testCase.TestData.registry;
    folder = tempname;
    mkdir(folder);
    testCase.addTeardown(@rmdir, folder, 's');
    copyfile(fullfile(registry, 'private'), fullfile(folder, 'private'));
    for name = {'seal_createAlgorithmSpec','seal_createParameterSpec','seal_spec_DeESI'}
        copyfile(fullfile(registry, [name{1} '.m']), folder);
    end
    originalPath = path;
    testCase.addTeardown(@path, originalPath);
    rmpath(registry);
    addpath(folder, '-begin');
    testCase.assertEqual(which('seal_spec_DeESI'), fullfile(folder, 'seal_spec_DeESI.m'));
    spec = seal_spec_DeESI();
    testCase.verifyEqual(spec.ID, 'DeESI');
    testCase.verifyEmpty(spec.Aliases);
    testCase.verifyEqual(spec.Execution.Solver, 'seal_debiased_GroupLasso_v2');
    testCase.verifyEqual(spec.Execution.ContextNameValues, {'NumOrientations'});
end
