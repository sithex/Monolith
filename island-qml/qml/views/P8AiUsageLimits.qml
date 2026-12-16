pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import com.monolith.island 1.0
import "P8AiUsageModel.js" as U
import "P8LiveFormat.js" as F

// Plan & rate limits: one row per account window. Bar fill = percent left; the marker sits at the elapsed fraction of the window.
ColumnLayout {
    id: root
    property var groups: []        // U.limits()
    signal connectProvider(string provider)
    spacing: 10
    function colorOf(key) { return U.providerColor(key) || Qt.alpha(Theme.text, .6) }
    function leftColor(left) { return left === null ? Theme.text_secondary : left <= 15 ? F.RED : left <= 40 ? F.AMBER : F.GREEN }
    P8Text { text: 'Plan & rate limits'; font.weight: Font.DemiBold }
    Repeater {
        model: root.groups.map(g => g.id)   // keys only: equal lists never rebuild the cards
        ColumnLayout {
            id: g
            required property string modelData
            readonly property var group: root.groups.find(x => x.id === modelData) ?? ({ id: modelData, name: '', family: '', plan: '', windows: [] })
            Layout.fillWidth: true
            spacing: 6
            RowLayout {
                spacing: 6
                Rectangle { width: 8; height: 8; radius: 4; color: root.colorOf(g.group.family) }
                P8Text { text: g.group.name; font.pixelSize: 12 }
                P8Text { visible: g.group.plan !== ''; text: g.group.plan; muted: true; font.pixelSize: 12 }
            }
            P8Card {
                visible: g.group.windows.length === 0
                Layout.fillWidth: true
                RowLayout {
                    Layout.fillWidth: true
                    P8Text { text: 'No limits reported'; muted: true; Layout.fillWidth: true }
                    P8Button { text: 'Sign in'; onClicked: root.connectProvider(g.group.id) }
                }
            }
            Repeater {
                model: g.group.windows.map(x => x.label)
                P8Card {
                    id: w
                    required property string modelData
                    required property int index
                    readonly property var win: g.group.windows[index] ?? ({ label: modelData, leftPct: null, elapsed: null, resetText: '' })
                    objectName: 'aiLimitWindow'
                    Layout.fillWidth: true
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 12
                        ColumnLayout {
                            Layout.preferredWidth: 120
                            spacing: 0
                            P8Text { text: w.win.label; font.pixelSize: 12; muted: true }
                            RowLayout {
                                spacing: 4
                                P8Text { objectName: 'aiLimitLeft'; text: w.win.leftPct === null ? F.DASH : Math.round(w.win.leftPct) + '%'; font.pixelSize: 22; font.weight: Font.DemiBold }
                                P8Text { text: 'left'; muted: true; font.pixelSize: 12; Layout.alignment: Qt.AlignBottom; Layout.bottomMargin: 3 }
                            }
                        }
                        Rectangle {
                            id: track
                            Layout.fillWidth: true; Layout.alignment: Qt.AlignVCenter
                            height: 8; radius: 4; color: Theme.v_track
                            Rectangle {
                                width: w.win.leftPct === null ? 0 : parent.width * w.win.leftPct / 100
                                height: parent.height; radius: 4; color: root.leftColor(w.win.leftPct)
                            }
                            Rectangle {
                                objectName: 'aiLimitPace'
                                visible: w.win.elapsed !== null
                                x: w.win.elapsed === null ? 0 : Math.max(0, Math.min(parent.width - width, parent.width * w.win.elapsed - width / 2))
                                y: -3; width: 2; height: 14; radius: 1; color: Theme.text
                            }
                        }
                        P8Text { text: '↻ ' + w.win.resetText; muted: true; font.pixelSize: 12; Layout.preferredWidth: 70; horizontalAlignment: Text.AlignRight }
                    }
                }
            }
        }
    }
}
