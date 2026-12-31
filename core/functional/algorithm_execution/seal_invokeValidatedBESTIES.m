function [source,metadata] = seal_invokeValidatedBESTIES(plan)
% Derive or accept a temporal basis, then call the snapshot's positional API.
context=plan.Context;
opts=plan.ResolvedParameters;
if isfield(context,'Phi')
    phi=context.Phi;
    method='explicit';
    if ~isempty(phi)
        validateattributes(phi,{'numeric'},{'2d','finite','real','ncols',size(context.Data,2)});
        assert(all(sum(abs(phi).^2,2)>0),'SEAL:BESTIES:InvalidPhi','Temporal basis must have nonzero rows.');
    end
elseif strcmpi(opts.TemporalBasisMode,'none') || opts.NumTBFs==0
    phi=[]; method='spatial-only';
else
    validateattributes(opts.NumTBFs,{'numeric'},{'scalar','integer','positive','finite'});
    [~,~,v]=svd(context.Data,'econ');
    n=min(opts.NumTBFs,size(v,2));
    phi=v(:,1:n)'; method='svd';
end
args=reshape([plan.NameValueNames;plan.NameValueArguments],1,[]);
[source,metadata]=seal_BESTIES(context.Data,context.Leadfield,phi,context.VertConn,args{:});
metadata.FrameworkTemporalBasis=phi;
metadata.FrameworkTemporalBasisMethod=method;
end
