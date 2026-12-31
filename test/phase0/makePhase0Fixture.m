function fixture = makePhase0Fixture()
%MAKEPHASE0FIXTURE Deterministic small inverse-problem fixture.
%   The fixture is intentionally synthetic and lightweight.  It is used to
%   characterize the pre-refactor solver call families without depending on
%   mutable project files such as "_current_*.mat" or "_latest_*.mat".

previousState = rng;
cleanup = onCleanup(@() rng(previousState));
rng(72029, 'twister');

nChannels = 6;
nLocations = 8;
nTimes = 15;
nOrientations = 3;

leadfieldFixed = randn(nChannels, nLocations);
leadfieldFixed = bsxfun(@rdivide, leadfieldFixed, ...
    max(sqrt(sum(leadfieldFixed .^ 2, 1)), eps));

sourceFixed = zeros(nLocations, nTimes);
sourceFixed(2, :) = exp(-0.5 * ((1:nTimes) - 6) .^ 2 / 2.2 ^ 2);
sourceFixed(6, :) = -0.55 * exp(-0.5 * ((1:nTimes) - 10) .^ 2 / 2.8 ^ 2);
dataFixed = leadfieldFixed * sourceFixed + ...
    0.002 * randn(nChannels, nTimes);

leadfieldFree = randn(nChannels, nLocations * nOrientations);
leadfieldFree = bsxfun(@rdivide, leadfieldFree, ...
    max(sqrt(sum(leadfieldFree .^ 2, 1)), eps));

sourceFree = zeros(nLocations * nOrientations, nTimes);
sourceFree((2 - 1) * nOrientations + (1:3), :) = [
    sourceFixed(2, :)
    0.35 * sourceFixed(2, :)
    -0.20 * sourceFixed(2, :)
    ];
sourceFree((6 - 1) * nOrientations + (1:3), :) = [
    0.25 * sourceFixed(6, :)
    sourceFixed(6, :)
    -0.15 * sourceFixed(6, :)
    ];
dataFree = leadfieldFree * sourceFree + ...
    0.002 * randn(nChannels, nTimes);

row = (1:nLocations)';
next = [2:nLocations, 1]';
vertConn = sparse([row; next], [next; row], true, ...
    nLocations, nLocations);

theta = linspace(0, 2 * pi, nLocations + 1)';
theta(end) = [];
cortex = struct();
cortex.Vertices = [cos(theta), sin(theta), 0.1 * sin(2 * theta)];
cortex.Faces = [(ones(nLocations - 2, 1)), ...
    (2:nLocations - 1)', (3:nLocations)'];
cortex.VertConn = vertConn;

fixture = struct();
fixture.SchemaVersion = 'phase0-fixture-v1';
fixture.Seed = 72029;
fixture.DataFixed = dataFixed;
fixture.LeadfieldFixed = leadfieldFixed;
fixture.SourceFixed = sourceFixed;
fixture.DataFree = dataFree;
fixture.LeadfieldFree = leadfieldFree;
fixture.SourceFree = sourceFree;
fixture.Cortex = cortex;
fixture.VertConn = vertConn;
fixture.NoiseCovariance = eye(nChannels);
fixture.NumOrientationsFixed = 1;
fixture.NumOrientationsFree = nOrientations;
fixture.NChannels = nChannels;
fixture.NLocations = nLocations;
fixture.NTimes = nTimes;

clear cleanup;
end
