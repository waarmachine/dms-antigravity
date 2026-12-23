import QtQuick
import qs.Common
import qs.Services
import qs.Widgets
import qs.Modules.Plugins
import "translations.js" as Tr

PluginSettings {
    id: root
    pluginId: "antigravityMonitor"

    property string lang: (SessionData.locale || Qt.locale().name).split(/[_-]/)[0]
    function tr(key) {
        return Tr.tr(key, lang);
    }

    StyledText {
        width: parent.width
        text: root.tr("Antigravity Monitor")
        font.pixelSize: Theme.fontSizeLarge
        font.weight: Font.Medium
        color: Theme.surfaceText
    }

    StyledText {
        width: parent.width
        text: root.tr("Monitor your Google Antigravity model quotas, reset countdowns, pacing, AI credits, and local CLI/IDE activity via the `agy` CLI.")
        font.pixelSize: Theme.fontSizeSmall
        color: Theme.surfaceVariantText
        wrapMode: Text.WordWrap
    }

    SliderSetting {
        settingKey: "refreshInterval"
        label: root.tr("Refresh Interval")
        description: root.tr("How often to query `agy usage` (minutes)")
        defaultValue: 5
        minimum: 2
        maximum: 15
        unit: "min"
        leftIcon: "schedule"
    }

    ToggleSetting {
        settingKey: "showPacing"
        label: root.tr("Show pacing")
        description: root.tr("Show whether usage is ahead of or behind the time window")
        defaultValue: true
    }

    ToggleSetting {
        settingKey: "showRemaining"
        label: root.tr("Show remaining quota")
        description: root.tr("Display percentage remaining instead of percentage used")
        defaultValue: false
    }

    Rectangle {
        width: parent.width
        height: 1
        color: Theme.outline
        opacity: 0.3
    }

    Column {
        id: taskbarGroupSetting
        width: parent.width
        spacing: Theme.spacingS

        property bool isLoading: false

        Component.onCompleted: {
            isLoading = true;
            groupInput.text = root.loadValue("taskbarGroup", "");
            isLoading = false;
        }

        StyledText {
            text: root.tr("Taskbar Quota Group")
            font.pixelSize: Theme.fontSizeMedium
            font.weight: Font.Medium
            color: Theme.surfaceText
        }

        StyledText {
            width: parent.width
            text: root.tr("Leave empty to automatically track the highest-usage 5-hour bucket, or enter a group name match (e.g. Gemini, Claude).")
            font.pixelSize: Theme.fontSizeSmall
            color: Theme.surfaceVariantText
            wrapMode: Text.WordWrap
        }

        DankTextField {
            id: groupInput
            width: parent.width
            placeholderText: root.tr("Auto (highest usage)")
            onTextChanged: {
                if (!taskbarGroupSetting.isLoading)
                    root.saveValue("taskbarGroup", text.trim());
            }
        }
    }

    Column {
        id: agyPathSetting
        width: parent.width
        spacing: Theme.spacingS

        property bool isLoading: false

        Component.onCompleted: {
            isLoading = true;
            agyPathInput.text = root.loadValue("agyPath", "");
            isLoading = false;
        }

        StyledText {
            text: root.tr("Custom `agy` Binary Path")
            font.pixelSize: Theme.fontSizeMedium
            font.weight: Font.Medium
            color: Theme.surfaceText
        }

        StyledText {
            width: parent.width
            text: root.tr("Optional override if `agy` is not in PATH, ~/.local/bin, or ~/.antigravity/bin.")
            font.pixelSize: Theme.fontSizeSmall
            color: Theme.surfaceVariantText
            wrapMode: Text.WordWrap
        }

        DankTextField {
            id: agyPathInput
            width: parent.width
            placeholderText: "~/.local/bin/agy"
            onTextChanged: {
                if (!agyPathSetting.isLoading)
                    root.saveValue("agyPath", text.trim());
            }
        }
    }
}
