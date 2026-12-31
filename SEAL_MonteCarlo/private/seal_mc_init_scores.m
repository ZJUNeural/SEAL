function row = seal_mc_init_scores(row)
% Give every attempt the same columns, including failed and empty trials.
for name = seal_mc_metric_names()
    row.(name{1}) = NaN;
end
row.EMD_method = "";
row.EMD_sinkhorn_converged = NaN;
row.EMD_marginal_residual = NaN;
end
