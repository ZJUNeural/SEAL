function [MSE,CORRall,CORRroi,CORRavg] = ESItemporalMetric(s_est,s_real,activevoxseed)

    MSE = norm(s_real/norm(s_real,'fro') - s_est/norm(s_est,'fro'),'fro');
    

    activevox = [];
    numK = numel(activevoxseed);
    Sgt = zeros(numK,size(s_est,2));
    Src = Sgt;
    for k = 1:numK
        tseed = activevoxseed{k};
        activevox = union(activevox,tseed);
        Sgt(k,:) = mean(s_real(tseed,:));
        Src(k,:) = mean(s_est(tseed,:));
    end
    Sgt = Sgt-mean(Sgt,2); Src = Src-mean(Src,2);
    CORRavg = mean(abs(sum(Sgt.*Src,2))./sqrt(sum(Sgt.^2,2).*sum(Src.^2,2)+1e-12));
    
    S_centered = s_real - mean(s_real,2);
    S_est_centerd = s_est - mean(s_est,2);
    CORRvox = abs(sum(S_centered.*S_est_centerd,2))./sqrt(sum(S_centered.^2,2).*sum(S_est_centerd.^2,2)+1e-12);
    CORRall = mean(CORRvox);
    CORRroi = mean(CORRvox(activevox));


end