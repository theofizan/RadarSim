function results = runTests()
%RUNTESTS Run the unit and end-to-end tests in tests/ and print a summary.
    root = fileparts(mfilename('fullpath'));
    addpath(root);
    results = runtests(fullfile(root, 'tests'));
    disp(table(results));
    fprintf('%d passed, %d failed, %d incomplete (%.0f s)\n', sum([results.Passed]), ...
        sum([results.Failed]), sum([results.Incomplete]), sum([results.Duration]));
end
