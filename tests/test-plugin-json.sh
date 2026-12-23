#!/usr/bin/env bash
# Tests for plugin.json validation
set -eu

SCRIPT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
PLUGIN_JSON="$SCRIPT_DIR/plugin.json"
PASS=0
FAIL=0

pass() { PASS=$((PASS + 1)); echo "  PASS: $1"; }
fail() { FAIL=$((FAIL + 1)); echo "  FAIL: $1" >&2; }

echo "=== Test 1: JSON is valid ==="
if jq empty "$PLUGIN_JSON" 2>/dev/null; then
    pass "plugin.json is valid JSON"
else
    fail "plugin.json is not valid JSON"
fi

echo "=== Test 2: Required fields present ==="
for field in id name version type component settings; do
    val=$(jq -r ".$field // empty" "$PLUGIN_JSON")
    if [ -n "$val" ]; then
        pass "field '$field' present ($val)"
    else
        fail "field '$field' missing or empty"
    fi
done

echo "=== Test 3: Referenced QML files exist ==="
for field in component settings; do
    rel=$(jq -r ".$field // empty" "$PLUGIN_JSON")
    if [ -f "$SCRIPT_DIR/$rel" ]; then
        pass "$field target exists ($rel)"
    else
        fail "$field target missing ($rel)"
    fi
done

echo "=== Test 4: Dependencies contain agy, jq, sqlite3 ==="
DEPS=$(jq -r '.dependencies[]' "$PLUGIN_JSON" 2>/dev/null)
for dep in agy jq sqlite3; do
    if echo "$DEPS" | grep -qx "$dep"; then
        pass "dependencies contains '$dep'"
    else
        fail "dependencies missing '$dep'"
    fi
done

echo ""
echo "Results: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ] || exit 1
