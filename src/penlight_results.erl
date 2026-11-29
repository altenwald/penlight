-module(penlight_results).
-export([write/7]).
write(none,_,_,_,_,_,_) -> ok;
write(Path,Package,Tests,Coverage,Duration,Threshold,Enabled) ->
    Data=#{schema=>2,target=><<"erlang">>,package=>unicode:characters_to_binary(Package),duration=>Duration,coverageEnabled=>Enabled,minCoverage=>case Enabled of true -> Threshold; false -> null end,
      tests=>[T#{name=>unicode:characters_to_binary(maps:get(name,T)),detail=>detail(maps:get(detail,T))}||T<-Tests],
      coverage=>[#{source=>unicode:characters_to_binary(maps:get(name,C)),text=>maps:get(source,C),
        lines=>maps:from_list([{integer_to_binary(L),N}||{L,N}<-maps:to_list(maps:get(lines,C))])}||C<-Coverage]},
    ok=filelib:ensure_dir(Path),file:write_file(Path,json:encode(Data)).
detail(<<>>) -> null;
detail(D) -> case D of #{file:=F} -> D#{file=>unicode:characters_to_binary(F)}; _ -> D end.
