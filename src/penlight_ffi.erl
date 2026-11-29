-module(penlight_ffi).
-export([main/0, with_location/5]).

main() ->
    try
        Opts = penlight_config:options(init:get_plain_arguments()),
        case Opts of help -> help(); #{compare := true} -> compare(Opts); _ -> run(Opts) end
    catch C:R:S ->
        io:format(standard_error, "Penlight could not complete: ~tp:~tp~n~tp~n", [C,R,S]),
        erlang:halt(2)
    end.
help() ->
    io:format("Penlight · Run tests. Illuminate coverage.~n~nUsage: gleam run -m penlight -- [options]~n~n  --coverage / --no-coverage  Enable/disable coverage (default off)~n  --config PATH       Read settings (default optional penlight.json)~n  --no-config         Ignore configuration files~n  --compare / --no-compare  Compare Erlang and Node.js~n  --json PATH         Export structured results~n  --filter TEXT       Match module/function names~n  --timeout MS        Per-test timeout (default 5000)~n  --min-coverage N    Fail below this percentage (0–100)~n  --html PATH / --no-html  Optional HTML report (default off)~n  --no-json           Disable configured JSON export~n  --no-tui            Disable configured explorer~n  --color             Override configured color/NO_COLOR~n  --tui               Browse source coverage interactively~n  --no-color          Plain terminal output; honors NO_COLOR~n  --help              Show this help~n").

run(O) ->
    {ok,Config} = file:read_file("gleam.toml"),
    {match,[Package]} = re:run(Config, "(?m)^name\\s*=\\s*\"([^\"]+)\"", [{capture,[1],list}]),
    Base = filename:join(["build","dev","erlang",Package]),
    build_project(),
    load_project(Base),
    TestSources = sources("test"),
    Tests0 = lists:flatmap(fun(S) ->
        M = module(S,"test"), {module,M} = code:ensure_loaded(M),
        [{M,F} || {F,0} <- M:module_info(exports), lists:suffix("_test",atom_to_list(F))]
    end, TestSources),
    Tests = lists:sort([{M,F} || {M,F} <- Tests0, string:find(label(M,F),maps:get(filter,O)) =/= nomatch]),
    case Tests of [] -> error(no_tests_matched); _ -> ok end,
    Enabled=maps:get(coverage,O),
    case Enabled of true -> case cover:start() of {ok,_} -> ok; {error,{already_started,_}} -> error(cover_already_running) end; false -> ok end,
    try
        Modules = case Enabled of true -> [{module(S,"src"),S} || S <- sources("src")]; false -> [] end,
        lists:foreach(fun({M,_}) -> instrument(M,Base) end,Modules),
        io:format("~n~ts~n  Run tests. Illuminate coverage.~n~n",[paint("1;38;5;221","  ✦ PENLIGHT",O)]),
        Start = erlang:monotonic_time(millisecond),
        Results = [test(M,F,O) || {M,F} <- Tests],
        Duration = erlang:monotonic_time(millisecond)-Start,
        Coverage = [coverage(M,S) || {M,S} <- Modules],
        Passed = length([ok || #{status := pass} <- Results]),
        {Hit,Total} = totals(Coverage), Pct = percent(Hit,Total),
        case Enabled of true -> terminal(Coverage,O); false -> ok end,
        io:format("~n  ~B passed · ~B failed · ~B ms",[Passed,length(Results)-Passed,Duration]),
        case Enabled of true -> io:format(" · ~.1f% coverage~n",[Pct]); false -> io:format("~n") end,
        ok = penlight_results:write(maps:get(json,O),Package,Results,Coverage,Duration,maps:get(min,O),Enabled),
        case maps:get(html,O) of
            none -> ok;
            Path ->
                ok = filelib:ensure_dir(Path),
                ok = penlight_report:write(Path,Package,Results,Coverage,Duration,Enabled),
                io:format("  HTML → ~ts~n~n",[Path])
        end,
        case maps:get(tui,O) of true -> penlight_tui:browse(Coverage); false -> ok end,
        case Passed =:= length(Results) andalso Pct >= maps:get(min,O) of
            true -> nil;
            false ->
                case Pct < maps:get(min,O) of true -> io:format("  Coverage is below the required ~p%.~n",[maps:get(min,O)]); false -> ok end,
                stop_cover(Enabled), erlang:halt(1)
        end
    after stop_cover(Enabled) end.
stop_cover(true) -> cover:stop();
stop_cover(false) -> ok.
sources(Dir) -> lists:sort(filelib:fold_files(Dir,"\\.gleam$",true,fun(F,A)->[F|A] end,[])).
module(Source,Root) ->
    Rel = string:slice(filename:rootname(Source),length(Root)+1),
    list_to_atom(lists:flatten(string:replace(Rel,"/","@",all))).
label(M,F) -> atom_to_list(M) ++ "." ++ atom_to_list(F).
instrument(M,Base) ->
    %% Gleam 1.19 stores abstract forms; older versions store BEAM files.
    Abstract = filename:join([Base,"_gleam_artefacts",atom_to_list(M)++".abstr"]),
    Beam = case file:read_file(Abstract) of
        {ok,Bin} ->
            Forms = binary_to_term(Bin),
            Compiled = compile:forms(Forms,[debug_info,binary,return_errors]),
            Bytes = case Compiled of {ok,M,B} -> B; {ok,M,B,_} -> B; E -> error({compile_failed,M,E}) end,
            Dest = filename:join(["build","penlight",atom_to_list(M)++".beam"]),
            ok = filelib:ensure_dir(Dest), ok = file:write_file(Dest,Bytes), Dest;
        {error,enoent} -> filename:join([Base,"ebin",atom_to_list(M)++".beam"]);
        E -> error({abstract_read_failed,M,E})
    end,
    case cover:compile_beam(Beam) of {ok,M} -> ok; Error -> error({coverage_instrumentation_failed,M,Error}) end.
test(M,F,O) ->
    Start = erlang:monotonic_time(microsecond),
    {Pid,Ref} = spawn_monitor(fun() ->
        Result = try apply(M,F,[]), pass catch C:R:S -> {fail,C,R,S} end,
        exit({penlight_result,Result})
    end),
    Result = receive
        {'DOWN',Ref,process,Pid,{penlight_result,R}} -> R;
        {'DOWN',Ref,process,Pid,R} -> {fail,exit,R,[]}
    after maps:get(timeout,O) ->
        exit(Pid,kill), receive {'DOWN',Ref,process,Pid,_} -> ok end,
        {fail,timeout,maps:get(timeout,O),[]}
    end,
    Ms = (erlang:monotonic_time(microsecond)-Start)/1000,
    {Status,Detail} = case Result of pass -> {pass,<<>>}; {fail,Class,Reason,Stack} -> {fail,penlight_diagnostic:make(Class,Reason,Stack)} end,
    Icon = case Status of pass -> paint("38;5;120","✓",O); fail -> paint("38;5;203","✗",O) end,
    io:format("  ~ts ~ts ~ts~n",[Icon,label(M,F),paint("2",io_lib:format("~.2f ms",[Ms]),O)]),
    case Status of fail -> io:format("~ts~n",[penlight_diagnostic:terminal(Detail,maps:get(color,O))]); _ -> ok end,
    #{name => label(M,F),status => Status,detail => Detail,ms => Ms}.
coverage(M,Source) ->
    {ok,Calls} = cover:analyse(M,calls,line),
    Lines = maps:from_list([{L,N} || {{_,L},N} <- Calls,L > 0]),
    {ok,Text} = file:read_file(Source),
    #{name => Source,lines => Lines,source => Text,hit => length([N || N <- maps:values(Lines),N > 0]),total => map_size(Lines)}.
totals(Cs) -> {lists:sum([maps:get(hit,C) || C <- Cs]),lists:sum([maps:get(total,C) || C <- Cs])}.
percent(_,0) -> 100.0;
percent(H,T) -> H*100/T.
paint(Code,Text,#{color := true}) -> ["\e[",Code,"m",Text,"\e[0m"];
paint(_,Text,_) -> Text.
terminal(Cs,O) ->
    io:format("~n  COVERAGE  ·  executable Gleam lines~n~n"),
    lists:foreach(fun(#{name := N,hit := H,total := T,lines := L}) ->
        P = percent(H,T), Filled = round(P/5),
        Bar = [lists:duplicate(Filled,$█),lists:duplicate(20-Filled,$░)],
        Color = case P of X when X >= 90 -> "38;5;120"; X when X >= 70 -> "38;5;221"; _ -> "38;5;203" end,
        io:format("  ~ts ~5.1f%  ~B/~B  ~ts~n",[paint(Color,Bar,O),P,H,T,N]),
        Missing = lists:sort([Line || {Line,0} <- maps:to_list(L)]),
        case Missing of [] -> ok; _ -> io:format("    uncovered: ~ts~n",[lists:join(", ",[integer_to_list(X)||X<-Missing])]) end
    end,Cs).

%% `gleam run -m dependency` may compile only that dependency on recent Gleam.
build_project() ->
    case os:find_executable("gleam") of
        false -> error(gleam_not_found);
        Exe ->
            Port = open_port({spawn_executable,Exe},[binary,exit_status,stderr_to_stdout,{args,["build","--target","erlang"]}]),
            wait_build(Port)
    end.
wait_build(Port) ->
    receive
        {Port,{data,Data}} -> io:put_chars(Data),wait_build(Port);
        {Port,{exit_status,0}} -> ok;
        {Port,{exit_status,Code}} -> error({project_compilation_failed,Code})
    after 120000 -> port_close(Port), error(project_compilation_timeout)
    end.
load_project(Base) ->
    code:add_patha(filename:absname(filename:join(Base,"ebin"))),
    lists:foreach(fun(Path) ->
        {ok,Bin}=file:read_file(Path),
        case compile:forms(test_locations(binary_to_term(Bin)),[debug_info,binary,return_errors]) of
            {ok,M,Bytes} -> {module,M}=code:load_binary(M,Path,Bytes);
            {ok,M,Bytes,_} -> {module,M}=code:load_binary(M,Path,Bytes);
            E -> error({load_project_failed,Path,E})
        end
    end,filelib:wildcard(filename:join([Base,"_gleam_artefacts","*.abstr"]))).

%% Preserve the original exception and record a Gleam call site even when the
%% compiler would otherwise eliminate the test frame as a tail call.
with_location(Action,Module,Function,File,Line) ->
    try Action() catch Class:Reason:Stack ->
        erlang:raise(Class,Reason,[{Module,Function,0,[{file,File},{line,Line}]}|Stack])
    end.
test_locations(Forms) ->
    Files=[File||{attribute,_,file,{File,_}}<-Forms],
    [Module]=[M||{attribute,_,module,M}<-Forms],
    case [File||File<-Files,lists:prefix("test/",File),filename:extension(File)=:=".gleam"] of
        [File|_] -> [case Form of
            {function,A,F,N,Clauses} -> {function,A,F,N,locate_calls(Clauses,Module,F,File)};
            _ -> Form end||Form<-Forms];
        [] -> Forms
    end.
%% Guard expressions must remain valid Erlang guards; instrument bodies only.
locate_calls({clause,A,Patterns,Guards,Body},M,F,File) ->
    {clause,A,Patterns,Guards,locate_calls(Body,M,F,File)};
locate_calls({call,A,Target,Args},M,F,File) ->
    Call={call,A,locate_calls(Target,M,F,File),locate_calls(Args,M,F,File)},
    Action={'fun',A,{clauses,[{clause,A,[],[],[Call]}]}},
    {call,A,{remote,A,{atom,A,?MODULE},{atom,A,with_location}},
     [Action,{atom,A,M},{atom,A,F},erl_parse:abstract(File),{integer,A,erl_anno:line(A)}]};
locate_calls(T,M,F,File) when is_tuple(T) -> list_to_tuple([locate_calls(X,M,F,File)||X<-tuple_to_list(T)]);
locate_calls(L,M,F,File) when is_list(L) -> [locate_calls(X,M,F,File)||X<-L];
locate_calls(X,_,_,_) -> X.

%% The comparison coordinator runs on Node and invokes each backend once.
compare(O) ->
    case os:find_executable("gleam") of
        false -> error(gleam_not_found);
        Exe ->
            Args=["run","--target","javascript","-m","penlight","--"|init:get_plain_arguments()],
            Port=open_port({spawn_executable,Exe},[binary,exit_status,stderr_to_stdout,{args,Args}]),
            case maps:get(tui,O) of
                true -> spawn(fun()->compare_input(Port) end);
                false -> ok
            end,
            compare_wait(Port)
    end.
compare_wait(Port) ->
    receive
        {Port,{data,Data}} -> io:put_chars(Data),compare_wait(Port);
        {Port,{exit_status,Code}} -> erlang:halt(Code)
    end.

compare_input(Port) ->
    case io:get_line("") of
        eof -> compare_send(Port,"q\nq\n"),ok;
        {error,_} -> compare_send(Port,"q\nq\n"),ok;
        Line -> case compare_send(Port,Line) of true -> compare_input(Port); _ -> ok end
    end.

compare_send(Port,Line) ->
    try port_command(Port,Line) catch error:badarg -> false end.
