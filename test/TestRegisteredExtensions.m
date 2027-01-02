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
s=zeros(N,T);s(3,:)=sin((1:T)/3);s(17,:)=.6*cos((1:T)/4);
data=L*s+.02*randn(M,T);Cn=.02^2*eye(M);
[basis,mu]=seal_GBF_BuildSurfaceBasis(v,f,8,'Verbose',false);
mu=mu(:);muRef=.05+.9*(mu-min(mu))/max(max(mu)-min(mu),eps);
regions=struct('K',L,'Basis',basis,'Eigenvalues',muRef,'Beta',1,'Name','mesh');
calls={
 'GBF_SourceImaging', @()seal_GBF_SourceImaging(data,L,basis,muRef,'NoiseCovariance',Cn,'Verbose',false), N
 'GBF_SourceImaging_MultiRegion', @()seal_GBF_SourceImaging_MultiRegion(data,regions,'NoiseCovariance',Cn,'Verbose',false), N
 'LBO_StructuredARD', @()seal_LBO_StructuredARD(data,L,basis,muRef,'NoiseCovariance',Cn,'NumGroups',3,'MaxIterations',2), N
 };

tc.TestData.calls=calls;
tc.TestData.base=struct('Data',data,'Leadfield',L,'SourceSpaceInfo',space, ...
    'NumOrientations',1,'NoiseCovariance',Cn);
tc.TestData.regions=regions;
tc.TestData.options={struct('Verbose',false),struct('Verbose',false), ...
    struct('NumGroups',3,'MaxIterations',2)};
end

function testNativeParityAndEntryPoints(tc)
catalog=seal_getAlgorithmCatalog('refresh');
tree=seal_buildAlgorithmTreeModel(catalog);
tc.verifyEqual(tree.LeafCount,31);
legacy=seal_getAlgorithmRegistry();
native=seal_getValidatedExtensionCatalog();
tc.verifyEqual({native.ID},tc.TestData.calls(:,1)');
for k=1:size(tc.TestData.calls,1)
    id=tc.TestData.calls{k,1};
    spec=seal_getAlgorithmSpec(id);
    c=tc.TestData.base;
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

function testNativeDefaultsAndMissingInputs(tc)
c=rmfield(tc.TestData.base,'NoiseCovariance');
tc.verifyError(@()seal_runAlgorithm('GBF_SourceImaging',c,struct()), ...
    'SEAL:AlgorithmContext:MissingRequiredInput');
c.Basis=tc.TestData.regions.Basis;
c.Eigenvalues=tc.TestData.regions.Eigenvalues;
plan=seal_planAlgorithmInvocation('LBO_StructuredARD',c,struct('NumGroups',3));
tc.verifyEmpty(plan.Context.NoiseCovariance);
tc.verifyEqual(plan.SolverParameters.NumGroups,3);
tc.verifyEqual(plan.SolverParameters.LaplacianWeight,0.1);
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
