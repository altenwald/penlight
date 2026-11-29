%% OTP-specific loading, abstract forms, process isolation and cover instrumentation.
-module(penlight_ffi).
-export([prepare/5,run_test/5,finish/1,close/1,with_location/5]).
prepare(PackageBin,Enabled,_DiscoveryTimeout,Ready,Failed) ->
 try
    Package=unicode:characters_to_list(PackageBin),
    Base = filename:join(["build","dev","erlang",Package]),
    build_project(),
    load_project(Base),
    TestSources = sources("test"),
    Tests0 = lists:flatmap(fun(S) ->
        M = module(S,"test"), {module,M} = code:ensure_loaded(M),
        [{M,F} || {F,0} <- M:module_info(exports)]
    end, TestSources),

    case Enabled of true -> case cover:start() of {ok,_} -> ok; {error,{already_started,_}} -> error(cover_already_running) end; false -> ok end,
    Modules=case Enabled of true -> [{module(S,"src"),S} || S<-sources("src")]; false -> [] end,
    Session=#{enabled=>Enabled,modules=>Modules},
    try
      lists:foreach(fun({M,_})->instrument(M,Base) end,Modules),
      Tests=[#{module=>atom_to_binary(M),function=>atom_to_binary(F),name=>unicode:characters_to_binary(label(M,F))} || {M,F}<-Tests0],
      Ready(Session,iolist_to_binary(json:encode(Tests)))
    catch C:R:S -> close(Session),erlang:raise(C,R,S) end
 catch Class:Reason:Stack -> Failed(error_text(Class,Reason,Stack)) end.
run_test(_Session,Descriptor,Timeout,Done,Failed) ->
 try
   T=json:decode(Descriptor),M=binary_to_existing_atom(maps:get(<<"module">>,T)),F=binary_to_existing_atom(maps:get(<<"function">>,T)),
   Done(iolist_to_binary(json:encode(test(M,F,#{timeout=>Timeout}))))
 catch C:R:S -> Failed(error_text(C,R,S)) end.
finish(#{modules:=Modules}) ->
 try {ok,iolist_to_binary(json:encode([coverage(M,S)||{M,S}<-Modules]))}
 catch C:R:S -> {error,error_text(C,R,S)} end.
close(#{enabled:=true,modules:=Modules}) ->
    case lists:keymember(penlight@internal@runner,1,Modules) of
        true ->
            %% Self-coverage: cover:stop/0 purges instrumented code, including
            %% the active Gleam continuation. Wait for its process to exit so
            %% cleanup cannot kill the runner while it is writing the report.
            Owner=self(),spawn(fun()->Ref=monitor(process,Owner),receive {'DOWN',Ref,process,Owner,_}->stop_cover(true) end end),nil;
        false -> stop_cover(true),nil
    end;
close(#{enabled:=false}) -> nil.
error_text(C,R,S) -> unicode:characters_to_binary(io_lib:format("~tp:~tp~n~tp",[C,R,S])).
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
    Normal = case Detail of <<>> -> null; #{file:=File} -> Detail#{file=>unicode:characters_to_binary(File)}; _ -> Detail end,
    #{name => unicode:characters_to_binary(label(M,F)),status => Status,detail => Normal,ms => Ms}.

coverage(M,Source) ->
    {ok,Calls} = cover:analyse(M,calls,line),
    Lines = maps:from_list([{L,N} || {{_,L},N} <- Calls,L > 0]),
    {ok,Text} = file:read_file(Source),
    #{source => unicode:characters_to_binary(Source),text => Text,lines => maps:from_list([{integer_to_binary(L),N} || {L,N} <- maps:to_list(Lines)])}.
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
