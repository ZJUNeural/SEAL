function [context,solverParameters,info] = seal_prepareValidatedSparseGraph(~,context,solverParameters)
% dMAP requires a sparse location-level adjacency, not a full matrix.
context.VertConn=sparse(context.VertConn);
info=struct('Binding','VertConn converted to sparse without changing weights');
end
