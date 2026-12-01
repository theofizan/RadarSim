function tests = test_codeQuality
%TEST_CODEQUALITY Repository hygiene: no Code Analyzer issues, every function documented.
    tests = functiontests(localfunctions);
end

function setupOnce(tc)
    tc.TestData.root = fileparts(fileparts(mfilename('fullpath')));
    addpath(tc.TestData.root);
end

function testCodeAnalyzerClean(tc)
    tc.assumeTrue(exist('codeIssues', 'file') > 0, 'codeIssues needs R2022b or newer.');
    ci = codeIssues(tc.TestData.root);
    T = ci.Issues;
    T = T(~contains(string(T.FullFilename), [filesep 'legacy' filesep]), :);
    msg = strjoin(compose('%s:%d %s', string(T.FullFilename), T.LineStart, string(T.Description)), newline);
    tc.verifyEqual(height(T), 0, msg);
end

function testEveryFileHasHelp(tc)
    % every function and class outside tests/legacy/examples starts with an H1 help line
    files = dir(fullfile(tc.TestData.root, '**', '*.m'));
    skip = contains({files.folder}, {'legacy', 'tests', 'examples', 'codegen'});
    files = files(~skip);
    for f = files'
        txt = fileread(fullfile(f.folder, f.name));
        lines = splitlines(txt);
        if startsWith(strtrim(lines{1}), '%')
            continue % script-style or Contents.m
        end
        tc.verifyTrue(numel(lines) > 1 && startsWith(strtrim(lines{2}), '%'), ...
            sprintf('%s has no help text', fullfile(f.folder, f.name)));
    end
end
