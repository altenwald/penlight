-module(penlight_diagnostic).
-export([make/3,terminal/2]).
make(Class,Reason,Stack) ->
    Base=case Reason of
        #{gleam_error:=Kind,message:=Msg} -> maps:merge(#{message=>Msg},assertion(Kind,Reason));
        _ when Class=:=timeout -> #{message=>unicode:characters_to_binary(io_lib:format("Test timed out after ~p ms",[Reason]))};
        _ -> #{message=>unicode:characters_to_binary(io_lib:format("~ts: ~ts",[atom_to_list(Class),inspect(Reason)]))}
    end,
    maps:merge(Base,location(Reason,Stack)).
assertion(assert,R) ->
    Values=case R of
        #{kind:=binary_operator,left:=L,right:=V} -> [value(<<"left">>,maps:get(value,L)),value(<<"right">>,maps:get(value,V))];
        #{kind:=function_call,arguments:=Args} -> [value(<<"argument ",(integer_to_binary(I))/binary>>,maps:get(value,A)) || {I,A}<-lists:enumerate(0,Args)];
        #{expression:=#{value:=V}} -> [value(<<"value">>,V)];
        _ -> []
    end,
    Base=#{kind=><<"assert">>,values=>Values},
    case R of #{operator:=Op} -> Base#{operator=>atom_to_binary(Op)}; _ -> Base end;
assertion(let_assert,R) -> #{kind=><<"let_assert">>,values=>[value(<<"unmatched">>,maps:get(value,R))]};
assertion(_,_) -> #{}.
value(Label,Value) -> #{label=>Label,value=>unicode:characters_to_binary(inspect(Value))}.
%% Compiler locations describe the assertion itself, even inside a helper.
location(#{file:=File,line:=Line}=R,_) when is_integer(Line),Line>0 ->
    Path=unicode:characters_to_list(File),
    Base=source(Path,Line),
    case {R,file:read_file(Path)} of
        {#{start:=Start,'end':=End},{ok,Bin}} when is_integer(Start),is_integer(End),Start>=0,End>=Start,End=<byte_size(Bin) ->
            Base#{snippet=>binary:part(Bin,Start,End-Start)};
        _ -> Base
    end;
location(_,Stack) ->
    Frames=[{File,Line}||{_,_,_,Info}<-Stack,
        File<-[proplists:get_value(file,Info,"")],Line<-[proplists:get_value(line,Info,0)],
        lists:prefix("test/",File),filename:extension(File)=:=".gleam",Line>0],
    case Frames of [{File,Line}|_] -> source(File,Line); [] -> #{} end.
source(File,Line) ->
    Snippet=case file:read_file(File) of
        {ok,Bin} -> Lines=binary:split(Bin,<<"\n">>,[global]),case length(Lines)>=Line of true -> lists:nth(Line,Lines); false -> <<>> end;
        _ -> <<>> end,
    #{file=>File,line=>Line,snippet=>Snippet}.
inspect(Value) -> try gleam@string:inspect(Value) catch _:_ -> io_lib:format("~tp",[Value]) end.
terminal(D,Color) ->
    Location=case D of #{file:=File,line:=Line,snippet:=Snippet} ->
        ["    ",File,":",integer_to_list(Line),"\n    ",integer_to_list(Line)," │ ",Snippet,"\n"];
        _ -> [] end,
    Values=[["    ",paint("36;1",[Label,":"],Color)," ",V,"\n"] || #{label:=Label,value:=V}<-maps:get(values,D,[])],
    [Location,"    ",maps:get(message,D),"\n",Values].
paint(Code,Text,true) -> ["\e[",Code,"m",Text,"\e[0m"];
paint(_,Text,_) -> Text.
