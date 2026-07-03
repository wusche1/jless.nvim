#!/usr/bin/env bash
# End-to-end test: drives the real plugin in nvim inside tmux and asserts on
# the rendered screen. Requires: tmux, jq, nvim >= 0.10, and a jless binary
# (bin/jless from ./build.sh, or a patched jless on PATH).
set -euo pipefail
cd "$(dirname "$0")/.."

FIX="$PWD/tests/fixtures/sample.jsonl"
S=jless_nvim_e2e
fail() {
    echo "FAIL: $1"
    tmux capture-pane -pt $S 2>/dev/null | head -20 || true
    tmux kill-session -t $S 2>/dev/null || true
    exit 1
}

tmux kill-session -t $S 2>/dev/null || true
tmux set -s set-clipboard on 2>/dev/null || true
tmux new-session -d -s $S -e SSH_TTY=/dev/pts/0 "nvim -u tests/e2e_init.lua --noplugin $FIX"
sleep 4

screen() { tmux capture-pane -pt $S; }

# renders: text rows bare (no quotes, no [N]: labels), numeric list compacted
# (collapsed container previews keep quotes by design, so match whole rows)
screen | grep -qE '^\s*[0-9]+\s+line one$' || fail "text rows not rendered bare (unpatched jless?)"
screen | grep -q "1 2 3" || fail "numeric list not compacted"

# path yank resolves through the side channel against the original file
tmux send-keys -t $S J y p
sleep 2
screen | grep -q "Copied path" || fail "yp did not resolve a path"

# R re-renders and restores the focused record
tmux send-keys -t $S R
sleep 6
screen | grep -q "line one" || fail "view did not survive R"

# q quits and cleans up the buffer
tmux send-keys -t $S q
sleep 1.5
screen | grep -q "line one" && fail "q did not close the view"

tmux kill-session -t $S 2>/dev/null || true
echo "e2e OK"
