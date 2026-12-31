function output = makePhase2Context(selector)
%MAKEPHASE2CONTEXT Build deterministic contexts for runner contract tests.
%   BUNDLE = MAKEPHASE2CONTEXT() returns fixed-orientation,
%   free-orientation, and three-dimensional trial contexts derived from the
%   Phase 0 fixture.
%
%   CONTEXT = MAKEPHASE2CONTEXT(SELECTOR) returns one context.  SELECTOR is
%   one of:
%       'fixed'
%       'free'
%       'trials-independent'
%       'trials-concatenate'
%       'trials-reject'
%       'bundle'
%
%   SourceSpaceInfo is the canonical source-space field.  Cortex is kept as
%   an intentionally redundant compatibility alias so that normalization
%   tests can verify that legacy callers are handled explicitly.

if nargin < 1 || isempty(selector)
    selector = 'bundle';
end

if ~(ischar(selector) || (isstring(selector) && isscalar(selector)))
    error('SEAL:TestFixture:InvalidSelector', ...
        'The context selector must be a character vector or string scalar.');
end

phase2Directory = fileparts(mfilename('fullpath'));
phase0Directory = fullfile(fileparts(phase2Directory), 'phase0');
originalPath = path;
pathCleanup = onCleanup(@() path(originalPath));
addpath(phase0Directory);
phase0 = makePhase0Fixture();

fixed = localMakeContext( ...
    phase0.DataFixed, phase0.LeadfieldFixed, ...
    phase0.NumOrientationsFixed, phase0);
free = localMakeContext( ...
    phase0.DataFree, phase0.LeadfieldFree, ...
    phase0.NumOrientationsFree, phase0);

trialScales = [1, 0.8, -0.5];
trialData = cat(3, ...
    trialScales(1) * phase0.DataFixed, ...
    trialScales(2) * phase0.DataFixed, ...
    trialScales(3) * phase0.DataFixed);

trialsIndependent = fixed;
trialsIndependent.Data = trialData;
trialsIndependent.Options.TrialMode = 'independent';

trialsConcatenate = trialsIndependent;
trialsConcatenate.Options.TrialMode = 'concatenate';

trialsReject = trialsIndependent;
trialsReject.Options.TrialMode = 'reject';

bundle = struct();
bundle.SchemaVersion = 'phase2-context-v1';
bundle.Seed = phase0.Seed;
bundle.Fixed = fixed;
bundle.Free = free;
bundle.TrialsIndependent = trialsIndependent;
bundle.TrialsConcatenate = trialsConcatenate;
bundle.TrialsReject = trialsReject;
bundle.GroundTruth = struct( ...
    'Fixed', phase0.SourceFixed, ...
    'Free', phase0.SourceFree);
bundle.Expected = struct( ...
    'NChannels', phase0.NChannels, ...
    'NLocations', phase0.NLocations, ...
    'NTimes', phase0.NTimes, ...
    'NTrials', numel(trialScales), ...
    'TrialScales', trialScales, ...
    'FixedOutputSize', [phase0.NLocations, phase0.NTimes], ...
    'FreeComponentOutputSize', ...
        [phase0.NLocations * phase0.NumOrientationsFree, phase0.NTimes], ...
    'FreeLocationOutputSize', [phase0.NLocations, phase0.NTimes], ...
    'IndependentTrialOutputSize', ...
        [phase0.NLocations, phase0.NTimes, numel(trialScales)], ...
    'ConcatenatedInputSize', ...
        [phase0.NChannels, phase0.NTimes * numel(trialScales)], ...
    'DefaultTrialMode', 'independent');

normalizedSelector = lower(strtrim(char(selector)));
normalizedSelector = strrep(normalizedSelector, '_', '-');
switch normalizedSelector
    case 'bundle'
        output = bundle;
    case 'fixed'
        output = fixed;
    case 'free'
        output = free;
    case 'trials-independent'
        output = trialsIndependent;
    case 'trials-concatenate'
        output = trialsConcatenate;
    case 'trials-reject'
        output = trialsReject;
    otherwise
        error('SEAL:TestFixture:UnknownContext', ...
            'Unknown Phase 2 context selector "%s".', char(selector));
end

clear pathCleanup;
end

function context = localMakeContext(data, leadfield, numOrientations, phase0)
samplingRate = 1000;
microstateColumns = [3, 7, 11, 14];

context = struct();
context.Data = data;
context.Leadfield = leadfield;
context.SourceSpaceInfo = phase0.Cortex;
context.Cortex = phase0.Cortex;
context.VertConn = phase0.VertConn;
context.NoiseCovariance = phase0.NoiseCovariance;
context.NoiseObservationMatrix = phase0.NoiseCovariance;
context.NumOrientations = numOrientations;
context.SamplingRate = samplingRate;
context.DepthWeightExp = 0.5;
context.DepthWeightLimit = 10;
context.DepthLeadfield = leadfield;
context.MicrostateMaps = data(:, microstateColumns);
context.CancelCheck = @() false;
context.Logger = @localNoOpLogger;
context.WhiteningInfo = struct( ...
    'Operator', eye(phase0.NChannels), ...
    'IsIdentity', true);
context.Options = struct('TrialMode', 'independent');
end

function localNoOpLogger(varargin)
% Deliberately empty logger used by deterministic runner tests.
end
