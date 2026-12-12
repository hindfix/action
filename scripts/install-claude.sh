#!/usr/bin/env bash
# describe: true runs the [describe] cmd of hindfix.toml on the runner itself
# (Claude Code headless, no tools). Install Claude Code from Anthropic's signed
# apt repo (the same source hindfix's agent image uses) if it isn't on PATH.
set -euo pipefail
# shellcheck source=lib.sh
. "$(dirname "$0")/lib.sh"

if command -v claude >/dev/null 2>&1; then
  note "claude already installed: $(claude --version 2>/dev/null || echo unknown version)"
  exit 0
fi
command -v apt-get >/dev/null 2>&1 || die "describe: claude is not on PATH and this runner has no apt-get: install Claude Code before this step"
sudo install -d -m 0755 /etc/apt/keyrings
curl -fsSL https://downloads.claude.ai/keys/claude-code.asc | sudo tee /etc/apt/keyrings/claude-code.asc >/dev/null
echo "deb [signed-by=/etc/apt/keyrings/claude-code.asc] https://downloads.claude.ai/claude-code/apt/stable stable main" \
  | sudo tee /etc/apt/sources.list.d/claude-code.list >/dev/null
sudo apt-get update -qq
sudo apt-get install -y -qq --no-install-recommends claude-code >/dev/null
note "installed $(claude --version)"
