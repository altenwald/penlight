-module(penlight_report).
-export([write/6]).

%% Each module is a separate document. Assets are shared, tests paginated.
write(Path,Package,Tests,Coverage,Duration,Enabled) ->
    AssetName = filename:basename(Path) ++ "_files",
    Dir = filename:join(filename:dirname(Path),AssetName),
    ok = filelib:ensure_dir(filename:join(Dir,"report.css")),
    ok = write_text(filename:join(Dir,"report.css"),[penlight_report_fonts:css(),css()]),
    ok = write_text(filename:join(Dir,"report.js"),script()),
    lists:foreach(fun({Name,Bytes})->ok=file:write_file(filename:join(Dir,Name),Bytes) end,penlight_report_fonts:assets() ++ penlight_brand:assets()),
    Overview = "../" ++ uri_string:quote(filename:basename(Path)),
    PageTests = chunks(Tests,100),
    lists:foreach(fun({Chunk,I})->
        Body = ["<h1>Tests</h1><p>",esc(Package)," · ",integer_to_list(length(Tests))," tests</p>",pagination(I,length(PageTests)),test_list(Chunk),pagination(I,length(PageTests))],
        ok=write_text(filename:join(Dir,test_path(I)),page(Package,"Tests",Overview,"",[],Body,Enabled))
    end,numbered(PageTests)),
    lists:foreach(fun({C,I})->
        Name=maps:get(name,C),
        Previous=case I of 1 -> []; _ -> ["<a href='",module_path(I-1),"'>← Previous module</a>"] end,
        Next=case I of N when N =:= length(Coverage) -> []; _ -> ["<a href='",module_path(I+1),"'>Next module →</a>"] end,
        Body=["<h1>",binary:replace(esc(Name),<<"/">>,<<"/<wbr>">>,[global]),"</h1><p><a href='",esc(Overview),"#modules'>All modules</a></p>",
          "<div class='section-heading'><h2>Source coverage</h2><label><input id='misses' type='checkbox'> Uncovered lines only</label></div>",legend(),source(C,I),
          "<nav class='pager' aria-label='Adjacent modules'>",Previous,Next,"</nav><p class='report-note'>Counts show executions per line. Branch coverage is not measured.</p>"],
        ok=write_text(filename:join(Dir,module_path(I)),page(Package,Name,Overview,"",["<h2>Current module</h2><a class='file-link' href='#file-",integer_to_list(I),"'>",esc(filename:rootname(string:slice(Name,4))),"</a>"],Body,Enabled))
    end,numbered(Coverage)),
    Prefix=uri_string:quote(AssetName)++"/",
    Passed=length([ok||#{status:=pass}<-Tests]),
    Hit=lists:sum([maps:get(hit,C)||C<-Coverage]), Total=lists:sum([maps:get(total,C)||C<-Coverage]),
    CoverageBody=["<h1>",esc(Package),"</h1><p>Test results and source coverage.</p><h2>Overview</h2><div class='table-wrap'><table class='overview'><thead><tr><th scope='col'>Coverage</th><th scope='col'>Passed</th><th scope='col'>Failed</th><th scope='col'>Time</th></tr></thead><tbody><tr><td><strong>",pct(Hit,Total),"%</strong><span class='subtext'>",integer_to_list(Hit)," / ",integer_to_list(Total)," lines</span></td><td>",integer_to_list(Passed),"</td><td>",integer_to_list(length(Tests)-Passed),"</td><td>",integer_to_list(Duration)," ms</td></tr></tbody></table></div>",
    "<p><a href='",Prefix,"tests-1.html'>View test results →</a></p><h2 id='modules'>Modules</h2><p>",integer_to_list(length(Coverage))," source files. Select a module to inspect its coverage.</p>",
    "<div class='table-wrap'><table class='module-table'><thead><tr><th scope='col'>Module</th><th scope='col'>Coverage</th><th scope='col'>Lines</th><th scope='col'>Missing</th></tr></thead><tbody>",
    [["<tr class='module-row' data-name='",esc(maps:get(name,C)),"'><td><a href='",Prefix,module_path(I),"'><code>",esc(maps:get(name,C)),"</code></a></td><td>",pct(maps:get(hit,C),maps:get(total,C)),"%</td><td>",integer_to_list(maps:get(total,C)),"</td><td>",integer_to_list(maps:get(total,C)-maps:get(hit,C)),"</td></tr>"]||{C,I}<-numbered(Coverage)],
    "</tbody></table></div><p id='no-results' hidden>No matching modules.</p><p class='report-note'>Line coverage, measured with Erlang/OTP. Source files are loaded individually.</p>"],
    Body=case Enabled of
      true -> CoverageBody;
      false -> ["<h1>",esc(Package),"</h1><h2>Test results</h2><p>",integer_to_list(Passed)," passed · ",integer_to_list(length(Tests)-Passed)," failed · ",integer_to_list(Duration)," ms</p><p><a href='",Prefix,"tests-1.html'>View test results →</a></p><h2 id='modules'>Coverage disabled</h2><p>Run with --coverage to measure source coverage.</p>"]
    end,
    write_text(Path,page(Package,"Overview",uri_string:quote(filename:basename(Path)),Prefix,[],Body,Enabled)).

write_text(Path,Content) -> file:write_file(Path,unicode:characters_to_binary(Content)).
module_path(I) -> "module-"++integer_to_list(I)++".html".
test_path(I) -> "tests-"++integer_to_list(I)++".html".
chunks([],_) -> [];
chunks(L,N) -> {Head,Tail}=lists:split(min(N,length(L)),L),[Head|chunks(Tail,N)].
pagination(I,Total) ->
    ["<nav class='pager' aria-label='Test result pages'>",case I of 1 -> "<span></span>"; _ -> ["<a href='",test_path(I-1),"'>← Previous</a>"] end,
     "<span>Page ",integer_to_list(I)," of ",integer_to_list(Total),"</span>",
     case I of Total -> "<span></span>"; _ -> ["<a href='",test_path(I+1),"'>Next →</a>"] end,"</nav>"].
test_list(Tests) ->
    ["<div class='test-list'>",[test_row(T)||T<-Tests],"</div>"].
test_row(#{status := pass}=T) ->
    ["<div class='test pass'><div class='test-row'>",test_label(T),"</div></div>"];
test_row(#{status := fail}=T) ->
    ["<details class='test fail' open><summary>",test_label(T),"</summary>",diagnostic(maps:get(detail,T)),"</details>"].
diagnostic(D) ->
    ["<div class='diagnostic'>",case D of
      #{file:=File,line:=Line,snippet:=Snippet} -> ["<p class='failure-location'><code>",esc(File),":",integer_to_list(Line),"</code></p><pre class='failure-source'><span class='failure-line'>",integer_to_list(Line)," │ </span>",penlight_highlight:lines(Snippet),"</pre>"];
      _ -> [] end,
     "<p class='failure-message'>",esc(maps:get(message,D)),"</p>",
     "<dl class='comparison'>",[["<div class='assertion-value'><dt>",esc(Label),"</dt><dd><pre>",esc(V),"</pre></dd></div>"] || #{label:=Label,value:=V}<-maps:get(values,D,[])],"</dl></div>"].

test_label(T) ->
    ["<span class='test-status'>",atom_to_list(maps:get(status,T)),"</span><code>",esc(maps:get(name,T)),"</code><time>",io_lib:format("~.2f",[maps:get(ms,T)])," ms</time>"].

legend() -> "<p class='legend'><span class='key hit'>Executed</span><span class='key miss'>Not executed</span><span class='key neutral-key'>Non-executable</span></p>".
page(Package,Title,Overview,Prefix,Nav,Body,Enabled) ->
    ["<!doctype html><html lang='en'><head><meta charset='utf-8'><meta name='viewport' content='width=device-width,initial-scale=1'><title>",esc(Title)," · ",esc(Package)," · Penlight</title><link rel='stylesheet' href='",Prefix,"report.css'><script defer src='",Prefix,"report.js'></script></head><body>",
    "<a class='skip' href='#top'>Skip to report</a><header class='topbar'><a class='brand' aria-label='Penlight overview' href='",esc(Overview),"'><img src='",Prefix,"logo-header.png' alt='' width='112' height='48'><span class='brand-name'>penlight</span></a><span class='report-kind'>tests</span>",
    case Enabled andalso Prefix =/= "" of false -> []; true -> "<label class='search-label' for='search'>Filter source files</label><input id='search' placeholder='Search modules' type='search' autocomplete='off'>" end,
    "<button id='menu' aria-expanded='false' aria-controls='sidebar'>Menu</button></header><aside id='sidebar'><nav aria-label='Report navigation'><h2>Report</h2><a href='",esc(Overview),"'>Overview</a><a href='",Prefix,"tests-1.html'>Tests</a><a href='",esc(Overview),"#modules'>Modules</a>",Nav,"</nav><footer>Generated by <a href='https://github.com/altenwald/penlight'>Penlight</a><br>Erlang / OTP test report</footer></aside><main id='top'>",Body,"</main></body></html>"].
script() -> "
const search=document.querySelector('#search');
if(search) search.addEventListener('input',()=>{const q=search.value.toLowerCase();const rows=[...document.querySelectorAll('.module-row')];rows.forEach(r=>r.hidden=!r.dataset.name.toLowerCase().includes(q));document.querySelector('#no-results').hidden=rows.some(r=>!r.hidden);});
const misses=document.querySelector('#misses');if(misses) misses.addEventListener('change',e=>document.body.classList.toggle('misses',e.target.checked));
const menu=document.querySelector('#menu');menu.addEventListener('click',()=>{const open=menu.getAttribute('aria-expanded')!=='true';menu.setAttribute('aria-expanded',String(open));document.body.classList.toggle('menu-open',open);});
document.querySelectorAll('#sidebar a').forEach(a=>a.addEventListener('click',()=>{document.body.classList.remove('menu-open');menu.setAttribute('aria-expanded','false');}));
".
numbered(L) -> lists:zip(L,lists:seq(1,length(L))).
pct(_,0) -> "100.0";
pct(H,T) -> lists:flatten(io_lib:format("~.1f",[H*100/T])).
esc(S) ->
    B = unicode:characters_to_binary(S),
    lists:foldl(fun({A,R},V)->binary:replace(V,A,R,[global]) end,B,[{<<"&">>,<<"&amp;">>},{<<"<">>,<<"&lt;">>},{<<">">>,<<"&gt;">>},{<<"\"">>,<<"&quot;">>},{<<"'">>,<<"&#39;">>}]).
source(#{name := Name,source := Text,lines := Lines,hit := H,total := T},I) ->
    ["<section class='source panel' id='file-",integer_to_list(I),"' data-name='",esc(Name),"'><div class='source-title'><h3>",esc(Name),"</h3><span>",pct(H,T),"% · ",integer_to_list(H),"/",integer_to_list(T)," lines</span></div><div class='code' role='region' aria-label='Source coverage' tabindex='0'>",
     [begin
        Count = maps:get(N,Lines,none),
        {Class,Badge} = case Count of none -> {"neutral","·"}; 0 -> {"uncovered","0"}; _ -> {"covered",integer_to_list(Count)} end,
        ["<div class='line ",Class,"'><a class='lineno' id='L",integer_to_list(I),"-",integer_to_list(N),"' href='#L",integer_to_list(I),"-",integer_to_list(N),"'>",integer_to_list(N),"</a><span class='count'>",Badge,"</span><code>",Line,"</code></div>"]
      end||{Line,N}<-numbered(penlight_highlight:lines(Text))],"</div></section>"].
css() -> "
:root{color-scheme:light;--pink:#ffaff3;--link:#b00096;--text:#24242b;--muted:#65656d;--rule:#e2e2e8;--code:#f5f5f7;--green:#276539;--red:#a52a3a}
*{box-sizing:border-box}html{scroll-padding-top:86px}body{margin:0;background:#fff;color:var(--text);font:17px/1.5 Karla,-apple-system,BlinkMacSystemFont,'Segoe UI',sans-serif}a{color:var(--link);text-decoration:none}a:hover{text-decoration:underline}.topbar{height:60px;background:var(--pink);display:flex;align-items:center;gap:20px;padding:0 24px;position:fixed;inset:0 0 auto;z-index:10}.brand{display:flex;align-items:center;gap:8px;flex-shrink:0;font-size:26px;font-weight:700;color:#17131b}.brand img{display:block;width:112px;height:48px;object-fit:contain}.report-kind{font-size:14px;color:#43303e;width:73px}.topbar input{font:16px Karla,sans-serif;border:0;background:#fff;padding:8px 13px;height:36px;width:min(724px,calc(100% - 270px));border-radius:0}.search-label{position:absolute;width:1px;height:1px;overflow:hidden;clip-path:inset(50%)}#menu{display:none}aside{position:fixed;top:60px;bottom:0;left:0;width:240px;padding:20px 24px;overflow:auto;background:white}aside h2{font-size:24px;margin:0 0 10px}aside h2:not(:first-child){margin-top:22px}nav>a{display:block;font-size:16px;line-height:1.5;margin:3px 0}.file-link{overflow-wrap:anywhere}.file-link span{display:block;color:var(--muted);font-size:13px;margin-bottom:9px}footer{font-size:13px;line-height:1.6;color:var(--muted);margin-top:32px}.module-table td:first-child{overflow-wrap:anywhere}.module-table td:not(:first-child){white-space:nowrap}.module-table code{font-size:16px}.pager{display:flex;justify-content:space-between;gap:20px;margin:22px 0}.syn-keyword{color:#a626a4}.syn-type{color:#986801}.syn-function{color:#4078f2}.syn-string{color:#398442}.syn-number{color:#986801}.syn-comment{color:#72747d;font-style:italic}.syn-attribute{color:#a626a4}main{margin:60px 0 0 240px;padding:44px 24px 72px;max-width:960px}h1{overflow-wrap:anywhere;font-size:34px;line-height:1.2;margin:3px 0 20px;font-weight:700}h2{font-size:25px;line-height:1.3;margin:30px 0 18px}p{margin:16px 0 22px}code,pre{font-family:'Ubuntu Mono',ui-monospace,monospace}table{border-collapse:collapse;width:100%;font-size:16px}th{text-align:left;background:#f5f5f7;font-weight:700}th,td{padding:10px 16px;border-bottom:1px solid var(--rule);vertical-align:top}td strong{font-size:18px}td .subtext{display:block;color:var(--muted);font-size:14px;margin-top:2px}.table-wrap{overflow:auto}.heading-count{font-size:16px;font-weight:400;color:var(--muted);margin-left:6px}.test-list{border-top:1px solid var(--rule)}.test{border-bottom:1px solid var(--rule)}.test summary,.test-row{display:flex;align-items:baseline;gap:12px;padding:9px 0;list-style:none}.test summary{cursor:pointer}.test-row{padding-left:19px}.test summary::-webkit-details-marker{display:none}.test summary:before{content:'▸';color:var(--muted);font-size:13px;flex-shrink:0}.test[open] summary:before{content:'▾'}.test-status{font-size:14px;min-width:29px}.pass .test-status{color:var(--green)}.fail .test-status{color:var(--red);font-weight:bold}.test summary code,.test-row code{font-size:15px;overflow-wrap:anywhere;min-width:0}.test time{margin-left:auto;white-space:nowrap;font:13px 'Ubuntu Mono',monospace;color:var(--muted)}.test pre{background:var(--code);border:1px solid var(--rule);padding:14px 18px;margin:0 0 12px 24px;white-space:pre-wrap;overflow-wrap:anywhere;font-size:15px}.fail pre{color:var(--red)}.section-heading{display:flex;align-items:baseline;justify-content:space-between;gap:16px}.section-heading label{font-size:14px;white-space:nowrap}input[type=checkbox]{accent-color:var(--link);vertical-align:middle}.legend{display:flex;flex-wrap:wrap;gap:20px;font-size:14px;color:var(--muted);margin:0 0 22px}.key:before{content:'';display:inline-block;width:9px;height:9px;margin-right:6px}.hit:before{background:#91bf9c}.miss:before{background:#e19ba6}.neutral-key:before{background:#d2d2d8}.source{margin:24px 0 32px;scroll-margin-top:85px}.source-title{display:flex;align-items:baseline;justify-content:space-between;gap:16px;background:#fff2fc;border-top:1px solid #f1cee9;padding:10px 14px}.source-title h3{font:17px 'Ubuntu Mono',monospace;margin:0;overflow-wrap:anywhere}.source-title span{color:var(--muted);font-size:13px;white-space:nowrap}.code{overflow:auto;background:var(--code);border:1px solid var(--rule);padding:10px 0}.line{display:flex;min-width:max-content;font:15px/1.6 'Ubuntu Mono',ui-monospace,monospace}.lineno{width:46px;flex-shrink:0;text-align:right;padding-right:12px;color:#686871}.count{width:40px;flex-shrink:0;text-align:center;color:#72727a;border-right:1px solid #dddde3}.line code{white-space:pre;padding:0 16px}.covered .count{color:var(--green);background:#e4f0e7}.uncovered{background:#fce8eb}.uncovered .count{color:var(--red);background:#f6d4db}.uncovered .lineno{color:var(--red)}.line:has(.lineno:target){outline:1px solid var(--link);outline-offset:-1px}.misses .line:not(.uncovered){display:none}.report-note{font-size:14px;color:var(--muted);border-top:1px solid var(--rule);padding-top:18px}[hidden]{display:none!important}:focus-visible{outline:2px solid var(--link);outline-offset:3px}.skip{position:fixed;top:-100px;left:10px;background:white;padding:8px;z-index:20}.skip:focus{top:8px}
.diagnostic{margin:0 0 20px 19px}.failure-location{font-size:15px;margin:8px 0;color:var(--link)}.test .failure-source{margin:8px 0;padding:12px 14px;color:var(--text)}.failure-line{color:var(--muted)}.failure-message{margin:14px 0;font-weight:700}.comparison{margin:0;display:grid;grid-template-columns:1fr 1fr;gap:16px}.comparison>div{min-width:0;border-left:3px solid;padding:10px 14px}.comparison .assertion-value{border-color:var(--green);background:#edf6ef}.comparison dt{font-weight:700;font-size:14px}.assertion-value dt{color:var(--link)}.comparison dd{margin:5px 0 0}.test .comparison pre{margin:0;padding:0;background:transparent;border:0;color:var(--text);font-size:18px}.comparison pre{white-space:pre-wrap;overflow-wrap:anywhere}@media(max-width:550px){.comparison{grid-template-columns:1fr}.diagnostic{margin-left:0}}@media(max-width:480px){.brand-name{display:none}.brand img{width:100px;height:44px}}@media(min-width:1400px){main{max-width:1040px}}
@media(max-width:760px){.topbar{padding:0 16px;gap:14px}.brand{font-size:23px}.report-kind{display:none}.topbar input{flex:1;min-width:0;width:auto}#menu{display:block;margin-left:auto;border:1px solid #945b89;background:transparent;border-radius:2px;padding:5px 8px;font:14px Karla,sans-serif}aside{display:none;z-index:9;width:250px;box-shadow:2px 0 8px #0001}.menu-open aside{display:block}main{margin-left:0;padding:28px 18px 50px}h1{font-size:30px}.section-heading{display:block}.section-heading h2{margin-bottom:10px}.section-heading label{display:block;margin-bottom:16px}.source-title{flex-wrap:wrap;gap:4px;padding:9px 12px}.source-title h3{font-size:16px}th,td{padding:9px 10px}.test summary,.test-row{flex-wrap:wrap;gap:7px}.test summary code,.test-row code{flex:1;font-size:14px}.test time{font-size:12px}.legend{gap:12px}}
".
