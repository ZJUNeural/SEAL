function [context, solverParameters, info] = seal_prepareValidatedNoiseAlias(~,context,solverParameters)
% The snapshot FOCUSS/VSSI-ARD use NoiseCov rather than NoiseCovariance.
context.NoiseCov=context.NoiseCovariance;
info=struct('Binding','context.NoiseCovariance -> NoiseCov','Applied',true);
end
