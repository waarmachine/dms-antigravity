import QtQuick
import Quickshell
import Quickshell.Io
import qs.Common
import qs.Services
import qs.Widgets
import qs.Modules.Plugins
import "translations.js" as Tr

PluginComponent {
    id: root

    // i18n
    property string lang: (SessionData.locale || Qt.locale().name).split(/[_-]/)[0]
    function tr(key) {
        return Tr.tr(key, lang);
    }

    // Calendar week labels: Monday to Sunday (fixed order)
    property int refreshEpoch: 0
    readonly property var dayLabelsByLanguage: ({
        en: ["Mo", "Tu", "We", "Th", "Fr", "Sa", "Su"],
        fr: ["Lu", "Ma", "Me", "Je", "Ve", "Sa", "Di"],
        es: ["Lu", "Ma", "Mi", "Ju", "Vi", "Sá", "Do"]
    })
    property var dayLabels: dayLabelsByLanguage[lang] || dayLabelsByLanguage.en

    // Settings
    property int refreshInterval: (pluginData.refreshInterval || 5) * 60000
    property bool showPacing: pluginData.showPacing !== false
    property bool showRemaining: pluginData.showRemaining === true
    property string taskbarGroup: (pluginData.taskbarGroup || "").trim()
    property string agyPath: (pluginData.agyPath || "").trim()
    property bool agyPathRefreshPending: false

    // Quota & account state
    // ok | missing | not_logged_in | no_quota | stale ("" until first script run)
    property string authState: ""
    property int remainingCredits: -1
    property string primaryGroup: ""
    property real fiveHourUtil: 0
    property string fiveHourReset: ""
    property real weeklyUtil: 0
    property string weeklyReset: ""

    // Dynamic model groups parsed from GROUPS_JSON
    // Each item: { id, name, shortName, description, hasFiveHour, fiveHourUtil,
    //              fiveHourReset, hasWeekly, weeklyUtil, weeklyReset, buckets }
    property var groups: []
    property string selectedGroupId: ""

    // Local CLI + IDE activity stats (from conversation_summaries.db)
    property bool hasLocalStats: false
    property int todaySessions: 0
    property real todaySteps: 0
    property int weekSessions: 0
    property real weekSteps: 0
    property int monthSessions: 0
    property real monthSteps: 0
    property int alltimeSessions: 0
    property real alltimeSteps: 0
    property string firstSession: ""
    property var dailySteps: [0, 0, 0, 0, 0, 0, 0]
    property var dailySessions: [0, 0, 0, 0, 0, 0, 0]

    // Chart hover state
    property int hoveredDay: -1
    property bool isLoading: true
    property real countdownNow: Date.now()

    readonly property bool authOk: authState === "" || authState === "ok"
    readonly property string authNoticeText: authNotice(authState)

    // Selected group object in popout (falls back to first group)
    property var currentGroup: {
        void (selectedGroupId);
        void (groups);
        if (!groups || groups.length === 0)
            return null;
        for (var i = 0; i < groups.length; i++) {
            if (groups[i].id === selectedGroupId)
                return groups[i];
        }
        return groups[0];
    }

    // Group displayed in the taskbar pill (matches taskbarGroup setting or highest 5h util)
    property var pillGroup: {
        void (taskbarGroup);
        void (groups);
        return resolvePillGroup(groups, taskbarGroup);
    }

    property real pillUtil: pillGroup ? (pillGroup.hasFiveHour ? pillGroup.fiveHourUtil : pillGroup.weeklyUtil) : fiveHourUtil
    property string pillReset: pillGroup ? (pillGroup.hasFiveHour ? pillGroup.fiveHourReset : pillGroup.weeklyReset) : fiveHourReset
    property real pillWindowMs: (pillGroup && !pillGroup.hasFiveHour && pillGroup.hasWeekly) ? 604800000 : 18000000

    property bool displayHasFiveHour: currentGroup ? currentGroup.hasFiveHour : true
    property real displayFiveHourUtil: currentGroup ? currentGroup.fiveHourUtil : fiveHourUtil
    property string displayFiveHourReset: currentGroup ? currentGroup.fiveHourReset : fiveHourReset

    property bool displayHasWeekly: currentGroup ? currentGroup.hasWeekly : true
    property real displayWeeklyUtil: currentGroup ? currentGroup.weeklyUtil : weeklyUtil
    property string displayWeeklyReset: currentGroup ? currentGroup.weeklyReset : weeklyReset

    property string displayFiveHourCountdown: {
        void (countdownNow);
        if (!displayFiveHourReset || !authOk)
            return "";
        return formatCountdown(displayFiveHourReset, countdownNow, false);
    }

    property string displayWeeklyCountdown: {
        void (countdownNow);
        if (!displayWeeklyReset || !authOk)
            return "";
        return formatCountdown(displayWeeklyReset, countdownNow, true);
    }

    readonly property var unknownPace: ({
            timeFrac: 0,
            delta: 0,
            status: "unknown"
        })

    property var fiveHourPace: {
        void (countdownNow);
        return authOk ? paceInfo(displayFiveHourUtil, displayFiveHourReset, 18000000) : unknownPace;
    }
    property var weeklyPace: {
        void (countdownNow);
        return authOk ? paceInfo(displayWeeklyUtil, displayWeeklyReset, 604800000) : unknownPace;
    }
    property var pillPace: {
        void (countdownNow);
        return authOk ? paceInfo(pillUtil, pillReset, pillWindowMs) : unknownPace;
    }
    readonly property bool pillOverPace: showPacing && authOk && (pillPace.status === "over" || pillPace.status === "over_quota")

    // Today's index in the calendar week (0=Monday, 6=Sunday)
    property int todayIndex: {
        void (countdownNow);
        var dow = new Date().getDay();
        return dow === 0 ? 6 : dow - 1;
    }

    property real maxDailySteps: Math.max.apply(null, dailySteps) || 0

    Timer {
        interval: 60000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            var now = Date.now();
            var elapsed = now - root.countdownNow;
            root.countdownNow = now;
            // Large gap (>2min) indicates wake from sleep — force immediate refresh
            if (elapsed > 120000 && !usageProcess.running) {
                usageProcess.running = true;
            }
        }
    }

    // Script path via PluginService
    property string scriptPath: PluginService.pluginDirectory + "/antigravityUsage/get-antigravity-usage"

    popoutWidth: 380
    popoutHeight: 740

    // --- Helpers ---

    function formatCount(n) {
        if (n >= 1000000)
            return (n / 1000000).toFixed(1) + "M";
        if (n >= 1000)
            return (n / 1000).toFixed(1) + "K";
        return Math.round(n).toString();
    }

    function displayPercent(util) {
        var u = Math.max(0, Math.min(100, util || 0));
        return showRemaining ? Math.round(100 - u) : Math.round(u);
    }

    function displayPercentSuffix() {
        return showRemaining ? tr("left") : tr("used");
    }

    function progressColor(utilPct) {
        if (utilPct > 80)
            return Theme.error;
        if (utilPct > 50)
            return Theme.warning;
        return Theme.primary;
    }

    function resolvePillGroup(groupList, filterName) {
        if (!groupList || groupList.length === 0)
            return null;
        if (filterName && filterName.length > 0) {
            var q = filterName.toLowerCase();
            for (var i = 0; i < groupList.length; i++) {
                var g = groupList[i];
                if ((g.shortName || "").toLowerCase().indexOf(q) >= 0 ||
                    (g.name || "").toLowerCase().indexOf(q) >= 0 ||
                    (g.id || "").toLowerCase() === q) {
                    return g;
                }
            }
        }
        // Auto: pick the group with highest 5h utilization (or highest weekly if none have 5h)
        var best = null;
        for (var j = 0; j < groupList.length; j++) {
            var candidate = groupList[j];
            if (!candidate.hasFiveHour)
                continue;
            if (!best || candidate.fiveHourUtil > best.fiveHourUtil)
                best = candidate;
        }
        if (best)
            return best;
        for (var k = 0; k < groupList.length; k++) {
            var wCand = groupList[k];
            if (!best || wCand.weeklyUtil > best.weeklyUtil)
                best = wCand;
        }
        return best || groupList[0];
    }

    function formatCountdown(resetIso, nowMs, includeDays) {
        if (!resetIso)
            return "";
        var resetMs = new Date(resetIso).getTime();
        if (isNaN(resetMs))
            return "";
        var remaining = Math.max(0, resetMs - nowMs);
        if (remaining <= 0)
            return tr("Resetting...");
        if (includeDays) {
            var days = Math.floor(remaining / 86400000);
            var dHours = Math.floor((remaining % 86400000) / 3600000);
            var dMins = Math.floor((remaining % 3600000) / 60000);
            if (days > 0)
                return days + "d " + dHours + "h " + (dMins < 10 ? "0" : "") + dMins + "m";
            return dHours + "h " + (dMins < 10 ? "0" : "") + dMins + "m";
        }
        var hours = Math.floor(remaining / 3600000);
        var mins = Math.floor((remaining % 3600000) / 60000);
        return hours + "h " + (mins < 10 ? "0" : "") + mins + "m";
    }

    // Returns { timeFrac, delta, status } for a usage window.
    // status: over_quota | over | under | on | unknown
    function paceInfo(util, resetIso, windowMs) {
        util = util || 0;
        if (!resetIso)
            return util >= 100 ? {
                timeFrac: 1,
                delta: util,
                status: "over_quota"
            } : {
                timeFrac: 0,
                delta: 0,
                status: "unknown"
            };
        var resetMs = new Date(resetIso).getTime();
        if (isNaN(resetMs))
            return {
                timeFrac: 0,
                delta: 0,
                status: "unknown"
            };
        var remaining = resetMs - countdownNow;
        var timeFrac = (windowMs - remaining) / windowMs;
        if (timeFrac < 0)
            timeFrac = 0;
        else if (timeFrac > 1)
            timeFrac = 1;
        var delta = util - timeFrac * 100;
        var status;
        if (util >= 100)
            status = "over_quota";
        else if (delta >= 5)
            status = "over";
        else if (delta <= -5)
            status = "under";
        else
            status = "on";
        return {
            timeFrac: timeFrac,
            delta: delta,
            status: status
        };
    }

    function paceLabel(p) {
        if (!p)
            return "";
        if (p.status === "over_quota")
            return tr("Over quota");
        if (p.status === "over")
            return Math.round(p.delta) + "% " + tr("over pace");
        if (p.status === "under")
            return Math.round(-p.delta) + "% " + tr("under pace");
        if (p.status === "on")
            return tr("On pace");
        return "";
    }

    function paceColor(status) {
        if (status === "over_quota")
            return Theme.error;
        if (status === "over")
            return Theme.warning;
        return Theme.surfaceVariantText;
    }

    function drawPaceTick(ctx, cx, cy, r, lw, pace) {
        if (!showPacing || !pace || pace.status === "unknown")
            return;
        var a = -Math.PI / 2 + 2 * Math.PI * Math.min(Math.max(pace.timeFrac, 0), 1);
        var ri = r - lw / 2 - 1, ro = r + lw / 2 + 1;
        ctx.beginPath();
        ctx.moveTo(cx + ri * Math.cos(a), cy + ri * Math.sin(a));
        ctx.lineTo(cx + ro * Math.cos(a), cy + ro * Math.sin(a));
        ctx.lineWidth = 2;
        ctx.lineCap = "butt";
        ctx.strokeStyle = Theme.surfaceText;
        ctx.stroke();
    }

    function authNotice(state) {
        switch (state) {
        case "missing":
            return tr("Antigravity CLI (agy) not found. Install it to monitor live model quotas.");
        case "not_logged_in":
            return tr("Not signed in to Antigravity CLI. Run `agy login` to see live quotas.");
        case "no_quota":
            return tr("No per-model quota summary available for this account or API key mode.");
        case "stale":
            return tr("Could not refresh Antigravity quotas. Showing the last known values.");
        default:
            return "";
        }
    }

    function parseLine(line) {
        var idx = line.indexOf("=");
        if (idx < 0)
            return;
        var key = line.substring(0, idx);
        var val = line.substring(idx + 1);

        switch (key) {
        case "AUTH_STATE":
            authState = val;
            break;
        case "REMAINING_CREDITS":
            remainingCredits = parseInt(val, 10);
            if (isNaN(remainingCredits))
                remainingCredits = -1;
            break;
        case "PRIMARY_GROUP":
            primaryGroup = val;
            break;
        case "FIVE_HOUR_UTIL":
            fiveHourUtil = parseFloat(val) || 0;
            break;
        case "FIVE_HOUR_RESET":
            fiveHourReset = val;
            break;
        case "WEEKLY_UTIL":
            weeklyUtil = parseFloat(val) || 0;
            break;
        case "WEEKLY_RESET":
            weeklyReset = val;
            break;
        case "GROUPS_JSON":
            try {
                var parsed = JSON.parse(val);
                if (Array.isArray(parsed)) {
                    groups = parsed;
                    if (groups.length > 0) {
                        var stillExists = false;
                        for (var gi = 0; gi < groups.length; gi++) {
                            if (groups[gi].id === selectedGroupId) {
                                stillExists = true;
                                break;
                            }
                        }
                        if (!stillExists)
                            selectedGroupId = groups[0].id;
                    } else {
                        selectedGroupId = "";
                    }
                }
            } catch (e) {
                // Keep previous groups on malformed JSON
            }
            break;
        case "HAS_LOCAL_STATS":
            hasLocalStats = (val === "true");
            break;
        case "TODAY_SESSIONS":
            todaySessions = parseInt(val, 10) || 0;
            break;
        case "TODAY_STEPS":
            todaySteps = parseFloat(val) || 0;
            break;
        case "WEEK_SESSIONS":
            weekSessions = parseInt(val, 10) || 0;
            break;
        case "WEEK_STEPS":
            weekSteps = parseFloat(val) || 0;
            break;
        case "MONTH_SESSIONS":
            monthSessions = parseInt(val, 10) || 0;
            break;
        case "MONTH_STEPS":
            monthSteps = parseFloat(val) || 0;
            break;
        case "ALLTIME_SESSIONS":
            alltimeSessions = parseInt(val, 10) || 0;
            break;
        case "ALLTIME_STEPS":
            alltimeSteps = parseFloat(val) || 0;
            break;
        case "FIRST_SESSION":
            firstSession = val;
            break;
        case "DAILY_STEPS":
            var sparts = val.split(",");
            var sarr = [];
            for (var si = 0; si < 7; si++)
                sarr.push(si < sparts.length ? (parseFloat(sparts[si]) || 0) : 0);
            dailySteps = sarr;
            break;
        case "DAILY_SESSIONS":
            var separts = val.split(",");
            var searr = [];
            for (var sei = 0; sei < 7; sei++)
                searr.push(sei < separts.length ? (parseInt(separts[sei], 10) || 0) : 0);
            dailySessions = searr;
            break;
        }
    }

    // --- Data fetching ---

    onAgyPathChanged: {
        if (usageProcess.running)
            agyPathRefreshPending = true;
        else
            usageProcess.running = true;
    }

    Process {
        id: usageProcess
        command: {
            var args = ["timeout", "120", "bash", root.scriptPath];
            if (root.agyPath.length > 0) {
                args.push("--agy-path");
                args.push(root.agyPath);
            }
            return args;
        }
        running: false

        stdout: SplitParser {
            onRead: data => root.parseLine(data.trim())
        }

        onExited: (exitCode, exitStatus) => {
            if (exitCode === 0) {
                root.isLoading = false;
                root.refreshEpoch++;
            }
            if (root.agyPathRefreshPending) {
                root.agyPathRefreshPending = false;
                Qt.callLater(function () {
                    if (!usageProcess.running)
                        usageProcess.running = true;
                });
            }
        }
    }

    Timer {
        interval: root.refreshInterval
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            if (!usageProcess.running)
                usageProcess.running = true;
        }
    }

    // --- Taskbar pills ---

    horizontalBarPill: Component {
        Row {
            spacing: Theme.spacingXS
            opacity: root.authOk ? 1 : 0.45

            Canvas {
                id: hRing
                width: root.iconSize
                height: root.iconSize
                anchors.verticalCenter: parent.verticalCenter
                renderStrategy: Canvas.Cooperative

                property real percent: root.pillUtil
                onPercentChanged: requestPaint()
                onWidthChanged: requestPaint()

                onPaint: {
                    var ctx = getContext("2d");
                    ctx.reset();
                    var cx = width / 2, cy = height / 2, r = width * 0.375, lw = width * 0.125;

                    ctx.beginPath();
                    ctx.arc(cx, cy, r, 0, 2 * Math.PI);
                    ctx.lineWidth = lw;
                    ctx.strokeStyle = Theme.surfaceVariant;
                    ctx.stroke();

                    var pct = percent / 100;
                    if (pct > 0) {
                        ctx.beginPath();
                        ctx.arc(cx, cy, r, -Math.PI / 2, -Math.PI / 2 + 2 * Math.PI * Math.min(pct, 1));
                        ctx.lineWidth = lw;
                        ctx.strokeStyle = root.progressColor(percent);
                        ctx.lineCap = "round";
                        ctx.stroke();
                    }
                }
            }

            StyledText {
                text: root.displayPercent(root.pillUtil) + "%" + (root.pillOverPace ? " ↑" : "")
                font.pixelSize: Theme.barTextSize(root.barThickness, root.barConfig?.fontScale, root.barConfig?.maximizeWidgetText)
                color: root.pillOverPace ? root.paceColor(root.pillPace.status) : Theme.surfaceText
                anchors.verticalCenter: parent.verticalCenter
            }
        }
    }

    verticalBarPill: Component {
        Column {
            spacing: Theme.spacingXS || 4
            opacity: root.authOk ? 1 : 0.45

            Canvas {
                id: vRing
                width: root.iconSize
                height: root.iconSize
                anchors.horizontalCenter: parent.horizontalCenter
                renderStrategy: Canvas.Cooperative

                property real percent: root.pillUtil
                onPercentChanged: requestPaint()
                onWidthChanged: requestPaint()

                onPaint: {
                    var ctx = getContext("2d");
                    ctx.reset();
                    var cx = width / 2, cy = height / 2, r = width * 0.375, lw = width * 0.125;

                    ctx.beginPath();
                    ctx.arc(cx, cy, r, 0, 2 * Math.PI);
                    ctx.lineWidth = lw;
                    ctx.strokeStyle = Theme.surfaceVariant;
                    ctx.stroke();

                    var pct = percent / 100;
                    if (pct > 0) {
                        ctx.beginPath();
                        ctx.arc(cx, cy, r, -Math.PI / 2, -Math.PI / 2 + 2 * Math.PI * Math.min(pct, 1));
                        ctx.lineWidth = lw;
                        ctx.strokeStyle = root.progressColor(percent);
                        ctx.lineCap = "round";
                        ctx.stroke();
                    }
                }
            }

            StyledText {
                text: root.displayPercent(root.pillUtil) + "%" + (root.pillOverPace ? " ↑" : "")
                font.pixelSize: Theme.barTextSize(root.barThickness, root.barConfig?.fontScale, root.barConfig?.maximizeWidgetText)
                color: root.pillOverPace ? root.paceColor(root.pillPace.status) : Theme.surfaceText
                anchors.horizontalCenter: parent.horizontalCenter
            }
        }
    }

    // --- Popout ---

    popoutContent: Component {
        PopoutComponent {
            headerText: root.tr("Antigravity Usage")
            detailsText: {
                var parts = [];
                if (root.currentGroup && root.currentGroup.shortName)
                    parts.push(root.currentGroup.shortName);
                if (root.remainingCredits > 0)
                    parts.push(root.tr("AI Credits") + ": " + root.remainingCredits);
                return parts.join("  ·  ");
            }
            showCloseButton: true

            Column {
                width: parent.width - Theme.spacingM * 2
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: Theme.spacingL

                // --- Model group selector pills (shown when >1 group) ---
                Flow {
                    width: parent.width
                    spacing: Theme.spacingXS
                    visible: root.groups.length > 1

                    Repeater {
                        model: root.groups
                        delegate: Rectangle {
                            required property var modelData
                            width: groupTabLabel.implicitWidth + Theme.spacingM * 2
                            height: 30
                            radius: 15
                            color: root.selectedGroupId === modelData.id ? Theme.primary : Theme.surfaceVariant

                            Behavior on color {
                                ColorAnimation {
                                    duration: 120
                                }
                            }

                            StyledText {
                                id: groupTabLabel
                                anchors.centerIn: parent
                                text: modelData.shortName || modelData.name || ""
                                font.pixelSize: Theme.fontSizeSmall
                                font.weight: root.selectedGroupId === modelData.id ? Font.Medium : Font.Normal
                                color: root.selectedGroupId === modelData.id ? Theme.primaryText : Theme.surfaceVariantText
                            }

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.selectedGroupId = modelData.id
                            }
                        }
                    }
                }

                // --- Auth / status notice ---
                StyledRect {
                    width: parent.width
                    height: noticeText.implicitHeight + Theme.spacingS * 2
                    color: Theme.surfaceContainerHigh
                    visible: root.authNoticeText !== ""

                    StyledText {
                        id: noticeText
                        anchors.fill: parent
                        anchors.margins: Theme.spacingS
                        text: root.authNoticeText
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.warning
                        wrapMode: Text.WordWrap
                    }
                }

                // --- 5h Rate Window card ---
                StyledRect {
                    width: parent.width
                    height: fiveHourContent.implicitHeight + Theme.spacingS * 2
                    color: Theme.surfaceContainerHigh
                    visible: root.displayHasFiveHour

                    Row {
                        id: fiveHourContent
                        opacity: root.authOk ? 1 : 0.45
                        anchors.fill: parent
                        anchors.margins: Theme.spacingS
                        spacing: Theme.spacingM

                        Canvas {
                            id: fiveHourRing
                            width: 100
                            height: 100
                            anchors.verticalCenter: parent.verticalCenter
                            renderStrategy: Canvas.Cooperative

                            property real percent: root.displayFiveHourUtil
                            onPercentChanged: requestPaint()
                            property var pace: root.fiveHourPace
                            onPaceChanged: requestPaint()

                            onPaint: {
                                var ctx = getContext("2d");
                                ctx.reset();
                                var cx = width / 2, cy = height / 2, r = 38, lw = 8;

                                ctx.beginPath();
                                ctx.arc(cx, cy, r, 0, 2 * Math.PI);
                                ctx.lineWidth = lw;
                                ctx.strokeStyle = Theme.surfaceVariant;
                                ctx.stroke();

                                var pct = percent / 100;
                                if (pct > 0) {
                                    ctx.beginPath();
                                    ctx.arc(cx, cy, r, -Math.PI / 2, -Math.PI / 2 + 2 * Math.PI * Math.min(pct, 1));
                                    ctx.lineWidth = lw;
                                    ctx.strokeStyle = root.progressColor(percent);
                                    ctx.lineCap = "round";
                                    ctx.stroke();
                                }

                                root.drawPaceTick(ctx, cx, cy, r, lw, pace);
                            }

                            StyledText {
                                anchors.centerIn: parent
                                text: root.displayPercent(root.displayFiveHourUtil) + "%"
                                font.pixelSize: Theme.fontSizeXLarge
                                font.weight: Font.DemiBold
                                color: Theme.surfaceText
                            }
                        }

                        Column {
                            width: Math.max(0, parent.width - fiveHourRing.width - parent.spacing)
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: Theme.spacingS

                            StyledText {
                                width: parent.width
                                text: root.tr("5h Rate Window")
                                font.pixelSize: Theme.fontSizeMedium
                                font.weight: Font.Medium
                                color: Theme.surfaceText
                                wrapMode: Text.WordWrap
                            }
                            StyledText {
                                width: parent.width
                                text: root.displayPercent(root.displayFiveHourUtil) + "% " + root.displayPercentSuffix()
                                font.pixelSize: Theme.fontSizeMedium
                                color: root.progressColor(root.displayFiveHourUtil)
                                wrapMode: Text.WordWrap
                            }
                            StyledText {
                                width: parent.width
                                text: root.paceLabel(root.fiveHourPace)
                                visible: root.showPacing && text !== ""
                                font.pixelSize: Theme.fontSizeMedium
                                color: root.paceColor(root.fiveHourPace.status)
                                wrapMode: Text.WordWrap
                            }
                            StyledText {
                                width: parent.width
                                text: root.displayFiveHourCountdown
                                    ? root.tr("Resets in") + " " + root.displayFiveHourCountdown
                                    : (root.authOk && root.displayFiveHourUtil === 0 ? root.tr("Not started") : "")
                                font.pixelSize: Theme.fontSizeMedium
                                color: Theme.surfaceVariantText
                                visible: text !== ""
                                wrapMode: Text.WordWrap
                            }
                        }
                    }
                }

                // --- Weekly Usage card ---
                StyledRect {
                    width: parent.width
                    height: weeklyContent.implicitHeight + Theme.spacingM * 2
                    color: Theme.surfaceContainerHigh
                    visible: root.displayHasWeekly

                    Row {
                        id: weeklyContent
                        opacity: root.authOk ? 1 : 0.45
                        anchors.fill: parent
                        anchors.margins: Theme.spacingM
                        spacing: Theme.spacingM

                        Canvas {
                            id: weeklySmallRing
                            width: 72
                            height: 72
                            anchors.verticalCenter: parent.verticalCenter
                            renderStrategy: Canvas.Cooperative

                            property real percent: root.displayWeeklyUtil
                            onPercentChanged: requestPaint()
                            property var pace: root.weeklyPace
                            onPaceChanged: requestPaint()

                            onPaint: {
                                var ctx = getContext("2d");
                                ctx.reset();
                                var cx = width / 2, cy = height / 2, r = 28, lw = 6;

                                ctx.beginPath();
                                ctx.arc(cx, cy, r, 0, 2 * Math.PI);
                                ctx.lineWidth = lw;
                                ctx.strokeStyle = Theme.surfaceVariant;
                                ctx.stroke();

                                var pct = percent / 100;
                                if (pct > 0) {
                                    ctx.beginPath();
                                    ctx.arc(cx, cy, r, -Math.PI / 2, -Math.PI / 2 + 2 * Math.PI * Math.min(pct, 1));
                                    ctx.lineWidth = lw;
                                    ctx.strokeStyle = root.progressColor(percent);
                                    ctx.lineCap = "round";
                                    ctx.stroke();
                                }

                                root.drawPaceTick(ctx, cx, cy, r, lw, pace);
                            }

                            StyledText {
                                anchors.centerIn: parent
                                text: root.displayPercent(root.displayWeeklyUtil) + "%"
                                font.pixelSize: 14
                                font.weight: Font.DemiBold
                                color: Theme.surfaceText
                            }
                        }

                        Column {
                            width: Math.max(0, parent.width - weeklySmallRing.width - parent.spacing)
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: Theme.spacingXS

                            StyledText {
                                width: parent.width
                                text: root.tr("Weekly Usage") + " · " + root.displayPercent(root.displayWeeklyUtil) + "%"
                                font.pixelSize: Theme.fontSizeMedium
                                font.weight: Font.Medium
                                color: Theme.surfaceText
                                wrapMode: Text.WordWrap
                            }
                            StyledText {
                                width: parent.width
                                text: root.paceLabel(root.weeklyPace)
                                visible: root.showPacing && text !== ""
                                font.pixelSize: Theme.fontSizeSmall
                                color: root.paceColor(root.weeklyPace.status)
                                wrapMode: Text.WordWrap
                            }
                            StyledText {
                                width: parent.width
                                text: {
                                    var parts = [];
                                    if (root.weekSessions > 0)
                                        parts.push(root.weekSessions + " " + root.tr("sessions"));
                                    if (root.weekSteps > 0)
                                        parts.push(root.formatCount(root.weekSteps) + " " + root.tr("steps"));
                                    return parts.join(" · ");
                                }
                                font.pixelSize: Theme.fontSizeSmall
                                color: Theme.surfaceVariantText
                                visible: text !== ""
                                wrapMode: Text.WordWrap
                            }
                            StyledText {
                                width: parent.width
                                text: root.displayWeeklyCountdown
                                    ? root.tr("Resets in") + " " + root.displayWeeklyCountdown
                                    : (root.authOk && root.displayWeeklyUtil === 0 ? root.tr("Not started") : "")
                                font.pixelSize: Theme.fontSizeSmall
                                color: Theme.surfaceVariantText
                                visible: text !== ""
                                wrapMode: Text.WordWrap
                            }
                        }
                    }
                }

                // --- All Model Groups overview card ---
                StyledRect {
                    width: parent.width
                    height: allGroupsCol.implicitHeight + Theme.spacingM * 2
                    color: Theme.surfaceContainerHigh
                    visible: root.groups.length > 1

                    Column {
                        id: allGroupsCol
                        anchors.fill: parent
                        anchors.margins: Theme.spacingM
                        spacing: Theme.spacingS

                        StyledText {
                            text: root.tr("All Model Groups")
                            font.pixelSize: Theme.fontSizeMedium
                            font.weight: Font.Medium
                            color: Theme.surfaceText
                        }

                        Column {
                            width: parent.width
                            spacing: Theme.spacingS

                            Repeater {
                                model: root.groups
                                delegate: Column {
                                    required property var modelData
                                    width: parent.width
                                    spacing: 3

                                    Row {
                                        width: parent.width
                                        spacing: Theme.spacingXS

                                        StyledText {
                                            text: modelData.shortName || modelData.name || ""
                                            font.pixelSize: Theme.fontSizeSmall
                                            font.weight: root.selectedGroupId === modelData.id ? Font.Medium : Font.Normal
                                            color: root.selectedGroupId === modelData.id ? Theme.primary : Theme.surfaceText
                                        }

                                        StyledText {
                                            text: {
                                                var items = [];
                                                if (modelData.hasFiveHour)
                                                    items.push(root.tr("5h") + " " + root.displayPercent(modelData.fiveHourUtil) + "%");
                                                if (modelData.hasWeekly)
                                                    items.push(root.tr("7d") + " " + root.displayPercent(modelData.weeklyUtil) + "%");
                                                return items.join(" · ");
                                            }
                                            font.pixelSize: Theme.fontSizeSmall
                                            color: Theme.surfaceVariantText
                                        }
                                    }

                                    Rectangle {
                                        width: parent.width
                                        height: 4
                                        radius: 2
                                        color: Theme.surfaceVariant

                                        property real barUtil: modelData.hasFiveHour ? modelData.fiveHourUtil : modelData.weeklyUtil

                                        Rectangle {
                                            width: parent.width * Math.min(Math.max(parent.barUtil, 0), 100) / 100
                                            height: parent.height
                                            radius: 2
                                            color: root.progressColor(parent.barUtil)
                                        }
                                    }

                                    MouseArea {
                                        width: parent.width
                                        height: 22
                                        anchors.top: parent.top
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.selectedGroupId = modelData.id
                                    }
                                }
                            }
                        }
                    }
                }

                // --- Activity Summary card (from local CLI/IDE SQLite DBs) ---
                StyledRect {
                    width: parent.width
                    height: activityCol.implicitHeight + Theme.spacingM * 2
                    color: Theme.surfaceContainerHigh
                    visible: root.hasLocalStats

                    Column {
                        id: activityCol
                        anchors.fill: parent
                        anchors.margins: Theme.spacingM
                        spacing: Theme.spacingM

                        StyledText {
                            text: root.tr("Activity")
                            font.pixelSize: Theme.fontSizeMedium
                            font.weight: Font.Medium
                            color: Theme.surfaceText
                        }

                        Row {
                            width: parent.width

                            Column {
                                width: parent.width / 3
                                spacing: 4

                                StyledText {
                                    text: root.tr("Today")
                                    font.pixelSize: Theme.fontSizeSmall
                                    color: Theme.surfaceVariantText
                                    anchors.horizontalCenter: parent.horizontalCenter
                                }
                                StyledText {
                                    text: root.formatCount(root.todaySteps)
                                    font.pixelSize: Theme.fontSizeLarge
                                    font.weight: Font.DemiBold
                                    color: Theme.primary
                                    anchors.horizontalCenter: parent.horizontalCenter
                                }
                                StyledText {
                                    text: root.todaySessions + " " + root.tr("sessions")
                                    font.pixelSize: Theme.fontSizeSmall
                                    color: Theme.surfaceVariantText
                                    anchors.horizontalCenter: parent.horizontalCenter
                                }
                            }

                            Column {
                                width: parent.width / 3
                                spacing: 4

                                StyledText {
                                    text: root.tr("Week")
                                    font.pixelSize: Theme.fontSizeSmall
                                    color: Theme.surfaceVariantText
                                    anchors.horizontalCenter: parent.horizontalCenter
                                }
                                StyledText {
                                    text: root.formatCount(root.weekSteps)
                                    font.pixelSize: Theme.fontSizeLarge
                                    font.weight: Font.DemiBold
                                    color: Theme.surfaceText
                                    anchors.horizontalCenter: parent.horizontalCenter
                                }
                                StyledText {
                                    text: root.weekSessions + " " + root.tr("sessions")
                                    font.pixelSize: Theme.fontSizeSmall
                                    color: Theme.surfaceVariantText
                                    anchors.horizontalCenter: parent.horizontalCenter
                                }
                            }

                            Column {
                                width: parent.width / 3
                                spacing: 4

                                StyledText {
                                    text: root.tr("Month")
                                    font.pixelSize: Theme.fontSizeSmall
                                    color: Theme.surfaceVariantText
                                    anchors.horizontalCenter: parent.horizontalCenter
                                }
                                StyledText {
                                    text: root.formatCount(root.monthSteps)
                                    font.pixelSize: Theme.fontSizeLarge
                                    font.weight: Font.DemiBold
                                    color: Theme.surfaceText
                                    anchors.horizontalCenter: parent.horizontalCenter
                                }
                                StyledText {
                                    text: root.monthSessions + " " + root.tr("sessions")
                                    font.pixelSize: Theme.fontSizeSmall
                                    color: Theme.surfaceVariantText
                                    anchors.horizontalCenter: parent.horizontalCenter
                                }
                            }
                        }
                    }
                }

                // --- Daily Activity bar chart card ---
                StyledRect {
                    width: parent.width
                    height: dailyCol.implicitHeight + Theme.spacingM * 2
                    color: Theme.surfaceContainerHigh
                    visible: root.hasLocalStats

                    Column {
                        id: dailyCol
                        anchors.fill: parent
                        anchors.margins: Theme.spacingM
                        spacing: Theme.spacingS

                        StyledText {
                            text: root.tr("Daily Activity")
                            font.pixelSize: Theme.fontSizeMedium
                            font.weight: Font.Medium
                            color: Theme.surfaceText
                        }

                        Item {
                            width: parent.width
                            height: 70

                            Row {
                                id: chartRow
                                anchors.fill: parent
                                spacing: 4

                                Repeater {
                                    model: 7
                                    delegate: Column {
                                        width: (chartRow.width - 6 * 4) / 7
                                        height: chartRow.height
                                        spacing: 2

                                        Item {
                                            width: parent.width
                                            height: parent.height - dayLabel.height - 2

                                            Rectangle {
                                                anchors.bottom: parent.bottom
                                                anchors.horizontalCenter: parent.horizontalCenter
                                                width: Math.max(parent.width - 4, 4)
                                                property real dayVal: root.maxDailySteps > 0 ? root.dailySteps[index] : root.dailySessions[index]
                                                property real dayMax: root.maxDailySteps > 0 ? root.maxDailySteps : (Math.max.apply(null, root.dailySessions) || 1)
                                                height: dayVal > 0 ? Math.max(dayVal / dayMax * parent.height, 3) : 0
                                                radius: 2
                                                color: index === root.todayIndex ? Theme.primary : Theme.surfaceVariant
                                                opacity: root.hoveredDay >= 0 && index !== root.hoveredDay ? 0.4 : 1.0

                                                Behavior on opacity {
                                                    NumberAnimation {
                                                        duration: 120
                                                    }
                                                }
                                            }

                                            MouseArea {
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                enabled: root.dailySteps[index] > 0 || root.dailySessions[index] > 0
                                                onEntered: root.hoveredDay = index
                                                onExited: root.hoveredDay = -1
                                            }
                                        }

                                        StyledText {
                                            id: dayLabel
                                            text: root.dayLabels[index]
                                            font.pixelSize: 11
                                            color: index === root.hoveredDay || index === root.todayIndex ? Theme.primary : Theme.surfaceVariantText
                                            anchors.horizontalCenter: parent.horizontalCenter
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Tooltip on hover
                    Rectangle {
                        id: chartTooltip
                        visible: root.hoveredDay >= 0 && (root.dailySteps[root.hoveredDay] > 0 || root.dailySessions[root.hoveredDay] > 0)
                        z: 10

                        x: {
                            var colW = (chartRow.width - 6 * 4) / 7;
                            var cx = root.hoveredDay * (colW + 4) + colW / 2 - width / 2;
                            var chartX = chartRow.mapToItem(chartTooltip.parent, 0, 0).x;
                            var raw = chartX + cx;
                            return Math.max(Theme.spacingM, Math.min(raw, parent.width - width - Theme.spacingM));
                        }
                        y: {
                            var chartY = chartRow.mapToItem(chartTooltip.parent, 0, 0).y;
                            return chartY - height - 2;
                        }

                        width: tooltipCol.width + Theme.spacingS * 2
                        height: tooltipCol.height + Theme.spacingXS * 2
                        radius: 4
                        color: Theme.surfaceContainer

                        Column {
                            id: tooltipCol
                            anchors.centerIn: parent
                            spacing: 1

                            StyledText {
                                text: root.hoveredDay >= 0 ? root.formatCount(root.dailySteps[root.hoveredDay]) + " " + root.tr("steps") : ""
                                font.pixelSize: 11
                                font.weight: Font.DemiBold
                                color: Theme.surfaceText
                                anchors.horizontalCenter: parent.horizontalCenter
                            }

                            StyledText {
                                text: root.hoveredDay >= 0 ? root.dailySessions[root.hoveredDay] + " " + root.tr("sessions") : ""
                                font.pixelSize: 11
                                color: Theme.surfaceVariantText
                                anchors.horizontalCenter: parent.horizontalCenter
                            }
                        }
                    }
                }

                // --- All-time footer card ---
                StyledRect {
                    width: parent.width
                    height: allTimeRow.implicitHeight + Theme.spacingM * 2
                    color: Theme.surfaceContainerHigh
                    visible: root.alltimeSessions > 0 || root.alltimeSteps > 0

                    Row {
                        id: allTimeRow
                        anchors.fill: parent
                        anchors.margins: Theme.spacingM
                        spacing: Theme.spacingS

                        DankIcon {
                            id: allTimeIcon
                            name: "calendar_today"
                            size: 14
                            color: Theme.surfaceVariantText
                            anchors.verticalCenter: parent.verticalCenter
                        }

                        StyledText {
                            width: Math.max(0, parent.width - allTimeIcon.width - parent.spacing)
                            text: {
                                var parts = [];
                                if (root.firstSession && root.firstSession !== "unknown")
                                    parts.push(root.tr("Since") + " " + root.firstSession);
                                parts.push(root.alltimeSessions + " " + root.tr("sessions"));
                                parts.push(root.alltimeSteps.toLocaleString() + " " + root.tr("steps"));
                                return parts.join("  ·  ");
                            }
                            font.pixelSize: Theme.fontSizeSmall
                            color: Theme.surfaceVariantText
                            wrapMode: Text.WordWrap
                            anchors.verticalCenter: parent.verticalCenter
                        }
                    }
                }

                // Bottom padding to match sides
                Item {
                    width: 1
                    height: 1
                }
            }
        }
    }
}
