function writeNpy(file, A, dtype)
%WRITENPY Write an array as a NumPy .npy file (version 1.0, little endian, C order).
%   util.writeNpy(file, A)            dtype from A: double '<f8', single '<f4', int16 '<i2',
%                                     int32 '<i4', uint8/logical '|u1', complex double '<c16',
%                                     complex single '<c8'
%   util.writeNpy(file, A, dtype)     convert to dtype first ('f8', 'f4', 'i2', 'i4', 'u1',
%                                     'c16', 'c8')
%   The shape is size(A) (a row or column vector is written 1-D) and the data are row-major,
%   so A(i,j) is element [i-1, j-1] in C++ or NumPy. This is the golden test vector format
%   of the C++ port (tools/export_golden.m) and the cube format a radio can record for
%   frontend.Replay (util.readNpy).
    if nargin < 3
        dtype = defaultType(A);
    end
    dtype = erase(dtype, {'<', '|'});
    switch dtype
        case 'f8',  A = double(A);      d = '<f8';
        case 'f4',  A = single(A);      d = '<f4';
        case 'i2',  A = int16(A);       d = '<i2';
        case 'i4',  A = int32(A);       d = '<i4';
        case 'u1',  A = uint8(A);       d = '|u1';
        case 'c16', A = complex(double(A)); d = '<c16';
        case 'c8',  A = complex(single(A)); d = '<c8';
        otherwise
            error('util:writeNpy', 'Unsupported dtype ''%s''.', dtype);
    end
    sz = size(A);
    if numel(sz) == 2 && any(sz == 1)
        sz = numel(A);
    end
    if isscalar(sz)
        shape = sprintf('%d,', sz);
    else
        shape = strjoin(arrayfun(@(n) sprintf('%d', n), sz, 'UniformOutput', false), ', ');
    end
    header = sprintf('{''descr'': ''%s'', ''fortran_order'': False, ''shape'': (%s), }', d, shape);
    pad = 64 - mod(10 + numel(header) + 1, 64);
    header = [header repmat(' ', 1, mod(pad, 64)) newline];

    % row-major: reverse the dimension order so MATLAB's column-major (:) walks C order
    if ~isvector(A)
        A = permute(A, ndims(A):-1:1);
    end
    A = A(:);
    if ~isreal(A)
        A = [real(A).'; imag(A).'];   % interleave re, im
        A = A(:);
    end

    fid = fopen(file, 'w', 'ieee-le');
    if fid < 0
        error('util:writeNpy', 'Cannot write %s.', file);
    end
    c = onCleanup(@() fclose(fid));
    fwrite(fid, [147 uint8('NUMPY') 1 0], 'uint8');
    fwrite(fid, numel(header), 'uint16');
    fwrite(fid, header, 'char');
    fwrite(fid, A, class(A));
end

function d = defaultType(A)
    if islogical(A)
        d = 'u1';
        return
    end
    switch class(A)
        case 'double', d = 'f8';
        case 'single', d = 'f4';
        case 'int16',  d = 'i2';
        case 'int32',  d = 'i4';
        case 'uint8',  d = 'u1';
        otherwise
            error('util:writeNpy', 'No .npy type for class %s; give dtype.', class(A));
    end
    if ~isreal(A)
        d = strrep(strrep(d, 'f8', 'c16'), 'f4', 'c8');
    end
end
