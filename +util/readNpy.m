function A = readNpy(file)
%READNPY Read a NumPy .npy file (version 1.x/2.x, little endian; C or Fortran order).
%   A = util.readNpy(file)
%   Types: f8, f4, i2, i4, i8, u1, u2, b1, c16, c8. 1-D arrays come back as columns; an IQ cube
%   recorded as int16 (pulses, samples, 2) comes back pulses x samples x 2, so
%   complex(double(A(:,:,1)), double(A(:,:,2))) is the complex cube (see frontend.Replay).
%   Inverse of util.writeNpy.
    fid = fopen(file, 'r', 'ieee-le');
    if fid < 0
        error('util:readNpy', 'Cannot read %s.', file);
    end
    c = onCleanup(@() fclose(fid));
    magic = fread(fid, 6, 'uint8=>uint8')';
    if ~isequal(magic, [147 uint8('NUMPY')])
        error('util:readNpy', '%s is not a .npy file.', file);
    end
    ver = fread(fid, 2, 'uint8');
    if ver(1) == 1
        hlen = fread(fid, 1, 'uint16');
    else
        hlen = fread(fid, 1, 'uint32');
    end
    header = fread(fid, hlen, 'char=>char')';
    descr = regexp(header, '''descr''\s*:\s*''([^'']*)''', 'tokens', 'once');
    fortran = contains(regexp(header, '''fortran_order''\s*:\s*(\w+)', 'match', 'once'), 'True');
    shape = regexp(header, '''shape''\s*:\s*\(([^)]*)\)', 'tokens', 'once');
    sz = str2double(strsplit(strtrim(shape{1}), ','));
    sz = sz(~isnan(sz));
    if isempty(sz)
        sz = 1;
    end
    d = descr{1};
    if d(1) == '>'
        error('util:readNpy', 'Big endian .npy is not supported.');
    end
    types = struct('f8', 'double', 'f4', 'single', 'i2', 'int16', 'i4', 'int32', 'i8', 'int64', ...
        'u1', 'uint8', 'u2', 'uint16', 'b1', 'uint8', 'c16', 'double', 'c8', 'single');
    key = d(2:end);
    if ~isfield(types, key)
        error('util:readNpy', 'Unsupported dtype ''%s''.', d);
    end
    cls = types.(key);
    n = prod(sz);
    is_cplx = startsWith(key, 'c');
    A = fread(fid, n * (1 + is_cplx), [cls '=>' cls]);
    if is_cplx
        A = complex(A(1:2:end), A(2:2:end));
    end
    if strcmp(key, 'b1')
        A = logical(A);
    end
    if isscalar(sz)
        return
    end
    if fortran
        A = reshape(A, sz);
    else
        A = permute(reshape(A, fliplr(sz)), numel(sz):-1:1);
    end
end
