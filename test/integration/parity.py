"""The same observations must produce byte-identical HTML on OTP and Node."""
import json
import subprocess
from pathlib import Path
root = Path(__file__).resolve().parents[2]
outputs = []
for target in ('erlang', 'javascript'):
    text = subprocess.check_output(['gleam', 'run', '--target', target, '-m', 'parity_probe'], cwd=root, text=True)
    outputs.append(json.loads(text))
assert outputs[0] == outputs[1], 'Shared report rendering differs across runtimes'
print('HTML parity passed: benchmarks, suite, comparison, disabled coverage, native failure observations, Unicode and escaped paths.')
