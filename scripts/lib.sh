# Shared helpers, sourced by the other scripts. Not executable on its own.
# shellcheck shell=bash

die() {
  # One clear error line in the log and as an annotation, then fail the step.
  echo "::error title=hindfix::$*" >&2
  exit 1
}

note() { echo "hindfix-action: $*"; }

set_output() {
  # set_output NAME VALUE: a single-line step output.
  local name="$1" value="$2"
  case "$value" in *$'\n'*) die "internal: output $name has a newline" ;; esac
  printf '%s=%s\n' "$name" "$value" >>"${GITHUB_OUTPUT:?GITHUB_OUTPUT is not set}"
}

parse_bool() {
  # parse_bool INPUT_NAME VALUE -> prints true or false, or fails.
  local v
  v="$(printf '%s' "$2" | tr '[:upper:]' '[:lower:]')"
  case "$v" in
    true | yes | 1 | on) echo true ;;
    false | no | 0 | off) echo false ;;
    *) die "input $1 must be true or false, got '$2'" ;;
  esac
}

# Git for the state repo ($HFA_STATE_GIT), authenticated with $HFA_TOKEN through
# an http.extraheader passed in the environment (GIT_CONFIG_*): never written to
# a config file, never on a command line.
state_git() {
  local dir="${HFA_STATE_GIT:?}"
  if [ -n "${HFA_TOKEN:-}" ]; then
    local basic
    basic="$(printf 'x-access-token:%s' "$HFA_TOKEN" | base64 | tr -d '\n')"
    GIT_CONFIG_COUNT=1 \
      GIT_CONFIG_KEY_0="http.${HFA_SERVER_URL:-https://github.com}/.extraheader" \
      GIT_CONFIG_VALUE_0="AUTHORIZATION: basic ${basic}" \
      GIT_TERMINAL_PROMPT=0 \
      git -C "$dir" "$@"
  else
    GIT_TERMINAL_PROMPT=0 git -C "$dir" "$@"
  fi
}

mask_token() {
  # The token itself is masked by the runner; mask the derived basic-auth value too.
  if [ -n "${HFA_TOKEN:-}" ] && [ -n "${GITHUB_ACTIONS:-}" ]; then
    echo "::add-mask::$(printf 'x-access-token:%s' "$HFA_TOKEN" | base64 | tr -d '\n')"
  fi
}

state_remote_url() {
  # HFA_STATE_REMOTE overrides the remote (local tests use a bare repo).
  if [ -n "${HFA_STATE_REMOTE:-}" ]; then
    printf '%s' "$HFA_STATE_REMOTE"
  else
    printf '%s/%s.git' "${HFA_SERVER_URL:-https://github.com}" "${GITHUB_REPOSITORY:?GITHUB_REPOSITORY is not set}"
  fi
}

remote_branch_exists() {
  # 0: exists, 1: does not exist; any other git failure ends the step.
  local rc=0
  state_git ls-remote --exit-code --heads origin "refs/heads/$1" >/dev/null || rc=$?
  case "$rc" in
    0) return 0 ;;
    2) return 1 ;;
    *) die "could not read branch '$1' from $(state_remote_url) (git exit $rc): check the github-token input and that the workflow has 'permissions: contents: read' or more" ;;
  esac
}
