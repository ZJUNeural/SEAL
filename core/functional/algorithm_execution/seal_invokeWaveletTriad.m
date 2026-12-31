function [source, info] = seal_invokeWaveletTriad(plan)
% The three local leadfields give one signed row per vertex, unlike XYZ.
args = plan.PositionalArguments;
if isfield(plan.Context,'LocalTriad')
    args{2} = plan.Context.LocalTriad;
end
nv = reshape([plan.NameValueNames; plan.NameValueArguments],1,[]);
[source,info] = feval(plan.Solver,args{:},nv{:});
end
