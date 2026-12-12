#!/usr/bin/env bash
# Install hindfix==$HFA_VERSION into its own venv, with the Python from setup-python.
set -euo pipefail
# shellcheck source=lib.sh
. "$(dirname "$0")/lib.sh"

python="${HFA_PYTHON:-}"
[ -n "$python" ] || python="$(command -v python3)"
venv="${HFA_WORK:?}/venv"
"$python" -m venv "$venv"
"$venv/bin/python" -m pip install --quiet --disable-pip-version-check "hindfix==${HFA_VERSION:?}" \
  || die "pip install hindfix==$HFA_VERSION failed (is that version on PyPI?)"
"$venv/bin/hindfix" --help >/dev/null || die "hindfix installed but does not start"
note "installed hindfix $("$venv/bin/python" -c 'import importlib.metadata as m; print(m.version("hindfix"))')"
set_output venv "$venv"
