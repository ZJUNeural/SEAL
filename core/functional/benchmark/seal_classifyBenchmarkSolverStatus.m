function [converged, numericalStatus] = ...
        seal_classifyBenchmarkSolverStatus(solverInfo)
%SEAL_CLASSIFYBENCHMARKSOLVERSTATUS Classify benchmark solver diagnostics.
%   [CONVERGED, STATUS] = SEAL_CLASSIFYBENCHMARKSOLVERSTATUS(INFO) returns
%   CONVERGED as 1, 0, or NaN. Nonfinite objective histories take
%   precedence over solver-reported convergence. A value of NaN means that
%   the available diagnostics do not establish convergence or failure.
%
%   The function is deliberately independent of any one inverse solver so
%   that the benchmark applies the same numerical-failure rule to every
%   registered algorithm.

    converged = NaN;
    numericalStatus = 'unknown';
    if ~(isstruct(solverInfo) && isscalar(solverInfo))
        return;
    end

    historyFields = { ...
        'CostHistory', 'ObjectiveHistory', ...
        'ObjectHistory', 'LossHistory'};
    for index = 1:numel(historyFields)
        fieldName = historyFields{index};
        if ~isfield(solverInfo, fieldName) || ...
                isempty(solverInfo.(fieldName))
            continue;
        end
        history = solverInfo.(fieldName);
        if ~isnumeric(history)
            continue;
        end
        history = history(:);
        performed = localIterationCount(solverInfo);
        if ~isnan(performed)
            count = min(numel(history), max(0, floor(performed)));
            history = history(1:count);
        end
        if ~isempty(history) && any(~isfinite(history))
            converged = 0;
            numericalStatus = [ ...
                'nonfinite_' lower(fieldName)];
            return;
        end
    end

    convergenceFields = {'Converged', 'converged', 'IsConverged'};
    for index = 1:numel(convergenceFields)
        fieldName = convergenceFields{index};
        if ~isfield(solverInfo, fieldName)
            continue;
        end
        candidate = solverInfo.(fieldName);
        validLogical = islogical(candidate) && isscalar(candidate);
        validNumeric = isnumeric(candidate) && isreal(candidate) && ...
            isscalar(candidate) && isfinite(candidate) && ...
            ismember(double(candidate), [0, 1]);
        if validLogical || validNumeric
            converged = double(logical(candidate));
            if converged == 1
                numericalStatus = 'converged';
            else
                numericalStatus = 'reported_nonconverged';
            end
            return;
        end
    end

    exitFields = {'ExitFlag', 'exitflag'};
    for index = 1:numel(exitFields)
        fieldName = exitFields{index};
        if ~isfield(solverInfo, fieldName)
            continue;
        end
        candidate = solverInfo.(fieldName);
        if isnumeric(candidate) && isreal(candidate) && ...
                isscalar(candidate) && isfinite(candidate)
            converged = double(candidate > 0);
            if converged == 1
                numericalStatus = 'positive_exit_flag';
            else
                numericalStatus = 'nonpositive_exit_flag';
            end
            return;
        end
    end

    performed = localIterationCount(solverInfo);
    maximum = localMaximumIterations(solverInfo);
    if isnan(performed) || isnan(maximum)
        return;
    end
    if performed >= maximum
        converged = 0;
        numericalStatus = 'maximum_iterations_reached';
    else
        % Early termination alone is not sufficient evidence of
        % convergence; retain NaN unless the solver reports it explicitly.
        numericalStatus = ...
            'terminated_before_max_iterations_unclassified';
    end
end


function value = localIterationCount(solverInfo)
    value = NaN;
    if ~isfield(solverInfo, 'NumIterationsPerformed')
        return;
    end
    candidate = solverInfo.NumIterationsPerformed;
    if isnumeric(candidate) && isreal(candidate) && ...
            isscalar(candidate) && isfinite(candidate) && ...
            candidate >= 0
        value = double(candidate);
    end
end


function value = localMaximumIterations(solverInfo)
    value = NaN;
    if ~isfield(solverInfo, 'OptionsPassed') || ...
            ~(isstruct(solverInfo.OptionsPassed) && ...
              isscalar(solverInfo.OptionsPassed)) || ...
            ~isfield(solverInfo.OptionsPassed, 'MaxIterations')
        return;
    end
    candidate = solverInfo.OptionsPassed.MaxIterations;
    if isnumeric(candidate) && isreal(candidate) && ...
            isscalar(candidate) && isfinite(candidate) && ...
            candidate > 0
        value = double(candidate);
    end
end
