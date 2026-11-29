%% Platform I/O only. Gleam owns all policy and rendering.
-module(penlight_runtime).
-export([now/0,args/0,color/0,read/1,write/2,exists/1,basename/1,exit_code/1,input/1,temporary/0,remove/1,assets/1,command/2]).
args() -> [unicode:characters_to_binary(A)||A<-init:get_plain_arguments()].
color() -> os:getenv("NO_COLOR") =:= false.
read(P) -> result(file:read_file(P)).
write(P,S) -> case filelib:ensure_dir(P) of ok -> result(file:write_file(P,S)); E -> result(E) end.
result(ok) -> {ok,nil};
result({ok,V}) -> {ok,V};
result({error,E}) -> {error,unicode:characters_to_binary(file:format_error(E))}.
exists(P) -> filelib:is_file(P).
basename(P) -> filename:basename(P).
exit_code(0) -> nil;
exit_code(C) -> erlang:halt(C).
input(P) -> case io:get_line(P) of eof -> <<"q">>; {error,_} -> <<"q">>; L -> string:trim(unicode:characters_to_binary(L)) end.
temporary() ->
    Root=case os:getenv("TMPDIR") of false -> "/tmp"; X -> X end,
    P=filename:join(Root,"penlight-compare-"++os:getpid()++"-"++integer_to_list(erlang:unique_integer([positive]))),
    ok=file:make_dir(P),unicode:characters_to_binary(P).
remove(P) -> case filelib:is_dir(P) of true -> file:del_dir_r(P); false -> file:delete(P) end,nil.
assets(P) -> penlight_static_assets:write(P).
command(Args,Done) ->
    case os:find_executable("gleam") of
        false -> Done(2,<<"gleam not found">>);
        Exe -> Port=open_port({spawn_executable,Exe},[binary,exit_status,stderr_to_stdout,{args,[unicode:characters_to_list(A)||A<-Args]}]),wait(Port,<<>>,Done)
    end.
wait(Port,Log,Done) -> receive
    {Port,{data,B}} -> io:put_chars(B), Full = <<Log/binary,B/binary>>, Keep = case byte_size(Full)>65536 of true -> binary:part(Full,byte_size(Full)-65536,65536); false -> Full end, wait(Port,Keep,Done);
    {Port,{exit_status,C}} -> Done(C,Log)
end.

now() -> erlang:monotonic_time(microsecond)/1000.
