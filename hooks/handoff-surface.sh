#!/usr/bin/env bash
# handoff-surface: SessionStart hook that surfaces, when reasonably fresh:
#   1. the newest handoff-*.md in ~/.claude/plans/ (written on purpose), and
#   2. the automatic snapshot of this same directory (see session-snapshot.sh).
#
# - Silent when neither exists or both are older than HANDOFF_MAX_AGE_DAYS
#   (default 14).
# - Prints to stdout: that is what Claude Code adds to Claude's context. Claude
#   never sees stderr from a hook that exits 0.
#
# Part of claude-continuity-kit — https://github.com/reallyunintented/claude-continuity-kit

set -u

PLANS_DIR="${HOME}/.claude/plans"
MAX_AGE_DAYS="${HANDOFF_MAX_AGE_DAYS:-14}"
DIR="${CLAUDE_PROJECT_DIR:-$PWD}"

[[ -d "$PLANS_DIR" ]] || exit 0

fresh() { [[ -r "$1" && -n "$(find "$1" -type f -mtime "-${MAX_AGE_DAYS}" 2>/dev/null)" ]]; }

newest=""
for f in "$PLANS_DIR"/handoff-*.md; do
    fresh "$f" || continue
    # Kit versions up to 0.4.0 saved snapshots under handoff names.
    [[ "$(head -n1 "$f")" == "# Auto-snapshot"* ]] && continue
    [[ -z "$newest" || "$f" -nt "$newest" ]] && newest="$f"
done

if [[ -n "$newest" ]]; then
    echo "[handoff-kit] Pending handoff from a previous session: $newest"
    echo ""
    cat "$newest"
    echo ""
    echo "[handoff-kit] Read the handoff before taking action. It may belong to a different project: if so, leave it alone. Delete the file once it is executed or superseded."
fi

snapshot="$PLANS_DIR/snapshot-$(printf '%s' "$DIR" | cksum | cut -d' ' -f1).md"
if fresh "$snapshot"; then
    echo "[handoff-kit] State of this directory when the last session ended. Orientation only, not a task:"
    echo ""
    cat "$snapshot"
fi

exit 0
