#!/usr/bin/env bash
# Fail the step on hindfix's exit code: 3 means a control check failed (oracle
# below 100% or noop above 0%), which fails unless fail-on-controls is false.
set -euo pipefail
# shellcheck source=lib.sh
. "$(dirname "$0")/lib.sh"

rc="${HFA_EXIT:-}"
log="${HFA_STATE_DIR:?}/hindfix.log"
problems() { grep '^control check failed: ' "$log" 2>/dev/null | sed 's/^control check failed: //' | paste -sd ';' - || true; }
case "$rc" in
  0) note "done" ;;
  3)
    if [ "${HFA_FAIL_ON_CONTROLS:-true}" = true ]; then
      die "control check failed: $(problems). The harness is not trustworthy for this repo: see the report and logs (or set fail-on-controls: false)"
    fi
    echo "::warning title=hindfix::control check failed: $(problems) (not failing: fail-on-controls is false)"
    ;;
  "") die "hindfix did not finish" ;;
  *) die "hindfix exited $rc: see the log above and the artifact ${HFA_ARTIFACT:-}" ;;
esac
