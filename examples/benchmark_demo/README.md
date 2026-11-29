# Input-matrix benchmark

Run from this directory. The four scenarios measure sorting and reversing two
prepared lists. Setup is outside the timer; callbacks return their computed list.

```sh
gleam run -- --check
gleam run -- --output runs/otp-main.json --html runs/otp-main.html --environment local-default
gleam run -- --baseline runs/otp-main.json --output runs/otp-change.json --environment local-default
gleam run -m penlight/benchmark -- --compare runs/otp-main.json runs/otp-change.json

gleam run --target javascript -- --output runs/node-main.json --environment local-default
```

For quick smoke checks, add `--samples 3 --warmup-ms 10 --sample-ms 5`.
Use identical settings and environment labels on both sides of a comparison.
These shortened runs verify operation; they are not performance conclusions.
Files are exclusively created: use a new filename for subsequent measurements.
