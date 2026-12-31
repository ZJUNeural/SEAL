%% Regression test for PR AUC on sparse focal source maps.
clear;

repoDir = fileparts(fileparts(mfilename('fullpath')));
addpath(fullfile(repoDir, 'core', 'functional'));
addpath(fullfile(repoDir, 'Validation', 'Metrics'));

nSources = 20;
Cortex = struct('Vertices', zeros(nSources, 3));
trueIndices = [1; 2; 3];

% One correctly ranked focal peak and a zero-valued tie for all remaining
% vertices.  Standard average precision is nonzero despite low recall at
% any positive threshold.
sparseScores = zeros(nSources, 1);
sparseScores(1) = 1;
result = seal_evaluate_spatial_metrics(sparseScores, trueIndices, 1, Cortex, ...
    'MetricsToCompute', {'PR_AUC'});
expectedAveragePrecision = 1 / 3 + (2 / 3) * (3 / nSources);
assert(abs(result.PR_AUC - expectedAveragePrecision) < 1e-12, ...
    'Sparse focal PR AUC must use ranked-score average precision.');

perfectScores = zeros(nSources, 1);
perfectScores(trueIndices) = [3; 2; 1];
result = seal_evaluate_spatial_metrics(perfectScores, trueIndices, 1, Cortex, ...
    'MetricsToCompute', {'PR_AUC'});
assert(abs(result.PR_AUC - 1) < 1e-12, ...
    'Perfect ranking must have PR AUC of one.');

fprintf('PR-AUC regression passed: sparse focal = %.6f, perfect = %.6f.\n', ...
    expectedAveragePrecision, result.PR_AUC);
