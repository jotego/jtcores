/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 7-6-2026 */

package seed

import (
	"encoding/json"
	"fmt"
	"math/rand"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
	"time"

	"jotego/jtframe/common"
	"jotego/jtframe/macros"

	"github.com/spf13/pflag"
)

type seed_config struct {
	max_trials   int
	nosta_trials int
	give_up      int
	give_up_ns   float64
	hopeless     int
	parallel     int
	jtcore_args  []string
	used_seeds   map[int]bool
	seed_count   int
	random       *rand.Rand
	best_slack   float64
	best_valid   bool
	best_pass    bool
	release      seed_release
	tools        toolchain
	nosta        bool
	sta_slack    float64
	sta_valid    bool
	walltime     time.Duration
	walljobs     int
	stop         bool
	zero         bool
}

type seed_release struct {
	core   string
	target string
	rbf    string
}

// The CI job reads the image from the same configuration. The report
// format and the ability to select a placement seed are independent.
type toolchain struct {
	publish   func(string) error
	fixedSeed *int
	timing    func(string) seed_timing
	stats     func(string) (seed_stats, error)
}

func targetToolchain(target string) (toolchain, error) {
	data, err := os.ReadFile(common.FrameworkPath("cfg", "toolchains.json"))
	if err != nil {
		return toolchain{}, err
	}
	var targets map[string]struct {
		ReleaseManifest bool   `json:"release_manifest"`
		Reports         string `json:"reports"`
		FixedSeed       *int   `json:"fixed_seed"`
	}
	if err := json.Unmarshal(data, &targets); err != nil {
		return toolchain{}, err
	}
	entry, ok := targets[target]
	if !ok {
		entry = targets["default"]
	}
	tools := toolchain{fixedSeed: entry.FixedSeed}
	if entry.ReleaseManifest {
		tools.publish = publish_release
	}
	switch entry.Reports {
	case "sta":
		tools.timing, tools.stats = worst_timing_slacks, read_seed_stats
	case "timing_summary_routed":
		tools.timing, tools.stats = vivadoTiming, vivadoStats
	default:
		return toolchain{}, fmt.Errorf("unknown report format %q for %s", entry.Reports, target)
	}
	return tools, nil
}

type seed_job struct {
	seed     int
	cmd      *exec.Cmd
	logfile  *os.File
	logname  string
	output   string
	builddir string
	pass     bool
	start    time.Time
	walltime time.Duration
	wait_e   error
}

// Run parses the seed command flags and runs the seed trials
func Run(flags *pflag.FlagSet, args []string) error {
	cfg, e := new_config(flags, args)
	if e != nil {
		return e
	}
	return cfg.run()
}

func new_config(flags *pflag.FlagSet, args []string) (*seed_config, error) {
	parallel, e := flags.GetInt("parallel")
	if e != nil {
		return nil, e
	}
	if parallel <= 0 {
		return nil, fmt.Errorf("Error: use a positive integer after --parallel")
	}
	max_trials, e := flags.GetInt("max-trials")
	if e != nil {
		return nil, e
	}
	if max_trials <= 0 {
		return nil, fmt.Errorf("Error: use a positive integer after --max-trials")
	}
	nosta_trials, e := flags.GetInt("nosta-trials")
	if e != nil {
		return nil, e
	}
	if nosta_trials <= 0 {
		return nil, fmt.Errorf("Error: use a positive integer after --nosta-trials")
	}
	give_up, e := flags.GetInt("give-up")
	if e != nil {
		return nil, e
	}
	if give_up < 0 {
		return nil, fmt.Errorf("Error: use zero or a positive integer after --give-up")
	}
	give_up_ns, e := flags.GetFloat64("give-up-ns")
	if e != nil {
		return nil, e
	}
	stop, e := flags.GetBool("stop")
	if e != nil {
		return nil, e
	}
	zero, e := flags.GetBool("zero")
	if e != nil {
		return nil, e
	}
	cfg := &seed_config{
		max_trials:   max_trials,
		nosta_trials: nosta_trials,
		give_up:      give_up,
		give_up_ns:   give_up_ns,
		stop:         stop,
		zero:         zero,
		parallel:     parallel,
		used_seeds:   make(map[int]bool),
		random:       rand.New(rand.NewSource(time.Now().UnixNano())),
	}
	e = validate_core_name(args)
	if e != nil {
		return nil, e
	}
	cfg.jtcore_args = append(cfg.jtcore_args, args...)
	return cfg, nil
}

func validate_core_name(args []string) error {
	if len(args) == 0 {
		return fmt.Errorf("Error: specify a core name")
	}
	root, e := common.Root()
	if e != nil {
		return e
	}
	info, e := os.Stat(filepath.Join(root, "cores", args[0]))
	if e != nil || !info.IsDir() {
		return fmt.Errorf("Error: %s is not a valid core folder under cores/", args[0])
	}
	return nil
}

func (cfg *seed_config) run() error {
	fmt.Println("Create a jtseed.last file at this folder to stop at the next compilation")
	fmt.Println("Seed timing format: setup/hold/recovery (ns), worst across STA corners; n/a means unavailable")
	os.Remove("jtseed.last")
	e := cfg.prepare()
	if e != nil {
		return e
	}
	return cfg.run_trials()
}

func (cfg *seed_config) prepare() error {
	info, e := cfg.release_info()
	if e != nil {
		return e
	}
	cfg.release = info
	cfg.tools, e = targetToolchain(info.target)
	if e != nil {
		return e
	}
	if cfg.tools.fixedSeed != nil {
		cfg.max_trials = 1
	}
	if e = cfg.load_core_macros(); e != nil {
		return e
	}
	cfg.release.rbf = strings.ToLower(macros.Get("CORENAME"))
	cfg.nosta = macros.IsSet("JTFRAME_NOSTA")
	cfg.limit_nosta_trials()
	cfg.append_nosta_undef()
	return nil
}

func (cfg *seed_config) giving_up() bool {
	return cfg.give_up > 0 && cfg.hopeless >= cfg.give_up
}

// hopeless_seed is a setup failure beyond limit_ns with hold met
func hopeless_seed(timing seed_timing, limit_ns float64) bool {
	setup, ok := parse_slack_value(timing.setup)
	if !ok || setup >= limit_ns {
		return false
	}
	hold, ok := parse_slack_value(timing.hold)
	return ok && hold >= 0
}

func (cfg *seed_config) limit_nosta_trials() {
	if cfg.nosta && cfg.nosta_trials > 0 && cfg.max_trials > cfg.nosta_trials {
		cfg.max_trials = cfg.nosta_trials
		fmt.Printf("JTFRAME_NOSTA: limited to %d seed builds\n", cfg.max_trials)
	}
}

func (cfg *seed_config) core() string {
	if len(cfg.jtcore_args) == 0 {
		return ""
	}
	return cfg.jtcore_args[0]
}

func (cfg *seed_config) run_trials() error {
	output_base, e := cfg.output_base()
	if e != nil {
		return e
	}
	defer cfg.report_walltime()
	for cfg.max_trials > 0 {
		batch := min(cfg.max_trials, cfg.parallel)
		jobs := cfg.start_batch(output_base, batch)
		batch_pass, e := cfg.wait_batch(jobs)
		if e != nil {
			return e
		}
		if batch_pass && cfg.stop {
			return cfg.finish_trials()
		}
		if cfg.giving_up() {
			fmt.Printf("Giving up: %d seeds failed setup by more than %.1f ns with hold met\n", cfg.hopeless, -cfg.give_up_ns)
			return cfg.finish_trials()
		}
		if stop_requested() {
			return cfg.finish_trials()
		}
	}
	return cfg.finish_trials()
}

func (cfg *seed_config) finish_trials() error {
	if cfg.best_pass || (cfg.nosta && cfg.best_valid) {
		fmt.Println("PASS")
		return nil
	}
	if cfg.sta_valid {
		return fmt.Errorf("STA timing was not met by any seed build, best slack %.3f ns", cfg.sta_slack)
	}
	return fmt.Errorf("STA timing was not met by any seed build")
}

func (cfg *seed_config) start_batch(output_base string, batch int) []seed_job {
	jobs := make([]seed_job, 0, batch)
	for range batch {
		seed := cfg.next_seed()
		output := filepath.Join(output_base, strconv.Itoa(seed))
		job, e := start_jtcore_logged(cfg.jtcore_args, seed, output)
		if e != nil {
			fmt.Printf("Seed %5d failed\n", seed)
			fmt.Println(e)
		} else {
			jobs = append(jobs, job)
		}
		cfg.max_trials--
	}
	return jobs
}

func (cfg *seed_config) wait_batch(jobs []seed_job) (bool, error) {
	batch_pass := false
	var first_error error
	for _, job := range wait_seed_jobs(jobs) {
		cfg.add_walltime(job.walltime)
		report := job.log_report()
		if report.error_msg != "" {
			fmt.Printf("Seed %5d error after %s: %s\n", job.seed, job.walltime, report.error_msg)
			if first_error == nil {
				first_error = fmt.Errorf("jtcore error in %s: %s", job.logname, report.error_msg)
			}
			continue
		}
		if !report.done {
			msg := report.error_context()
			if msg == "" {
				msg = "jtcore exited without PASS/FAIL"
				if job.wait_e != nil {
					msg = job.wait_e.Error()
				}
			}
			fmt.Printf("Seed %5d error after %s: %s\n", job.seed, job.walltime, msg)
			if first_error == nil {
				first_error = fmt.Errorf("jtcore stopped before PASS/FAIL in %s: %s", job.logname, msg)
			}
			continue
		}
		timing := cfg.tools.timing(job.builddir)
		slack := timing.setup
		cfg.record_sta_slack(slack)
		copy_msg, e := cfg.copy_if_best(job, slack)
		if e != nil {
			return false, e
		}
		if job.pass {
			fmt.Printf("Seed %5d passed in %s, STA %s/%s/%s%s\n", job.seed, job.walltime, timing.setup, timing.hold, timing.recovery, copy_msg)
			batch_pass = true
		} else {
			fmt.Printf("Seed %5d failed in %s, STA %s/%s/%s%s\n", job.seed, job.walltime, timing.setup, timing.hold, timing.recovery, copy_msg)
			if hopeless_seed(timing, cfg.give_up_ns) {
				cfg.hopeless++
			}
		}
	}
	if first_error != nil {
		return false, first_error
	}
	return batch_pass, nil
}

func wait_seed_jobs(jobs []seed_job) []seed_job {
	done := make(chan seed_job, len(jobs))
	for _, job := range jobs {
		go func(job seed_job) {
			job.pass = job.wait()
			done <- job
		}(job)
	}
	waited := make([]seed_job, 0, len(jobs))
	for range jobs {
		waited = append(waited, <-done)
	}
	return waited
}

func (cfg *seed_config) add_walltime(elapsed time.Duration) {
	cfg.walltime += elapsed
	cfg.walljobs++
}

func (cfg *seed_config) report_walltime() {
	if cfg.walljobs == 0 {
		return
	}
	fmt.Printf("Average compilation walltime per job: %s\n", (cfg.walltime / time.Duration(cfg.walljobs)).Round(time.Second))
}

func (cfg *seed_config) load_core_macros() error {
	return macros.MakeMacros(cfg.release.core, cfg.release.target, cfg.convert_args_to_macros()...)
}

func (cfg *seed_config) convert_args_to_macros() []string {
	defs := make([]string, 0, 4)
	for k := 0; k < len(cfg.jtcore_args); k++ {
		each := cfg.jtcore_args[k]
		switch each {
		case "--nodbg":
			defs = append(defs, "JTFRAME_RELEASE=1")
		case "--def", "-d":
			k++
			if k < len(cfg.jtcore_args) {
				defs = append(defs, strings.Split(cfg.jtcore_args[k], ",")...)
			}
		default:
			if after, ok := strings.CutPrefix(each, "--def="); ok {
				defs = append(defs, strings.Split(after, ",")...)
			}
		}
	}
	return defs
}

func (cfg *seed_config) append_nosta_undef() {
	cfg.jtcore_args = append(cfg.jtcore_args, "-u", "JTFRAME_NOSTA")
}

func (cfg *seed_config) next_seed() int {
	if fixed := cfg.tools.fixedSeed; fixed != nil {
		return *fixed
	}
	seed := 0
	if cfg.seed_count != 0 || !cfg.zero {
		seed = cfg.random.Intn(32768)
		for cfg.used_seeds[seed] {
			seed = cfg.random.Intn(32768)
		}
	}
	cfg.used_seeds[seed] = true
	cfg.seed_count++
	return seed
}

func start_jtcore_logged(jtcore_args []string, seed int, output string) (seed_job, error) {
	e := os.MkdirAll(output, 0775)
	if e != nil {
		return seed_job{}, e
	}
	logname := filepath.Join(output, "jtcore.log")
	logfile, e := os.Create(logname)
	if e != nil {
		return seed_job{}, e
	}
	builddir := filepath.Join(output, "build")
	job, e := start_jtcore_with_io(jtcore_args, seed, builddir, logfile, logfile)
	if e != nil {
		logfile.Close()
		return seed_job{}, e
	}
	job.logfile = logfile
	job.logname = logname
	job.output = output
	job.builddir = builddir
	return job, nil
}

func start_jtcore_with_io(jtcore_args []string, seed int, output string, stdout, stderr *os.File) (seed_job, error) {
	args := append([]string{}, jtcore_args...)
	args = append(args, "--nocopy", "--seed", strconv.Itoa(seed))
	if output != "" {
		args = append(args, "--output", output)
	}
	cmd := exec.Command("jtcore", args...)
	cmd.Stdin = os.Stdin
	cmd.Stdout = stdout
	cmd.Stderr = stderr
	start := time.Now()
	e := cmd.Start()
	if e != nil {
		return seed_job{}, e
	}
	return seed_job{seed: seed, cmd: cmd, start: start}, nil
}

func (job *seed_job) wait() bool {
	e := job.cmd.Wait()
	job.wait_e = e
	job.walltime = time.Since(job.start)
	if job.logfile != nil {
		job.logfile.Close()
	}
	return e == nil
}

func stop_requested() bool {
	_, e := os.Stat("jtseed.last")
	if e != nil {
		return false
	}
	os.Remove("jtseed.last")
	return true
}

func (cfg *seed_config) output_base() (string, error) {
	info := cfg.release
	if info.core == "" {
		var e error
		info, e = cfg.release_info()
		if e != nil {
			return "", e
		}
	}
	root, e := common.Root()
	if e != nil {
		return "", e
	}
	return filepath.Join(root, "cores", info.core, "seed", info.target), nil
}
