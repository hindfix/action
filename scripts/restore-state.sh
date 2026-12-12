#!/usr/bin/env bash
# Restore the durable hindfix state (tasks, meta, results, patches) into
# $HFA_STATE_DIR, so tasks validated in earlier runs are not validated again.
#   branch:   from the orphan branch $HFA_STATE_BRANCH of this repository
#   artifact: from the newest unexpired state-artifact-name artifact in this
#             repository (never one uploaded by a run from a fork)
#   none:     start empty
set -euo pipefail
# shellcheck source=lib.sh
. "$(dirname "$0")/lib.sh"

state_dir="${HFA_STATE_DIR:?}"
work="${HFA_WORK:?}"
py="${HFA_VENV:?}/bin/python"
helper="$(dirname "$0")/state.py"
mkdir -p "$state_dir"
mask_token

restored=false
case "${HFA_STATE:?}" in
  none)
    note "state: none, starting from scratch (every candidate is validated again)"
    ;;
  branch)
    branch="${HFA_STATE_BRANCH:?}"
    export HFA_STATE_GIT="$work/state-git"
    rm -rf "$HFA_STATE_GIT"
    git init -q "$HFA_STATE_GIT"
    state_git remote add origin "$(state_remote_url)"
    if remote_branch_exists "$branch"; then
      state_git fetch -q --depth=1 origin "refs/heads/$branch" \
        || die "could not fetch state branch '$branch'"
      state_git checkout -q -f -B "$branch" FETCH_HEAD
      n="$("$py" -I "$helper" copy-subset "$HFA_STATE_GIT" "$state_dir")"
      note "state: restored $n files from branch '$branch' ($(state_git rev-parse --short HEAD))"
      restored=true
    else
      note "state: branch '$branch' does not exist yet; it is created when this run saves its state"
    fi
    ;;
  artifact)
    export GH_TOKEN="${HFA_TOKEN:-}"
    name="${HFA_STATE_ARTIFACT:?}"
    repo="${GITHUB_REPOSITORY:?}"
    err="$work/gh-error.txt"
    id="$(gh api "repos/$repo/actions/artifacts?name=$name&per_page=100" \
      --jq '[.artifacts[] | select(.expired == false and .workflow_run.head_repository_id == .workflow_run.repository_id)] | sort_by(.created_at) | reverse | .[0].id // empty' 2>"$err")" \
      || die "could not list artifacts of $repo ($(tail -n 1 "$err")): state: artifact needs 'permissions: actions: read'"
    if [ -n "$id" ]; then
      zip="$work/state.zip"
      gh api "repos/$repo/actions/artifacts/$id/zip" >"$zip" 2>"$err" \
        || die "could not download artifact $name ($id): $(tail -n 1 "$err")"
      mkdir -p "$work/state-in"
      unzip -q -o "$zip" -d "$work/state-in"
      n="$("$py" -I "$helper" copy-subset "$work/state-in" "$state_dir")"
      note "state: restored $n files from artifact $name ($id)"
      restored=true
    else
      note "state: no artifact named $name yet; this run uploads one"
    fi
    ;;
  *) die "unknown state mode '$HFA_STATE'" ;;
esac
set_output restored "$restored"
