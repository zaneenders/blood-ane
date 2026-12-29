# Blood ANE

Run an FP16 matrix-vector product on the Apple M1 Neural Engine under Aurora Linux.
The demo uses deterministic signed integer values small enough for exact FP16 sums.
It checks all 512 final values against an independent FP32 calculation in Blood.
A device or compiler error fails the run. There is no CPU fallback.

## Run

From this directory, with Blood on PATH and Aurora's pacman repository configured, run

```sh
make tools
blood run .
blood run . -- --vitals
```

The first command extracts the compiler and runner under `.tools/usr` after checking
their SHA-256 hashes against the local pacman database. It requires curl, bsdtar,
make and sha256sum. Skip it if the tools are already present. The demo looks
in `.tools/usr/bin` relative to the working directory, then uses `/usr/bin` if
the local compiler is absent. Run from a trusted directory.

Tested with mil-hwx-compiler 0.3.6-1, omarchy-ane-tools 0.5.14-1 and
linux-aurora 7.3.0.aurora1-96 on the base M1 (T8103). The driver must expose
the ANE as `/dev/accel/accel0` with read and write access for your user.
The runner takes a nonblocking lock. A single execution has a one-second timeout and batches have a
60-second execution limit.

A single job can finish between dashboard samples. In Blood Vitals, press 6
and run the last command in a second terminal. It compiles once, submits
50,000 jobs with identical input, then checks the last result. To see the
kernel counters, read `/sys/class/accel/accel0/device/ane_stats` before and after.
The counters include other users of that device.

## Blood API

`ane.matvec(w, x)?` takes a flat row-major slice of 262,144 f16 weights and
a slice of 512 f16 inputs. It returns 512 f16 results. The convenience call writes a
temporary weights blob, compiles a MIL graph with [mil-hwxc](https://github.com/aurora-silicon/mil-hwx-compiler),
and invokes [omarchy-ane-run](https://github.com/aurora-silicon/omarchy-ane)
to submit the program. This is a correctness example. Compilation and process
startup dominate a single call.

H13 uses one FP16 value per 64-byte channel for this graph. The runner checks
input channel 5 and output channel 4. Blood checks output length and zero
padding. Arbitrary FP16 weights may produce rounding differences from FP32.

Run `blood test` for the hardware-independent blob, channel layout, malformed
output and CPU tests. Use `blood run .` for the hardware check.

## Importing the driver

Use the Git package `ane` at path `pkg/ane` from `https://github.com/zaneenders/blood-ane.git`.
The library defaults to `/usr/bin`. Pass an absolute trusted tools directory to
use a local installation. The importing application supplies Fs and Process.

```blood
let model = ane.compile(weights, bin)?
let first = model.infer(x)?
let second = model.infer(other_input)?
```

`ane.available(bin)` checks the device family and paths. Permission, contention
and runtime errors can still occur. Handle them at the call site. The compiled
program stays in memory. Each inference stages a fresh program and input in
a scoped temporary directory and launches the Aurora runner. This is a
userspace driver adapter, with no kernel module or model weights bundled.

## Per-user inference service

Blood OS ships the user units and installer in `systemd/ane`. The
`blood-ane --serve` entry expects one systemd listening descriptor on fd 3.
Run `blood-ane --check` to test socket activation and hardware correctness.
The standalone library is independent of systemd.

The v1 protocol uses a same-user Unix stream at
`$XDG_RUNTIME_DIR/blood-ane-v1`, mode 0600. Each connection carries one
512 × 512 row-major FP16 matrix followed by 512 FP16 inputs, all little
endian. The response contains 512 little-endian FP16 results. A short
reply or closed connection means failure. See `src/client.blood`.
Clients send the full matrix on every call so they can reconnect after
restarts without managing handles. Treat model data as private.

One worker processes requests in arrival order. It retains eight compiled
models in memory, evicting the least recently used. Cache keys compare
every weight byte. The worker allows 500 ms to receive a frame once it
starts reading. Compiler and runner subprocesses have separate timeouts.
A failed job closes its connection. Systemd restarts a failed daemon.

The service publishes aggregate counters to `$XDG_RUNTIME_DIR/blood-ane/stats`.
Queue depth counts accepted waiting clients and excludes the kernel backlog.
The last duration includes request transfer and any compilation, excluding
queue time. Counters reset on restart.
