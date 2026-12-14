#!/usr/bin/env bash
# Cants run, get the file named on the command line, and nothing else.
set -euo pipefail
work="$(mktemp -d)"
cd "$work"
echo hello > notes.txt
test "$(cant run cat notes.txt)" = hello
mkdir -p "$HOME/.ssh"
echo secret > "$HOME/.ssh/setup-cant-test"
if cant run cat "$HOME/.ssh/setup-cant-test" 2> err.txt; then
  echo "read a file under ~/.ssh" >&2
  exit 1
fi
grep -q "can't" err.txt
rm "$HOME/.ssh/setup-cant-test"
echo "confined: ok"
