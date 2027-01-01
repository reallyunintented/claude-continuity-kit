#!/usr/bin/env bash
# Test all hooks: memory-guard, session-reminder, handoff-surface, session-snapshot.
# Usage: ./test.sh
set -uo pipefail
unset CLAUDE_PROJECT_DIR  # set when this runs inside Claude Code

HOOK_MEMORY="./hooks/memory-guard.sh"
HOOK_SESSION="./hooks/session-reminder.sh"
HOOK_HANDOFF="./hooks/handoff-surface.sh"
HOOK_SNAPSHOT="./hooks/session-snapshot.sh"

for f in "$HOOK_MEMORY" "$HOOK_SESSION" "$HOOK_HANDOFF" "$HOOK_SNAPSHOT"; do
    if [[ ! -x "$f" ]]; then
        echo "ERROR: $f is not executable or does not exist."
        echo "Run: chmod +x $f"
        exit 1
    fi
done

if ! command -v jq >/dev/null 2>&1; then
    echo "ERROR: jq is required for the memory-guard hook to function."
    exit 1
fi

PASS=0
FAIL=0

run_memory_test() {
    local name="$1"
    local stdin_data="$2"
    local expect_checklist="$3"  # "yes" or "no"

    local out exit_code
    # Claude only sees additionalContext on stdout here, never stderr.
    out=$(bash "$HOOK_MEMORY" <<<"$stdin_data" 2>/dev/null \
        | jq -r 'select(.hookSpecificOutput.hookEventName == "PreToolUse")
                 | .hookSpecificOutput.additionalContext // empty' 2>/dev/null)
    exit_code=$?

    local has_checklist="no"
    [[ "$out" == *"[memory-guard]"* ]] && has_checklist="yes"

    if [[ "$exit_code" -eq 0 ]] && [[ "$has_checklist" == "$expect_checklist" ]]; then
        echo "  PASS: $name"
        PASS=$((PASS+1))
    else
        echo "  FAIL: $name (exit=$exit_code, checklist=$has_checklist, expected=$expect_checklist)"
        FAIL=$((FAIL+1))
    fi
}

run_session_test() {
    local out exit_code
    out=$(bash "$HOOK_SESSION" </dev/null 2>/dev/null)
    exit_code=$?

    if [[ "$exit_code" -eq 0 ]] && [[ "$out" == *"[memory-kit]"* ]]; then
        echo "  PASS: session-reminder emits on SessionStart"
        PASS=$((PASS+1))
    else
        echo "  FAIL: session-reminder (exit=$exit_code, output=$out)"
        FAIL=$((FAIL+1))
    fi
}

TMPHOME=""
cleanup_handoff() {
    [[ -n "${TMPHOME:-}" && -d "$TMPHOME" ]] && rm -rf "$TMPHOME"
}
trap cleanup_handoff EXIT

run_handoff_test() {
    local name="$1"
    local setup_cmd="$2"
    local expect_output="$3"  # "yes" or "no"

    TMPHOME=$(mktemp -d)
    rm -rf "$TMPHOME/.claude"
    mkdir -p "$TMPHOME/.claude/plans"
    eval "$setup_cmd"

    local out exit_code
    out=$(HOME="$TMPHOME" bash "$HOOK_HANDOFF" </dev/null 2>/dev/null)
    exit_code=$?

    local has_output="no"
    [[ -n "$out" ]] && has_output="yes"

    if [[ "$exit_code" -eq 0 ]] && [[ "$has_output" == "$expect_output" ]]; then
        echo "  PASS: $name"
        PASS=$((PASS+1))
    else
        echo "  FAIL: $name (exit=$exit_code, output=$has_output, expected=$expect_output)"
        FAIL=$((FAIL+1))
    fi

    rm -rf "$TMPHOME"
    TMPHOME=""
}

echo "Testing memory-guard hook..."
echo ""

run_memory_test "memory path emits checklist" \
    '{"tool_input":{"file_path":"/home/x/.claude/projects/foo/memory/bar.md"}}' \
    "yes"

run_memory_test "non-memory path stays silent" \
    '{"tool_input":{"file_path":"/tmp/unrelated.md"}}' \
    "no"

run_memory_test "malformed JSON does not crash" \
    'not json at all' \
    "no"

run_memory_test "empty input does not crash" \
    '' \
    "no"

echo ""
echo "Testing session-reminder hook..."
echo ""

run_session_test

echo ""
echo "Testing handoff-surface hook..."
echo ""

run_handoff_test "fresh handoff surfaces" \
    "echo 'test handoff' > \"\$TMPHOME/.claude/plans/handoff-2026-04-23-topic.md\"" \
    "yes"

run_handoff_test "no plans dir stays silent" \
    "rm -rf \"\$TMPHOME/.claude/plans\"" \
    "no"

run_handoff_test "empty plans dir stays silent" \
    ":" \
    "no"

run_handoff_test "stale handoff (old mtime) stays silent" \
    "echo 'old' > \"\$TMPHOME/.claude/plans/handoff-2024-01-01-old.md\"; touch -d '30 days ago' \"\$TMPHOME/.claude/plans/handoff-2024-01-01-old.md\"" \
    "no"

run_handoff_test "unrelated files in plans dir ignored" \
    "echo 'not a handoff' > \"\$TMPHOME/.claude/plans/random.md\"" \
    "no"

run_snapshot_test() {
    local name="$1"
    local setup_cmd="$2"
    local expect_written="$3" # "yes" or "no" — whether hook should write a NEW file
    local expect_content="$4" # substring to find in newly written file (ignored when "no")

    TMPHOME=$(mktemp -d)
    mkdir -p "$TMPHOME/.claude/plans"
    eval "$setup_cmd"

    # Count files before so we detect only hook-written files.
    local before_count exit_code after_count
    before_count=$(find "$TMPHOME/.claude/plans" -maxdepth 1 -type f -name '*.md' 2>/dev/null | wc -l)

    HOME="$TMPHOME" bash "$HOOK_SNAPSHOT" </dev/null 2>/dev/null
    exit_code=$?

    after_count=$(find "$TMPHOME/.claude/plans" -maxdepth 1 -type f -name '*.md' 2>/dev/null | wc -l)

    local file_written="no"
    (( after_count > before_count )) && file_written="yes"

    local content_ok="yes"
    if [[ "$expect_written" == "yes" && -n "$expect_content" ]]; then
        local newest
        newest=$(find "$TMPHOME/.claude/plans" -maxdepth 1 -type f -name '*.md' \
            -printf '%T@ %p\n' 2>/dev/null | sort -rn | head -n1 | cut -d' ' -f2-)
        grep -q "$expect_content" "$newest" 2>/dev/null || content_ok="no"
    fi

    if [[ "$exit_code" -eq 0 ]] && [[ "$file_written" == "$expect_written" ]] && [[ "$content_ok" == "yes" ]]; then
        echo "  PASS: $name"
        PASS=$((PASS+1))
    else
        echo "  FAIL: $name (exit=$exit_code, written=$file_written, expected=$expect_written, content_ok=$content_ok)"
        FAIL=$((FAIL+1))
    fi

    rm -rf "$TMPHOME"
    TMPHOME=""
}

echo ""
echo "Testing session-snapshot hook..."
echo ""

run_snapshot_test "writes snapshot on clean exit" \
    ":" \
    "yes" "Auto-snapshot"

run_snapshot_test "includes git info when in repo" \
    ":" \
    "yes" "Branch"

run_snapshot_test "writes its own file next to a fresh handoff" \
    "echo 'manual handoff' > \"\$TMPHOME/.claude/plans/handoff-$(date +%Y-%m-%d)-manual.md\"" \
    "yes" "Auto-snapshot"

# check NAME CONDITION... : passes when the condition command succeeds.
check() {
    local name="$1"; shift
    if "$@"; then
        echo "  PASS: $name"; PASS=$((PASS+1))
    else
        echo "  FAIL: $name"; FAIL=$((FAIL+1))
    fi
}
snapshot_in() { (cd "$1" && HOME="$TMPHOME" bash "$HERE/$HOOK_SNAPSHOT" </dev/null); }
surface_in() { (cd "$1" && HOME="$TMPHOME" bash "$HERE/$HOOK_HANDOFF" </dev/null 2>/dev/null); }
new_home() {
    [[ -n "$TMPHOME" ]] && rm -rf "$TMPHOME"
    TMPHOME=$(mktemp -d)
    PLANS="$TMPHOME/.claude/plans"
    mkdir -p "$PLANS" "$TMPHOME/a" "$TMPHOME/b"
}
has() { [[ "$1" == *"$2"* ]]; }
lacks() { [[ "$1" != *"$2"* ]]; }
HERE=$PWD
TODAY=$(date +%Y-%m-%d)

new_home
check "snapshot prints nothing" test -z "$(snapshot_in "$TMPHOME/a" 2>&1)"
check "snapshot surfaces in the same directory" has "$(surface_in "$TMPHOME/a")" "Auto-snapshot"
check "snapshot stays out of other directories" lacks "$(surface_in "$TMPHOME/b")" "Auto-snapshot"
snapshot_in "$TMPHOME/b"
check "second project gets its own snapshot" has "$(surface_in "$TMPHOME/b")" "$TMPHOME/b"
check "first project's snapshot survives" has "$(surface_in "$TMPHOME/a")" "$TMPHOME/a"

new_home
git init -q -b main "$TMPHOME/a"
echo "manual handoff" > "$PLANS/handoff-$TODAY-main.md"
touch -d '2 hours ago' "$PLANS/handoff-$TODAY-main.md"
snapshot_in "$TMPHOME/a"
check "snapshot never overwrites a manual handoff" grep -q "manual handoff" "$PLANS/handoff-$TODAY-main.md"
check "newer snapshot does not hide a manual handoff" has "$(surface_in "$TMPHOME/a")" "manual handoff"

new_home
git init -q -b main "$TMPHOME/a"
git -C "$TMPHOME/a" -c user.name=t -c user.email=t@example.invalid commit -q --allow-empty -m first
git -C "$TMPHOME/a" checkout -q --detach
snapshot_in "$TMPHOME/a"
check "detached HEAD keeps git info" has "$(surface_in "$TMPHOME/a")" "first"

# BSD/macOS find has no -printf.
mkdir "$TMPHOME/bin"
printf '#!/bin/sh\nfor a; do [ "$a" = -printf ] && exit 1; done\nexec %s "$@"\n' "$(command -v find)" > "$TMPHOME/bin/find"
chmod +x "$TMPHOME/bin/find"
echo "portable handoff" > "$PLANS/handoff-$TODAY-topic.md"
check "surfaces without GNU find" has "$(PATH="$TMPHOME/bin:$PATH" surface_in "$TMPHOME/a")" "portable handoff"

echo ""
echo "Testing skills and commands..."
echo ""
for f in skills/*/SKILL.md commands/*.md; do
    check "$f has a description" grep -q '^description: .' <(awk 'NR==1 && $0!="---"{exit} NR>1 && $0=="---"{exit} NR>1' "$f")
done

echo ""
echo "Passed: $PASS, Failed: $FAIL"
[[ $FAIL -eq 0 ]] && exit 0 || exit 1
