# hindfix action

Benchmark coding agents on **your own repo's bug-fix history**, in GitHub
Actions. The action runs [hindfix](https://github.com/hindfix/hindfix): it
mines past bug-fix commits, keeps the ones whose tests prove the bug existed,
gives each agent the code from before the fix (in Docker, behind a network
allowlist), and scores it with the real fix's tests.

```yaml
- uses: hindfix/action@v1
  with:
    agents: claude oracle noop
  env:
    ANTHROPIC_API_KEY: ${{ secrets.ANTHROPIC_API_KEY }}
```

What you get from each run:

- the report (`report.md`) in the **job summary**: scoreboard, control checks, per-task table;
- a workflow **artifact** (`hindfix-report`) with the self-contained `report.html`, `summary.json`, every log and patch, and the `hindfix.toml` that was used;
- **step outputs** for later steps: `controls-ok`, `results` (per agent resolved/total/pct/cost), `summary-json`;
- a **red step** when the harness is broken: `oracle` (applies the real fix) must score 100% and `noop` (changes nothing) 0%.

Tasks and results are kept between runs (on a `hindfix-state` branch by
default), so a weekly run only validates new fixes.

## Quick start

1. Optional but recommended: run `hindfix init` locally, check that
   `hindfix all . --agent oracle --agent noop` passes, and commit
   `hindfix.toml`. Without one, the action runs `hindfix init` (Python, or
   JavaScript when there is a `package.json`) and says so in the summary.
2. Add `.github/workflows/hindfix.yml`:

```yaml
name: hindfix
on:
  workflow_dispatch:
    inputs:
      agents: { description: "Agents to run", default: "oracle noop" }
      limit: { description: "Tasks", default: "30" }
  schedule:
    - cron: "0 3 * * 1" # Mondays 03:00 UTC

permissions:
  contents: write # only for the hindfix-state branch; see "State" for read-only modes

concurrency:
  group: hindfix # one run at a time: they share the state branch
  cancel-in-progress: false

jobs:
  bench:
    runs-on: ubuntu-latest
    timeout-minutes: 300
    steps:
      - uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1
        with:
          fetch-depth: 0 # mining needs the full history
          persist-credentials: false
      - uses: hindfix/action@v1
        with:
          agents: ${{ inputs.agents || 'oracle noop' }}
          limit: ${{ inputs.limit || '30' }}
        env:
          ANTHROPIC_API_KEY: ${{ secrets.ANTHROPIC_API_KEY }} # only needed for claude
```

3. Run it once with the default `oracle noop` (free, no key): it checks that
   your tests work under hindfix and validates the tasks. Then add the
   `ANTHROPIC_API_KEY` secret and dispatch it with `agents: claude oracle noop`.

**JavaScript / TypeScript repos** work the same way. `hindfix init` detects
`package.json` and writes a JavaScript config (Node 22, `npm ci`, Jest with
jest-junit). For pnpm, yarn or vitest set `install` and `test` in
`hindfix.toml`, e.g.:

```toml
[repo]
language = "javascript"
node = "22"
install = "pnpm install --frozen-lockfile"
test = "pnpm exec vitest run --reporter=junit --outputFile={junit} {files}"
```

More in [examples/](examples/): [Python with Claude](examples/python-claude.yml),
[JavaScript](examples/javascript.yml), [read-only, artifact state](examples/controls-artifact-state.yml).

## Inputs

| Input | Default | What it does |
| --- | --- | --- |
| `agents` | `oracle noop` | Agents to run, separated by spaces or commas. `oracle` and `noop` are built-in controls (free). Any other name, e.g. `claude`, must be an `[agents.<name>]` table in `hindfix.toml` (`hindfix init` writes a `claude` one). |
| `limit` | `30` | Valid tasks to run. Validation stops once this many tasks are valid. |
| `hindfix-version` | `0.1.1` | hindfix release installed from PyPI (`pip install hindfix==<version>`). |
| `python-version` | `3.12` | Python that runs hindfix itself (via `actions/setup-python`, without changing the Python of your later steps). Your repo's Python is `[repo] python` in `hindfix.toml`, inside Docker. |
| `working-directory` | `.` | Root of the checkout to benchmark (set it if `actions/checkout` uses `path:`). `hindfix.toml` is read from here. |
| `state` | `branch` | `branch`, `artifact` or `none`: see [State](#state). |
| `state-branch` | `hindfix-state` | Branch for `state: branch`. |
| `describe` | `false` | `true`: rewrite each task's bug report as a symptom-only description before running (`hindfix describe`). See [describe](#describe). |
| `fail-on-controls` | `true` | Fail the step when a control check fails (oracle below 100%, noop above 0%). `false` turns it into a warning. |
| `github-token` | `${{ github.token }}` | Token for the state branch or artifact and for GitHub issue lookups (`describe`). Never given to agents. |
| `artifact-name` | `hindfix-report` | Name of the report artifact. Set a different name for each use of the action in one workflow run. |
| `state-artifact-name` | `<artifact-name>-state` | Artifact that holds the state for `state: artifact`. |

Keys go in the step's `env`, not in inputs: `ANTHROPIC_API_KEY` for the
`claude` agent (and `describe`), or the key your own agent's `env` list names.

## Outputs

| Output | Example |
| --- | --- |
| `controls-ok` | `true` / `false`; empty when hindfix stopped before writing a report |
| `results` | `{"claude":{"cost_estimated":false,"cost_usd":1.62,"pct":70.0,"resolved":21,"total":30},"noop":{...},"oracle":{...}}` |
| `summary-json` | path of hindfix's full `summary.json` ([schema](https://github.com/hindfix/hindfix#ci--automation)): tokens, median time, filters |
| `exit-code` | hindfix's exit code: `0`, `3` (control check failed), other values an error |
| `state-restored` | `true` when earlier state was found |

```yaml
- uses: hindfix/action@v1
  id: hindfix
  # ...
- run: echo "claude resolved $RESOLVED"
  env:
    RESOLVED: ${{ fromJSON(steps.hindfix.outputs.results).claude.resolved }}
```

`results` and the report count each task's latest result per agent across all
runs kept in the state, as `hindfix report` does; `summary.json` lists the run
ids it read.

## State

Validation (installing and running the tests before and after each fix, twice)
is the slow part, so the action keeps its results between runs.

| `state` | Where | Needs | Notes |
| --- | --- | --- | --- |
| `branch` (default) | orphan branch `hindfix-state` in your repo | `permissions: contents: write` | Durable and diffable. Holds only `tasks/`, `meta.json`, and each run's `results.jsonl` and `patches/` (the tasks contain the fixes from your history and their tests, so nothing that isn't already in your repo, plus the agents' patches). |
| `artifact` | artifact `hindfix-report-state` (`state-artifact-name`): the newest unexpired one from a run of this repo, never one from a fork's run | `permissions: actions: read` (and `contents: read`) | No write access to the repo. Artifacts expire (90 days here, or your repo's lower limit): a weekly schedule stays well inside it. |
| `none` | nowhere | `contents: read` | Every run validates from scratch. |

Logs and reports are never put on the branch: they are big and echo your
code and test output. They go only into the run's artifact.

How the branch is written: the action fetches the branch's tip, copies this
run's files over it (new runs are added, tasks both runs validated take this
run's copy, nothing is deleted) and pushes, with up to 5 attempts if another
push got in first; then it fails with git's message. Use a `concurrency`
group as in the quick start so two runs don't race. The commits come from
`github-actions[bot]` with `GITHUB_TOKEN`, so they don't trigger other
workflows. To start over, delete the branch. A protected-branch rule that
covers `hindfix-state` makes the push fail; exclude it or use `state: artifact`.

State is saved even when hindfix fails or the job hits `timeout-minutes`, so
validation already done isn't lost.

## Requirements and checks

- **Linux runner with Docker**: `ubuntu-latest` (Docker is installed and running). The action fails early without Docker. macOS and Windows runners are not supported.
- **Full history**: `actions/checkout` with `fetch-depth: 0`. The action fails on a shallow clone with a message saying so.
- `working-directory` must be the root of a git checkout.
- An agent named `claude` without `ANTHROPIC_API_KEY` or `CLAUDE_CODE_OAUTH_TOKEN` fails before validation starts, not an hour in.

## describe

By default an agent is given the fix commit's message as its bug report, which
often names the fix. `describe: true` runs `hindfix describe` after validation:
it looks up the linked GitHub issue (with `github-token`) and has an AI rewrite
it, or the commit message, as a symptom-only report. The rewrite is the
`[describe] cmd` in `hindfix.toml` and runs **on the runner, not in Docker**:
by default Claude Code headless with no tools, Sonnet, capped at $0.50 per task.
The action installs Claude Code from Anthropic's signed apt repo when `claude`
isn't on PATH, and it authenticates with the `ANTHROPIC_API_KEY` in the step's
env. Off by default because it costs a model call per task. Descriptions are
saved with the tasks, so with state each task is described once.

## Keys: API key or subscription token

Use an **`ANTHROPIC_API_KEY`** (pay as you go, billed to that API account): it
is the default and what this README shows. A team running the action in its
own CI may instead use **its own `CLAUDE_CODE_OAUTH_TOKEN`** (from
`claude setup-token`), which Anthropic's docs allow for your own CI pipelines;
it is tied to one person's subscription and its usage limits, so prefer an API
key for anything shared. Set only one; if both are set, Claude Code uses the
API key. The action never stores, uploads or proxies either outside the runner.

## Security

- **Only run on `workflow_dispatch` and `schedule`** (or `push` to your own
  branches). Never on `pull_request` / `pull_request_target` from forks: the
  benchmark runs the repo's install and test commands and, with an agent, a
  key. The examples use dispatch and schedule only.
- **Least privilege:** give the job only what the state mode needs
  (`contents: write` for `branch`, `actions: read` for `artifact`, otherwise
  `contents: read`), and check out with `persist-credentials: false`.
- **Secrets reach only the agent.** hindfix passes an agent only the
  environment variables its `[agents.<name>]` `env` lists; the install and test
  phases get none. On the Docker backend with the default network allowlist, the
  agent gets a **placeholder**: hindfix's proxy holds the real key and adds it
  only to requests to `api.anthropic.com`. The key is still in the action's own
  environment (hindfix itself, and the `describe` command on the runner);
  `github-token` is used for git and `gh` only.
- **Your code never leaves the runner** except as the agent's model requests
  (to the hosts its `allow_hosts` names). The state branch stays in your repo;
  artifacts stay in your repo's Actions storage.
- Third-party actions used by this action are pinned to commit SHAs;
  pin this action too (`hindfix/action@<sha> # v1`) if your policy requires it.
- Inputs are passed to the scripts through environment variables, never
  pasted into shell code, and are validated (agent names, numbers, branch name).

## Time and cost on standard runners

A standard GitHub-hosted Linux runner has **2 vCPUs and 7 GB RAM** (4 vCPUs / 16 GB
for public repos), and a job may run at most **6 hours**. hindfix runs one
workspace at a time with `memory = "3g"`, `cpus = 2` by default, which fits.

| Phase | Rough time |
| --- | --- |
| Install hindfix, build the Docker images | 1 to 3 min per run (images are rebuilt each run) |
| Validate a candidate (install + tests, 4 times) | about 0.5 to 2 min for a small Python repo; much more if your tests are slow. Roughly half of the candidates become valid tasks. |
| `oracle` / `noop` | seconds per task plus one test run |
| `claude` (Sonnet) | about 1 to 3 min per task, up to the agent's `timeout_s` (900 s) |

So a first run with `limit: 30` on a repo like tomlkit validates about 60
candidates (well under an hour) and later runs skip validation. Keep `limit`
so that `limit × (agents × per-task time)` plus validation stays below
`timeout-minutes` (300 in the examples). Slow test suites: start with
`limit: 5`.

Model cost: on tomlkit, 30 tasks cost Claude Code (Sonnet) $1.62 and Haiku
$0.22 at API prices; the shipped `claude` agent caps each task at $1
(`--max-budget-usd`). Runner minutes are billed at GitHub's standard rate on
private repos and free on public ones.

## Versioning

`hindfix/action@v1` moves with compatible releases of this action. The hindfix
CLI version is pinned separately by `hindfix-version`, so a new hindfix
release changes nothing until you bump it.

## License

Apache-2.0, see [LICENSE](LICENSE) and [NOTICE](NOTICE).
