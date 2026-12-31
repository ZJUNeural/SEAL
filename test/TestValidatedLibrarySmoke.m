function report=TestValidatedLibrarySmoke(outputPath,orientationCounts,useDefaultBudgets)
% Small deterministic API smoke tests, not scientific validation.
% All registered algorithms are planned using defaults. Execution uses
% bounded iteration counts where the solver exposes an iteration budget.
if nargin<1 || isempty(outputPath)
    root=fileparts(fileparts(mfilename('fullpath')));
    outputPath=fullfile(tempdir,'smoke_results.json');
end
if nargin<2,orientationCounts=[1 3];end
if nargin<3,useDefaultBudgets=false;end
root=fileparts(fileparts(mfilename('fullpath')));
addpath(root); seal_setupValidatedAlgorithmLibrary();
catalog=seal_getAlgorithmCatalog('refresh');
fprintf('VALIDATED_CATALOG_COUNT=%d\n',numel(catalog.Algorithms));
assert(numel(catalog.Algorithms)==41,'Expected 41 registered algorithms.');
rng(8021,'twister');
M=12;N=24;T=96;
v=randn(N,3); v=75*v./sqrt(sum(v.^2,2)); f=convhull(v);
a=sparse(N,N);
for i=1:size(f,1)
    q=f(i,:); a(q,q)=1;
end
a=a-spdiags(diag(a),0,N,N); a=spones(a);
space=struct('Vertices',v,'Faces',f,'VertConn',a,'Normals',v./75);
records=struct('id',{},'orientations',{},'solver',{},'planOK',{},'executeOK',{}, ...
    'size',{},'seconds',{},'message',{});
for nd=orientationCounts
    L=randn(M,nd*N); L=L./max(sqrt(sum(L.^2,1)),eps);
    s=zeros(nd*N,T); s(2,:)=sin(2*pi*(0:T-1)/20); s(nd*10,:)=.7*cos(2*pi*(0:T-1)/15);
    data=L*s+.05*randn(M,T);
    context=struct('Data',data,'Leadfield',L,'NoiseCovariance',eye(M), ...
        'NumOrientations',nd,'SourceSpaceInfo',space,'VertConn',a,'SamplingRate',250);
    % Supply explicit component-space resources without changing the RNG
    % stream or context of the original 31 solvers.
    [basis,~]=qr(L',0);
    mu=linspace(.05,.95,size(basis,2))';
    regions=struct('K',L,'Basis',basis,'Eigenvalues',mu);
    original=context;
    for spec=catalog.Algorithms
        context=original;
        if isfield(spec.Requirements,'ResourceFields')
            resources=struct('Basis',basis,'Phi',basis,'Eigenvalues',mu,'RegionModels',regions);
            for key=spec.Requirements.ResourceFields
                context.(key{1})=resources.(key{1});
            end
        end
        % MSWavelet_v52 uses local frames for one signed output per vertex.
        if nd==1 && strcmp(spec.ID,'MSWavelet_v52')
            context.Leadfield={L,circshift(L,1,2),circshift(L,2,2)};
        end
        if ~ismember(nd,spec.Capabilities.Orientations),continue;end
        rec=struct('id',spec.ID,'orientations',nd,'solver',which(spec.Execution.Solver), ...
            'planOK',false,'executeOK',false,'size',[],'seconds',0,'message','');
        started=tic;
        try
            assert(startsWith(rec.solver,fullfile(root,'Algorithms')), ...
                'Solver did not resolve inside the main project.');
            plan=seal_planAlgorithmInvocation(spec.ID,context,struct());
            rec.planOK=true;
            overrides=struct();
            for p=spec.Parameters
                if useDefaultBudgets,break;end
                key=p.Key;
                switch lower(key)
                    case {'maxiter','maxiterh0','maxiterations','max_iter','solvermaxiter','maxadmmiterations', ...
                            'maxirlsiterations','maxouteriterations','max_outer','numirmxneiter', ...
                            'maxinneriterationsx','maxinneriterationsy','maxinneriterationsproj', ...
                            'maxiterationsdebias','debiasmaxiter','riccati_iter'}
                        if ~isempty(p.Default)&&isnumeric(p.Default)&&isscalar(p.Default)
                            overrides.(key)=min(p.Default,8);
                        end
                    case 'verbose'
                        overrides.(key)=false;
                end
            end
            plan=seal_planAlgorithmInvocation(spec.ID,context,overrides);
            execution=seal_executeAlgorithmPlan(plan);
            x=execution.RawSource;
            assert(all(isfinite(x(:))),'Nonfinite reconstruction.');
            assert(size(x,2)==T,'Unexpected time dimension.');
            rec.executeOK=true;
            rec.size=size(x);
        catch err
            rec.message=getReport(err,'extended','hyperlinks','off');
        end
        rec.seconds=toc(started);
        records(end+1)=rec; %#ok<AGROW>
        fprintf('SMOKE %s nd=%d plan=%d solve=%d seconds=%.3f\n', ...
            rec.id,nd,rec.planOK,rec.executeOK,rec.seconds);
        if ~rec.executeOK,fprintf('%s\n',rec.message);end
        writeResults(outputPath,records,useDefaultBudgets);
    end
end
report=struct('catalogCount',numel(catalog.Algorithms),'records',records, ...
    'planPassed',sum([records.planOK]),'executionPassed',sum([records.executeOK]), ...
    'caseCount',numel(records));
fprintf('SMOKE_TOTAL cases=%d plan=%d solve=%d\n', ...
    report.caseCount,report.planPassed,report.executionPassed);
end

function writeResults(path,records,useDefaultBudgets)
report=struct('records',records,'caseCount',numel(records), ...
    'planPassed',sum([records.planOK]),'executionPassed',sum([records.executeOK]), ...
    'usesDefaultBudgets',logical(useDefaultBudgets));
fid=fopen(path,'w','n','UTF-8'); assert(fid>=0,'Cannot save smoke results.');
cleanup=onCleanup(@()fclose(fid)); %#ok<NASGU>
fwrite(fid,jsonencode(report,'PrettyPrint',true));
end
