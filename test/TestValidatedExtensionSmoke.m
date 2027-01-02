function report=TestValidatedExtensionSmoke(outputPath)
% Native-interface smoke tests for the three method-specific extensions.
% The very small mesh/budgets are only for API and dimensional checks.
root=fileparts(fileparts(mfilename('fullpath')));
if nargin<1,outputPath=fullfile(tempdir,'extension_smoke_results.json');end
addpath(root);seal_setupValidatedAlgorithmLibrary();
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
records=struct('id',{},'executeOK',{},'size',{},'seconds',{},'message',{});
for i=1:size(calls,1)
    rec=struct('id',calls{i,1},'executeOK',false,'size',[],'seconds',0,'message','');
    t=tic;
    try
        x=calls{i,2}();
        assert(isequal(size(x),[calls{i,3},T]),'Unexpected source dimension.');
        assert(all(isfinite(x(:))),'Nonfinite reconstruction.');
        rec.executeOK=true;rec.size=size(x);
    catch err
        rec.message=getReport(err,'extended','hyperlinks','off');
    end
    rec.seconds=toc(t);records(end+1)=rec; %#ok<AGROW>
    fprintf('EXTENSION %s solve=%d seconds=%.3f\n',rec.id,rec.executeOK,rec.seconds);
    if ~rec.executeOK,fprintf('%s\n',rec.message);end
    report=struct('caseCount',numel(records),'executionPassed',sum([records.executeOK]),'records',records);
    fid=fopen(outputPath,'w','n','UTF-8');fwrite(fid,jsonencode(report,'PrettyPrint',true),'char');fclose(fid);
end
end
