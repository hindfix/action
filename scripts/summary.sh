#!/usr/bin/env bash
# Append report.md to the job summary and publish the step outputs from
# summary.json: controls-ok, summary-json, results.
set -euo pipefail
# shellcheck source=lib.sh
. "$(dirname "$0")/lib.sh"

state_dir="${HFA_STATE_DIR:?}"
summary="$state_dir/summary.json"
rc="${HFA_EXIT:-}"
out="${GITHUB_STEP_SUMMARY:-/dev/null}"

{
  echo "## hindfix"
  echo
  case "${HFA_STATE:-none}" in
    branch) where="branch \`${HFA_STATE_BRANCH:-}\`" ;;
    artifact) where="artifact \`${HFA_STATE_ARTIFACT:-}\`" ;;
    *) where="" ;;
  esac
  if [ -n "$where" ]; then
    if [ "${HFA_RESTORED:-false}" = true ]; then
      echo "State restored from $where: tasks validated in earlier runs were not validated again."
    else
      echo "No earlier state in $where: this run validated from scratch and saved its state there."
    fi
  else
    echo "State: none (every candidate was validated in this run)."
  fi
  if [ "${HFA_INIT_NEEDED:-false}" = true ]; then
    echo
    echo "> **No \`hindfix.toml\` in the repo:** this run used the default from \`hindfix init\`."
    echo "> It is in the artifact \`${HFA_ARTIFACT:-}\`; commit it (and adjust install/test) to make runs reproducible."
  fi
  echo
  echo "Full HTML report, logs and patches: artifact \`${HFA_ARTIFACT:-}\`."
  echo
} >>"$out"

if [ -f "$state_dir/report.md" ]; then
  # A job summary may be at most 1 MiB: cut a very long report (the artifact has all of it).
  max=$((900 * 1024))
  if [ "$(wc -c <"$state_dir/report.md")" -gt "$max" ]; then
    head -c "$max" "$state_dir/report.md" >>"$out"
    printf '\n\n_(report cut here: see report.md in the artifact)_\n' >>"$out"
  else
    cat "$state_dir/report.md" >>"$out"
  fi
else
  {
    echo "**hindfix stopped before writing a report** (exit code ${rc:-unknown}). Last lines of its log:"
    echo
    echo '```'
    tail -n 30 "$state_dir/hindfix.log" 2>/dev/null || echo "(no log)"
    echo '```'
  } >>"$out"
fi

if [ -f "$summary" ]; then
  "${HFA_VENV:?}/bin/python" -I "$(dirname "$0")/state.py" outputs "$summary" >>"${GITHUB_OUTPUT:?}"
  set_output summary-json "$summary"
else
  set_output controls-ok ""
  set_output results "{}"
  set_output summary-json ""
fi
