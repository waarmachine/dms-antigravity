#!/usr/bin/env bash
# End-to-end tests for get-antigravity-usage with stubbed `agy` and fixture SQLite DBs
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
COLLECTOR="$SCRIPT_DIR/get-antigravity-usage"

TMPDIR_TEST=$(mktemp -d)
trap 'rm -rf "$TMPDIR_TEST"' EXIT

PASS=0
FAIL=0

pass() { PASS=$((PASS + 1)); echo "  PASS: $1"; }
fail() { FAIL=$((FAIL + 1)); echo "  FAIL: $1" >&2; }

assert_eq() {
    local desc="$1" expected="$2" actual="$3"
    if [ "$expected" = "$actual" ]; then
        pass "$desc ($actual)"
    else
        fail "$desc: expected '$expected', got '$actual'"
    fi
}

get_val() {
    local output="$1" key="$2"
    printf '%s\n' "$output" | grep "^${key}=" | head -1 | cut -d= -f2-
}

# --- Test 1: Multi-group Pro usage + credits + fresh cache ---
echo "=== Test 1: Multi-group usage, credits, and caching ==="
STUB1="$TMPDIR_TEST/agy-stub-1"
CALL_LOG="$TMPDIR_TEST/stub1.calls"
cat > "$STUB1" <<EOF
#!/usr/bin/env bash
echo "\$*" >> "$CALL_LOG"
if [ "\$1" = "usage" ] && [ "\$2" = "--json" ]; then
    cat <<'JSON'
{"status":"SUCCESS","command":{"name":"usage","data":{"groups":[
  {"name":"Gemini Models","description":"Gemini Flash, Gemini Pro","buckets":[
    {"id":"gemini-weekly","name":"Weekly Limit Remaining","window":"weekly","remaining_fraction":0.75,"reset_time":"2026-12-28T12:00:00Z"},
    {"id":"gemini-5h","name":"Five Hour Limit Remaining","window":"5h","remaining_fraction":0.80,"reset_time":"2026-12-23T18:00:00Z"}
  ]},
  {"name":"Claude and GPT models","description":"Claude Opus, Claude Sonnet","buckets":[
    {"id":"3p-weekly","name":"Weekly Limit Remaining","window":"weekly","remaining_fraction":0.60,"reset_time":"2026-12-29T12:00:00Z"},
    {"id":"3p-5h","name":"Five Hour Limit Remaining","window":"5h","remaining_fraction":1,"reset_time":"1970-01-01T00:00:00Z"}
  ]},
  {"name":"Gemini 4 Argon","description":"Separate Argon quota","buckets":[
    {"id":"argon-weekly","name":"Argon Weekly","window":"weekly","reset_time":"2026-12-30T00:00:00Z"}
  ]}
]}}}
JSON
    exit 0
fi
if [ "\$1" = "-p" ] && [ "\$2" = "/credits" ]; then
    echo '{"status":"SUCCESS","command":{"name":"credits","data":{"remaining_credits":42}}}'
    exit 0
fi
exit 1
EOF
chmod +x "$STUB1"

CACHE1="$TMPDIR_TEST/cache1.json"
OUT1=$(ANTIGRAVITY_AGY="$STUB1" ANTIGRAVITY_GEMINI_DIR="$TMPDIR_TEST/empty-gemini" ANTIGRAVITY_CACHE_FILE="$CACHE1" bash "$COLLECTOR")

assert_eq "AUTH_STATE is ok" "ok" "$(get_val "$OUT1" AUTH_STATE)"
assert_eq "REMAINING_CREDITS is 42" "42" "$(get_val "$OUT1" REMAINING_CREDITS)"
assert_eq "FIVE_HOUR_UTIL picks highest 5h (Gemini 20%)" "20" "$(get_val "$OUT1" FIVE_HOUR_UTIL)"
assert_eq "WEEKLY_UTIL picks highest weekly (Argon exhausted 100%)" "100" "$(get_val "$OUT1" WEEKLY_UTIL)"

GROUPS1=$(get_val "$OUT1" GROUPS_JSON)
assert_eq "3 groups normalized" "3" "$(jq 'length' <<<"$GROUPS1")"
assert_eq "Claude & GPT unused 5h reset cleared" "" "$(jq -r '.[1].fiveHourReset' <<<"$GROUPS1")"
assert_eq "Argon omitted remaining_fraction treated as 100% used" "100" "$(jq -r '.[2].weeklyUtil' <<<"$GROUPS1")"
assert_eq "Argon hasFiveHour is false" "false" "$(jq -r '.[2].hasFiveHour' <<<"$GROUPS1")"

# Second call should hit cache (no extra stub invocations)
BEFORE_CALLS=$(wc -l < "$CALL_LOG")
OUT1_CACHED=$(ANTIGRAVITY_AGY="$STUB1" ANTIGRAVITY_GEMINI_DIR="$TMPDIR_TEST/empty-gemini" ANTIGRAVITY_CACHE_FILE="$CACHE1" bash "$COLLECTOR")
AFTER_CALLS=$(wc -l < "$CALL_LOG")
assert_eq "Second call served from cache" "$BEFORE_CALLS" "$AFTER_CALLS"
assert_eq "Cached AUTH_STATE is ok" "ok" "$(get_val "$OUT1_CACHED" AUTH_STATE)"

# --- Test 2: Fallback to `agy -p "/usage" --output-format json` ---
echo "=== Test 2: Fallback to legacy -p /usage ==="
STUB2="$TMPDIR_TEST/agy-stub-2"
cat > "$STUB2" <<'EOF'
#!/usr/bin/env bash
if [ "$1" = "usage" ]; then
    echo "unknown command: usage" >&2
    exit 1
fi
if [ "$1" = "-p" ] && [ "$2" = "/usage" ]; then
    echo '{"status":"SUCCESS","command":{"name":"usage","data":{"groups":[{"name":"Gemini Models","buckets":[{"id":"g-5h","window":"5h","remaining_fraction":0.5,"reset_time":"2026-12-23T18:00:00Z"}]}]}}}'
    exit 0
fi
exit 1
EOF
chmod +x "$STUB2"

OUT2=$(ANTIGRAVITY_AGY="$STUB2" ANTIGRAVITY_GEMINI_DIR="$TMPDIR_TEST/empty-gemini" ANTIGRAVITY_CACHE_FILE="$TMPDIR_TEST/cache2.json" bash "$COLLECTOR")
assert_eq "Fallback AUTH_STATE is ok" "ok" "$(get_val "$OUT2" AUTH_STATE)"
assert_eq "Fallback FIVE_HOUR_UTIL is 50" "50" "$(get_val "$OUT2" FIVE_HOUR_UTIL)"

# --- Test 3: Not signed in + stale cache preservation ---
echo "=== Test 3: Auth error classification and stale cache fallback ==="
STUB3="$TMPDIR_TEST/agy-stub-3"
cat > "$STUB3" <<'EOF'
#!/usr/bin/env bash
echo '{"status":"ERROR","error":"Authentication required. Run agy login."}'
exit 1
EOF
chmod +x "$STUB3"

OUT3=$(ANTIGRAVITY_AGY="$STUB3" ANTIGRAVITY_GEMINI_DIR="$TMPDIR_TEST/empty-gemini" ANTIGRAVITY_CACHE_FILE="$CACHE1" bash "$COLLECTOR" --force)
assert_eq "AUTH_STATE is not_logged_in" "not_logged_in" "$(get_val "$OUT3" AUTH_STATE)"
assert_eq "Stale cache preserves last FIVE_HOUR_UTIL" "20" "$(get_val "$OUT3" FIVE_HOUR_UTIL)"

# --- Test 4: Missing agy binary ---
echo "=== Test 4: Missing agy binary ==="
OUT4=$(ANTIGRAVITY_AGY="/nonexistent/agy-binary" ANTIGRAVITY_GEMINI_DIR="$TMPDIR_TEST/empty-gemini" ANTIGRAVITY_CACHE_FILE="$TMPDIR_TEST/cache4.json" bash "$COLLECTOR")
assert_eq "Missing agy sets AUTH_STATE=missing" "missing" "$(get_val "$OUT4" AUTH_STATE)"

# --- Test 5: Local SQLite CLI + IDE activity aggregation ---
echo "=== Test 5: Local SQLite CLI + IDE activity ==="
if command -v sqlite3 >/dev/null 2>&1; then
    GDIR="$TMPDIR_TEST/gemini-sql"
    mkdir -p "$GDIR/antigravity-cli" "$GDIR/antigravity" "$GDIR/antigravity-ide" "$GDIR/antigravity-backup"
    TODAY_ISO="$(date -u +%Y-%m-%d) 12:00:00.000000+00:00"
    sqlite3 "$GDIR/antigravity-cli/conversation_summaries.db" "
        CREATE TABLE conversation_summaries (conversation_id text PRIMARY KEY, step_count integer, last_modified_time datetime);
        INSERT INTO conversation_summaries VALUES ('c1', 12, '$TODAY_ISO');
        INSERT INTO conversation_summaries VALUES ('c2', 8, '$TODAY_ISO');
    "
    sqlite3 "$GDIR/antigravity/conversation_summaries.db" "
        CREATE TABLE conversation_summaries (conversation_id text PRIMARY KEY, step_count integer, last_modified_time datetime);
        INSERT INTO conversation_summaries VALUES ('i1', 5, '$TODAY_ISO');
        INSERT INTO conversation_summaries VALUES ('i2', 3, '2026-01-15 10:00:00.000000+00:00');
    "
    sqlite3 "$GDIR/antigravity-ide/conversation_summaries.db" "
        CREATE TABLE conversation_summaries (conversation_id text PRIMARY KEY, step_count integer, last_modified_time datetime);
        INSERT INTO conversation_summaries VALUES ('i1', 5, '$TODAY_ISO');
        INSERT INTO conversation_summaries VALUES ('ide1', 10, '$TODAY_ISO');
    "
    sqlite3 "$GDIR/antigravity-backup/conversation_summaries.db" "
        CREATE TABLE conversation_summaries (conversation_id text PRIMARY KEY, step_count integer, last_modified_time datetime);
        INSERT INTO conversation_summaries VALUES ('bak1', 999, '$TODAY_ISO');
    "
    OUT5=$(ANTIGRAVITY_AGY="$STUB1" ANTIGRAVITY_GEMINI_DIR="$GDIR" ANTIGRAVITY_CACHE_FILE="$CACHE1" bash "$COLLECTOR")
    assert_eq "HAS_LOCAL_STATS is true" "true" "$(get_val "$OUT5" HAS_LOCAL_STATS)"
    assert_eq "TODAY_SESSIONS deduplicates CLI+App+IDE and skips backup (4)" "4" "$(get_val "$OUT5" TODAY_SESSIONS)"
    assert_eq "TODAY_STEPS deduplicates CLI+App+IDE and skips backup (35)" "35" "$(get_val "$OUT5" TODAY_STEPS)"
    assert_eq "ALLTIME_SESSIONS is 5" "5" "$(get_val "$OUT5" ALLTIME_SESSIONS)"
    assert_eq "ALLTIME_STEPS is 38" "38" "$(get_val "$OUT5" ALLTIME_STEPS)"
    assert_eq "FIRST_SESSION is 2026-01-15" "2026-01-15" "$(get_val "$OUT5" FIRST_SESSION)"

    # Alternate timestamp formats + per-conversation DB fallback
    GDIR2="$TMPDIR_TEST/gemini2"
    mkdir -p "$GDIR2/antigravity-cli/conversations"
    NOW_S=$(date +%s)
    GO_TS="$(date -u +'%Y-%m-%d %H:%M:%S').123456789 +0000 UTC"
    sqlite3 "$GDIR2/antigravity-cli/conversation_summaries.db" "
        CREATE TABLE conversation_summaries (conversation_id text PRIMARY KEY, step_count integer, last_modified_time, last_user_input_time);
        INSERT INTO conversation_summaries VALUES ('go1', 1, '$GO_TS', NULL);
        INSERT INTO conversation_summaries VALUES ('sec1', 2, $NOW_S, NULL);
        INSERT INTO conversation_summaries VALUES ('ms1', 3, $((NOW_S * 1000)), NULL);
        INSERT INTO conversation_summaries VALUES ('txt1', 4, '$NOW_S', NULL);
        INSERT INTO conversation_summaries VALUES ('ui1', 5, '2026-01-15 10:00:00', '$TODAY_ISO');
    "
    touch "$GDIR2/antigravity-cli/conversations/go1.db" "$GDIR2/antigravity-cli/conversations/newconv.db"
    OUT6=$(ANTIGRAVITY_AGY="$STUB1" ANTIGRAVITY_GEMINI_DIR="$GDIR2" ANTIGRAVITY_CACHE_FILE="$CACHE1" bash "$COLLECTOR")
    assert_eq "Alt formats + conv files: TODAY_SESSIONS (6)" "6" "$(get_val "$OUT6" TODAY_SESSIONS)"
    assert_eq "Alt formats + conv files: TODAY_STEPS (15)" "15" "$(get_val "$OUT6" TODAY_STEPS)"

    # Only per-conversation DBs present (no summaries index)
    GDIR3="$TMPDIR_TEST/gemini3"
    mkdir -p "$GDIR3/antigravity-cli/conversations"
    touch "$GDIR3/antigravity-cli/conversations/a.db" "$GDIR3/antigravity-cli/conversations/b.db"
    OUT7=$(ANTIGRAVITY_AGY="$STUB1" ANTIGRAVITY_GEMINI_DIR="$GDIR3" ANTIGRAVITY_CACHE_FILE="$CACHE1" bash "$COLLECTOR")
    assert_eq "Conv-files only: HAS_LOCAL_STATS" "true" "$(get_val "$OUT7" HAS_LOCAL_STATS)"
    assert_eq "Conv-files only: TODAY_SESSIONS (2)" "2" "$(get_val "$OUT7" TODAY_SESSIONS)"
else
    echo "  SKIP: sqlite3 not installed"
fi

echo ""
echo "Results: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ] || exit 1
