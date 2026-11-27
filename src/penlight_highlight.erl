-module(penlight_highlight).
-export([lines/1]).

%% Tokenise the complete source so multiline strings keep their lexical context.
%% Every token is escaped before markup is added; each line has balanced spans.
lines(Text) ->
    Pattern = <<"//[^\\n]*|\"(?:\\\\.|[^\"\\\\])*\"|@[a-z_]+|\\b(?:as|assert|case|const|echo|fn|if|import|let|opaque|panic|pub|todo|type|use)\\b|\\b(?:0[xX][0-9a-fA-F_]+|0[bB][01_]+|0[oO][0-7_]+|[0-9][0-9_]*(?:\\.[0-9_]+)?(?:[eE][+-]?[0-9_]+)?)\\b|\\b[A-Z][A-Za-z0-9_]*\\b|\\b[a-z_][a-z0-9_]*(?=\\s*\\()">>,
    Matches = case re:run(Text,Pattern,[global,unicode,{capture,first,index}]) of nomatch -> []; {match,M} -> M end,
    Markup=unicode:characters_to_binary(render(Text,Matches,0)),
    binary:split(Markup,<<"\n">>,[global]).
render(Text,[],Offset) -> escape(binary:part(Text,Offset,byte_size(Text)-Offset));
render(Text,[[{At,Length}]|Rest],Offset) ->
    Token=binary:part(Text,At,Length),
    Class=class(Token),
    Open=["<span class='syn-",Class,"'>"],
    Pieces=binary:split(Token,<<"\n">>,[global]),
    [escape(binary:part(Text,Offset,At-Offset)),
     lists:join("\n",[[Open,escape(P),"</span>"]||P<-Pieces]),
     render(Text,Rest,At+Length)].
class(<<"//",_/binary>>) -> "comment";
class(<<$",_/binary>>) -> "string";
class(<<$@,_/binary>>) -> "attribute";
class(<<C,_/binary>>) when C >= $0,C =< $9 -> "number";
class(<<C,_/binary>>) when C >= $A,C =< $Z -> "type";
class(Token) ->
    case lists:member(Token,[<<"as">>,<<"assert">>,<<"case">>,<<"const">>,<<"echo">>,<<"fn">>,<<"if">>,<<"import">>,<<"let">>,<<"opaque">>,<<"panic">>,<<"pub">>,<<"todo">>,<<"type">>,<<"use">>]) of true -> "keyword"; false -> "function" end.
escape(Bin) ->
    lists:foldl(fun({A,R},V)->binary:replace(V,A,R,[global]) end,Bin,[{<<"&">>,<<"&amp;">>},{<<"<">>,<<"&lt;">>},{<<">">>,<<"&gt;">>},{<<"\"">>,<<"&quot;">>},{<<"'">>,<<"&#39;">>}]).
