function tests = TestRegisteredExtensions
% Compare Registry V2 against the original call signatures on the same mesh.
tests = functiontests(localfunctions);
end

function setupOnce(tc)
root=fileparts(fileparts(mfilename('fullpath')));
tc.addTeardown(@path,path);
tc.addTeardown(@rng,rng);
addpath(root);
seal_setupValidatedAlgorithmLibrary();

rng(8022,'twister');
M=12;N=32;T=64;
v=randn(N,3);v=75*v./sqrt(sum(v.^2,2));f=convhull(v);
a=sparse(N,N);
for i=1:size(f,1),q=f(i,:);a(q,q)=1;end
a=spones(a-spdiags(diag(a),0,N,N));
space=struct('Vertices',v,'Faces',f,'VertConn',a,'VertNormals',v./75);
L=randn(M,N);L=L./sqrt(sum(L.^2,1));
L3=randn(M,3*N);L3=L3./sqrt(sum(L3.^2,1));
s=zeros(N,T);s(3,:)=sin((1:T)/3);s(17,:)=.6*cos((1:T)/4);
data=L*s+.02*randn(M,T);Cn=.02^2*eye(M);
[basis,mu]=seal_GBF_BuildSurfaceBasis(v,f,8,'Verbose',false);
mu=mu(:);muRef=.05+.9*(mu-min(mu))/max(max(mu)-min(mu),eps);
regions=struct('K',L,'Basis',basis,'Eigenvalues',muRef,'Beta',1,'Name','mesh');
wave={'NoiseCovariance',Cn,'MaxIterations',2,'NumSpectralModes',12, ...
    'NumPatchModes',6,'NumGlobalModes',3,'FPSCounts',[4 3 2], ...
    'MaxLocalVertices',16,'GlobalWarmupIters',2,'BurnInIters',2, ...
    'MMInnerIters',1,'LBFGSInnerIters',1,'Verbose',false};
calls={
 'MSWavelet_v43', @()seal_MSWavelet_v43(data,L,space,wave{:}), N
 'MSWavelet_v52', @()seal_MSWavelet_v52(data,L3,space,wave{:}), 3*N
 'multiscale_esi', @()seal_multiscale_esi(data,L,space,struct('MaxIter',2,'NumComponents',2,'Scales',0:1,'NoiseCovariance',Cn,'Verbose',false)), N
 'GBF_SourceImaging', @()seal_GBF_SourceImaging(data,L,basis,muRef,'NoiseCovariance',Cn,'Verbose',false), N
 'GBF_SourceImaging_MultiRegion', @()seal_GBF_SourceImaging_MultiRegion(data,regions,'NoiseCovariance',Cn,'Verbose',false), N
 'LBO_StructuredARD', @()seal_LBO_StructuredARD(data,L,basis,muRef,'NoiseCovariance',Cn,'NumGroups',3,'MaxIterations',2), N
 'EB_GlobalCoarseLocal_Stage1', @()seal_EB_GlobalCoarseLocal_Stage1(data,L,space,'NoiseCovariance',Cn,'NumGlobalModes',8,'MaxCoarseBlocks',8,'CoarseHopRadius',1,'MaxIterations',2,'Display',false), N
 'VB_LBO_NonstationaryCov', @()seal_VB_LBO_NonstationaryCov(data,L,basis,muRef,space,'NoiseCovariance',Cn,'VarianceRank',4,'MaxIterations',2,'Verbose',false), N
 'VB_LBO_VisibilityCov', @()seal_VB_LBO_VisibilityCov(data,L,basis,muRef,space,'NoiseCovariance',Cn,'LocalRadiusHops',1,'MaxIterations',2,'Verbose',false), N
 'lbo_esi', @()seal_lbo_esi(data,L,space,struct('NoiseCovariance',Cn,'NumModes',8,'MaxIterH0',4,'MaxIter',6,'LocalScales',[0 10],'NumBootstrap',0,'Verbose',false)), N
 };

tc.TestData.calls=calls;
tc.TestData.base=struct('Data',data,'Leadfield',L,'SourceSpaceInfo',space, ...
    'NumOrientations',1,'NoiseCovariance',Cn);
tc.TestData.L3=L3;
tc.TestData.regions=regions;
tc.TestData.wave=struct(wave{3:end});
tc.TestData.options={tc.TestData.wave,tc.TestData.wave, ...
    struct('MaxIter',2,'NumComponents',2,'Scales',0:1,'Verbose',false), ...
    struct('Verbose',false),struct('Verbose',false), ...
    struct('NumGroups',3,'MaxIterations',2), ...
    struct('NumGlobalModes',8,'MaxCoarseBlocks',8,'CoarseHopRadius',1,'MaxIterations',2,'Display',false), ...
    struct('VarianceRank',4,'MaxIterations',2,'Verbose',false), ...
    struct('LocalRadiusHops',1,'MaxIterations',2,'Verbose',false), ...
    struct('NumModes',8,'MaxIterH0',4,'MaxIter',6,'LocalScales',[0 10],'NumBootstrap',0,'Verbose',false)};
end

function testNativeParityAndEntryPoints(tc)
catalog=seal_getAlgorithmCatalog('refresh');
tree=seal_buildAlgorithmTreeModel(catalog);
tc.verifyEqual(tree.LeafCount,41);
legacy=seal_getAlgorithmRegistry();
native=seal_getValidatedExtensionCatalog();
tc.verifyEqual({native.ID},tc.TestData.calls(:,1)');
for k=1:10
    id=tc.TestData.calls{k,1};
    spec=seal_getAlgorithmSpec(id);
    c=tc.TestData.base;
    if k==2, c.Leadfield=tc.TestData.L3; c.NumOrientations=3; end
    opts=tc.TestData.options{k};
    R=tc.TestData.regions;
    resources=struct('RegionModels',R,'Basis',R.Basis,'Phi',R.Basis,'Eigenvalues',R.Eigenvalues);
    task=struct('AlgorithmName',id,'Parameters',opts);
    for field=spec.Requirements.ResourceFields
        name=field{1};
        c.(name)=resources.(name);
        task.Parameters.(name)=resources.(name);
    end
    tc.verifyTrue(isfield(legacy,id));
    rng(1942); expected=tc.TestData.calls{k,2}();
    rng(1942); actual=seal_runAlgorithm(id,c,opts);
    delta=norm(expected-actual.RawSource,'fro')/max(1,norm(expected,'fro'));
    tc.verifyLessThanOrEqual(delta,1e-10,id);
    batchContext=tc.TestData.base;
    batchContext.Leadfield=c.Leadfield;
    batchContext.NumOrientations=c.NumOrientations;
    b=seal_executeBatchTask(task,batchContext);
    tc.verifySize(b.SourceEstimate,[size(R.K,2) size(c.Data,2)],id);
    cfg=seal_mc_default_config();
    cfg.algorithmOptions.NumOrientations=c.NumOrientations;
    cfg.algorithmOptions.ByAlgorithm.(id)=task.Parameters;
    rng(1942);
    mc=seal_mc_run_algorithm(id,c.Data,c.Leadfield,c.NoiseCovariance,c.SourceSpaceInfo,cfg);
    tc.verifySize(mc,size(expected),id);
    tc.verifyLessThanOrEqual(norm(mc-expected,'fro')/max(1,norm(expected,'fro')),1e-10,id);
    fprintf('REGISTRY %s relative error %.3g, batch and MC executed\n',id,delta);
end
end

function testLocalTriad(tc)
c=tc.TestData.base;
L=tc.TestData.L3;
c.Leadfield={L(:,1:3:end),L(:,2:3:end),L(:,3:3:end)};
opts=tc.TestData.wave;
nv=namedargs2cell(opts);
rng(128);
x=seal_MSWavelet_v52(c.Data,c.Leadfield,c.SourceSpaceInfo,nv{:},'NoiseCovariance',c.NoiseCovariance);
rng(128);
a=seal_runAlgorithm('MSWavelet_v52',c,opts);
tc.verifyEqual(a.RawSource,x,'AbsTol',1e-10);
tc.verifyFalse(a.OutputMetadata.NeedsOrientationReduction);
e=seal_executeAlgorithmWithPolicy('MSWavelet_v52',c,opts,struct('NoiseStrategy','brainstorm'));
tc.verifySize(e.SourceEstimate,size(x));
end

function testNativeDefaultsAndMissingInputs(tc)
c=rmfield(tc.TestData.base,'NoiseCovariance');
plan=seal_planAlgorithmInvocation('lbo_esi',c,struct('SupportPenalty',0.4));
tc.verifyEmpty(plan.Context.NoiseCovariance);
tc.verifyEqual(plan.SolverParameters.SupportPenalty,0.4);
tc.verifyEqual(plan.SolverParameters.PartitionAlpha,[2 2 2]);
tc.verifyError(@()seal_runAlgorithm('GBF_SourceImaging',c,struct()), ...
    'SEAL:AlgorithmContext:MissingRequiredInput');
tc.verifyError(@()seal_runAlgorithm('MSWavelet_v52',c,struct()), ...
    'SEAL:Extension:Orientations');
c.Leadfield=tc.TestData.L3; c.NumOrientations=3;
tc.verifyError(@()seal_runAlgorithm('EB_GlobalCoarseLocal_Stage1',c,struct()), ...
    'SEAL:AlgorithmContext:UnsupportedNumOrientations');
end

function testRegionOrderAndWhitening(tc)
c=tc.TestData.base;
r=tc.TestData.regions;
regions=[r r];
for j=1:2
    ii=(1:16)+16*(j-1);
    regions(j).K=r.K(:,ii);
    regions(j).Basis=r.Basis(ii,:);
end
c.RegionModels=regions;
id='GBF_SourceImaging_MultiRegion';
p=struct('Verbose',false);
native=seal_runValidatedExtension(id,c.Data,regions,'NoiseCovariance',c.NoiseCovariance,'Verbose',false);
a=seal_runAlgorithm(id,rmfield(c,{'Leadfield','NumOrientations','SourceSpaceInfo'}),p);
tc.verifyEqual(a.RawSource,native,'AbsTol',1e-10);
e=seal_executeAlgorithmWithPolicy(id,c,p,struct('NoiseStrategy','brainstorm'));
ctx=e.RunnerResult.InvocationPlans{1}.Context;
tc.verifyEqual([ctx.RegionModels.K],ctx.Leadfield);
tc.verifyNotEqual(ctx.Leadfield,c.Leadfield);
c.RegionModels=fliplr(regions);
tc.verifyError(@()seal_runAlgorithm(id,c,p),'SEAL:Extension:RegionOrder');
end

function testCovarianceFit(tc)
c=tc.TestData.base;
p=tc.TestData.options{10};
p.InputIsCovariance=true;
p.EffectiveSamples=size(c.Data,2);
c.Data=c.Data*c.Data'/p.EffectiveSamples;
a=seal_runAlgorithm('lbo_esi',c,p);
tc.verifyEmpty(a.RawSource);
tc.verifyEqual(a.OutputMetadata.Layout,'metadata_only');
tc.verifyTrue(all(isfinite(a.SolverInfo.ModelCovariance(:))));
e=seal_executeAlgorithmWithPolicy('lbo_esi',c,p,struct('NoiseStrategy','unwhitened'));
tc.verifyEmpty(e.SourceEstimate);
tc.verifyEqual(e.OutputMetadata.Layout,'metadata_only');
end
