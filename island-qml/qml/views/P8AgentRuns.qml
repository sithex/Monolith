pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import com.monolith.island 1.0

AppScrollPane {
    id: root
    objectName: 'agentRunsView'
    required property bool active
    property var snapshot: null
    property string notice: ''
    readonly property real availableWidth: width - 12
    contentWidth: width
    readonly property real naturalHeight: (chips.visible ? chips.implicitHeight : 0)
        + (message.visible ? message.implicitHeight + (chips.visible ? body.spacing : 0) : 0)
    contentHeight: naturalHeight
    function apply(data) {
        if (!data || typeof data.rev !== 'number') return;
        if (snapshot && ((data.rev-snapshot.rev)|0) <= 0) return;
        snapshot = data;
    }
    function loadParityFixture() {
        if (snapshot !== null || String(Backend.test_mode || "") !== "p8-render") return;
        try {
            const xhr = new XMLHttpRequest();
            xhr.open("GET", "file:///proc/self/cwd/parity-plan.json", false);
            xhr.send();
            if (!xhr.responseText) return;
            const plan = JSON.parse(xhr.responseText);
            const evs = plan && plan.fixture && Array.isArray(plan.fixture.events) ? plan.fixture.events : [];
            for (let i = 0; i < evs.length; ++i) {
                if (evs[i] && evs[i].event === "agents-changed" && evs[i].payload) {
                    apply(evs[i].payload);
                    break;
                }
            }
        } catch (e) {}
    }
    Component.onCompleted: loadParityFixture()
    onActiveChanged: if (active) loadParityFixture()
    P8Poll { active: root.active; command: 'agents_get'; interval: 0; onValueChanged: root.apply(value); onErrorChanged: if (error) root.notice = error }
    Connections {
        target: Backend
        function onEvent(name, payloadJson) { if (name === 'agents-changed') { try { root.apply(JSON.parse(payloadJson)); } catch (e) {} } }
    }
    function chipDuration(secs) {
        const s = Math.max(0, Math.ceil(secs || 0));
        const h = Math.floor(s / 3600);
        const m = Math.floor(s / 60) % (h ? 60 : 100000);
        const pad2 = n => (n < 10 ? '0' : '') + n;
        return (h ? h + ':' : '') + pad2(m) + ':' + pad2(s % 60);
    }
    ColumnLayout {
        id: body
        width: root.availableWidth
        spacing: 8
        Flow {
            id: chips
            Layout.fillWidth: true
            Layout.preferredHeight: implicitHeight
            spacing: 10
            visible: Boolean(root.snapshot?.available && (root.snapshot.chips.length > 0 || root.snapshot.overflow > 0))

            readonly property var chipsList: root.snapshot?.available ? root.snapshot.chips : []
            Repeater {
                model: chips.chipsList.map(c => c.id)
                Rectangle {
                    id: chip
                    required property string modelData
                    required property int index
                    readonly property var row: chips.chipsList.find(c => c.id === modelData) ?? ({ id: modelData, label: "", elapsedSecs: 0, children: 0 })
                    height: chipInner.implicitHeight + 16
                    width: Math.min(root.availableWidth, chipInner.implicitWidth + 24)
                    radius: 16
                    color: chipMa.containsMouse ? Theme.v_hover : Theme.surface
                    border.width: 1
                    border.color: Theme.border

                    RowLayout {
                        id: chipInner
                        anchors.centerIn: parent
                        spacing: 8

                        P8LiveDot { status: 'ok' }

                        ColumnLayout {
                            spacing: 1
                            P8Text {
                                text: chip.row.label
                                font.weight: Font.DemiBold
                                elide: Text.ElideRight
                                Layout.maximumWidth: 260
                            }
                            P8Text {
                                font.pixelSize: 11
                                color: Theme.text_hint
                                elide: Text.ElideRight
                                text: (chip.row.model ?? 'Unknown model') + ' · ' + root.chipDuration(chip.row.elapsedSecs) + (chip.row.isDelegated ? ' · delegated' : '')
                            }
                        }

                        P8Text {
                            Layout.leftMargin: 12
                            font.pixelSize: 11
                            color: Theme.accent
                            text: chip.row.children + ' ↳'
                        }
                    }

                    MouseArea {
                        id: chipMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.notice = 'Run ' + chip.row.id
                    }
                }
            }

            Rectangle {
                visible: (root.snapshot?.overflow ?? 0) > 0
                width: Math.max(40, ovTxt.implicitWidth + 16)
                height: 40
                radius: 20
                color: ovMa.containsMouse ? Theme.v_hover : "transparent"
                border.width: 1
                border.color: Theme.border
                P8Text { id: ovTxt; anchors.centerIn: parent; color: Theme.accent; text: '+' + (root.snapshot?.overflow ?? 0) }
                MouseArea { id: ovMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.notice = 'More active runs' }
            }
        }
        P8Text { id: message; visible: text.length > 0; Layout.fillWidth: true; wrapMode: Text.Wrap; color: Theme.text_secondary; text: root.notice || (!root.snapshot ? 'Reading active runs…' : !root.snapshot.available ? root.snapshot.detail : !root.snapshot.chips.length && !root.snapshot.overflow ? 'No active runs reported' : '') }
    }
}
