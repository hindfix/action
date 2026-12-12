#!/usr/bin/env bash
# Validate the inputs and the checkout, then publish normalised values as step
# outputs for the later steps. Inputs arrive as INPUT_* environment variables
# (never interpolated into this script).
set -euo pipefail
# shellcheck source=lib.sh
. "$(dirname "$0")/lib.sh"

# ---- agents: space, comma or newline separated names
agents_raw="${INPUT_AGENTS:-}"
agents_raw="${agents_raw//,/ }"
agents_raw="$(printf '%s' "$agents_raw" | tr '\n\r\t' '   ')"
agents=()
for a in $agents_raw; do
  [[ "$a" =~ ^[A-Za-z0-9][A-Za-z0-9_.+-]*$ ]] || die "input agents: '$a' is not a valid agent name (letters, digits, _ . + -)"
  dup=false
  for b in ${agents[@]+"${agents[@]}"}; do [ "$a" = "$b" ] && dup=true; done
  $dup || agents+=("$a")
done
[ "${#agents[@]}" -gt 0 ] || die "input agents is empty: give at least one agent, e.g. 'oracle noop'"

# ---- limit
limit="${INPUT_LIMIT:-}"
[[ "$limit" =~ ^[1-9][0-9]{0,4}$ ]] || die "input limit must be a positive whole number, got '$limit'"

# ---- hindfix version: a pinned release, passed to pip as hindfix==<version>
version="${INPUT_HINDFIX_VERSION:-}"
[[ "$version" =~ ^[0-9]+(\.[0-9]+)*([abc]|rc|\.post|\.dev)?[0-9]*$ ]] \
  || die "input hindfix-version must be a release number like 0.1.1, got '$version'"

# ---- state
state="${INPUT_STATE:-}"
case "$state" in
  branch | artifact | none) ;;
  *) die "input state must be branch, artifact or none, got '$state'" ;;
esac
state_branch="${INPUT_STATE_BRANCH:-}"
if [ "$state" = branch ]; then
  git check-ref-format --branch "$state_branch" >/dev/null 2>&1 \
    || die "input state-branch: '$state_branch' is not a valid branch name"
fi

describe="$(parse_bool describe "${INPUT_DESCRIBE:-}")"
fail_on_controls="$(parse_bool fail-on-controls "${INPUT_FAIL_ON_CONTROLS:-}")"

artifact="${INPUT_ARTIFACT_NAME:-}"
[[ "$artifact" =~ ^[A-Za-z0-9][A-Za-z0-9_.-]{0,99}$ ]] \
  || die "input artifact-name must be letters, digits, _ . - (at most 100), got '$artifact'"
state_artifact="${INPUT_STATE_ARTIFACT_NAME:-}"
[ -n "$state_artifact" ] || state_artifact="$artifact-state"
[[ "$state_artifact" =~ ^[A-Za-z0-9][A-Za-z0-9_.-]{0,99}$ ]] \
  || die "input state-artifact-name must be letters, digits, _ . - (at most 100), got '$state_artifact'"
[ "$state_artifact" != "$artifact" ] || die "state-artifact-name must differ from artifact-name"

# ---- the checkout: a git repo root, with full history
wd_in="${INPUT_WORKING_DIRECTORY:-.}"
[ -d "$wd_in" ] || die "input working-directory: '$wd_in' is not a directory"
workdir="$(cd "$wd_in" && pwd -P)"
top="$(git -C "$workdir" rev-parse --show-toplevel 2>/dev/null)" \
  || die "working-directory '$wd_in' is not a git checkout: add actions/checkout (with fetch-depth: 0) before this action"
top="$(cd "$top" && pwd -P)"
[ "$top" = "$workdir" ] \
  || die "working-directory must be the root of the checkout ($top), not a subdirectory: hindfix mines the whole repo"
if [ "$(git -C "$workdir" rev-parse --is-shallow-repository)" = true ]; then
  die "the checkout is shallow, but mining needs the full history: set 'fetch-depth: 0' on actions/checkout"
fi
git -C "$workdir" rev-parse --verify -q HEAD >/dev/null || die "the checkout has no commits"

# ---- Docker: hindfix's sandbox backend
command -v docker >/dev/null 2>&1 || die "docker is not installed: use a Linux runner with Docker (e.g. ubuntu-latest)"
docker info >/dev/null 2>&1 || die "docker is installed but not running or not reachable: use a Linux runner with Docker (e.g. ubuntu-latest)"

# ---- keys: fail now rather than after an hour of validation
has_key=false
if [ -n "${ANTHROPIC_API_KEY:-}" ] || [ -n "${CLAUDE_CODE_OAUTH_TOKEN:-}" ]; then has_key=true; fi
for a in "${agents[@]}"; do
  if [ "$a" = claude ] && ! $has_key; then
    die "agent 'claude' needs ANTHROPIC_API_KEY (or your own CLAUDE_CODE_OAUTH_TOKEN) in the step's env: add 'env: ANTHROPIC_API_KEY: \${{ secrets.ANTHROPIC_API_KEY }}'"
  fi
done
if [ "$describe" = true ] && ! $has_key; then
  die "describe: true runs Claude Code on the runner and needs ANTHROPIC_API_KEY (or CLAUDE_CODE_OAUTH_TOKEN) in the step's env"
fi

init_needed=false
[ -f "$workdir/hindfix.toml" ] || init_needed=true

work="${RUNNER_TEMP:?RUNNER_TEMP is not set}/hindfix-action-$artifact"
rm -rf "$work"
mkdir -p "$work/state"

set_output agents "${agents[*]}"
set_output limit "$limit"
set_output hindfix-version "$version"
set_output state "$state"
set_output state-branch "$state_branch"
set_output describe "$describe"
set_output fail-on-controls "$fail_on_controls"
set_output artifact-name "$artifact"
set_output state-artifact-name "$state_artifact"
set_output workdir "$workdir"
set_output work "$work"
set_output state-dir "$work/state"
set_output init-needed "$init_needed"

note "agents: ${agents[*]}; limit $limit; hindfix $version; state: $state; describe: $describe"
$init_needed && note "no hindfix.toml in $workdir: hindfix init will write a default one"
exit 0
