-module(penlight_testing).
-export([capture/1]).
capture(Action) ->
    try {ok,Action()} catch
        _:#{message:=Message} when is_binary(Message) -> {error,Message};
        Class:Reason -> {error,unicode:characters_to_binary(io_lib:format("~tp: ~tp",[Class,Reason]))}
    end.
