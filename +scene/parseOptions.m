function o = parseOptions(o, args, id)
%PARSEOPTIONS Fill the defaults struct o from name, value pairs, rejecting unknown names.
    if mod(numel(args), 2) ~= 0
        error(id, 'Arguments must be name, value pairs.');
    end
    for i = 1:2:numel(args)
        name = char(args{i});
        if ~isfield(o, name)
            error(id, 'Unknown option ''%s''. Valid: %s.', name, strjoin(fieldnames(o), ', '));
        end
        o.(name) = args{i+1};
    end
end
