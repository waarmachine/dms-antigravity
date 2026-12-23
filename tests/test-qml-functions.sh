#!/usr/bin/env bash
# Unit tests for helper functions in AntigravityUsageWidget.qml using Node.js
set -eu

SCRIPT_DIR="$(cd "$(dirname "$0")/.." && pwd)"

if ! command -v node >/dev/null 2>&1; then
    echo "SKIP: Node.js not available"
    exit 0
fi

node - "$SCRIPT_DIR" <<'NODE'
const fs = require("fs");
const path = require("path");
const vm = require("vm");
const assert = require("assert");

const root = process.argv[2];
const qml = fs.readFileSync(path.join(root, "AntigravityUsageWidget.qml"), "utf8");

function extractFunction(name) {
    const startIdx = qml.indexOf(`function ${name}(`);
    if (startIdx < 0) throw new Error(`Function ${name} not found`);
    let i = qml.indexOf("{", startIdx);
    let depth = 0;
    for (; i < qml.length; i++) {
        if (qml[i] === "{") depth++;
        else if (qml[i] === "}") {
            depth--;
            if (depth === 0) return qml.slice(startIdx, i + 1);
        }
    }
    throw new Error(`Unclosed function ${name}`);
}

const fns = [
    "formatCount",
    "displayPercent",
    "displayPercentSuffix",
    "progressColor",
    "resolvePillGroup",
    "formatCountdown",
    "paceInfo",
    "paceLabel",
    "paceColor",
    "authNotice",
    "parseLine"
];

const sandbox = {
    Theme: {
        error: "ERR",
        warning: "WARN",
        primary: "PRI",
        surfaceVariantText: "MUTED"
    },
    tr: (k) => k,
    showRemaining: false,
    countdownNow: Date.parse("2026-12-23T12:00:00Z"),
    authState: "",
    remainingCredits: -1,
    primaryGroup: "",
    fiveHourUtil: 0,
    fiveHourReset: "",
    weeklyUtil: 0,
    weeklyReset: "",
    groups: [],
    selectedGroupId: "",
    todayCreditsSpent: 0,
    weekCreditsSpent: 0,
    monthCreditsSpent: 0,
    alltimeCreditsSpent: 0,
    firstTracked: "",
    dailyCreditsSpent: [0, 0, 0, 0, 0, 0, 0],
    dailyBurnByGroup: {}
};

vm.createContext(sandbox);
vm.runInContext(fns.map(extractFunction).join("\n\n"), sandbox);

let passed = 0;
function test(name, fn) {
    fn();
    passed++;
    console.log(`  PASS: ${name}`);
}

test("formatCount formats small, K, and M numbers", () => {
    assert.strictEqual(sandbox.formatCount(42), "42");
    assert.strictEqual(sandbox.formatCount(1500), "1.5K");
    assert.strictEqual(sandbox.formatCount(2300000), "2.3M");
});

test("displayPercent toggles between used and remaining", () => {
    sandbox.showRemaining = false;
    assert.strictEqual(sandbox.displayPercent(23.4), 23);
    assert.strictEqual(sandbox.displayPercentSuffix(), "used");
    sandbox.showRemaining = true;
    assert.strictEqual(sandbox.displayPercent(23.4), 77);
    assert.strictEqual(sandbox.displayPercentSuffix(), "left");
    sandbox.showRemaining = false;
});

test("progressColor respects 50/80 thresholds", () => {
    assert.strictEqual(sandbox.progressColor(20), "PRI");
    assert.strictEqual(sandbox.progressColor(65), "WARN");
    assert.strictEqual(sandbox.progressColor(85), "ERR");
});

test("resolvePillGroup picks highest 5h util in auto mode and matches filter", () => {
    const gs = [
        { id: "gemini", name: "Gemini Models", shortName: "Gemini", hasFiveHour: true, fiveHourUtil: 15, hasWeekly: true, weeklyUtil: 30 },
        { id: "claude-gpt", name: "Claude and GPT models", shortName: "Claude & GPT", hasFiveHour: true, fiveHourUtil: 45, hasWeekly: true, weeklyUtil: 20 }
    ];
    assert.strictEqual(sandbox.resolvePillGroup(gs, "").id, "claude-gpt");
    assert.strictEqual(sandbox.resolvePillGroup(gs, "gemini").id, "gemini");
    assert.strictEqual(sandbox.resolvePillGroup(gs, "Claude").id, "claude-gpt");
});

test("formatCountdown formats 5h and 7d countdowns", () => {
    const now = Date.parse("2026-12-23T12:00:00Z");
    assert.strictEqual(sandbox.formatCountdown("2026-12-23T14:05:00Z", now, false), "2h 05m");
    assert.strictEqual(sandbox.formatCountdown("2026-12-26T15:30:00Z", now, true), "3d 3h 30m");
    assert.strictEqual(sandbox.formatCountdown("2026-12-23T11:00:00Z", now, false), "Resetting...");
});

test("paceInfo classifies under, on, over, and over_quota", () => {
    // 2.5h remaining out of 5h -> timeFrac = 0.5 -> 50% linear target
    const reset = "2026-12-23T14:30:00Z";
    assert.strictEqual(sandbox.paceInfo(50, reset, 18000000).status, "on");
    assert.strictEqual(sandbox.paceInfo(70, reset, 18000000).status, "over");
    assert.strictEqual(sandbox.paceInfo(20, reset, 18000000).status, "under");
    assert.strictEqual(sandbox.paceInfo(100, reset, 18000000).status, "over_quota");
    assert.strictEqual(sandbox.paceInfo(0, "", 18000000).status, "unknown");
});

test("parseLine updates state, credits, and daily burn", () => {
    sandbox.parseLine("AUTH_STATE=ok");
    sandbox.parseLine("REMAINING_CREDITS=42");
    sandbox.parseLine('GROUPS_JSON=[{"id":"gemini","shortName":"Gemini","hasFiveHour":true,"fiveHourUtil":18.7,"fiveHourReset":"2026-12-23T15:00:00Z","hasWeekly":true,"weeklyUtil":22.7,"weeklyReset":"2026-12-28T12:00:00Z"}]');
    sandbox.parseLine("TODAY_CREDITS_SPENT=15");
    sandbox.parseLine("DAILY_CREDITS_SPENT=0,10,15,0,0,0,0");
    sandbox.parseLine('DAILY_BURN_JSON={"gemini":[0,3.2,5.5,0,0,0,0]}');
    assert.strictEqual(sandbox.authState, "ok");
    assert.strictEqual(sandbox.remainingCredits, 42);
    assert.strictEqual(sandbox.groups.length, 1);
    assert.strictEqual(sandbox.selectedGroupId, "gemini");
    assert.strictEqual(sandbox.todayCreditsSpent, 15);
    assert.deepStrictEqual(Array.from(sandbox.dailyCreditsSpent), [0, 10, 15, 0, 0, 0, 0]);
    assert.deepStrictEqual(Array.from(sandbox.dailyBurnByGroup.gemini), [0, 3.2, 5.5, 0, 0, 0, 0]);
});

console.log(`\nResults: ${passed} passed, 0 failed`);
NODE
