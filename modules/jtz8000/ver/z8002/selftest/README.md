# jtz8000 bench self-test

Runs `../stub/negative.sh` from `init.go`: eight defects injected in the
behavioural stub (one T-state too many, wrong flag, late write DS, WAIT
ignored, wrong store address, extra transaction, late capture strobe, WAIT
sampled at the wrong step) must each be caught by the bench named in the
script, and the clean stub must pass. It also runs the RTL with one step per clock
(`CEN_DIV=1`, allowed only there through `ALLOW_CEN1`), which must fail
through `cdrop`. `test.v` only prints PASS.

`gather.f` names `jtz8000_cenwrap.v` only because simunit lints the first file
of the list; the stub itself is a simulation model and is not lint-clean.
