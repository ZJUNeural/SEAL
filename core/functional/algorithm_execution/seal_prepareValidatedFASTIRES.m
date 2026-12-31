function [context,solverParameters,info] = seal_prepareValidatedFASTIRES(~,context,solverParameters)
% Preserve the exact upstream 99% chi-square bound when chi2inv is absent.
% Chi-square(k) is Gamma(k/2,2); the inverse CDF is exactly
% 2*gammaincinv(q,k/2,'lower'). No solver objective is changed.
info=struct('NoiseBoundSource','upstream');
if (~isfield(solverParameters,'BettaTilda')||isempty(solverParameters.BettaTilda)) && ...
        exist('chi2inv','file')==0
    dof=numel(context.Data);
    solverParameters.BettaTilda=2*gammaincinv(.99,dof/2,'lower');
    info.NoiseBoundSource='equivalent_base_MATLAB_gamma_quantile';
    info.DegreesOfFreedom=dof;
    info.BettaTilda=solverParameters.BettaTilda;
end
% The release accepted a location adjacency without an explicit edge
% operator. Preserve that contract using the old binary undirected
% incidence construction. The snapshot handles orientation expansion.
space=context.SourceSpaceInfo;
nLoc=size(context.Leadfield,2)/context.NumOrientations;
if ~isfield(space,'EdgeOperator')||isempty(space.EdgeOperator)
    if ~isfield(space,'VertConn')||isempty(space.VertConn)
        error('SEAL:ValidatedFASTIRES:MissingGraph', ...
            'SourceSpaceInfo must have EdgeOperator or VertConn.');
    end
    assert(isequal(size(space.VertConn),[nLoc nLoc]), ...
        'SEAL:ValidatedFASTIRES:GraphSize','VertConn must be location-by-location.');
    A=spones(sparse(space.VertConn));
    A=A-spdiags(diag(A),0,nLoc,nLoc);
    [i,j]=find(triu(spones(A|A'),1));
    m=numel(i);assert(m>0,'SEAL:ValidatedFASTIRES:EmptyGraph','No graph edges.');
    k=(1:m)';
    space.EdgeOperator=sparse([k;k],[i;j],[-ones(m,1);ones(m,1)],m,nLoc);
    info.EdgeOperatorSource='derived_undirected_location_incidence';
else
    info.EdgeOperatorSource='provided';
end
context.SourceSpaceInfo=space;
info.EdgeOperatorSize=size(space.EdgeOperator);
end
