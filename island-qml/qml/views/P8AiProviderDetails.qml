pragma ComponentBehavior: Bound
import QtQuick
import com.monolith.island 1.0
import "P8AiUsageModel.js" as U
import "P8LiveFormat.js" as F

Item {
    id: root
    signal connectProvider(string provider)
    required property var summary
    property alias markGradient: mark.gradient
    required property color ink
    required property string range
    required property string env
    readonly property var windows: summary?.windows ?? []
    readonly property int pages: Math.ceil(windows.length / 3)
    property int page: 0
    onPagesChanged: page = 0
    readonly property int count: Math.max(0, Math.min(3, windows.length - 3 * page))

    component Label: P8AiText {
        font.pixelSize: 11
        renderType: Text.NativeRendering
        elide: Text.ElideRight
    }

    Row {
        spacing: 9
        P8ProviderIcon {
            id: mark
            provider: root.summary?.key ?? "other"
            color: root.ink
            size: 26
        }
        Label {
            text: root.summary?.name ?? ""
            anchors.verticalCenter: parent.verticalCenter
            font.pixelSize: 17; font.weight: Font.DemiBold
        }
    }
    Row {
        anchors.right: parent.right
        spacing: 6
        height: 26
        Label { width: Math.min(112, implicitWidth); text: root.summary?.plan || "Account limits"; muted: true; anchors.verticalCenter: parent.verticalCenter }
        P8Button {
            objectName: "aiNextWindows"
            visible: root.pages > 1
            text: (root.page + 1) + "/" + root.pages + "  ›"
            Accessible.name: "Next account limits"
            height: 25
            leftPadding: 7; rightPadding: 7
            topPadding: 0; bottomPadding: 0
            onClicked: root.page = (root.page + 1) % root.pages
        }
    }

    Item {
        id: limits
        width: parent.width; y: 30; height: 62
        Label {
            visible: root.windows.length === 0
            anchors.verticalCenter: parent.verticalCenter
            text: "No limits reported"
            muted: true; font.pixelSize: 12
        }
        P8Button {
            objectName: "aiPanelSignIn"
            visible: !root.windows.length && !!root.summary?.accountId
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            text: "Sign in"
            onClicked: root.connectProvider(root.summary.accountId)
        }
        Repeater {
            model: root.count
            Item {
                id: line
                required property int index
                readonly property var win: root.windows[root.page * 3 + index]
                readonly property var leftPct: win && !win.expired ? win.leftPct : null
                width: limits.width
                height: limits.height / Math.max(1, root.count)
                y: Math.round(index * height)
                Label {
                    id: title
                    objectName: "aiWindowName"
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(line.width * .42, line.win?.detail ? 158 : 108)
                    text: {
                        if (!line.win) return ""
                        const w = line.win
                        const label = w.window === "Current session" ? "Session" : w.window === "Current week" ? "Weekly" : w.window
                        return w.detail ? w.detail + " · " + label : label
                    }
                    font.weight: Font.Medium
                    elide: Text.ElideMiddle
                    Accessible.name: line.win?.label ?? ""
                }
                P8AiUsageLimits {
                    anchors.left: title.right; anchors.leftMargin: 6
                    anchors.right: remaining.left; anchors.rightMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    leftPct: line.leftPct
                    elapsed: line.win?.elapsed ?? null
                    ink: root.ink
                }
                Label {
                    id: remaining
                    objectName: "aiRemaining"
                    anchors.right: reset.left
                    anchors.verticalCenter: parent.verticalCenter
                    width: 62
                    text: line.leftPct === null ? F.DASH : U.remainingText(line.leftPct) + " left"
                    num: true; font.weight: Font.DemiBold
                    horizontalAlignment: Text.AlignRight
                }
                Label {
                    id: reset
                    objectName: "aiReset"
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    width: 78
                    text: line.win?.expired ? "Reset" : "↻ " + (line.win?.resetText ?? F.DASH)
                    Accessible.name: line.win?.expired ? "Window reset" : "Resets in " + (line.win?.resetText ?? F.DASH)
                    num: true; muted: true
                    horizontalAlignment: Text.AlignRight
                }
            }
        }
    }

    Rectangle { y: 97; width: parent.width; height: 1; color: Qt.alpha(Theme.text, .11) }
    Row {
        y: 106
        width: parent.width
        Repeater {
            model: ["History", "Tokens", "Calls", "Sessions"]
            Column {
                id: cell
                required property string modelData
                required property int index
                width: root.width / 4
                spacing: 1
                Label {
                    width: parent.width
                    text: cell.index === 0 ? U.RANGE_LABEL[root.range] : cell.modelData
                    muted: true; font.pixelSize: 10
                }
                Label {
                    objectName: "aiPanel" + cell.modelData
                    width: parent.width
                    text: {
                        if (cell.index === 0) return root.env === "all" ? "All envs" : U.envLabel(root.env)
                        const n = root.summary?.[cell.modelData.toLowerCase()]
                        if (cell.index === 1 || !F.isNum(n) || n >= 1e6) return F.tok(n)
                        return n.toLocaleString(Qt.locale(), "f", 0)
                    }
                    num: cell.index !== 0
                    font.pixelSize: num ? 14 : 12; font.weight: Font.DemiBold
                }
            }
        }
    }
}