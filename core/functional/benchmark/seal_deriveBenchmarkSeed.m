function [seed, derivationID] = seal_deriveBenchmarkSeed( ...
        masterSeed, varargin)
%SEAL_DERIVEBENCHMARKSEED Derive a stable RNG seed from semantic IDs.
%   SEED = SEAL_DERIVEBENCHMARKSEED(MASTERSEED, PART1, ...) hashes the
%   master seed and scalar identifier parts with a versioned FNV-1a
%   procedure. The result is independent of loop or algorithm order and is
%   suitable for RNG(SEED, 'twister') in MATLAB R2021a.
%
%   Supported identifier parts are scalar text, finite real numeric
%   scalars, and scalar logical values.

    masterSeed = localMasterSeed(masterSeed);
    parts = varargin;
    if isscalar(parts) && iscell(parts{1})
        parts = parts{1};
    end

    bytes = localTaggedBytes('master', ...
        unicode2native(num2hex(double(masterSeed)), 'UTF-8'));
    tokens = cell(1, numel(parts));
    for index = 1:numel(parts)
        [partBytes, tokens{index}] = localPartBytes(parts{index}, index);
        bytes = [bytes, partBytes]; %#ok<AGROW>
    end

    hashValue = localFnv1a32(bytes);
    maximumSeed = 2147483646;
    seed = 1 + mod(double(hashValue), maximumSeed);

    derivationID = sprintf( ...
        'phase5-fnv1a32-v1|master=%d|%s', ...
        masterSeed, strjoin(tokens, '|'));
end


function value = localMasterSeed(value)
    isValid = isnumeric(value) && isreal(value) && isscalar(value) && ...
        isfinite(value) && value >= 0 && value <= 2147483646 && ...
        value == fix(value);
    if ~isValid
        error('SEAL:BenchmarkSeed:InvalidMasterSeed', ...
            ['MasterSeed must be an integer from 0 through ' ...
             '2147483646.']);
    end
    value = double(value);
end


function [bytes, token] = localPartBytes(value, index)
    if isstring(value)
        if ~isscalar(value)
            localInvalidPart(index);
        end
        value = char(value);
    end

    if ischar(value) && (isrow(value) || isempty(value))
        payload = unicode2native(value, 'UTF-8');
        bytes = localTaggedBytes('text', payload);
        token = sprintf('text:%s', value);
        return;
    end

    if islogical(value) && isscalar(value)
        payload = uint8('0' + double(value));
        bytes = localTaggedBytes('logical', payload);
        token = sprintf('logical:%d', value);
        return;
    end

    if isnumeric(value) && isreal(value) && isscalar(value) && ...
            isfinite(value)
        hexadecimal = num2hex(double(value));
        payload = unicode2native(hexadecimal, 'UTF-8');
        bytes = localTaggedBytes('numeric', payload);
        token = sprintf('numeric:%s', hexadecimal);
        return;
    end

    localInvalidPart(index);
end


function localInvalidPart(index)
    error('SEAL:BenchmarkSeed:InvalidIdentifierPart', ...
        ['Identifier part %d must be scalar text, a finite real ' ...
         'numeric scalar, or a scalar logical value.'], index);
end


function bytes = localTaggedBytes(tag, payload)
    tagBytes = unicode2native(tag, 'UTF-8');
    lengthBytes = unicode2native( ...
        sprintf('%08x', numel(payload)), 'UTF-8');
    bytes = [uint8(tagBytes), uint8(':'), uint8(lengthBytes), ...
        uint8(':'), uint8(payload), uint8(0)];
end


function hashValue = localFnv1a32(bytes)
    hashValue = uint32(2166136261);
    prime = uint64(16777619);
    mask = uint64(4294967295);

    for index = 1:numel(bytes)
        hashValue = bitxor(hashValue, uint32(bytes(index)));
        product = uint64(hashValue) * prime;
        hashValue = uint32(bitand(product, mask));
    end
end
