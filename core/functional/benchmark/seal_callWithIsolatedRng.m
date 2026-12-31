function varargout = seal_callWithIsolatedRng(seed, callable, varargin)
%SEAL_CALLWITHISOLATEDRNG Invoke a function with a scoped RNG state.
%   [OUT1, ...] = SEAL_CALLWITHISOLATEDRNG(SEED, FUNCTION, ARGS...)
%   temporarily selects RNG(SEED, 'twister'), invokes FUNCTION, and restores
%   the caller's complete RNG state on success or failure.

    seed = localSeed(seed);
    if ~isa(callable, 'function_handle')
        error('SEAL:BenchmarkRng:InvalidCallable', ...
            'The callable input must be a function handle.');
    end

    callerState = rng;
    stateCleanup = onCleanup(@() rng(callerState));
    rng(seed, 'twister');

    if nargout == 0
        callable(varargin{:});
    else
        [varargout{1:nargout}] = callable(varargin{:});
    end
end


function value = localSeed(value)
    isValid = isnumeric(value) && isreal(value) && isscalar(value) && ...
        isfinite(value) && value >= 0 && value <= 2147483646 && ...
        value == fix(value);
    if ~isValid
        error('SEAL:BenchmarkRng:InvalidSeed', ...
            'Seed must be an integer from 0 through 2147483646.');
    end
    value = double(value);
end
