%% Native environment boundary and observable sink. Algorithms live in Gleam.
-module(penlight_benchmark).
-export([consume/1,available/0,metadata/0,timestamp/0,save_new/2]).
consume(V) -> put(penlight_benchmark_last_result,V),nil.
available() -> whereis(cover_server)=:=undefined.
timestamp() -> list_to_binary(calendar:system_time_to_rfc3339(erlang:system_time(millisecond),[{unit,millisecond},{offset,"Z"}])).
metadata() ->
 [{<<"target">>,<<"erlang">>},{<<"runtime">>,text(erlang:system_info(otp_release))},{<<"engine">>,text(erlang:system_info(version))},{<<"compiler">>,string:trim(text(os:cmd("gleam --version")))},{<<"logical_cpus">>,text(erlang:system_info(logical_processors_available))},{<<"schedulers">>,text(erlang:system_info(schedulers_online))},
  {<<"os">>,text(os:type())},{<<"os_release">>,text(os:version())},{<<"arch">>,text(erlang:system_info(system_architecture))},
  {<<"cpu">>,cpu()},{<<"clock">>,<<"erlang:monotonic_time(microsecond)">>},{<<"process_model">>,<<"single process; sequential cases">>}].
text(V) when is_list(V) -> unicode:characters_to_binary(V);
text(V) -> unicode:characters_to_binary(io_lib:format("~p",[V])).
cpu() -> case os:type() of
 {unix,darwin} -> string:trim(text(os:cmd("sysctl -n machdep.cpu.brand_string")));
 {unix,linux} -> case file:read_file("/proc/cpuinfo") of {ok,B} -> case re:run(B,<<"(?m)^model name\\s*:\\s*(.+)$">>,[{capture,[1],binary}]) of {match,[Name]} -> Name; _ -> <<"unknown">> end; _ -> <<"unknown">> end;
 _ -> <<"unknown">> end.
save_new(Path,Contents) ->
 case filelib:ensure_dir(Path) of
  ok -> case file:open(Path,[write,binary,exclusive]) of
   {ok,F} -> R=file:write(F,Contents), C=file:close(F),case {R,C} of {ok,ok} -> {ok,nil}; _ -> file:delete(Path),{error,<<"Cannot write benchmark result">>} end;
   {error,E} -> {error,text(file:format_error(E))}
  end;
  {error,E} -> {error,text(file:format_error(E))}
 end.
