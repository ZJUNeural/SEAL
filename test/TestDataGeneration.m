function tests = TestDataGeneration
tests = functiontests(localfunctions);
end

function setupOnce(testCase)
root = fileparts(fileparts(mfilename('fullpath')));
previous = path;
testCase.addTeardown(@path, previous);
addpath(fullfile(root,'core','functional'));
addpath(fullfile(root,'DataGeneration'),'-begin');
testCase.TestData.root = root;
end

function setup(testCase)
previous = rng;
testCase.addTeardown(@rng, previous);
rng(991, 'twister');
v = 10 * [1 0 0; -1 0 0; 0 1 0; 0 -1 0; 0 0 1; 0 0 -1];
f = convhull(v);
conn = sparse(6,6);
for k = 1:size(f,1)
    conn(f(k,:),f(k,:)) = 1;
end
testCase.TestData.c = struct('Vertices',v,'Faces',f,'Normals',v/10,'VertConn',conn-speye(6));
testCase.TestData.t = (0:255)/256;
testCase.TestData.L = randn(5,6);
p = struct('waveformtype','erp','samplingRate',256,'amplitude',1e-9,'decay',20);
testCase.TestData.r = struct('seedvox',1,'extent',330,'waveform_params',p);
end

function testPaths(tc)
for type = {'source_activity','waveform','sensor_activity','sensor_noise'}
    name = ['seal_generate_' type{1}];
    tc.verifyEqual(which(name), fullfile(tc.TestData.root,'DataGeneration',[name '.m']));
    tc.verifyFalse(isfile(fullfile(tc.TestData.root,'core','functional',[name '.m'])));
end
end

function testLegacyDecayAndERP(tc)
d = tc.TestData;
r = d.r;
expected = 1e-9*exp(-((d.t-0.5).^2)/(2*0.05^2));
for mode = {'gaussian','linear','flat','exponential'}
    r.waveform_params.decay_model = mode{1};
    [s,ix] = seal_generate_source_activity(d.c,r,d.t);
    dist = vecnorm(d.c.Vertices(ix{1},:) - d.c.Vertices(1,:),2,2);
    switch mode{1}
        case 'flat', w = ones(size(dist));
        case 'linear', w = max(0,1-dist/20);
        case 'exponential', w = 2.^(-dist/20);
        case 'gaussian', w = 2.^(-(dist/20).^2);
    end
    tc.verifyGreaterThan(numel(ix{1}),1);
    tc.verifyEqual(s(ix{1},:),w.*expected,'AbsTol',1e-23);
end
end

function testSimulationPresets(tc)
t = tc.TestData.t;
p = struct('amplitude',2e-9,'Freq',11,'Freq1',7,'Freq2',17,'Lat',0.1,'Tau',0.03);
u = max(0,(t-p.Lat)/p.Tau);
names = {'rest_sin_custom','rest_2_custom','nmm_spike_custom'};
waves = {sin(2*pi*11*t), (sin(2*pi*7*t)+sin(2*pi*17*t))/2, u.*exp(1-u)};
for k=1:3
    w = seal_generate_waveform(t,256,names{k},p);
    tc.verifyEqual(w,p.amplitude*waves{k},'AbsTol',1e-23);
end
end

function testSavedPatchWeightsAndCustomWaveform(tc)
d = tc.TestData;
p = struct('waveformtype','custom','samplingRate',256,'amplitude',2,'waveform',d.t');
r = struct('seedvox',3,'patch_indices',[3 1],'spatial_weights',[1 .25],'waveform_params',p);
[s,ids,m] = seal_generate_source_activity(struct('Vertices',d.c.Vertices),r,d.t);
tc.verifyEqual(ids{1},[1;3]);
tc.verifyEqual(m.spatial_weights{1},[.25;1]);
tc.verifyEqual(s([1 3],:),[.5;2]*d.t);
r.waveform_params.waveform = 1;
tc.verifyError(@()seal_generate_source_activity(d.c,r,d.t), ...
    'seal_generate_waveform:CustomWaveformLengthMismatch');
end

function testOrientations(tc)
d = tc.TestData;
L = randn(5,18);
c = d.c;
c.Normals = randn(6,3);
fixed = seal_reduceLeadfield(L,3,c.Normals);
s = seal_generate_source_activity(c,d.r,d.t);
opts = struct('num_orientations',3,'sensor_noise_type','none', ...
    'average_reference',false,'center_sensor_time',false);
[y,clean,noise,xyz] = seal_generate_sensor_activity(c,d.r,d.t,L,opts);
tc.verifySize(xyz,[18,256]);
tc.verifyEqual(y, fixed*s,'AbsTol',1e-22);
tc.verifyEqual(clean,y);
tc.verifyEqual(noise,zeros(size(y)));
tc.verifyError(@()seal_generate_source_activity(rmfield(c,'Normals'),d.r,d.t,[],opts), ...
    'SEAL:Generation:Normals');
end

function testSeededNoiseAndSNR(tc)
d = tc.TestData;
opts = struct('source_activity',1e-10*randn(6,256),'source_snr_db',7, ...
    'random_seed',21,'sensor_noise_type','mixed','sensor_snr_mode','global_rms', ...
    'sensor_snr_db',-3);
before = rng;
[y,clean,n,s,m] = seal_generate_sensor_activity([],[],d.t,d.L,opts);
tc.verifyEqual(rng,before);
tc.verifyEqual(seal_generate_sensor_activity([],[],d.t,d.L,opts),y);
tc.verifyEqual(y,clean+n);
tc.verifyEqual(mean(y,1),zeros(1,256),'AbsTol',1e-23);
tc.verifyEqual(mean(clean,2),zeros(5,1),'AbsTol',1e-23);
tc.verifyEqual(20*log10(norm(clean,'fro')/norm(n,'fro')),-3,'AbsTol',1e-10);
tc.verifyEqual(20*log10(norm(opts.source_activity,'fro')/norm(s-opts.source_activity,'fro')),7,'AbsTol',1e-10);
tc.verifyEqual(m.realized_source_snr_db,7,'AbsTol',1e-10);
tc.verifyEqual(m.realized_sensor_snr_db,-3,'AbsTol',1e-10);
end

function testSensorModesAndNoNoise(tc)
d = tc.TestData;
for mode = {'global_rms','active_rms','robust_global_rms'}
    options = struct('random_seed',33,'sensor_snr_mode',mode{1});
    [~,~,~,~,m] = seal_generate_sensor_activity(d.c,d.r,d.t,d.L,options);
    tc.verifyEqual(m.realized_sensor_snr_reference_db,10,'AbsTol',1e-10);
end
opts = struct('sensor_noise_type','none','average_reference',false,'center_sensor_time',false);
[y,~,~,s,meta] = seal_generate_sensor_activity(d.c,d.r,d.t,d.L,opts);
tc.verifyEqual(y,d.L*s);
tc.verifyEqual(meta.realized_sensor_snr_db,inf);
end

function testErrorRestoresSeed(tc)
before = rng;
opts = struct('random_seed',41);
tc.verifyError(@() seal_generate_sensor_noise(5,100,256,'real',opts), ...
    'SEAL:Generation:RealNoise');
tc.verifyEqual(rng,before);
tc.verifyError(@() seal_generate_waveform(1:4,256,'custom',struct('random_seed',41,'amplitude',1)), ...
    'seal_generate_waveform:MissingCustomWaveform');
tc.verifyEqual(rng,before);
end
