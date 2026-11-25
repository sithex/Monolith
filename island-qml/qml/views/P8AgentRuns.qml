pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import com.monolith.island 1.0
import "P8AiModel.js" as Ai

ScrollView {
    id: root
    objectName: 'agentRunsView'
    required property bool active
    property var snapshot: null
    property string notice: ''
    clip: true
    contentWidth: availableWidth
    ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
    function apply(data) {
        if (!data || typeof data.rev !== 'number') return;
        if (snapshot && ((data.rev-snapshot.rev)|0) <= 0) return;
        snapshot = data;
    }
    P8Poll { active: root.active; command: 'agents_get'; interval: 0; onValueChanged: root.apply(value); onErrorChanged: if (error) root.notice = error }
    Connections {
        target: Backend
        function onEvent(name, payloadJson) { if (name === 'agents-changed') root.apply(JSON.parse(payloadJson)); }
    }
    ColumnLayout {
        width: root.availableWidth
        spacing: 8
        Repeater {
            model: root.snapshot?.available ? root.snapshot.chips : []
            P8Card {
                id: chip
                required property var modelData
                Layout.fillWidth: true
                RowLayout {
                    Layout.fillWidth: true
                    P8LiveDot { status: 'running' }
                    P8Button { Layout.fillWidth: true; text: chip.modelData.label; onClicked: root.notice = 'Run '+chip.modelData.id }
                    P8Text { text: chip.modelData.children+' ↳'; muted: true }
                }
                P8Text { Layout.fillWidth: true; elide: Text.ElideRight; muted: true; text: (chip.modelData.model ?? 'Unknown model')+' · '+Ai.duration(chip.modelData.elapsedSecs)+(chip.modelData.isDelegated ? ' · delegated' : '') }
            }
        }
        P8Button { visible: (root.snapshot?.overflow ?? 0) > 0; text: '+'+(root.snapshot?.overflow ?? 0); onClicked: root.notice = 'More active runs' }
        P8Text { Layout.fillWidth: true; wrapMode: Text.Wrap; muted: true; text: root.notice || (!root.snapshot ? 'Reading active runs…' : !root.snapshot.available ? root.snapshot.detail : !root.snapshot.chips.length && !root.snapshot.overflow ? 'No active runs reported' : '') }
    }
}
