# Pull-request checks on Gitea

GitHub runs the full CI, including all core compilations. The office Gitea
server (`http://gitea.jotego.es/jotego/jtcores`) runs the lighter checks on
pull requests with `.gitea/workflows/pull-request.yaml`. Core compilations
stay on GitHub.

| Check          | Commands                                                                                                               | GitHub workflow       |
|----------------|------------------------------------------------------------------------------------------------------------------------|-----------------------|
| `beta`         | `beta-checks.sh`                                                                                                       | `beta-checks.yml`     |
| `affected`     | jotego/jtcheck, comment on the pull request                                                                            | `affected-cores.yaml` |
| `framework`    | jtsim/cabinet/jtbin2mr/reg-cabs/save-reports/simunit-all tests, `reg-cabs.sh --check`, `go-checks.sh`, `go test ./...` | `framework.yaml`      |
| `simunit-KofN` | `simunit-all.sh --shard K/N`, rotation suite in shard N                                                                | `simunit.yaml`        |
| `lint`         | `lint-all.sh`, `lint-mra.sh`                                                                                           | `linter.yaml`         |

`go-checks.sh` fails when a Go file in `jtframe` or `jtutil` is not
gofmt-clean, or when `go vet` or staticcheck report anything. staticcheck is
pinned by a `tool` directive in each `go.mod`, and
`modules/jtframe/src/staticcheck.conf` lists the checks that are not enforced
yet. Run it before pushing Go changes; `--deadcode` also lists unreachable
functions without failing.

Each check is one matrix job, so Gitea spreads them over the registered hosts.
The unit simulations are the longest check, so they are split into three
shards, `simunit-1of3` to `simunit-3of3`, which run `simunit-all.sh --shard K/N`.
`simunit-all.sh` reads the test durations in `$JTFRAME/ver/simunit-times.txt`
to start the longest tests first and to give each shard a similar total time.
Tests missing from the file count as 30 s. To change the number of shards, edit
the matrix only.

Gitea queues the jobs of a run in name order, so the shards start after the
short checks and each runner, which takes one job at a time, ends the run on a
shard. Use one shard per runner host. The longest test, which takes up to 16
minutes on a loaded host, limits how short a run can be. Refresh the durations
after adding long tests:

```bash
GITHUB_ACTIONS=true simunit-all.sh --jobs 4 --save-times $JTFRAME/ver/simunit-times.txt
```
The jobs run directly on the hosts, without Docker, through
`modules/jtframe/devops/gitea-pr.sh <check>`. That script can also be run by
hand from any checkout after sourcing `setprj.sh`.

Differences from GitHub:

- Gitea tests the pull-request head commit, GitHub the merge commit.
- GitHub runs each unit simulation as its own job. Here each shard runs its
  slice in one job, using half of the host CPUs (`JTCI_JOBS` overrides it).
  The log tail of a failed test is printed after its FAIL line. Tests that skip
  on GitHub skip here too because act_runner sets `GITHUB_ACTIONS=true`.
- Jobs run under `nice -n 10` because the hosts are also used interactively.

## Formal verification

The separate formal workflow fetches the exact PR head, push or manual
revision on a `jtcores-host` runner. It uses the [formal runner](formal.md)
and installs the pinned suite once per runner user. A fresh workspace avoids
picking up generated files from earlier jobs. Failed runs keep logs and VCDs
in the results path printed by the step. The formal suites need no submodules.

## Pushing master to GitHub

`.gitea/workflows/mirror-github.yaml` pushes Gitea `master` to the
`master` branch of `jotego/jtcores-private` on GitHub every night at 4am Madrid
time. It can also be started by hand from the Actions page. The job runs on a
`jtcores-host` runner and pushes over SSH with the runner user's GitHub key. It
keeps a bare repository at `$JTCI_ROOT/mirror-github.git`, so each night only
the new commits are fetched and pushed.

The push is never forced. If someone pushed commits to GitHub `master` that are
not on Gitea, the push is rejected and the job fails. Bring those commits into
Gitea `master` and the next run, or a manual one, catches up.

## Checkouts

The workflow does not use `actions/checkout`. Each host keeps one checkout per
check under `$JTCI_ROOT/<check>` (default `/tmp/jtcores-<uid>/gitea-runner/ci`),
so submodules are not cloned again for every pull request. The simunit shards
share the `simunit` checkout. A job fetches `refs/pull/<n>/head` with depth 2
(some Go tests read `HEAD~1`) and the job token, scoped to the Gitea URL. If the
fetch or the checkout fails, for example because the system removed old files
from `/tmp`, the job clears the folder and clones again. The job fails as
superseded when the pull request no longer points to the commit of the run, so
all jobs of a run test the same commit. `gitea-pr.sh` then removes every
untracked and ignored file, including submodule ones, and updates the
submodules with depth 1. A lock file serializes jobs that share a checkout. The
directory is disposable: delete it to force a fresh clone.

When a run is cancelled, act_runner kills only the step's shell. A watchdog
started by the step then stops every process left in the step's session, so
simulations do not keep running or holding the checkout lock.

The affected-cores check reads the changed files from the Gitea API and runs
jtcheck at the commit pinned in `gitea-pr.sh`. It creates or updates one
comment marked `<!-- jtcores-affected-cores -->`, which needs
`pull-requests: write`. `gitea-pr.sh` removes the job token from the
environment before the checks run, so that tools do not pass it on by accident.
This is not a security barrier: `setprj.sh` and `gitea-pr.sh` come from the
pull request and run while the token is set.

jtcheck takes about 45 seconds on an idle host. Most of it is spent regenerating
the MMR files of every core for each core.

## Runner hosts

Hosts run act_runner 0.2.13 in host mode, as a systemd user service called
`jtcores-pr-runner` with the label `jtcores-host:host`. It is separate from the
`regression-host` runner described in `hardware-regression.md`.
Each runner takes one job at a time.

Pull-request code runs with the runner user's permissions, which includes its
SSH keys, tokens and NFS access. Only trusted accounts must be able to open pull
requests in the jotego/jtcores Gitea repository.

### Tools

| Tool       | Version  | Location                                    |
|------------|----------|---------------------------------------------|
| Verilator  | 5.050    | `$VERILATOR_DIR` (shared install)           |
| Go         | 1.27.4   | `/usr/local/go/bin`                         |
| Icarus     | 13       | `/usr/local/bin`                            |
| yq         | 4.47.2   | `/usr/local/bin` (mikefarah)                |
| Node.js    | Ubuntu   | `/usr/bin` (jtcheck)                        |
| act_runner | 0.2.13   | `/usr/local/bin`                            |

`gitea-runner-deps.sh` installs the Go release named by the `toolchain` line
of the `go.mod` files of `jtframe` and `jtutil`. When that line changes, update
`GO_VERSION` and `GO_SHA256` there, `GOVER` in `bin/install/jotego_20.04.sh`
and in `devops/jtcore-base.df` and `devops/jtcore13.df`, and rerun the
installer on each host. A host with an older Go still works: with
`GOTOOLCHAIN=auto`, the default, Go downloads the `toolchain` version to the
module cache on first use.

All hosts use the same Verilator install from a shared folder: pass
`<shared>/current/bin` to `gitea-runner.sh` in `VERILATOR_DIR` and
`<shared>/current` to `jotego_20.04.sh` in `VERILATOR_SHARED`. Releases go in
`<shared>/<version>`, built with
`./configure --prefix=<shared>/<version>` and `make install`.
`current` is a symbolic link to the release in use. Do not set
`VERILATOR_ROOT` with these installed trees. To upgrade, install the new
release in its own folder and then move the `current` link, so running
simulations keep a complete tree.

### Adding a host

1. Install the system packages, yq, act_runner and user lingering:

   ```bash
   sudo modules/jtframe/bin/install/gitea-runner-deps.sh
   ```

2. Get a registration token from the repository settings: Actions, Runners,
   Create new runner. Then register and start the service as the runner user:

   ```bash
   VERILATOR_DIR=<shared>/current/bin modules/jtframe/bin/install/gitea-runner.sh register
   ```

   The command prompts for the token. `--token-file FILE` reads it from a file.
   Without `VERILATOR_DIR`, jobs use the folder of the verilator on `PATH`.

`gitea-runner.sh config` rewrites the configuration and service files and
restarts the runner. `gitea-runner.sh status` shows the service state. Logs are
available with `journalctl --user -u jtcores-pr-runner`.
