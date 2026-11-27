-module(penlight_tui).
-export([browse/1]).
browse(Cs) ->
    io:format("~n  ✦ COVERAGE EXPLORER~n"),
    lists:foreach(fun({C,I})->io:format("  [~B] ~ts~n",[I,maps:get(name,C)]) end,lists:zip(Cs,lists:seq(1,length(Cs)))),
    io:format("  Enter file number, or q to quit. Within a file: n/p pages, m missing only, b back.~n"),
    case io:get_line("  penlight › ") of
        eof -> ok;
        {error,_} -> ok;
        Line -> case string:trim(unicode:characters_to_list(Line)) of
            "q" -> ok;
            Num -> case string:to_integer(Num) of
                {N,[]} when N > 0, N =< length(Cs) -> show(lists:nth(N,Cs),1,false), browse(Cs);
                _ -> browse(Cs)
            end
        end
    end.
show(C,Page,Missing) ->
    Lines=maps:get(lines,C), Text=binary:split(maps:get(source,C),<<"\n">>,[global]),
    Rows=[{N,L}||{L,N}<-lists:zip(Text,lists:seq(1,length(Text))),not Missing orelse maps:get(N,Lines,none)=:=0],
    Pages=max(1,(length(Rows)+23) div 24), P=min(Page,Pages),
    io:format("~n  ━━ ~ts · page ~B/~B · ~ts ━━~n",[maps:get(name,C),P,Pages,case Missing of true -> "uncovered"; false -> "all lines" end]),
    lists:foreach(fun({N,L})->
        Count=maps:get(N,Lines,none), Marker=case Count of none -> "·"; 0 -> "✗"; _ -> "✓" end,
        Hits=case Count of none -> "—"; _ -> integer_to_list(Count) end,
        io:format("  ~ts ~4B ~6ts │ ~ts~n",[Marker,N,Hits,L])
    end,lists:sublist(Rows,(P-1)*24+1,24)),
    case io:get_line("  [n]ext [p]rev [m]issing [b]ack › ") of
        eof -> ok; {error,_} -> ok;
        Input -> case string:trim(unicode:characters_to_list(Input)) of
            "n" -> show(C,min(P+1,Pages),Missing);
            "p" -> show(C,max(1,P-1),Missing);
            "m" -> show(C,1,not Missing);
            "b" -> ok;
            "q" -> ok;
            _ -> show(C,P,Missing)
        end
    end.
