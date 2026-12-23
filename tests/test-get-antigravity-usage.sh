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

# --- Test 5: Credits spend & daily quota burn history tracking ---
echo "=== Test 5: Credits spend & daily quota burn history ==="
HIST5="$TMPDIR_TEST/history5.json"
CACHE5="$TMPDIR_TEST/cache5.json"
STUB5A="$TMPDIR_TEST/agy-5a"
STUB5B="$TMPDIR_TEST/agy-5b"
STUB5C="$TMPDIR_TEST/agy-5c"

# Poll 1: baseline (500 credits, Gemini weekly 20% used, reset 2026-12-28)
cat > "$STUB5A" <<'EOF'
#!/usr/bin/env bash
if [ "${1:-}" = "usage" ]; then
    echo '{"status":"SUCCESS","command":{"name":"usage","data":{"groups":[{"name":"Gemini Models","buckets":[{"id":"g-5h","window":"5h","remaining_fraction":0.9,"reset_time":"2026-12-23T22:00:00Z"},{"id":"g-w","window":"weekly","remaining_fraction":0.8,"reset_time":"2026-12-28T22:00:00Z"}]}]}}}'
else
    echo '{"status":"SUCCESS","command":{"name":"credits","data":{"remaining_credits":500}}}'
fi
EOF
# Poll 2: 35 credits spent (500->465), Gemini weekly increased 20%->27.5% (+7.5% burn)
cat > "$STUB5B" <<'EOF'
#!/usr/bin/env bash
if [ "${1:-}" = "usage" ]; then
    echo '{"status":"SUCCESS","command":{"name":"usage","data":{"groups":[{"name":"Gemini Models","buckets":[{"id":"g-5h","window":"5h","remaining_fraction":0.7,"reset_time":"2026-12-23T22:00:00Z"},{"id":"g-w","window":"weekly","remaining_fraction":0.725,"reset_time":"2026-12-28T22:00:00Z"}]}]}}}'
else
    echo '{"status":"SUCCESS","command":{"name":"credits","data":{"remaining_credits":465}}}'
fi
EOF
# Poll 3: credit top-up (465->1000 should NOT record negative spend), weekly window rolled over to 2027-01-04 with 3.0% used (+3.0% burn -> total 10.5%)
cat > "$STUB5C" <<'EOF'
#!/usr/bin/env bash
if [ "${1:-}" = "usage" ]; then
    echo '{"status":"SUCCESS","command":{"name":"usage","data":{"groups":[{"name":"Gemini Models","buckets":[{"id":"g-5h","window":"5h","remaining_fraction":0.95,"reset_time":"2026-12-24T03:00:00Z"},{"id":"g-w","window":"weekly","remaining_fraction":0.97,"reset_time":"2027-01-04T22:00:00Z"}]}]}}}'
else
    echo '{"status":"SUCCESS","command":{"name":"credits","data":{"remaining_credits":1000}}}'
fi
EOF
chmod +x "$STUB5A" "$STUB5B" "$STUB5C"

OUT5A=$(ANTIGRAVITY_AGY="$STUB5A" ANTIGRAVITY_CACHE_FILE="$CACHE5" ANTIGRAVITY_HISTORY_FILE="$HIST5" bash "$COLLECTOR" --force)
assert_eq "Baseline poll records 0 credits spent" "0" "$(get_val "$OUT5A" TODAY_CREDITS_SPENT)"

OUT5B=$(ANTIGRAVITY_AGY="$STUB5B" ANTIGRAVITY_CACHE_FILE="$CACHE5" ANTIGRAVITY_HISTORY_FILE="$HIST5" bash "$COLLECTOR" --force)
assert_eq "Credit drop records 35 spent today" "35" "$(get_val "$OUT5B" TODAY_CREDITS_SPENT)"
assert_eq "Credit drop records 35 spent this week" "35" "$(get_val "$OUT5B" WEEK_CREDITS_SPENT)"
assert_eq "Credit drop records 35 spent all-time" "35" "$(get_val "$OUT5B" ALLTIME_CREDITS_SPENT)"
TODAY_IDX=$(( $(date +%u) - 1 ))
BURN5B=$(get_val "$OUT5B" DAILY_BURN_JSON | jq -r ".gemini[$TODAY_IDX]")
assert_eq "Quota increase records +7.5% burn today" "7.5" "$BURN5B"

OUT5C=$(ANTIGRAVITY_AGY="$STUB5C" ANTIGRAVITY_CACHE_FILE="$CACHE5" ANTIGRAVITY_HISTORY_FILE="$HIST5" bash "$COLLECTOR" --force)
assert_eq "Top-up does not reduce credits spent (stays 35)" "35" "$(get_val "$OUT5C" TODAY_CREDITS_SPENT)"
assert_eq "Remaining credits updated to 1000" "1000" "$(get_val "$OUT5C" REMAINING_CREDITS)"
BURN5C=$(get_val "$OUT5C" DAILY_BURN_JSON | jq -r ".gemini[$TODAY_IDX]")
assert_eq "Weekly rollover adds +3.0% burn today (total 10.5)" "10.5" "$BURN5C"

echo ""
echo "Results: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ] || exit 1
