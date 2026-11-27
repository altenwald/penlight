"""Add CI provenance and browser-accessible test output to the coverage site."""
import html
import os
from pathlib import Path

root = Path("coverage")
sha = os.environ.get("GITHUB_SHA", "local")
repo = os.environ.get("GITHUB_REPOSITORY", "altenwald/penlight")
run = os.environ.get("GITHUB_RUN_ID", "")
url = f"https://github.com/{repo}/actions/runs/{run}"
log = (root / "test-output.txt").read_text() if (root / "test-output.txt").exists() else "No test output captured."
(root / "test-output.html").write_text(
    '<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width">'
    '<title>Test output · Penlight</title><link rel="stylesheet" href="index.html_files/report.css">'
    '<body><main style="margin:2rem;max-width:100%"><a href="index.html">← Coverage report</a>'
    '<h1>Test output</h1><pre style="white-space:pre-wrap;overflow-wrap:anywhere">'
    + html.escape(log) + '</pre></main></body></html>'
)
p = root / "index.html"
banner = ('<p class="compare-note">Commit <code>' + html.escape(sha[:12])
          + '</code> · <a href="test-output.html">Full test output</a> · <a href="'
          + html.escape(url, quote=True) + '">GitHub Actions run</a></p>')
p.write_text(p.read_text().replace("<main id='top'>", "<main id='top'>" + banner, 1))
