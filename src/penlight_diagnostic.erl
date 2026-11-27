-module(penlight_diagnostic).
-export([make/3,terminal/2]).
make(Class,Reason,Stack) ->
    Location=location(Reason,Stack),
    Base=case Reason of
        #{penlight_assertion:=true,message:=Msg,expected:=E,actual:=A} -> #{message=>Msg,expected=>E,actual=>A};
        #{gleam_error:=_,message:=Msg} -> #{message=>Msg};
        _ when Class=:=timeout -> #{message=>unicode:characters_to_binary(io_lib:format("Test timed out after ~p ms",[Reason]))};
        _ -> #{message=>unicode:characters_to_binary(io_lib:format("~ts: ~ts",[atom_to_list(Class),inspect(Reason)]))}
    end,
    maps:merge(Base,Location).
location(Reason,Stack) ->
    TestFrames=[{File,Line}||{_,_,_,Info}<-Stack,
        File<-[proplists:get_value(file,Info,"")],Line<-[proplists:get_value(line,Info,0)],
        lists:prefix("test/",File),filename:extension(File)=:=".gleam",Line>0],
    case TestFrames of
        [{File,Line}|_] -> source(File,Line);
        [] -> case Reason of
            #{file:=File,line:=Line} when is_integer(Line),Line>0 -> source(unicode:characters_to_list(File),Line);
            _ -> #{}
        end
    end.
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
    Values=case D of #{expected:=E,actual:=A} ->
        ["    ",paint("32;1","expected:",Color)," ",E,"\n    ",paint("31;1","  actual:",Color)," ",A,"\n"];
        _ -> [] end,
    [Location,"    ",maps:get(message,D),"\n",Values].
paint(Code,Text,true) -> ["\e[",Code,"m",Text,"\e[0m"];
paint(_,Text,false) -> Text.
