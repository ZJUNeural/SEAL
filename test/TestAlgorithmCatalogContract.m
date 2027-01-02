classdef TestAlgorithmCatalogContract < matlab.unittest.TestCase
    %TESTALGORITHMCATALOGCONTRACT Phase-1 registry-v2 contract tests.

    properties (SetAccess = private)
        ProjectRoot
        RegistryFolder
        InventoryFile
    end

    methods (TestClassSetup)
        function locateProjectAndConfigurePath(testCase)
            testFile = mfilename('fullpath');
            testCase.ProjectRoot = fileparts(fileparts(testFile));
            testCase.RegistryFolder = fullfile( ...
                testCase.ProjectRoot, 'Algorithms', 'registry');
            testCase.InventoryFile = fullfile( ...
                testCase.ProjectRoot, 'test', 'phase0', ...
                'algorithm_contract_inventory.csv');

            testCase.assertTrue(isfolder(testCase.RegistryFolder));
            testCase.assertTrue(isfile(testCase.InventoryFile));

            oldPath = path;
            addpath(genpath(fullfile(testCase.ProjectRoot, 'Algorithms')));
            addpath(fullfile(testCase.ProjectRoot, 'test', 'phase1'));
            testCase.addTeardown(@path, oldPath);
        end
    end

    methods (Test)
        function testCatalogShapeCoverageAndOrder(testCase)
            catalog = seal_getAlgorithmCatalog('refresh');

            testCase.verifyEqual(catalog.SchemaVersion, '2.0');
            testCase.verifyNumElements(catalog.Categories, 4);
            testCase.verifyNumElements(catalog.Algorithms, 31);
            testCase.verifyNumElements(catalog.SourceFiles, 31);
            testCase.verifyEqual( ...
                {catalog.Categories.ID}, ...
                {'minL2', 'beamformer', 'sparse', 'spatio'});

            identifiers = {catalog.Algorithms.ID};
            testCase.verifyEqual( ...
                numel(unique(lower(identifiers))), numel(identifiers), ...
                'Canonical algorithm IDs must be case-insensitively unique.');

            inventory = testCase.activeInventory(testCase.readInventory());
            testCase.verifyEqual( ...
                sort(identifiers(:)), ...
                sort([cellstr(inventory.AlgorithmID); testCase.addedAlgorithmIDs()]), ...
                ['Catalog coverage differs from the active phase-0 ' ...
                 'inventory adjusted for algorithm additions and removals.']);
            testCase.verifyFalse(any(ismember( ...
                identifiers, testCase.retiredAlgorithmIDs())));

            previousCategoryOrder = -Inf;
            previousAlgorithmOrder = -Inf;
            previousCategory = '';
            for index = 1:numel(catalog.Algorithms)
                spec = catalog.Algorithms(index);
                categoryIndex = find(strcmp( ...
                    {catalog.Categories.ID}, spec.CategoryID), 1);
                categoryOrder = catalog.Categories(categoryIndex).Order;

                testCase.verifyGreaterThanOrEqual( ...
                    categoryOrder, previousCategoryOrder);
                if strcmp(spec.CategoryID, previousCategory)
                    testCase.verifyGreaterThanOrEqual( ...
                        spec.Order, previousAlgorithmOrder);
                end

                previousCategoryOrder = categoryOrder;
                previousAlgorithmOrder = spec.Order;
                previousCategory = spec.CategoryID;
            end
        end

        function testEachAlgorithmHasOneIndependentSpec(testCase)
            catalog = seal_getAlgorithmCatalog();
            files = dir(fullfile( ...
                testCase.RegistryFolder, 'seal_spec_*.m'));
            files = files(~[files.isdir]);
            testCase.verifyNumElements(files, 31);

            discoveredFunctions = cell(1, numel(files));
            discoveredIDs = cell(1, numel(files));
            for index = 1:numel(files)
                [~, functionName] = fileparts(files(index).name);
                discoveredFunctions{index} = functionName;
                spec = feval(functionName);
                discoveredIDs{index} = spec.ID;

                testCase.verifyEqual( ...
                    functionName, ['seal_spec_' spec.ID], ...
                    'Spec filename/function and canonical ID must agree.');
                sourceText = fileread(fullfile( ...
                    testCase.RegistryFolder, files(index).name));
                testCase.verifyFalse(contains( ...
                    sourceText, 'seal_getAlgorithmRegistry'), ...
                    'An independent spec must not read the legacy registry.');
            end

            testCase.verifyEqual( ...
                numel(unique(discoveredFunctions)), 31);
            testCase.verifyEqual(numel(unique(discoveredIDs)), 31);
            testCase.verifyEqual( ...
                sort(discoveredIDs(:)), ...
                sort({catalog.Algorithms.ID}.'));

            for index = 1:numel(catalog.SourceFiles)
                sourceFile = fullfile( ...
                    testCase.ProjectRoot, catalog.SourceFiles{index});
                testCase.verifyTrue(isfile(sourceFile), ...
                    ['Catalog source file was not found: ' sourceFile]);
                [~, functionName] = fileparts(sourceFile);
                testCase.verifyEqual( ...
                    functionName, ...
                    ['seal_spec_' catalog.Algorithms(index).ID]);
            end
        end

        function testCatalogValidatorAcceptsCurrentCatalog(testCase)
            catalog = seal_getAlgorithmCatalog();
            [isValid, report] = seal_validateAlgorithmCatalog(catalog);

            testCase.verifyTrue(isValid);
            testCase.verifyEqual(report.SchemaVersion, '2.0');
            testCase.verifyEqual(report.CategoryCount, 4);
            testCase.verifyEqual(report.AlgorithmCount, 31);
            testCase.verifyEmpty(report.Errors);
            testCase.verifyEmpty(report.Warnings);
        end

        function testAlgorithmTreeModelUsesCatalogMetadata(testCase)
            catalog = seal_getAlgorithmCatalog();
            model = seal_buildAlgorithmTreeModel(catalog);

            testCase.verifyEqual( ...
                model.SchemaVersion, ...
                'seal-algorithm-tree-model-v1');
            testCase.verifyEqual(model.CategoryCount, 4);
            testCase.verifyEqual(model.LeafCount, 31);
            testCase.verifyEqual( ...
                {model.Categories.ID}, ...
                {catalog.Categories.ID});
            testCase.verifyEqual( ...
                {model.Categories.Text}, ...
                {catalog.Categories.DisplayName});

            disabledCatalog = catalog;
            disabledID = disabledCatalog.Algorithms(1).ID;
            disabledCatalog.Algorithms(1).Enabled = false;
            disabledModel = ...
                seal_buildAlgorithmTreeModel(disabledCatalog);
            disabledIDs = {};
            for categoryIndex = 1:numel(disabledModel.Categories)
                disabledIDs = [disabledIDs, ...
                    {disabledModel.Categories( ...
                    categoryIndex).Children.NodeData}]; %#ok<AGROW>
            end
            testCase.verifyEqual(disabledModel.LeafCount, 30);
            testCase.verifyFalse(any(strcmp(disabledIDs, disabledID)));
        end

        function testCatalogMetadataMatchesPhase0Inventory(testCase)
            catalog = seal_getAlgorithmCatalog();
            inventory = testCase.activeInventory(testCase.readInventory());

            for row = 1:height(inventory)
                identifier = char(inventory.AlgorithmID(row));
                spec = seal_getAlgorithmSpec(identifier);
                testCase.verifyEqual( ...
                    spec.CategoryID, char(inventory.Category(row)), ...
                    ['Category mismatch for ' identifier '.']);
                testCase.verifyEqual( ...
                    spec.Execution.Solver, ...
                    char(inventory.SolverFunction(row)), ...
                    ['Solver mismatch for ' identifier '.']);
                testCase.verifyEqual( ...
                    spec.Migration.Status, ...
                    char(inventory.Classification(row)), ...
                    ['Migration classification mismatch for ' identifier '.']);
            end

            statuses = {catalog.Algorithms.Migration};
            statuses = cellfun( ...
                @(migration) migration.Status, statuses, ...
                'UniformOutput', false);
            testCase.verifyEqual(sum(strcmp(statuses, 'preserve')), 13);
            testCase.verifyEqual(sum(strcmp(statuses, 'correct')), 8);
            testCase.verifyEqual(sum(strcmp(statuses, 'investigate')), 9);
        end

        function testLegacyWrapperMatchesFrozenPhase0Snapshot(testCase)
            expected = seal_getAlgorithmRegistry_phase0_snapshot();
            actual = seal_getAlgorithmRegistry();
            expected = rmfield( ...
                expected, testCase.retiredAlgorithmIDs());
            expectedIDs = fieldnames(expected);
            actualIDs = fieldnames(actual);

            testCase.verifyEqual(sort(actualIDs), sort([expectedIDs; testCase.addedAlgorithmIDs()]));
            for index = 1:numel(expectedIDs)
                identifier = expectedIDs{index};
                testCase.verifyEqual( ...
                    actual.(identifier), expected.(identifier), ...
                    ['Legacy registry drift for ' identifier '.']);
            end
        end

        function testCanonicalAndLegacyIdentifiersResolve(testCase)
            cases = {
                'MNE', 'MNE'
                ' mne ', 'MNE'
                'seal_MNE', 'MNE'
                'Smooth-Cham', 'SmoothChampagne'
                'SI-STBF', 'STBFSI'
                'DeESI', 'DeESI'
                };

            for index = 1:size(cases, 1)
                testCase.verifyEqual( ...
                    seal_normalizeAlgorithmID(cases{index, 1}), ...
                    cases{index, 2});
            end

            [spec, catalogIndex] = seal_getAlgorithmSpec('smooth-cham');
            testCase.verifyEqual(spec.ID, 'SmoothChampagne');
            testCase.verifyGreaterThan(catalogIndex, 0);
            testCase.verifyError( ...
                @() seal_getAlgorithmSpec('not-a-seal-algorithm'), ...
                'SEAL:AlgorithmCatalog:UnknownIdentifier');

            retired = testCase.retiredAlgorithmIDs();
            for index = 1:numel(retired)
                testCase.verifyError( ...
                    @() seal_getAlgorithmSpec(retired{index}), ...
                    'SEAL:AlgorithmCatalog:UnknownIdentifier');
            end
        end

        function testParameterResolverConvertsAndRoutesValues(testCase)
            overrides = struct( ...
                'regularizationparameter', '0.25', ...
                'sourcecovariance', 'identity');
            [resolved, report] = seal_resolveAlgorithmParameters( ...
                'MNE', overrides);

            testCase.verifyEqual( ...
                resolved.RegularizationParameter, 0.25, ...
                'AbsTol', eps);
            testCase.verifyEqual(resolved.sourceCovariance, 'identity');
            testCase.verifyEqual( ...
                report.SolverParameters.RegularizationParameter, 0.25, ...
                'AbsTol', eps);
            testCase.verifyEqual( ...
                report.SolverParameters.SourceCovariance, 'identity');

            [resolvedMxNE, reportMxNE] = ...
                seal_resolveAlgorithmParameters( ...
                'MxNE', {'debias', 'true'});
            testCase.verifyTrue(resolvedMxNE.Debias);
            testCase.verifyTrue(reportMxNE.SolverParameters.Debias);
            testCase.verifyTrue(any(strcmp( ...
                reportMxNE.ProvidedKeys, 'Debias')));
        end

        function testUnknownParameterPolicies(testCase)
            testCase.verifyError( ...
                @() seal_resolveAlgorithmParameters( ...
                'dSPM', struct('UnknownField', 7)), ...
                'SEAL:AlgorithmParameters:UnknownParameter');

            [ignored, ignoreReport] = ...
                seal_resolveAlgorithmParameters( ...
                'dSPM', struct('UnknownField', 7), ...
                'UnknownParameterPolicy', 'ignore');
            testCase.verifyFalse(isfield(ignored, 'UnknownField'));
            testCase.verifyEqual( ...
                ignoreReport.UnknownKeys, {'UnknownField'});

            [preserved, preserveReport] = ...
                seal_resolveAlgorithmParameters( ...
                'dSPM', struct('UnknownField', 7), ...
                'UnknownParameterPolicy', 'preserve');
            testCase.verifyEqual(preserved.UnknownField, 7);
            testCase.verifyEqual( ...
                preserveReport.SolverParameters.UnknownField, 7);
        end

        function testCompatibilityOnlyParametersAreNotRouted(testCase)
            cases = {
                'eLORETA', 'sourceCovariance'
                'BlockChampagne', 'NoiseObservationMatrix'
                'BESTIES', 'NoiseObservationMatrix'
                };

            for index = 1:size(cases, 1)
                spec = seal_getAlgorithmSpec(cases{index, 1});
                key = cases{index, 2};
                parameterIndex = find(strcmp( ...
                    {spec.Parameters.Key}, key), 1);
                parameter = spec.Parameters(parameterIndex);

                testCase.verifyFalse(parameter.PassToSolver);
                testCase.verifyFalse(parameter.Visible);
                testCase.verifyTrue(parameter.Legacy.Include);
                [~, report] = seal_resolveAlgorithmParameters(spec, struct());
                testCase.verifyFalse(isfield( ...
                    report.SolverParameters, parameter.SolverName));
                testCase.verifyTrue(any(strcmp( ...
                    report.SkippedSolverKeys, parameter.Key)));
                testCase.verifyTrue(testCase.legacyContainsKey( ...
                    spec.Legacy.Params, key));
            end

            blockSpec = seal_getAlgorithmSpec('BlockChampagne');
            atlasIndex = find(strcmp( ...
                {blockSpec.Parameters.Key}, 'AtlasConstraints'), 1);
            atlas = blockSpec.Parameters(atlasIndex);
            testCase.verifyEqual(atlas.Type, 'cell');
            testCase.verifyTrue(iscell(atlas.Default));
            testCase.verifyEmpty(atlas.Default);
            testCase.verifyEqual( ...
                blockSpec.Legacy.Params{1}{4}, 0, ...
                'Legacy numeric placeholder must remain frozen at zero.');
        end

        function testDynamicOutputContractsAreExplicit(testCase)
            pickOrientationAlgorithms = {'MxNE', 'irMxNE', 'TFMxNE'};
            for index = 1:numel(pickOrientationAlgorithms)
                spec = seal_getAlgorithmSpec( ...
                    pickOrientationAlgorithms{index});
                testCase.verifyEqual(spec.Output.Layout, 'dynamic');
                testCase.verifyEqual( ...
                    spec.Output.LayoutResolver, ...
                    'seal_resolvePickOriOutputLayout');
            end

            lcmv = seal_getAlgorithmSpec('LCMV');
            testCase.verifyEqual(lcmv.Output.Layout, 'dynamic');
            testCase.verifyEqual( ...
                lcmv.Output.LayoutResolver, ...
                'seal_resolveLCMVOutputLayout');
        end

        function testEverySpecResolvesItsDefaults(testCase)
            catalog = seal_getAlgorithmCatalog();

            for index = 1:numel(catalog.Algorithms)
                spec = catalog.Algorithms(index);
                [resolved, report] = ...
                    seal_resolveAlgorithmParameters(spec, struct());
                testCase.verifyEqual( ...
                    numel(fieldnames(resolved)), ...
                    numel(spec.Parameters), ...
                    ['Resolved parameter count mismatch for ' spec.ID '.']);
                testCase.verifyEqual( ...
                    numel(fieldnames(report.SolverParameters)), ...
                    sum([spec.Parameters.PassToSolver]), ...
                    ['Solver parameter count mismatch for ' spec.ID '.']);
            end
        end

        function testRefreshIsDeterministic(testCase)
            first = seal_getAlgorithmCatalog('refresh');
            second = seal_getAlgorithmCatalog();
            third = seal_getAlgorithmCatalog('Refresh', true);

            testCase.verifyEqual( ...
                {first.Algorithms.ID}, {second.Algorithms.ID});
            testCase.verifyEqual( ...
                {first.Algorithms.ID}, {third.Algorithms.ID});
            testCase.verifyEqual(first.SourceFiles, second.SourceFiles);
            testCase.verifyEqual(first.SourceFiles, third.SourceFiles);
            testCase.verifyEqual(first.Categories, third.Categories);
        end

        function testValidatorRejectsDuplicateAliasAndUnknownCategory(testCase)
            duplicateAlias = seal_getAlgorithmCatalog();
            duplicateAlias.Algorithms(2).Aliases{end + 1} = ...
                duplicateAlias.Algorithms(1).ID;
            [isValid, report] = ...
                seal_validateAlgorithmCatalog(duplicateAlias);
            testCase.verifyFalse(isValid);
            testCase.verifyNotEmpty(report.Errors);

            unknownCategory = seal_getAlgorithmCatalog();
            unknownCategory.Algorithms(1).CategoryID = 'not-a-category';
            [isValid, report] = ...
                seal_validateAlgorithmCatalog(unknownCategory);
            testCase.verifyFalse(isValid);
            testCase.verifyNotEmpty(report.Errors);
        end
    end

    methods (Access = private)
        function inventory = readInventory(testCase)
            inventory = readtable(testCase.InventoryFile, ...
                'TextType', 'string', ...
                'VariableNamingRule', 'preserve');
        end

        function inventory = activeInventory(testCase, inventory)
            inventory = inventory(~ismember( ...
                cellstr(inventory.AlgorithmID), ...
                testCase.retiredAlgorithmIDs()), :);
        end

        function identifiers = addedAlgorithmIDs(~)
            identifiers = {'DeESI'; 'VSSI_ARD'; 'GBF_SourceImaging'; ...
                'GBF_SourceImaging_MultiRegion'; 'LBO_StructuredARD'};
        end

        function identifiers = retiredAlgorithmIDs(~)
            identifiers = {'LOGURA','sSTARTS','IRES','VSSI_Lp','dSPN','debiased_GroupLasso'};
        end

        function result = legacyContainsKey(~, parameters, key)
            result = false;
            for index = 1:numel(parameters)
                tuple = parameters{index};
                if strcmp(tuple{1}, key)
                    result = true;
                    return;
                end
            end
        end
    end
end
