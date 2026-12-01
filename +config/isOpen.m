function tf = isOpen(path)
%ISOPEN True for parameter sections that accept new user-defined fields.
    tf = any(strcmp(path, {'waveform.modes'}));
end
