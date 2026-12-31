function hashValue = seal_hashBenchmarkValue(value)
%SEAL_HASHBENCHMARKVALUE Return a SHA-256 digest for a MATLAB value.
%   HASH = SEAL_HASHBENCHMARKVALUE(VALUE) serializes VALUE with MATLAB's
%   byte-stream serializer and returns a lowercase hexadecimal SHA-256
%   digest. The helper is intended for within-release benchmark provenance,
%   configuration identity, and paired-data checks.

    try
        value = localCanonicalize(value);
        bytes = getByteStreamFromArray(value);
    catch ME
        error('SEAL:BenchmarkHash:SerializationFailed', ...
            'Could not serialize the benchmark value: %s', ME.message);
    end

    try
        digest = java.security.MessageDigest.getInstance('SHA-256');
        digest.update(typecast(uint8(bytes(:)), 'int8'));
        rawDigest = typecast(digest.digest(), 'uint8');
    catch ME
        error('SEAL:BenchmarkHash:DigestFailed', ...
            'Could not calculate the SHA-256 digest: %s', ME.message);
    end

    hashValue = lower(reshape(dec2hex(rawDigest, 2).', 1, []));
end


function value = localCanonicalize(value)
    if isstruct(value)
        names = sort(fieldnames(value));
        value = orderfields(value, names);
        for elementIndex = 1:numel(value)
            for fieldIndex = 1:numel(names)
                value(elementIndex).(names{fieldIndex}) = ...
                    localCanonicalize( ...
                        value(elementIndex).(names{fieldIndex}));
            end
        end
    elseif iscell(value)
        for index = 1:numel(value)
            value{index} = localCanonicalize(value{index});
        end
    elseif istable(value)
        names = sort(value.Properties.VariableNames);
        value = value(:, names);
        for index = 1:numel(names)
            value.(names{index}) = ...
                localCanonicalize(value.(names{index}));
        end
    end
end
