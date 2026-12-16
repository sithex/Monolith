pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import com.monolith.island 1.0
import "P8AiUsageModel.js" as U
import "P8LiveFormat.js" as F

// Plan & rate limits: one card per account window. Bar fill = percent left (provider colour, dimmed); the white marker sits
// at the elapsed fraction of the window; the reset countdown sits in a small mono chip at the bar's right end.
ColumnLayout {
    id: root
    property var groups: []        // U.limits()
    signal connectProvider(string provider)
    spacing: 10
    function colorOf(key) { return U.providerColor(key, Theme.is_light) ?? Qt.alpha(Theme.text, .5) }
    ColumnLayout {
        Layout.fillWidth: true; Layout.leftMargin: 4
        spacing: 2
        P8AiText { text: 'Plan & rate limits'; font.pixelSize: 13; font.weight: Font.DemiBold }
        P8AiText { text: 'Remaining quota; the white marker shows elapsed window progress'; dim: true; font.pixelSize: 10; Layout.fillWidth: true; elide: Text.ElideRight }
    }
    Repeater {
        model: root.groups.map(g => g.id)   // keys only: equal lists never rebuild the cards
        ColumnLayout {
            id: g
            required property string modelData
            readonly property var group: root.groups.find(x => x.id === modelData) ?? ({ id: modelData, name: '', family: '', plan: '', windows: [] })
            Layout.fillWidth: true
            spacing: 6
            RowLayout {
                Layout.leftMargin: 4
                spacing: 6
                P8ProviderIcon { provider: g.group.family; size: 12 }
                P8AiText { text: g.group.name; font.pixelSize: 12; font.weight: Font.Medium }
                P8AiText { visible: g.group.plan !== ''; text: g.group.plan; dim: true; font.pixelSize: 10 }
            }
            P8AiCard {
                visible: g.group.windows.length === 0
                Layout.fillWidth: true
                RowLayout {
                    Layout.fillWidth: true
                    P8AiText { text: 'No limits reported'; dim: true; font.pixelSize: 11; Layout.fillWidth: true }
                    P8Button { text: 'Sign in'; onClicked: root.connectProvider(g.group.id) }
                }
            }
            Repeater {
                model: g.group.windows.map(x => x.label)
                P8AiCard {
                    id: w
                    required property string modelData
                    required property int index
                    readonly property var win: g.group.windows[index] ?? ({ label: modelData, leftPct: null, elapsed: null, resetText: '' })
                    objectName: 'aiLimitWindow'
                    Layout.fillWidth: true
                    pad: 14
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 14
                        ColumnLayout {
                            Layout.preferredWidth: root.width < 560 ? 108 : 150
                            Layout.maximumWidth: root.width < 560 ? 108 : 150
                            spacing: 0
                            P8AiText { text: w.win.label; font.pixelSize: 11; muted: true; Layout.fillWidth: true; elide: Text.ElideRight }
                            RowLayout {
                                spacing: 4
                                P8AiText { objectName: 'aiLimitLeft'; text: w.win.leftPct === null ? F.DASH : Math.round(w.win.leftPct) + '%'; font.pixelSize: 22; font.weight: Font.Bold; font.letterSpacing: -.3 }
                                P8AiText { text: 'left'; dim: true; font.pixelSize: 10; Layout.alignment: Qt.AlignBottom; Layout.bottomMargin: 4 }
                            }
                        }
                        Rectangle {
                            id: track
                            Layout.fillWidth: true; Layout.alignment: Qt.AlignVCenter
                            height: 26; radius: 5; color: Qt.alpha(Theme.text, .05)
                            border.width: 1; border.color: Qt.alpha(Theme.text, .05)
                            Rectangle {
                                width: w.win.leftPct === null ? 0 : parent.width * w.win.leftPct / 100
                                height: parent.height; radius: 5; color: Qt.alpha(root.colorOf(g.group.family), .42)
                            }
                            Rectangle {
                                objectName: 'aiLimitPace'
                                visible: w.win.elapsed !== null
                                x: w.win.elapsed === null ? 0 : Math.max(0, Math.min(parent.width - width, parent.width * w.win.elapsed - width / 2))
                                y: 0; width: 2; height: parent.height; color: Theme.text
                            }
                            Rectangle {
                                anchors.right: parent.right; anchors.rightMargin: 3; anchors.verticalCenter: parent.verticalCenter
                                width: chip.implicitWidth + 12; height: 18; radius: 4
                                color: Qt.alpha(Theme.background, .78)
                                border.width: 1; border.color: Qt.alpha(Theme.text, .08)
                                P8AiText { id: chip; anchors.centerIn: parent; text: '↻ ' + w.win.resetText; num: true; muted: true; font.pixelSize: 10 }
                            }
                        }
                    }
                }
            }
        }
    }
}
