function [source,metadata] = seal_invokeValidatedTFMxNE(plan)
% The validated solver has two mutually exclusive regularization modes.
names=plan.NameValueNames; values=plan.NameValueArguments;
opts=plan.ResolvedParameters;
if ~isempty(opts.Alpha)||~isempty(opts.L1Ratio)
    if isempty(opts.Alpha)||isempty(opts.L1Ratio)
        error('SEAL:TFMxNE:IncompleteRegularization','Supply Alpha and L1Ratio together.');
    end
    provided=plan.ParameterReport.ProvidedKeys;
    if any(ismember(lower(string(provided)),["spatialreg","temporalreg"]))
        error('SEAL:TFMxNE:ConflictingRegularization','Do not combine the two regularization modes.');
    end
    keep=~ismember(lower(string(names)),["spatialreg","temporalreg"]);
    names=names(keep);values=values(keep);
end
args=reshape([names;values],1,[]);
[source,metadata]=seal_TFMxNE(plan.PositionalArguments{:},args{:});
metadata.FrameworkNameValueNames=names;
end
