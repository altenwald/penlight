"""Render Penlight's comparison JSON as a GitHub Actions job summary."""
import html
import json
import sys
from pathlib import Path


def escape(value):
    return html.escape(str(value)).replace("|", "&#124;").replace("\n", " ")


def coverage(modules, enabled=True):
    if not enabled:
        return "Disabled"
    counts = [count for module in modules for count in module["lines"].values()]
    hit = sum(count > 0 for count in counts)
    total = len(counts)
    return f"{100 * hit / total if total else 100:.1f}% ({hit}/{total})"


def render(path):
    print("# Penlight coverage\n")
    if not path.exists():
        print("No comparison report was produced. Check the setup/build logs.")
        return
    model = json.loads(path.read_text())
    print("| Target | Passed | Failed | Line coverage | Exit status |")
    print("| --- | ---: | ---: | ---: | ---: |")
    for run in model["runs"]:
        data = run.get("data")
        target = escape(run["target"])
        if data is None:
            print(f"| {target} | — | — | Unavailable | {run['code']} |")
        else:
            passed = sum(t["status"] == "pass" for t in data["tests"])
            failed = sum(t["status"] == "fail" for t in data["tests"])
            print(f"| {target} | {passed} | {failed} | {coverage(data['coverage'], data.get('coverageEnabled', True))} | {run['code']} |")
        if run.get("error"):
            print(f"\n{target}: {escape(run['error'])}\n")
    print(f"\n**{model['differentTests']} tests with different outcomes or missing from one target.**\n")
    print("| Module | Erlang | Node.js | Covered-line differences |")
    print("| --- | ---: | ---: | ---: |")
    for module in model["modules"]:
        values = [coverage([module[t]]) if module.get(t) else "—" for t in ("erlang", "javascript")]
        differences = "Source changed" if module["sourceChanged"] else len(module["coverageDifferent"])
        print(f"| {escape(module['source'])} | {values[0]} | {values[1]} | {differences} |")
    print("\nOTP and V8 instrument different executable lines; each percentage uses its own denominator.")
    print("\n[Browse coverage and test results](https://altenwald.github.io/penlight/). The site shows the latest deployed main run; pull request reports are summarized above.")


if __name__ == "__main__":
    render(Path(sys.argv[1]))
