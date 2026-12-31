function report = seal_writeBenchmarkCheckpoint( ...
        outputRoot, manifest, designOrSeedPlan, varargin)
%SEAL_WRITEBENCHMARKCHECKPOINT Atomically persist one benchmark snapshot.
%   REPORT = SEAL_WRITEBENCHMARKCHECKPOINT(OUTPUTROOT, MANIFEST,
%   DESIGNORSEEDPLAN, RUNTABLE, METRICTABLE, SUMMARYTABLE, CONTRASTTABLE)
%   writes the following fixed snapshot files:
%
%       benchmark_runs.csv
%       benchmark_metrics_long.csv
%       benchmark_summary.csv
%       paired_contrasts.csv
%       benchmark_results.mat
%
%   DESIGNORSEEDPLAN can be either the design struct returned by
%   seal_buildBenchmarkDesign or a seed-plan struct/table. The MAT snapshot
%   always contains both variables, with the unavailable one left empty.
%
%   An explicit design and seed plan may also be supplied:
%       seal_writeBenchmarkCheckpoint(OUTPUTROOT, MANIFEST, DESIGN,
%           SEEDPLAN, RUNTABLE, METRICTABLE, SUMMARYTABLE, CONTRASTTABLE)
%
%   Every file is first written to a unique temporary path in OUTPUTROOT and
%   then replaced with movefile(...,'f'). Existing checkpoint files are
%   overwritten; no historical CSV or MAT file is read, appended, or merged.
%   Empty tables, including a zero-variable table(), are supported.
%
%   This function uses base MATLAB only and is compatible with R2021a.

    outputRoot = localOutputRoot(outputRoot);
    if ~(isstruct(manifest) && isscalar(manifest))
        error('SEAL:BenchmarkCheckpoint:InvalidManifest', ...
            'manifest must be one scalar struct.');
    end

    if numel(varargin) == 4
        [design, seedPlan] = localResolveDesignSeedPlan( ...
            designOrSeedPlan);
        runTable = varargin{1};
        metricTable = varargin{2};
        summaryTable = varargin{3};
        contrastTable = varargin{4};
    elseif numel(varargin) == 5
        design = designOrSeedPlan;
        seedPlan = varargin{1};
        runTable = varargin{2};
        metricTable = varargin{3};
        summaryTable = varargin{4};
        contrastTable = varargin{5};
    else
        error('SEAL:BenchmarkCheckpoint:InvalidInputCount', ...
            ['Expected design/seedPlan plus four tables, or explicit ' ...
             'design and seedPlan plus four tables.']);
    end

    tables = {runTable, metricTable, summaryTable, contrastTable};
    tableLabels = {'runTable', 'metricTable', ...
        'summaryTable', 'contrastTable'};
    for iTable = 1:numel(tables)
        if ~istable(tables{iTable})
            error('SEAL:BenchmarkCheckpoint:InvalidTable', ...
                '%s must be a table, including when empty.', ...
                tableLabels{iTable});
        end
    end

    if isfolder(outputRoot)
        % Use the caller-selected snapshot directory exactly as supplied.
    elseif isfile(outputRoot)
        error('SEAL:BenchmarkCheckpoint:OutputRootIsFile', ...
            'outputRoot refers to an existing file: %s.', outputRoot);
    else
        [created, message, messageID] = mkdir(outputRoot);
        if ~created
            error('SEAL:BenchmarkCheckpoint:CreateDirectoryFailed', ...
                'Could not create outputRoot "%s": %s (%s).', ...
                outputRoot, message, messageID);
        end
    end

    paths = struct();
    paths.RunCSV = fullfile(outputRoot, 'benchmark_runs.csv');
    paths.MetricCSV = fullfile( ...
        outputRoot, 'benchmark_metrics_long.csv');
    paths.SummaryCSV = fullfile( ...
        outputRoot, 'benchmark_summary.csv');
    paths.ContrastCSV = fullfile( ...
        outputRoot, 'paired_contrasts.csv');
    paths.MatFile = fullfile(outputRoot, 'benchmark_results.mat');

    temporaryPaths = {
        [tempname(outputRoot), '.csv']
        [tempname(outputRoot), '.csv']
        [tempname(outputRoot), '.csv']
        [tempname(outputRoot), '.csv']
        [tempname(outputRoot), '.mat']
    };
    cleanupObject = onCleanup( ...
        @() localDeleteExistingFiles(temporaryPaths));

    localWriteTable(runTable, temporaryPaths{1});
    localWriteTable(metricTable, temporaryPaths{2});
    localWriteTable(summaryTable, temporaryPaths{3});
    localWriteTable(contrastTable, temporaryPaths{4});

    checkpointMetadata = struct();
    checkpointMetadata.SchemaVersion = ...
        'phase5-benchmark-checkpoint-v1';
    checkpointMetadata.CreatedUTC = char(datetime( ...
        'now', 'TimeZone', 'UTC', ...
        'Format', 'yyyy-MM-dd''T''HH:mm:ss.SSS''Z'''));
    checkpointMetadata.RowCounts = struct( ...
        'Runs', height(runTable), ...
        'Metrics', height(metricTable), ...
        'Summary', height(summaryTable), ...
        'Contrasts', height(contrastTable));
    checkpointMetadata.FileNames = struct( ...
        'Runs', 'benchmark_runs.csv', ...
        'Metrics', 'benchmark_metrics_long.csv', ...
        'Summary', 'benchmark_summary.csv', ...
        'Contrasts', 'paired_contrasts.csv', ...
        'Mat', 'benchmark_results.mat');
    save(temporaryPaths{5}, 'manifest', 'design', 'seedPlan', ...
        'runTable', 'metricTable', 'summaryTable', 'contrastTable', ...
        'checkpointMetadata', '-v7.3');

    targetPaths = {
        paths.RunCSV
        paths.MetricCSV
        paths.SummaryCSV
        paths.ContrastCSV
        paths.MatFile
    };
    replacedExisting = false(numel(targetPaths), 1);
    for iPath = 1:numel(targetPaths)
        replacedExisting(iPath) = isfile(targetPaths{iPath});
    end

    % All staged files exist before any published checkpoint is replaced.
    for iPath = 1:numel(targetPaths)
        [moved, message, messageID] = movefile( ...
            temporaryPaths{iPath}, targetPaths{iPath}, 'f');
        if ~moved
            error('SEAL:BenchmarkCheckpoint:PublishFailed', ...
                'Could not publish "%s": %s (%s).', ...
                targetPaths{iPath}, message, messageID);
        end
    end

    report = struct();
    report.SchemaVersion = 'phase5-benchmark-checkpoint-report-v1';
    report.OutputRoot = outputRoot;
    report.RunCSV = paths.RunCSV;
    report.MetricCSV = paths.MetricCSV;
    report.SummaryCSV = paths.SummaryCSV;
    report.ContrastCSV = paths.ContrastCSV;
    report.MatFile = paths.MatFile;
    report.Paths = paths;
    report.RowCounts = checkpointMetadata.RowCounts;
    report.ReplacedExisting = struct( ...
        'RunCSV', replacedExisting(1), ...
        'MetricCSV', replacedExisting(2), ...
        'SummaryCSV', replacedExisting(3), ...
        'ContrastCSV', replacedExisting(4), ...
        'MatFile', replacedExisting(5));
    report.AtomicStagingDirectory = outputRoot;
    report.MergedHistoricalResults = false;
end

function outputRoot = localOutputRoot(value)
    if isstring(value)
        if ~isscalar(value)
            error('SEAL:BenchmarkCheckpoint:InvalidOutputRoot', ...
                'outputRoot must be scalar text.');
        end
        value = char(value);
    end
    if ~(ischar(value) && isrow(value))
        error('SEAL:BenchmarkCheckpoint:InvalidOutputRoot', ...
            'outputRoot must be scalar text.');
    end
    value = strtrim(value);
    if isempty(value)
        error('SEAL:BenchmarkCheckpoint:InvalidOutputRoot', ...
            'outputRoot must not be empty.');
    end
    if localIsAbsolutePath(value)
        outputRoot = value;
    else
        outputRoot = fullfile(pwd, value);
    end
end

function tf = localIsAbsolutePath(pathValue)
    if ispc
        tf = ~isempty(regexp(pathValue, ...
            '^[A-Za-z]:[\\/]|^\\\\', 'once'));
    else
        tf = strncmp(pathValue, filesep, 1);
    end
end

function [design, seedPlan] = localResolveDesignSeedPlan(value)
    design = [];
    if localLooksLikeDesign(value)
        design = value;
        seedPlan = localExtractSeedPlan(value);
    else
        seedPlan = value;
    end
end

function tf = localLooksLikeDesign(value)
    tf = isstruct(value) && isscalar(value) && ...
        (isfield(value, 'DataCases') || ...
         isfield(value, 'AlgorithmRuns') || ...
         isfield(value, 'designTable') || ...
         isfield(value, 'algorithmRunTable'));
    if ~tf && isstruct(value) && isscalar(value) && ...
            isfield(value, 'SchemaVersion')
        schema = lower(string(value.SchemaVersion));
        tf = isscalar(schema) && contains(schema, 'benchmark-design');
    end
end

function seedPlan = localExtractSeedPlan(design)
    if isfield(design, 'SeedPlan')
        seedPlan = design.SeedPlan;
    elseif isfield(design, 'algorithmRunTable') && ...
            istable(design.algorithmRunTable)
        seedPlan = design.algorithmRunTable;
    elseif isfield(design, 'AlgorithmRuns') && ...
            isstruct(design.AlgorithmRuns)
        seedPlan = struct2table(design.AlgorithmRuns(:));
    else
        seedPlan = [];
    end
end

function localWriteTable(inputTable, filePath)
    if width(inputTable) > 0
        writetable(inputTable, filePath);
        return;
    end

    fileID = fopen(filePath, 'wt');
    if fileID < 0
        error('SEAL:BenchmarkCheckpoint:CreateCSVFailed', ...
            'Could not create empty CSV file "%s".', filePath);
    end
    closeObject = onCleanup(@() fclose(fileID));
end

function localDeleteExistingFiles(paths)
    for iPath = 1:numel(paths)
        if isfile(paths{iPath})
            try
                delete(paths{iPath});
            catch
                % Cleanup is best effort and must not mask the original error.
            end
        end
    end
end
