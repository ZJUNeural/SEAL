function [source, info] = seal_invokeExtensionOptions(plan)
% These solvers take one options struct, not trailing name-value arguments.
opts = cell2struct(plan.NameValueArguments, plan.NameValueNames, 2);
[source,info] = feval(plan.Solver, plan.PositionalArguments{:}, opts);
end
