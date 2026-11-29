-module(penlight_config).
-export([options/1]).
options(Args) ->
    case lists:member("--help",Args) of
        true -> help;
        false ->
            Defaults=#{coverage=>false,filter=>"",timeout=>5000,min=>0,html=>none,json=>none,
                color=>os:getenv("NO_COLOR")=:=false,tui=>false,compare=>false},
            {File,Explicit}=config_path(Args,"penlight.json",false),
            O=flags(Args,load(File,Explicit,Defaults)),
            case not maps:get(coverage,O) andalso (maps:get(min,O)>0 orelse maps:get(tui,O)) of
                true -> error({coverage_required,"--min-coverage and --tui require --coverage; use --min-coverage 0 / --no-tui to override config"});
                false -> O
            end
    end.
config_path([],File,Explicit) -> {File,Explicit};
config_path(["--config",V|T],_,_) when V=/="" -> config_path(T,V,true);
config_path(["--config"|_],_,_) -> error(missing_config_path);
config_path(["--no-config"|T],_,_) -> config_path(T,none,false);
config_path([K,_|T],F,E) when K=:="--filter"; K=:="--timeout"; K=:="--min-coverage"; K=:="--html"; K=:="--json" -> config_path(T,F,E);
config_path([_|T],F,E) -> config_path(T,F,E).
load(none,_,O) -> O;
load(File,Explicit,O) ->
    case file:read_file(File) of
        {error,enoent} when not Explicit -> O;
        {error,E} -> error({config_read_failed,File,E});
        {ok,Bin} ->
            Data=try json:decode(Bin) catch _:_ -> error({invalid_config_json,File}) end,
            case is_map(Data) of
                true -> maps:fold(fun(K,V,Acc)->set(K,V,Acc) end,O,Data);
                false -> error(config_must_be_object)
            end
    end.
set(K,V,O) when K=:= <<"coverage">>; K=:= <<"color">>; K=:= <<"tui">>; K=:= <<"compare">> ->
    case is_boolean(V) of true -> O#{(key(K))=>V}; false -> error({invalid_config_option,K}) end;
set(<<"filter">>,V,O) when is_binary(V) -> O#{filter=>unicode:characters_to_list(V)};
set(K,null,O) when K=:= <<"html">>; K=:= <<"json">> -> O#{(key(K))=>none};
set(K,V,O) when (K=:= <<"html">> orelse K=:= <<"json">>),is_binary(V),byte_size(V)>0 -> O#{(key(K))=>unicode:characters_to_list(V)};
set(<<"timeout">>,V,O) when is_number(V),V>0,V=<9007199254740991,trunc(V)==V -> O#{timeout=>trunc(V)};
set(<<"min_coverage">>,V,O) when is_number(V),V>=0,V=<100 -> O#{min=>V};
set(K,_,_) -> error({invalid_config_option,K}).
key(<<"coverage">>) -> coverage;
key(<<"color">>) -> color;
key(<<"tui">>) -> tui;
key(<<"compare">>) -> compare;
key(<<"html">>) -> html;
key(<<"json">>) -> json.
flags([],O) -> O;
flags(["--"|T],O) -> flags(T,O);
flags(["--config",_|T],O) -> flags(T,O);
flags(["--no-config"|T],O) -> flags(T,O);
flags(["--coverage"|T],O) -> flags(T,O#{coverage=>true});
flags(["--no-coverage"|T],O) -> flags(T,O#{coverage=>false});
flags(["--compare"|T],O) -> flags(T,O#{compare=>true});
flags(["--no-compare"|T],O) -> flags(T,O#{compare=>false});
flags(["--tui"|T],O) -> flags(T,O#{tui=>true});
flags(["--no-tui"|T],O) -> flags(T,O#{tui=>false});
flags(["--color"|T],O) -> flags(T,O#{color=>true});
flags(["--no-color"|T],O) -> flags(T,O#{color=>false});
flags(["--no-html"|T],O) -> flags(T,O#{html=>none});
flags(["--no-json"|T],O) -> flags(T,O#{json=>none});
flags([K,V|T],O) when K=:="--filter"; K=:="--html"; K=:="--json"; K=:="--timeout"; K=:="--min-coverage" ->
    case lists:prefix("--",V) of true -> error({missing_option_value,K}); false -> ok end,
    Key=unicode:characters_to_binary(string:replace(string:slice(K,2),"-","_",all)),
    Value=case K of
        N when N=:="--timeout"; N=:="--min-coverage" ->
            try json:decode(unicode:characters_to_binary(V)) catch _:_ -> error({invalid_option_value,K}) end;
        _ -> unicode:characters_to_binary(V)
    end,
    flags(T,set(Key,Value,O));
flags([K|_],_) -> error({invalid_option,K}).
