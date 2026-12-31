function [summaryTable, diagnostics] = seal_summarizeBenchmarkResults(runTable, metricTable, varargin)
%SEAL_SUMMARIZEBENCHMARKRESULTS Robustly summarize long-form benchmark data.
%   SUMMARY = SEAL_SUMMARIZEBENCHMARKRESULTS(RUNS, METRICS) returns one row
%   per condition, algorithm, and metric. RUNS must contain exactly one row
%   per planned ObservationID. METRICS must contain at most one row per
%   ObservationID and MetricName.
%
%   Failed executions remain in NPlanned. A metric contributes to the
%   descriptive statistics only when the corresponding execution and metric
%   statuses are successful and MetricValue is finite.
%
%   Name-value options:
%       GroupVariables         Variables defining a summary cell. By default,
%                              available standard benchmark variables are
%                              selected automatically.
%       ExecutionSuccessValues ExecutionStatus values counted as successful.
%       MetricSuccessValues    MetricStatus values counted as successful.
%
%   Quartiles use the Hyndman-Fan type-7 definition:
%       h = 1 + (n - 1) * p
%   MAD is the unscaled median absolute deviation. RobustSD is 1.4826*MAD.
%
%   This implementation uses only base MATLAB functionality and is compatible
%   with MATLAB R2021a.

    parser = inputParser;
    parser.FunctionName = mfilename;
    addRequired(parser, 'runTable', @istable);
    addRequired(parser, 'metricTable', @istable);
    addParameter(parser, 'GroupVariables', {}, @localIsNameList);
    addParameter(parser, 'ExecutionSuccessValues', ...
        {'ok', 'completed', 'success', 'succeeded'}, @localIsNameList);
    addParameter(parser, 'MetricSuccessValues', ...
        {'ok', 'completed', 'success', 'succeeded'}, @localIsNameList);
    parse(parser, runTable, metricTable, varargin{:});

    if isempty(runTable)
        error('SEAL:BenchmarkStatistics:EmptyRunTable', ...
            'runTable must contain at least one planned observation.');
    end
    if isempty(metricTable)
        error('SEAL:BenchmarkStatistics:EmptyMetricTable', ...
            'metricTable must contain at least one planned metric row.');
    end

    runObservationVariable = localFirstAvailable( ...
        runTable.Properties.VariableNames, {'ObservationID', 'RunID'});
    metricObservationVariable = localFirstAvailable( ...
        metricTable.Properties.VariableNames, {'ObservationID', 'RunID'});
    if isempty(runObservationVariable) || isempty(metricObservationVariable)
        error('SEAL:BenchmarkStatistics:MissingVariable', ...
            'Both tables must contain ObservationID or RunID.');
    end
    localRequireVariables(metricTable, ...
        {'MetricName', 'MetricValue'}, 'metricTable');
    if ~isnumeric(metricTable.MetricValue) || ...
            size(metricTable.MetricValue, 2) ~= 1
        error('SEAL:BenchmarkStatistics:InvalidMetricValue', ...
            'metricTable.MetricValue must be a numeric scalar column.');
    end

    runObservationID = localValidatedIDs( ...
        runTable.(runObservationVariable), ...
        ['runTable.' runObservationVariable]);
    if numel(unique(runObservationID)) ~= numel(runObservationID)
        error('SEAL:BenchmarkStatistics:DuplicateObservationID', ...
            'runTable must contain exactly one row per ObservationID.');
    end

    metricObservationID = localValidatedIDs( ...
        metricTable.(metricObservationVariable), ...
        ['metricTable.' metricObservationVariable]);
    metricName = localValidatedIDs(metricTable.MetricName, ...
        'metricTable.MetricName');
    metricKey = metricObservationID + string(char(31)) + metricName;
    if numel(unique(metricKey)) ~= numel(metricKey)
        error('SEAL:BenchmarkStatistics:DuplicateObservationMetric', ...
            ['metricTable contains a duplicate ' ...
             'ObservationID-by-MetricName record.']);
    end

    [isKnownObservation, runLocation] = ismember( ...
        metricObservationID, runObservationID);
    if any(~isKnownObservation)
        firstUnknown = find(~isKnownObservation, 1, 'first');
        error('SEAL:BenchmarkStatistics:UnknownObservationID', ...
            'Metric row refers to unknown ObservationID "%s".', ...
            char(metricObservationID(firstUnknown)));
    end

    designHash = localValidateHash(runTable, metricTable, ...
        'DesignHash', 'SEAL:BenchmarkStatistics:MixedDesignHash');
    modelHash = localValidateHash(runTable, metricTable, ...
        'ModelHash', 'SEAL:BenchmarkStatistics:MixedModelHash');

    requestedGroups = localNameList(parser.Results.GroupVariables);
    if isempty(requestedGroups)
        requestedGroups = localDefaultGroupVariables(runTable, metricTable);
    end
    if isempty(requestedGroups)
        error('SEAL:BenchmarkStatistics:NoGroupVariables', ...
            'No usable grouping variables were found.');
    end
    if ~any(strcmp(requestedGroups, 'MetricName'))
        requestedGroups{end + 1} = 'MetricName';
    end

    analysisMetrics = metricTable;
    for iVariable = 1:numel(requestedGroups)
        variableName = requestedGroups{iVariable};
        if ~ismember(variableName, analysisMetrics.Properties.VariableNames)
            if ismember(variableName, runTable.Properties.VariableNames)
                analysisMetrics.(variableName) = ...
                    runTable.(variableName)(runLocation, :);
            else
                error('SEAL:BenchmarkStatistics:MissingGroupVariable', ...
                    'Grouping variable "%s" is absent from both tables.', ...
                    variableName);
            end
        end
    end
    analysisRuns = runTable;
    for iVariable = 1:numel(requestedGroups)
        variableName = requestedGroups{iVariable};
        if ~ismember(variableName, analysisRuns.Properties.VariableNames) && ...
                ~localIsMetricSpecificGroup(variableName)
            analysisRuns.(variableName) = localMapMetricVariableToRuns( ...
                metricTable, metricObservationID, runObservationID, ...
                runLocation, variableName);
        end
    end
    countMetadata = {'TruthID', 'TruthRepeat', 'NoiseID', 'NoiseRepeat'};
    for iVariable = 1:numel(countMetadata)
        variableName = countMetadata{iVariable};
        if ~ismember(variableName, analysisRuns.Properties.VariableNames) && ...
                ismember(variableName, metricTable.Properties.VariableNames)
            analysisRuns.(variableName) = localMapMetricVariableToRuns( ...
                metricTable, metricObservationID, runObservationID, ...
                runLocation, variableName);
        end
    end

    groupDefinitions = unique( ...
        analysisMetrics(:, requestedGroups), 'rows', 'stable');
    nGroups = height(groupDefinitions);
    summaryTable = groupDefinitions;

    nPlanned = zeros(nGroups, 1);
    nExecutionOK = zeros(nGroups, 1);
    nMetricOK = zeros(nGroups, 1);
    nTruth = nan(nGroups, 1);
    nNoise = nan(nGroups, 1);
    executionSuccessRate = nan(nGroups, 1);
    metricSuccessRate = nan(nGroups, 1);
    medians = nan(nGroups, 1);
    q1 = nan(nGroups, 1);
    q3 = nan(nGroups, 1);
    iqrValue = nan(nGroups, 1);
    madValue = nan(nGroups, 1);
    robustSD = nan(nGroups, 1);
    minimumValue = nan(nGroups, 1);
    maximumValue = nan(nGroups, 1);

    executionOKAll = localSuccessfulStatus( ...
        runTable, 'ExecutionStatus', ...
        localNameList(parser.Results.ExecutionSuccessValues));
    metricOKAll = localSuccessfulStatus( ...
        metricTable, 'MetricStatus', ...
        localNameList(parser.Results.MetricSuccessValues));

    for iGroup = 1:nGroups
        metricMask = localRowsMatch( ...
            analysisMetrics, groupDefinitions(iGroup, :), requestedGroups);

        runMask = true(height(runTable), 1);
        for iVariable = 1:numel(requestedGroups)
            variableName = requestedGroups{iVariable};
            if ismember(variableName, analysisRuns.Properties.VariableNames)
                runMask = runMask & localColumnEquals( ...
                    analysisRuns.(variableName), ...
                    groupDefinitions.(variableName)(iGroup, :));
            end
        end

        plannedRows = analysisRuns(runMask, :);
        nPlanned(iGroup) = height(plannedRows);
        nExecutionOK(iGroup) = sum(executionOKAll(runMask));
        nTruth(iGroup) = localCountTruth(plannedRows);
        nNoise(iGroup) = localCountNoise(plannedRows);

        groupMetricRows = find(metricMask);
        groupRunLocations = runLocation(groupMetricRows);
        groupValues = double(metricTable.MetricValue(groupMetricRows));
        validMetric = metricOKAll(groupMetricRows) & ...
            executionOKAll(groupRunLocations) & isfinite(groupValues);
        validValues = groupValues(validMetric);
        nMetricOK(iGroup) = numel(validValues);

        if nPlanned(iGroup) > 0
            executionSuccessRate(iGroup) = ...
                nExecutionOK(iGroup) / nPlanned(iGroup);
            metricSuccessRate(iGroup) = ...
                nMetricOK(iGroup) / nPlanned(iGroup);
        end

        statistics = localRobustStatistics(validValues);
        medians(iGroup) = statistics.Median;
        q1(iGroup) = statistics.Q1;
        q3(iGroup) = statistics.Q3;
        iqrValue(iGroup) = statistics.IQR;
        madValue(iGroup) = statistics.MAD;
        robustSD(iGroup) = statistics.RobustSD;
        minimumValue(iGroup) = statistics.Min;
        maximumValue(iGroup) = statistics.Max;
    end

    summaryTable.NPlanned = nPlanned;
    summaryTable.NExecutionOK = nExecutionOK;
    summaryTable.NMetricOK = nMetricOK;
    summaryTable.NTruth = nTruth;
    summaryTable.NNoise = nNoise;
    summaryTable.ExecutionSuccessRate = executionSuccessRate;
    summaryTable.MetricSuccessRate = metricSuccessRate;
    summaryTable.MetricAvailabilityRate = metricSuccessRate;
    summaryTable.Median = medians;
    summaryTable.Q1 = q1;
    summaryTable.Q3 = q3;
    summaryTable.IQR = iqrValue;
    summaryTable.MAD = madValue;
    summaryTable.RobustSD = robustSD;
    summaryTable.Min = minimumValue;
    summaryTable.Max = maximumValue;

    diagnostics = struct();
    diagnostics.SchemaVersion = 'phase5-benchmark-summary-v1';
    diagnostics.DesignHash = designHash;
    diagnostics.ModelHash = modelHash;
    diagnostics.GroupVariables = requestedGroups;
    diagnostics.QuantileMethod = 'Hyndman-Fan type 7';
    diagnostics.MADDefinition = 'median(abs(x - median(x)))';
    diagnostics.NumRunRows = height(runTable);
    diagnostics.NumMetricRows = height(metricTable);
    diagnostics.NumSummaryRows = height(summaryTable);
end

function tf = localIsNameList(value)
    tf = ischar(value) || isstring(value) || iscellstr(value);
end

function names = localNameList(value)
    if isempty(value)
        names = {};
    elseif ischar(value)
        names = {value};
    else
        names = cellstr(string(value(:)));
    end
    names = names(:)';
end

function localRequireVariables(inputTable, variableNames, tableLabel)
    missing = setdiff(variableNames, inputTable.Properties.VariableNames);
    if ~isempty(missing)
        error('SEAL:BenchmarkStatistics:MissingVariable', ...
            '%s is missing required variable(s): %s.', ...
            tableLabel, strjoin(missing, ', '));
    end
end

function variableName = localFirstAvailable(available, candidates)
    variableName = '';
    selected = find(ismember(candidates, available), 1, 'first');
    if ~isempty(selected)
        variableName = candidates{selected};
    end
end

function identifiers = localValidatedIDs(values, label)
    identifiers = strtrim(string(values));
    invalid = ismissing(identifiers) | strlength(identifiers) == 0;
    if any(invalid)
        error('SEAL:BenchmarkStatistics:InvalidIdentifier', ...
            '%s contains an empty or missing identifier.', label);
    end
end

function hashValue = localValidateHash(runTable, metricTable, ...
        variableName, errorIdentifier)
    values = strings(0, 1);
    if ismember(variableName, runTable.Properties.VariableNames)
        values = [values; string(runTable.(variableName))];
    end
    if ismember(variableName, metricTable.Properties.VariableNames)
        values = [values; string(metricTable.(variableName))];
    end
    values = strtrim(values(:));
    values = values(~ismissing(values) & strlength(values) > 0);
    uniqueValues = unique(values);
    if numel(uniqueValues) > 1
        error(errorIdentifier, ...
            'Input tables contain multiple %s values: %s.', ...
            variableName, strjoin(cellstr(uniqueValues), ', '));
    end
    if isempty(uniqueValues)
        hashValue = '';
    else
        hashValue = char(uniqueValues(1));
    end
end

function groupVariables = localDefaultGroupVariables(runTable, metricTable)
    available = union(runTable.Properties.VariableNames, ...
        metricTable.Properties.VariableNames, 'stable');
    groupVariables = {};
    fixedCandidates = {'Sweep', 'ConditionID', 'Level', 'LevelUnit'};
    for iCandidate = 1:numel(fixedCandidates)
        if ismember(fixedCandidates{iCandidate}, available)
            groupVariables{end + 1} = fixedCandidates{iCandidate}; %#ok<AGROW>
        end
    end

    alternatives = {
        {'TargetSNRDB', 'SensorSNRDB', 'SNRDB'}
        {'AlgorithmID', 'Algorithm'}
    };
    for iSet = 1:numel(alternatives)
        candidates = alternatives{iSet};
        selected = find(ismember(candidates, available), 1, 'first');
        if ~isempty(selected)
            groupVariables{end + 1} = candidates{selected}; %#ok<AGROW>
        end
    end

    metricCandidates = {'MetricName', 'MetricUnit', 'MetricDirection'};
    for iCandidate = 1:numel(metricCandidates)
        if ismember(metricCandidates{iCandidate}, available)
            groupVariables{end + 1} = metricCandidates{iCandidate}; %#ok<AGROW>
        end
    end
end

function tf = localIsMetricSpecificGroup(variableName)
    tf = ismember(variableName, ...
        {'MetricName', 'MetricUnit', 'MetricDirection', ...
         'MetricMethod', 'MetricVersion', 'MetricConfigHash', ...
         'IsPrimary'});
end

function mapped = localMapMetricVariableToRuns(metricTable, ...
        metricObservationID, runObservationID, runLocation, variableName)
    if ~ismember(variableName, metricTable.Properties.VariableNames)
        error('SEAL:BenchmarkStatistics:MissingGroupVariable', ...
            'Grouping variable "%s" is absent from both tables.', ...
            variableName);
    end

    [hasMetricRow, firstMetricLocation] = ismember( ...
        runObservationID, metricObservationID);
    if any(~hasMetricRow)
        firstMissing = find(~hasMetricRow, 1, 'first');
        error('SEAL:BenchmarkStatistics:MissingMetricRows', ...
            ['Planned ObservationID "%s" has no metric row from which ' ...
             'grouping variable "%s" can be recovered.'], ...
            char(runObservationID(firstMissing)), variableName);
    end

    mapped = metricTable.(variableName)(firstMetricLocation, :);
    expected = mapped(runLocation, :);
    if any(~localPairwiseColumnEquals( ...
            metricTable.(variableName), expected))
        error('SEAL:BenchmarkStatistics:InconsistentObservationMetadata', ...
            ['Grouping variable "%s" is inconsistent across metric rows ' ...
             'for the same ObservationID.'], variableName);
    end
end

function equalRows = localPairwiseColumnEquals(left, right)
    if isnumeric(left)
        left = double(left);
        right = double(right);
        equalValues = (left == right) | (isnan(left) & isnan(right));
        equalRows = all(equalValues, 2);
    elseif islogical(left)
        equalRows = all(left == right, 2);
    elseif isstring(left)
        equalRows = all(left == string(right), 2);
    elseif iscategorical(left)
        equalRows = all(left == right, 2);
    elseif iscell(left)
        equalRows = all(string(left) == string(right), 2);
    elseif isdatetime(left) || isduration(left)
        equalRows = all(left == right, 2);
    else
        equalRows = all(string(left) == string(right), 2);
    end
end

function mask = localRowsMatch(inputTable, oneRow, variableNames)
    mask = true(height(inputTable), 1);
    for iVariable = 1:numel(variableNames)
        variableName = variableNames{iVariable};
        mask = mask & localColumnEquals( ...
            inputTable.(variableName), oneRow.(variableName)(1, :));
    end
end

function equalRows = localColumnEquals(column, reference)
    if isnumeric(column)
        reference = double(reference);
        column = double(column);
        equalValues = bsxfun(@eq, column, reference) | ...
            (isnan(column) & isnan(reference));
        equalRows = all(equalValues, 2);
    elseif islogical(column)
        equalRows = all(bsxfun(@eq, column, logical(reference)), 2);
    elseif isstring(column)
        equalRows = all(column == string(reference), 2);
    elseif iscategorical(column)
        equalRows = all(column == reference, 2);
    elseif iscell(column)
        equalRows = all(string(column) == string(reference), 2);
    elseif isdatetime(column) || isduration(column)
        equalRows = all(column == reference, 2);
    else
        equalRows = all(string(column) == string(reference), 2);
    end
end

function successful = localSuccessfulStatus(inputTable, variableName, ...
        successfulValues)
    if ~ismember(variableName, inputTable.Properties.VariableNames)
        if strcmp(variableName, 'ExecutionStatus') && ...
                ismember('Status', inputTable.Properties.VariableNames)
            variableName = 'Status';
        else
            successful = true(height(inputTable), 1);
            return;
        end
    end
    status = lower(strtrim(string(inputTable.(variableName))));
    successful = ismember(status, lower(string(successfulValues)));
end

function count = localCountTruth(plannedRows)
    if ismember('TruthID', plannedRows.Properties.VariableNames)
        values = localNonemptyStrings(plannedRows.TruthID);
        count = numel(unique(values));
    elseif ismember('TruthRepeat', plannedRows.Properties.VariableNames)
        values = double(plannedRows.TruthRepeat);
        values = values(isfinite(values));
        count = numel(unique(values));
    else
        count = NaN;
    end
end

function count = localCountNoise(plannedRows)
    if ismember('NoiseID', plannedRows.Properties.VariableNames)
        values = localNonemptyStrings(plannedRows.NoiseID);
        count = numel(unique(values));
        return;
    end
    if ~ismember('NoiseRepeat', plannedRows.Properties.VariableNames)
        count = NaN;
        return;
    end

    noiseRepeat = string(plannedRows.NoiseRepeat);
    if ismember('TruthID', plannedRows.Properties.VariableNames)
        truthID = string(plannedRows.TruthID);
        values = truthID + string(char(31)) + noiseRepeat;
    elseif ismember('TruthRepeat', plannedRows.Properties.VariableNames)
        truthRepeat = string(plannedRows.TruthRepeat);
        values = truthRepeat + string(char(31)) + noiseRepeat;
    else
        values = noiseRepeat;
    end
    values = values(~ismissing(values) & strlength(strtrim(values)) > 0);
    count = numel(unique(values));
end

function values = localNonemptyStrings(inputValues)
    values = strtrim(string(inputValues));
    values = values(~ismissing(values) & strlength(values) > 0);
end

function statistics = localRobustStatistics(values)
    values = double(values(:));
    values = sort(values(isfinite(values)));
    statistics = struct('Median', NaN, 'Q1', NaN, 'Q3', NaN, ...
        'IQR', NaN, 'MAD', NaN, 'RobustSD', NaN, ...
        'Min', NaN, 'Max', NaN);
    if isempty(values)
        return;
    end

    statistics.Median = localType7Quantile(values, 0.5);
    statistics.Q1 = localType7Quantile(values, 0.25);
    statistics.Q3 = localType7Quantile(values, 0.75);
    statistics.IQR = statistics.Q3 - statistics.Q1;
    absoluteDeviation = sort(abs(values - statistics.Median));
    statistics.MAD = localType7Quantile(absoluteDeviation, 0.5);
    statistics.RobustSD = 1.4826 * statistics.MAD;
    statistics.Min = values(1);
    statistics.Max = values(end);
end

function value = localType7Quantile(sortedValues, probability)
    nValues = numel(sortedValues);
    if nValues == 1
        value = sortedValues(1);
        return;
    end
    position = 1 + (nValues - 1) * probability;
    lowerIndex = floor(position);
    upperIndex = ceil(position);
    weight = position - lowerIndex;
    value = sortedValues(lowerIndex) + ...
        weight * (sortedValues(upperIndex) - sortedValues(lowerIndex));
end
