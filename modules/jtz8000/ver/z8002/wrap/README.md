# jtz8000 wrapper bench

Runs the functional suite (`../tests.yaml`, body in `../inc/functest.vh`)
through the wrappers instead of the bare core:

- `JTZ_WRAP`: `jtz8000` (core, `jtz8000_ucode`, `jtz8000_cenwrap`). The memory
  raises `ok` 0 to `OKLAT` clocks (default 40, pseudo-random; capture comes about 18
  clocks after AS, so part of the transactions stall) after AS, so the
  wrapper must hold `cen` at the capture step and replay the lost steps.
- `JTZ_DUAL`: `jtz8000_dual`. CPU 0 is checked as above; CPU 1 runs the same
  program from its own memory with a fixed latency of 3 clocks (no stall) and must end
  with the same registers.

- `JTZ_WRAP_FAST`: `jtz8000` with `OKLAT=0` at `CEN_DIV=2`; the wrapper must
  never hold `cen`.

With `OKLAT>0` the benches run at `CEN_DIV=4` (one step every four clocks),
the minimum for the `cenwrap` replay; the core alone needs `CEN_DIV>=2`, and
the benches reject anything lower. The run fails if a slow-memory variant
never stalls or if `ovf` ever sets.

The functional checks do not depend on timing, so every done test must pass
whatever the latency. `.simunit` runs the three variants; `../sim.sh --wrap`
runs `JTZ_WRAP` and `JTZ_DUAL`.
It needs the RTL: the stub has no wrappers.
