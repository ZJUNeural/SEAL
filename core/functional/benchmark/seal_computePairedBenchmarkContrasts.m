function [contrastTable, diagnostics] = seal_computePairedBenchmarkContrasts(runTable, metricTable, varargin)
%SEAL_COMPUTEPAIREDBENCHMARKCONTRASTS Pairwise algorithm contrasts.
%   CONTRASTS = SEAL_COMPUTEPAIREDBENCHMARKCONTRASTS(RUNS, METRICS)
%   compares algorithms on the same planned dataset/pair. Only the two
%   algorithms in a contrast determine its valid pairs; a failure in any
%   third algorithm cannot remove that pair.
%
%   RUNS must contain one row per planned ObservationID and one row per
%   PairVariable-by-algorithm combination within a comparison cell. METRICS
%   must contain at most one row per ObservationID and MetricName.
%
%   Name-value options:
%       PairVariable           Pairing key. Auto-detected in the order
%                              DatasetID, PairID, PairBlockID.
%       GroupVariables         Variables defining a comparison cell.
%       AlgorithmPairs         N-by-2 list. Default: all unordered pairs.
%       ExecutionSuccessValues Successful ExecutionStatus values.
%       MetricSuccessValues    Successful MetricStatus values.
%       TieTolerance           Absolute tolerance for win/tie rates.
%
%   For higher-is-better metrics, Difference = A-B. For lower-is-better
%   metrics, Difference = B-A, so a positive value always favors AlgorithmA.
%   If MetricDirection is unavailable, the raw A-B difference is used.
%
%   Quartiles use Hyndman-Fan type 7. This function uses base MATLAB only
%   and is compatible with MATLAB R2021a.

    parser = inputParser;
    parser.FunctionName = mfilename;
    addRequired(parser, 'runTable', @istable);
    addRequired(parser, 'metricTable', @istable);
    addParameter(parser, 'PairVariable', '', ...
        @(x) ischar(x) || (isstring(x) && isscalar(x)));
    addParameter(parser, 'GroupVariables', {}, @localIsNameList);
    addParameter(parser, 'AlgorithmPairs', {}, @localIsPairList);
    addParameter(parser, 'ExecutionSuccessValues', ...
        {'ok', 'completed', 'success', 'succeeded'}, @localIsNameList);
    addParameter(parser, 'MetricSuccessValues', ...
        {'ok', 'completed', 'success', 'succeeded'}, @localIsNameList);
    addParameter(parser, 'TieTolerance', 0, ...
        @(x) isnumeric(x) && isscalar(x) && isfinite(x) && x >= 0);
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

    algorithmVariable = localFirstAvailable( ...
        runTable.Properties.VariableNames, {'AlgorithmID', 'Algorithm'});
    if isempty(algorithmVariable)
        error('SEAL:BenchmarkStatistics:MissingAlgorithmID', ...
            'runTable must contain AlgorithmID or Algorithm.');
    end

    pairVariable = char(string(parser.Results.PairVariable));
    if isempty(strtrim(pairVariable))
        pairVariable = localFirstAvailable( ...
            runTable.Properties.VariableNames, ...
            {'DatasetID', 'PairID', 'PairBlockID'});
    end
    if isempty(pairVariable) || ...
            ~ismember(pairVariable, runTable.Properties.VariableNames)
        error('SEAL:BenchmarkStatistics:MissingPairVariable', ...
            ['A pairing variable is required. Provide PairVariable or add ' ...
             'DatasetID, PairID, or PairBlockID to runTable.']);
    end

    runObservationID = localValidatedIDs( ...
        runTable.(runObservationVariable), ...
        ['runTable.' runObservationVariable]);
    if numel(unique(runObservationID)) ~= numel(runObservationID)
        error('SEAL:BenchmarkStatistics:DuplicateObservationID', ...
            'runTable must contain exactly one row per ObservationID.');
    end
    runPairID = localValidatedIDs( ...
        runTable.(pairVariable), ['runTable.' pairVariable]);
    runAlgorithm = localValidatedIDs( ...
        runTable.(algorithmVariable), ['runTable.' algorithmVariable]);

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
    requestedGroups(strcmp(requestedGroups, algorithmVariable)) = [];
    requestedGroups(strcmp(requestedGroups, pairVariable)) = [];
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
    if ~ismember(algorithmVariable, analysisMetrics.Properties.VariableNames)
        analysisMetrics.(algorithmVariable) = ...
            runTable.(algorithmVariable)(runLocation, :);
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

    groupDefinitions = unique( ...
        analysisMetrics(:, requestedGroups), 'rows', 'stable');
    algorithmPairs = localResolveAlgorithmPairs( ...
        runAlgorithm, parser.Results.AlgorithmPairs);

    executionOKAll = localSuccessfulStatus( ...
        runTable, 'ExecutionStatus', ...
        localNameList(parser.Results.ExecutionSuccessValues));
    metricOKAll = localSuccessfulStatus( ...
        metricTable, 'MetricStatus', ...
        localNameList(parser.Results.MetricSuccessValues));
    tieTolerance = double(parser.Results.TieTolerance);

    outputGroups = groupDefinitions([], :);
    contrastID = strings(0, 1);
    algorithmAOutput = strings(0, 1);
    algorithmBOutput = strings(0, 1);
    orientationOutput = strings(0, 1);
    nPairPlanned = zeros(0, 1);
    nPairValid = zeros(0, 1);
    nOnlyAFailed = zeros(0, 1);
    nOnlyBFailed = zeros(0, 1);
    nBothFailed = zeros(0, 1);
    pairValidityRate = zeros(0, 1);
    medianDifference = zeros(0, 1);
    q1Difference = zeros(0, 1);
    q3Difference = zeros(0, 1);
    iqrDifference = zeros(0, 1);
    madDifference = zeros(0, 1);
    robustSDDifference = zeros(0, 1);
    minDifference = zeros(0, 1);
    maxDifference = zeros(0, 1);
    aWinRate = zeros(0, 1);
    tieRate = zeros(0, 1);
    bWinRate = zeros(0, 1);

    for iGroup = 1:height(groupDefinitions)
        metricGroupMask = localRowsMatch( ...
            analysisMetrics, groupDefinitions(iGroup, :), requestedGroups);

        runGroupMask = true(height(runTable), 1);
        for iVariable = 1:numel(requestedGroups)
            variableName = requestedGroups{iVariable};
            if ismember(variableName, analysisRuns.Properties.VariableNames)
                runGroupMask = runGroupMask & localColumnEquals( ...
                    analysisRuns.(variableName), ...
                    groupDefinitions.(variableName)(iGroup, :));
            end
        end
        runGroupRows = find(runGroupMask);
        groupPairAlgorithmKey = runPairID(runGroupRows) + ...
            string(char(31)) + runAlgorithm(runGroupRows);
        if numel(unique(groupPairAlgorithmKey)) ~= ...
                numel(groupPairAlgorithmKey)
            error('SEAL:BenchmarkStatistics:DuplicatePairAlgorithm', ...
                ['A comparison cell contains more than one planned row for ' ...
                 'the same %s-by-algorithm pair.'], pairVariable);
        end

        groupMetricRows = find(metricGroupMask);
        groupMetricObservationID = ...
            metricObservationID(groupMetricRows);
        groupMetricOK = metricOKAll(groupMetricRows);
        groupMetricValues = double( ...
            metricTable.MetricValue(groupMetricRows));

        for iPair = 1:size(algorithmPairs, 1)
            algorithmA = algorithmPairs(iPair, 1);
            algorithmB = algorithmPairs(iPair, 2);

            rowsA = runGroupRows(runAlgorithm(runGroupRows) == algorithmA);
            rowsB = runGroupRows(runAlgorithm(runGroupRows) == algorithmB);
            pairA = runPairID(rowsA);
            pairB = runPairID(rowsB);
            [plannedPairs, locationA, locationB] = ...
                intersect(pairA, pairB, 'stable');
            rowsA = rowsA(locationA);
            rowsB = rowsB(locationB);

            observationA = runObservationID(rowsA);
            observationB = runObservationID(rowsB);
            [hasMetricA, metricLocationA] = ismember( ...
                observationA, groupMetricObservationID);
            [hasMetricB, metricLocationB] = ismember( ...
                observationB, groupMetricObservationID);

            validA = executionOKAll(rowsA) & hasMetricA;
            validB = executionOKAll(rowsB) & hasMetricB;
            valueA = nan(numel(plannedPairs), 1);
            valueB = nan(numel(plannedPairs), 1);
            if any(hasMetricA)
                metricIndicesA = metricLocationA(hasMetricA);
                valueA(hasMetricA) = groupMetricValues(metricIndicesA);
                validA(hasMetricA) = validA(hasMetricA) & ...
                    groupMetricOK(metricIndicesA) & ...
                    isfinite(valueA(hasMetricA));
            end
            if any(hasMetricB)
                metricIndicesB = metricLocationB(hasMetricB);
                valueB(hasMetricB) = groupMetricValues(metricIndicesB);
                validB(hasMetricB) = validB(hasMetricB) & ...
                    groupMetricOK(metricIndicesB) & ...
                    isfinite(valueB(hasMetricB));
            end

            bothValid = validA & validB;
            direction = localMetricDirection( ...
                groupDefinitions(iGroup, :));
            if direction == "lower"
                differences = valueB(bothValid) - valueA(bothValid);
                orientation = "B_minus_A_positive_favors_A";
            else
                differences = valueA(bothValid) - valueB(bothValid);
                if direction == "higher"
                    orientation = "A_minus_B_positive_favors_A";
                else
                    orientation = "A_minus_B_direction_unspecified";
                end
            end
            statistics = localRobustStatistics(differences);

            outputGroups = [outputGroups; ...
                groupDefinitions(iGroup, :)]; %#ok<AGROW>
            contrastID(end + 1, 1) = algorithmA + "_vs_" + algorithmB; %#ok<AGROW>
            algorithmAOutput(end + 1, 1) = algorithmA; %#ok<AGROW>
            algorithmBOutput(end + 1, 1) = algorithmB; %#ok<AGROW>
            orientationOutput(end + 1, 1) = orientation; %#ok<AGROW>
            nPairPlanned(end + 1, 1) = numel(plannedPairs); %#ok<AGROW>
            nPairValid(end + 1, 1) = sum(bothValid); %#ok<AGROW>
            nOnlyAFailed(end + 1, 1) = sum(~validA & validB); %#ok<AGROW>
            nOnlyBFailed(end + 1, 1) = sum(validA & ~validB); %#ok<AGROW>
            nBothFailed(end + 1, 1) = sum(~validA & ~validB); %#ok<AGROW>
            if isempty(plannedPairs)
                pairValidityRate(end + 1, 1) = NaN; %#ok<AGROW>
            else
                pairValidityRate(end + 1, 1) = ...
                    sum(bothValid) / numel(plannedPairs); %#ok<AGROW>
            end
            medianDifference(end + 1, 1) = statistics.Median; %#ok<AGROW>
            q1Difference(end + 1, 1) = statistics.Q1; %#ok<AGROW>
            q3Difference(end + 1, 1) = statistics.Q3; %#ok<AGROW>
            iqrDifference(end + 1, 1) = statistics.IQR; %#ok<AGROW>
            madDifference(end + 1, 1) = statistics.MAD; %#ok<AGROW>
            robustSDDifference(end + 1, 1) = statistics.RobustSD; %#ok<AGROW>
            minDifference(end + 1, 1) = statistics.Min; %#ok<AGROW>
            maxDifference(end + 1, 1) = statistics.Max; %#ok<AGROW>
            if isempty(differences)
                aWinRate(end + 1, 1) = NaN; %#ok<AGROW>
                tieRate(end + 1, 1) = NaN; %#ok<AGROW>
                bWinRate(end + 1, 1) = NaN; %#ok<AGROW>
            else
                aWinRate(end + 1, 1) = ...
                    mean(differences > tieTolerance); %#ok<AGROW>
                tieRate(end + 1, 1) = ...
                    mean(abs(differences) <= tieTolerance); %#ok<AGROW>
                bWinRate(end + 1, 1) = ...
                    mean(differences < -tieTolerance); %#ok<AGROW>
            end
        end
    end

    contrastTable = outputGroups;
    contrastTable.ContrastID = contrastID;
    contrastTable.AlgorithmA = algorithmAOutput;
    contrastTable.AlgorithmB = algorithmBOutput;
    contrastTable.DifferenceOrientation = orientationOutput;
    contrastTable.NPairPlanned = nPairPlanned;
    contrastTable.NPairValid = nPairValid;
    contrastTable.NOnlyAFailed = nOnlyAFailed;
    contrastTable.NOnlyBFailed = nOnlyBFailed;
    contrastTable.NBothFailed = nBothFailed;
    contrastTable.PairValidityRate = pairValidityRate;
    contrastTable.MedianDifference = medianDifference;
    contrastTable.Q1Difference = q1Difference;
    contrastTable.Q3Difference = q3Difference;
    contrastTable.IQRDifference = iqrDifference;
    contrastTable.MADDifference = madDifference;
    contrastTable.RobustSDDifference = robustSDDifference;
    contrastTable.MinDifference = minDifference;
    contrastTable.MaxDifference = maxDifference;
    contrastTable.AWinRate = aWinRate;
    contrastTable.TieRate = tieRate;
    contrastTable.BWinRate = bWinRate;

    diagnostics = struct();
    diagnostics.SchemaVersion = 'phase5-benchmark-contrasts-v1';
    diagnostics.DesignHash = designHash;
    diagnostics.ModelHash = modelHash;
    diagnostics.PairVariable = pairVariable;
    diagnostics.AlgorithmVariable = algorithmVariable;
    diagnostics.GroupVariables = requestedGroups;
    diagnostics.QuantileMethod = 'Hyndman-Fan type 7';
    diagnostics.TieTolerance = tieTolerance;
    diagnostics.NumContrastRows = height(contrastTable);
end

function tf = localIsNameList(value)
    tf = ischar(value) || isstring(value) || iscellstr(value);
end

function tf = localIsPairList(value)
    if isempty(value)
        tf = true;
        return;
    end
    tf = iscell(value) || isstring(value) || ischar(value);
    if tf && ~ischar(value)
        tf = size(value, 2) == 2;
    end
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

function identifiers = localValidatedIDs(values, label)
    identifiers = strtrim(string(values));
    invalid = ismissing(identifiers) | strlength(identifiers) == 0;
    if any(invalid)
        error('SEAL:BenchmarkStatistics:InvalidIdentifier', ...
            '%s contains an empty or missing identifier.', label);
    end
end

function variableName = localFirstAvailable(available, candidates)
    variableName = '';
    selected = find(ismember(candidates, available), 1, 'first');
    if ~isempty(selected)
        variableName = candidates{selected};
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
    snrCandidates = {'TargetSNRDB', 'SensorSNRDB', 'SNRDB'};
    selectedSNR = find(ismember(snrCandidates, available), 1, 'first');
    if ~isempty(selectedSNR)
        groupVariables{end + 1} = snrCandidates{selectedSNR};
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

function algorithmPairs = localResolveAlgorithmPairs(runAlgorithm, requested)
    if isempty(requested)
        algorithms = unique(runAlgorithm, 'stable');
        if numel(algorithms) < 2
            error('SEAL:BenchmarkStatistics:TooFewAlgorithms', ...
                'At least two algorithms are required for paired contrasts.');
        end
        pairIndices = nchoosek(1:numel(algorithms), 2);
        algorithmPairs = [algorithms(pairIndices(:, 1)), ...
            algorithms(pairIndices(:, 2))];
    else
        algorithmPairs = string(requested);
        if ischar(requested)
            error('SEAL:BenchmarkStatistics:InvalidAlgorithmPairs', ...
                'AlgorithmPairs must be an N-by-2 string or cell array.');
        end
        if size(algorithmPairs, 2) ~= 2 || isempty(algorithmPairs)
            error('SEAL:BenchmarkStatistics:InvalidAlgorithmPairs', ...
                'AlgorithmPairs must be an N-by-2 string or cell array.');
        end
        algorithmPairs = strtrim(algorithmPairs);
        if any(ismissing(algorithmPairs(:)) | ...
                strlength(algorithmPairs(:)) == 0)
            error('SEAL:BenchmarkStatistics:InvalidAlgorithmPairs', ...
                'AlgorithmPairs contains an empty algorithm identifier.');
        end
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

function direction = localMetricDirection(groupRow)
    direction = "unspecified";
    if ~ismember('MetricDirection', groupRow.Properties.VariableNames)
        return;
    end
    value = lower(strtrim(string(groupRow.MetricDirection(1))));
    if ismember(value, ["higher", "higher_is_better", ...
            "maximize", "maximum", "max"])
        direction = "higher";
    elseif ismember(value, ["lower", "lower_is_better", ...
            "minimize", "minimum", "min"])
        direction = "lower";
    end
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
