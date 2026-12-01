function T = list()
%LIST Available scenarios with their descriptions.
%   scenarios.list() prints them; T = scenarios.list() returns a table.
    folder = fileparts(mfilename('fullpath'));
    files = dir(fullfile(folder, '*.m'));
    skip = {'load', 'normalize', 'list', 'Contents', 'fromFile', 'toFile'};
    names = {};
    desc = {};
    for f = files'
        [~, n] = fileparts(f.name);
        if any(strcmp(n, skip))
            continue
        end
        names{end+1, 1} = n; %#ok<AGROW>
        try
            s = feval(['scenarios.' n]);
            desc{end+1, 1} = s.description; %#ok<AGROW>
        catch err
            desc{end+1, 1} = ['(error: ' err.message ')']; %#ok<AGROW>
        end
    end
    T = table(names, desc, 'VariableNames', {'Name', 'Description'});
    if nargout == 0
        for k = 1:height(T)
            fprintf('  %-18s %s\n', T.Name{k}, T.Description{k});
        end
        clear T
    end
end
