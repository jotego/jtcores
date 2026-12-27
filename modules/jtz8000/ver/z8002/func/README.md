# jtz8000 functional bench

Runs every test of `../tests.yaml` in one simulation: for each test it loads
the memory image, resets the CPU and, at every instruction boundary
(`sim_ni`/`sim_int`), compares the registers, flags, PSAP and memory with the
expected state of the instruction that just finished. See `../README.md` for
the test syntax, the result words (ok, FAIL, todo, XOK) and how to run it.
