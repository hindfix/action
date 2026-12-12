#!/usr/bin/env bash
# Run hindfix all (mine -> validate -> [describe] -> run -> report) in the
# checkout, with the state in $HFA_STATE_DIR. Never fails on hindfix's own exit
# code: the state is saved and the report uploaded first, and the verdict step
# decides. The exit code is published as the step output exit-code.
set -euo pipefail
# shellcheck source=lib.sh
. "$(dirname "$0")/lib.sh"

workdir="${HFA_WORKDIR:?}"
state_dir="${HFA_STATE_DIR:?}"
hindfix="${HFA_VENV:?}/bin/hindfix"
export HINDFIX_STATE_DIR="$state_dir"
# describe looks up linked GitHub issues with gh: give it the token.
export GH_TOKEN="${HFA_TOKEN:-${GH_TOKEN:-}}"
# The token is for gh and the state branch only; agents never get it (hindfix
# passes an agent only the env names its config lists).
cd "$workdir"

if [ "${HFA_INIT_NEEDED:-false}" = true ] && [ ! -f hindfix.toml ]; then
  "$hindfix" init
  note "wrote a default hindfix.toml (hindfix init); commit your own to change install/test commands or agents"
fi
cp hindfix.toml "$state_dir/hindfix.toml"

read -r -a agents <<<"${HFA_AGENTS:?}"
# Unknown agent names would only fail after mining and validation: check now.
unknown="$("${HFA_VENV}/bin/python" -I -c '
import sys, tomllib
with open("hindfix.toml", "rb") as f:
    known = {"oracle", "noop", *tomllib.load(f).get("agents", {})}
print(" ".join(a for a in sys.argv[1:] if a not in known))
' "${agents[@]}")" || die "could not read hindfix.toml in $workdir"
[ -z "$unknown" ] || die "unknown agent(s): $unknown. Define them as [agents.<name>] in hindfix.toml (built in: oracle, noop)"
args=()
for a in "${agents[@]}"; do args+=(--agent "$a"); done
args+=(--limit "${HFA_LIMIT:?}" --json "$state_dir/summary.json")
[ "${HFA_DESCRIBE:-false}" = true ] && args+=(--describe)

note "hindfix all $workdir ${args[*]}"
rc=0
"$hindfix" all "$workdir" "${args[@]}" 2>&1 | tee "$state_dir/hindfix.log" || rc="${PIPESTATUS[0]}"
note "hindfix exited $rc"
set_output exit-code "$rc"
