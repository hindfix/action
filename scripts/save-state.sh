#!/usr/bin/env bash
# Save the durable hindfix state.
#   branch:   commit it to the orphan branch $HFA_STATE_BRANCH and push. Each
#             attempt starts from the branch's current tip and copies this run's
#             files over it (new runs are added, tasks validated by both runs
#             take this run's copy), so a concurrent push is merged, not lost.
#             Up to 5 attempts, then the step fails with git's message.
#   artifact: stage it in $HFA_WORK/state-out for the upload step.
#   none:     nothing.
set -euo pipefail
# shellcheck source=lib.sh
. "$(dirname "$0")/lib.sh"

state_dir="${HFA_STATE_DIR:?}"
work="${HFA_WORK:?}"
py="${HFA_VENV:?}/bin/python"
helper="$(dirname "$0")/state.py"
mask_token

case "${HFA_STATE:?}" in
  none) exit 0 ;;
  artifact)
    rm -rf "$work/state-out"
    mkdir -p "$work/state-out"
    n="$("$py" -I "$helper" copy-subset "$state_dir" "$work/state-out")"
    note "state: staged $n files for the state artifact"
    exit 0
    ;;
  branch) ;;
  *) die "unknown state mode '$HFA_STATE'" ;;
esac

branch="${HFA_STATE_BRANCH:?}"
export HFA_STATE_GIT="$work/state-git"
if [ ! -d "$HFA_STATE_GIT/.git" ]; then
  git init -q "$HFA_STATE_GIT"
  state_git remote add origin "$(state_remote_url)"
fi

readme() {
  cat <<EOF
# hindfix state

Written by the [hindfix action](https://github.com/hindfix/action): the tasks
mined and validated from this repository's history, and each run's results and
patches, so later runs skip validation they have already done. Logs and reports
are in each workflow run's artifact, not here.

Safe to delete: the next run starts over. Do not merge this branch.
EOF
}

last_lines() { grep -v -e '^To ' -e '^hint:' "$1" | tail -n 3 | paste -sd ' ' -; }

run_label="${GITHUB_WORKFLOW:-local} run ${GITHUB_RUN_ID:-0}.${GITHUB_RUN_ATTEMPT:-1}"
err="$work/push-error.txt"
for attempt in 1 2 3 4 5; do
  if remote_branch_exists "$branch"; then
    state_git fetch -q --depth=1 origin "refs/heads/$branch" || die "could not fetch state branch '$branch'"
    state_git checkout -q -f -B "$branch" FETCH_HEAD
    state_git clean -q -f -d -x
  else
    # orphan: no history shared with the code branches
    state_git update-ref -d "refs/heads/$branch" 2>/dev/null || true # drop a failed attempt's commit
    state_git symbolic-ref HEAD "refs/heads/$branch"
    state_git read-tree --empty
    find "$HFA_STATE_GIT" -mindepth 1 -maxdepth 1 ! -name .git -exec rm -rf {} +
  fi
  n="$("$py" -I "$helper" copy-subset "$state_dir" "$HFA_STATE_GIT")"
  readme >"$HFA_STATE_GIT/README.md"
  state_git add -A
  if state_git diff --cached --quiet && state_git rev-parse -q --verify HEAD >/dev/null; then
    note "state: branch '$branch' already up to date"
    exit 0
  fi
  state_git -c user.name="github-actions[bot]" \
    -c user.email="41898282+github-actions[bot]@users.noreply.github.com" \
    commit -q -m "hindfix state: $run_label" -m "$n files from ${GITHUB_REPOSITORY:-local} @ ${GITHUB_SHA:-unknown}"
  if state_git push -q origin "HEAD:refs/heads/$branch" 2>"$err"; then
    note "state: pushed $n files to branch '$branch' ($(state_git rev-parse --short HEAD))"
    exit 0
  fi
  note "state: push attempt $attempt failed: $(last_lines "$err")"
  sleep $((attempt * 3))
done
die "could not push the state to branch '$branch' after 5 attempts ($(last_lines "$err")). It needs 'permissions: contents: write', and the branch must not be protected. Use a concurrency group so two runs don't race, or set state: artifact / none"
