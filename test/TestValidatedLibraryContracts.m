function report=TestValidatedLibraryContracts(outputPath)
% Targeted checks for changed solver contracts, plus a real batch invocation.
root=fileparts(fileparts(mfilename('fullpath')));
if nargin<1,outputPath=fullfile(tempdir,'contract_results.json');end
addpath(root);seal_setupValidatedAlgorithmLibrary();
rng(8023,'twister'); M=10;N=20;T=80;
L=randn(M,N); L=L./sqrt(sum(L.^2,1));
s=zeros(N,T);s(4,:)=sin((1:T)/4);s(8,:)=cos((1:T)/5);
data=L*s+.05*randn(M,T);
a=sparse(1:N,[2:N 1],1,N,N);a=spones(a+a');
c=struct('Data',data,'Leadfield',L,'NoiseCovariance',eye(M),'NumOrientations',1, ...
    'SourceSpaceInfo',struct('VertConn',a),'VertConn',a,'SamplingRate',250);
tests={'MNE_default_native_parity',@()testMNE(c); ...
       'FOCUSS_zero_lambda_native_parity',@()testFOCUSS(c); ...
       'FASTIRES_default_noise_bound_and_rank',@()testFAST(c); ...
       'TFMxNE_percentage_mode',@()testTF(c); ...
       'BESTIES_explicit_temporal_basis',@()testBESTIES(c); ...
       'MNE_batch_override',@()testBatch(c); ...
       'DeESI_native_and_batch',@()testDeESI(c); ...
        'exclusive_algorithm_IDs',@testIdentifiers; ...
        'snapshot_native_parity',@()testSnapshot(c)};
rec=struct('name',{},'ok',{},'message',{});
for i=1:size(tests,1)
    r=struct('name',tests{i,1},'ok',false,'message','');
    try
        tests{i,2}(); r.ok=true;
    catch err
        r.message=getReport(err,'extended','hyperlinks','off');
    end
    rec(end+1)=r; %#ok<AGROW>
    fprintf('CONTRACT %s passed=%d\n',r.name,r.ok);
    if ~r.ok,fprintf('%s\n',r.message);end
end
report=struct('caseCount',numel(rec),'passed',sum([rec.ok]),'records',rec);
fid=fopen(outputPath,'w','n','UTF-8');fwrite(fid,jsonencode(report,'PrettyPrint',true),'char');fclose(fid);
end

function testMNE(c)
r=seal_runAlgorithm('MNE',c,struct());
x=seal_MNE(c.Data,c.Leadfield,'NoiseCovariance',c.NoiseCovariance,'NumOrientations',1);
assert(norm(r.RawSource-x,'fro')<=1e-12*max(1,norm(x,'fro')));
end
function testFOCUSS(c)
p=struct('lambda',0,'max_iter',5,'Verbose',false);
r=seal_runAlgorithm('FOCUSS',c,p);
x=seal_FOCUSS(c.Data,c.Leadfield,'lambda',0,'max_iter',5,'Verbose',false, ...
    'NoiseCov',c.NoiseCovariance,'NumOrientations',1);
assert(all(isfinite(r.RawSource(:))));
assert(norm(r.RawSource-x,'fro')<=1e-12*max(1,norm(x,'fro')));
end
function testFAST(c)
c.Data=10*c.Data;
% The deliberately high-SNR input exercises a nonzero projection. Give
% the scalar projection solver a real numerical budget rather than the
% tiny six-step smoke cap (which correctly reported budget exhaustion).
p=struct('MaxIterations',3,'MaxInnerIterationsProj',100);
plan=seal_planAlgorithmInvocation('FASTIRES',c,p);
assert(~any(strcmpi(plan.NameValueNames,'NumTBFs')),'Automatic rank was not preserved.');
if exist('chi2inv','file')==0
    b=plan.SolverParameters.BettaTilda;
    assert(abs(gammainc(b/2,numel(c.Data)/2,'lower')-.99)<1e-10);
end
e=seal_executeAlgorithmPlan(plan);
assert(all(isfinite(e.RawSource(:))));
end
function testTF(c)
options=struct('Alpha',50,'L1Ratio',.3,'MaxIterations',4);
r=seal_runAlgorithm('TFMxNE',c,options);
assert(isequal(size(r.RawSource),[size(c.Leadfield,2),size(c.Data,2)]));
options.SpatialReg=90;
try
    seal_runAlgorithm('TFMxNE',c,options);
    error('SEAL:Test:ExpectedConflict','Expected conflicting-regularization error.');
catch err
    assert(~strcmp(err.identifier,'SEAL:Test:ExpectedConflict'));
end
end
function testBESTIES(c)
[~,~,v]=svd(c.Data,'econ');c.Phi=v(:,1:3)';
plan=seal_planAlgorithmInvocation('BESTIES',c,struct('MaxIterations',3));
e=seal_executeAlgorithmPlan(plan);
assert(isequal(e.SolverInfo.FrameworkTemporalBasis,c.Phi));
end
function testBatch(c)
task=struct('AlgorithmName','MNE','Parameters',struct('DepthWeightExp',.7));
[~,overrides]=seal_adaptLegacyAlgorithmInputs('MNE',c,task.Parameters);
assert(overrides.DepthWeightExp==.7);
b=seal_executeBatchTask(task,c);
assert(~isempty(b.SourceEstimate)&&all(isfinite(b.SourceEstimate(:))));
end

function testDeESI(c)
spec=seal_getAlgorithmSpec('DeESI');
assert(strcmp(spec.ID,'DeESI') && strcmp(spec.DisplayName,'DeESI'));
assert(isempty(spec.Aliases));
assert(strcmp(spec.Execution.Solver,'seal_debiased_GroupLasso_v2'));
assert(spec.Parameters(strcmp({spec.Parameters.Key},'RegularizationParameter')).Default==1);
assert(spec.Parameters(strcmp({spec.Parameters.Key},'MaxIterations')).Default==2000);
opts=struct('RegularizationParameter',.7,'DynamicLambda',false,'MaxIterations',80);
plan=seal_planAlgorithmInvocation('DeESI',c,opts);
e=seal_executeAlgorithmPlan(plan);
[s,p]=seal_debiased_GroupLasso_v2(c.Data,c.Leadfield, ...
    'NumOrientations',1,'RegularizationParameter',.7,'DynamicLambda',false,'MaxIterations',80);
assert(norm(e.RawSource-s,'fro')<=1e-12*max(1,norm(s,'fro')));
assert(isequal(e.SolverInfo.Significance,p.Significance));
task=struct('AlgorithmName','DeESI','Parameters',opts);
b=seal_executeBatchTask(task,c);
assert(strcmp(b.RunnerResult.InvocationPlans{1}.Solver,'seal_debiased_GroupLasso_v2'));
assert(all(isfinite(b.SourceEstimate(:))));
end

function testIdentifiers()
catalog=seal_getAlgorithmCatalog('refresh');
reg=seal_getAlgorithmRegistry();
expected={'MNE','dSPM','sLORETA','eLORETA','LORETA','LAURA','MCMV','LCMV', ...
    'BlockChampagne','Champagne','TS_Champagne','SmoothChampagne','IRES', ...
    'FOCUSS','Lq_ADMM', ...
    'MSWavelet_v43','MSWavelet_v52','multiscale_esi','GBF_SourceImaging', ...
    'GBF_SourceImaging_MultiRegion','LBO_StructuredARD','EB_GlobalCoarseLocal_Stage1', ...
    'VB_LBO_NonstationaryCov','VB_LBO_VisibilityCov','lbo_esi','uSTAR','STARTS','BESTIES','STBFSI','MxNE','irMxNE', ...
    'FASTIRES','VSSI_Lp','VSSI_GGD','STOUT','dMAP','dSPN','DeESI', ...
    'SISSY_L21','TFMxNE','VSSI_ARD'};
assert(isequal({catalog.Algorithms.ID},expected));
assert(isequal(sort(fieldnames(reg)),sort(expected(:))));
assert(isempty(which('seal_LOGURA')) && isempty(which('seal_debiased_GroupLasso')));
solvers=arrayfun(@(s) s.Execution.Solver,catalog.Algorithms,'UniformOutput',false);
assert(nnz(strcmp(solvers,'seal_debiased_GroupLasso_v2'))==1);
extensions=seal_getValidatedExtensionCatalog();
assert(numel(extensions)==10 && all(strcmp({extensions.RegistryStatus},'Registered')));
excluded={'STARTS_fix','sSTARTS','LOGURA','seal_LOGURA','debiased_GroupLasso','seal_debiased_GroupLasso', ...
    'debiased_GroupLasso_v2','seal_debiased_GroupLasso_v2', ...
    'debiased_GroupLasso_amplitude','debiased_GroupLasso_amplitude_scaling'};
for i=1:numel(excluded)
    id=excluded{i};
    assert(~any(strcmpi(id,[{extensions.ID},{extensions.Solver}])));
    try
        seal_getAlgorithmSpec(id);
        error('SEAL:Test:UnexpectedIdentifier','Unexpected ID: %s',id);
    catch err
        assert(strcmp(err.identifier,'SEAL:AlgorithmCatalog:UnknownIdentifier'),err.message);
    end
end
end

function testSnapshot(c)
% Exercise optional inputs that differ from the older solver contracts.
N=size(c.Leadfield,2);
cases={
    'Lq_ADMM', {'DataFidelity','L1','MaxIterations',4}, {}
    'STOUT', {'SpatialBasis',eye(N),'MaxIterations',4}, {c.SourceSpaceInfo}
    'VSSI_GGD', {'Transform','Sparse','MaxOuterIterations',2,'Verbose',false}, ...
        {c.SourceSpaceInfo,'NoiseCovariance',c.NoiseCovariance}
    };
for k=1:size(cases,1)
    id=cases{k,1}; opts=cases{k,2}; extra=cases{k,3};
    rng(411);
    r=seal_runAlgorithm(id,c,struct(opts{:}));
    rng(411);
    x=feval(['seal_' id],c.Data,c.Leadfield,extra{:},'NumOrientations',1,opts{:});
    assert(norm(r.RawSource-x,'fro')<=1e-12*max(1,norm(x,'fro')),id);
end
end
