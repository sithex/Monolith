pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import com.monolith.island 1.0
import ".." as Views
import "." as Settings
import "../../ThemeCache.js" as ThemeCache

Views.AppScrollPane {
    id: contentScroll
    objectName: "settingsContentPane"

    required property Views.SettingsView page
    required property SettingsModel settingsModel
    required property SettingsIpc settingsIpc

    readonly property alias contentLayout: contentCol
    readonly property alias sectionCards: activeCardsHost

    // Keep the previous card active until the next card reaches the viewport top.
    readonly property string activeCardId: {
        if (contentCol.searching)
            return "";
        let active = "";
        for (let i = 0; i < sectionCardsRepeater.count; ++i) {
            const card = sectionCardsRepeater.itemAt(i);
            if (!card)
                continue;
            if (active && contentCol.y + activeCardsHost.y + card.y > contentY + 0.5)
                break;
            active = card.modelData.id;
        }
        return active;
    }

    function cardItem(cardId) {
        for (let i = 0; i < sectionCardsRepeater.count; ++i) {
            const card = sectionCardsRepeater.itemAt(i);
            if (card?.modelData.id === cardId)
                return card;
        }
        return null;
    }

    // Rail card clicks glide to the card (same curve and speed scale as the rail).
    readonly property real glideSpeed: Math.max(0.5, Math.min(2, Theme.animation_speed / 100))
    function glideTo(y: real) {
        if (Theme.reduce_motion || !visible) {
            cardGlide.stop();
            contentY = y;
            return;
        }
        if (cardGlide.running ? Math.abs(cardGlide.to - y) < 0.5 : Math.abs(contentY - y) < 0.5)
            return;
        const distance = Math.abs(contentY - y);
        cardGlide.stop();
        cardGlide.from = contentY;
        cardGlide.to = y;
        cardGlide.duration = Math.round(Math.min(480, Math.max(260, distance * 0.5)) / glideSpeed);
        cardGlide.start();
    }
    function interruptGlide() {
        if (!cardGlide.running)
            return;
        cardGlide.stop();
        if (page.pendingScrollToCard)
            page.pendingScrollRow = "";
    }

    NumberAnimation {
        id: cardGlide
        objectName: "settingsCardGlide"
        target: contentScroll
        property: "contentY"
        easing.type: Easing.BezierSpline
        easing.bezierCurve: [0.23, 1, 0.32, 1, 1, 1]
    }
    Connections {
        target: contentScroll
        function onWheelScrolled() { contentScroll.interruptGlide(); }
        function onDraggingChanged() { if (contentScroll.dragging) contentScroll.interruptGlide(); }
        function onVisibleChanged() { if (!contentScroll.visible) contentScroll.interruptGlide(); }
    }
    Connections {
        target: Theme
        function onReduce_motionChanged() { if (Theme.reduce_motion && cardGlide.running) cardGlide.complete(); }
    }

    Layout.fillWidth: true
    Layout.minimumWidth: 120
    Layout.preferredWidth: 420
    Layout.fillHeight: true
    Layout.rightMargin: -12
    contentWidth: width
    contentHeight: contentCol.implicitHeight + 14

    ColumnLayout {
        id: contentCol
        x: 4
        y: 2
        width: Math.max(80, contentScroll.width - 16)
        spacing: 14

        readonly property bool searching: contentScroll.settingsModel.normalizeText(contentScroll.page.query) !== ""
        readonly property var searchResults: searching ? contentScroll.settingsModel.searchRows(contentScroll.page.query) : []

        // ── SEARCH RESULTS VIEW ──────────────────────────────
        ColumnLayout {
            visible: contentCol.searching
            Layout.fillWidth: true
            spacing: 10

            Text {
                visible: contentCol.searchResults.length === 0
                text: "No settings match “" + contentScroll.page.query.trim() + "”"
                color: Theme.text_secondary
                font.family: Theme.font_family
                font.pixelSize: 12
            }

            Repeater {
                model: contentCol.searchResults
                Rectangle {
                    id: resGroup
                    required property var modelData
                    Layout.fillWidth: true
                    implicitHeight: resCol.implicitHeight + 20
                    radius: 14
                    color: contentScroll.page.cardFill
                    border.width: 1
                    border.color: Theme.v_stroke

                    ColumnLayout {
                        id: resCol
                        anchors.fill: parent
                        anchors.margins: 10
                        spacing: 6

                        Text {
                            text: contentScroll.settingsModel.sectionName(resGroup.modelData.card.tab) + " · " + resGroup.modelData.card.title
                            color: Theme.text_hint
                            font.family: Theme.font_family
                            font.pixelSize: 10
                            font.weight: Font.DemiBold
                        }

                        Repeater {
                            model: resGroup.modelData.rows
                            Rectangle {
                                id: resRow
                                required property var modelData
                                Layout.fillWidth: true
                                implicitHeight: rrCol.implicitHeight + 10
                                radius: 8
                                color: rrArea.containsMouse ? Theme.v_hover : "transparent"

                                ColumnLayout {
                                    id: rrCol
                                    anchors.fill: parent
                                    anchors.margins: 6
                                    spacing: 2

                                    Text {
                                        text: resRow.modelData.label
                                        color: Theme.text
                                        font.family: Theme.font_family
                                        font.pixelSize: 12
                                        font.weight: Font.Medium
                                    }
                                    Text {
                                        visible: Boolean(resRow.modelData.hint)
                                        text: resRow.modelData.hint || ""
                                        color: Theme.text_secondary
                                        font.family: Theme.font_family
                                        font.pixelSize: 11
                                        wrapMode: Text.WordWrap
                                        Layout.fillWidth: true
                                    }
                                }

                                MouseArea {
                                    id: rrArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: contentScroll.page.jumpToSetting(resRow.modelData.id)
                                }
                            }
                        }
                    }
                }
            }
        }

        // ── ACTIVE SECTION VIEW ──────────────────────────────
        Column {
            id: activeCardsHost
            visible: !contentCol.searching
            Layout.fillWidth: true
            spacing: 14

            // Section header + two-tap SectionReset
            RowLayout {
                width: activeCardsHost.width
                height: 19.5
                spacing: 12

                Text {
                    text: contentScroll.settingsModel.sectionName(contentScroll.page.currentTab)
                    color: Theme.text
                    font.family: Theme.font_family
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                    Layout.fillWidth: true
                }

                RowLayout {
                    // surface.css:214: don't let the Reset hitbox push down the first card.
                    Layout.topMargin: -8
                    Layout.bottomMargin: -8
                    Layout.alignment: Qt.AlignVCenter
                    visible: contentScroll.settingsModel.sectionKeys(contentScroll.page.currentTab).length > 0
                    spacing: 6

                    Text {
                        visible: contentScroll.page.resetArmed
                        text: "Reset all " + contentScroll.settingsModel.sectionName(contentScroll.page.currentTab) + " settings?"
                        color: Theme.error
                        font.family: Theme.font_family
                        font.pixelSize: 11
                    }

                    SettingsButton {
                        visible: contentScroll.page.resetArmed
                        text: contentScroll.page.resetBusy ? "Resetting…" : "Confirm"
                        variant: "danger"
                        controlEnabled: !(contentScroll.page.resetBusy || !contentScroll.page.resetReady)
                        onClicked: contentScroll.page.confirmSectionReset()
                    }

                    SettingsButton {
                        visible: contentScroll.page.resetArmed
                        text: "Cancel"
                        variant: "quiet"
                        onClicked: contentScroll.page.disarmReset()
                    }

                    SettingsButton {
                        visible: !contentScroll.page.resetArmed
                        text: "Reset section"
                        variant: "quiet"
                        controlEnabled: !contentScroll.page.resetBusy
                        onClicked: contentScroll.page.armReset()
                    }
                }
            }

            // Cards of the active section
            Repeater {
                id: sectionCardsRepeater
                model: contentScroll.settingsModel.cards.filter(function(c) { return c.tab === contentScroll.page.currentTab; })

                Loader {
                    id: cardHolder
                    required property var modelData
                    width: activeCardsHost.width
                    readonly property bool cardHighlighted: contentScroll.page.highlightCardId === cardHolder.modelData.id

                    // Whole-card glow for rail card clicks; fades in, holds, fades out.
                    Rectangle {
                        objectName: "settingsCardHighlight"
                        anchors.fill: parent
                        z: 1
                        radius: 16
                        color: Qt.rgba(Qt.color(Theme.accent).r, Qt.color(Theme.accent).g, Qt.color(Theme.accent).b, 0.10)
                        border.width: 1.5
                        border.color: Theme.accent
                        opacity: cardHolder.cardHighlighted ? 1 : 0
                        visible: opacity > 0
                        Behavior on opacity {
                            enabled: !Theme.reduce_motion
                            NumberAnimation {
                                duration: cardHolder.cardHighlighted ? 160 : 520
                                easing.type: Easing.OutCubic
                            }
                        }
                    }
                    sourceComponent: {
                        if (cardHolder.modelData.id === "notch" || cardHolder.modelData.id === "companion") return notchCardComp;
                        if (cardHolder.modelData.id === "layoutEditor") return layoutCardComp;
                        return stdCardComp;
                    }

                    Component {
                        id: notchCardComp
                        SettingsNotchControls {
                            cardId: cardHolder.modelData.id
                            label: cardHolder.modelData.title
                            showNote: cardHolder.modelData.id === "notch"
                            settings: contentScroll.page.settings
                            outputs: contentScroll.page.outputs
                            recentColors: contentScroll.page.recentColors
                            anchorRoot: contentScroll.page.anchorRoot
                            highlightRowId: contentScroll.page.highlightRowId
                            onPatchSetting: function(p) { contentScroll.page.patchSetting(p); }
                            onRecentAdded: function(h) { contentScroll.page.addRecentColor(h); }
                        }
                    }

                    Component {
                        id: layoutCardComp
                        Views.LayoutEditor {
                            anchorRoot: contentScroll.page.anchorRoot
                        }
                    }

                    Component {
                        id: stdCardComp
                        Rectangle {
                            id: stdCard
                            implicitHeight: stdCol.implicitHeight + 10 // 4px padding + 1px snapped border per side (surface.css:252)
                            radius: 16
                            color: contentScroll.page.cardFill
                            border.width: 0.5
                            border.color: Theme.v_stroke

                            Column {
                                id: stdCol
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.top: parent.top
                                anchors.topMargin: 5
                                anchors.leftMargin: 15
                                anchors.rightMargin: 15
                                spacing: 0

                                Item {
                                    visible: !contentScroll.settingsModel.titleRepeats(cardHolder.modelData)
                                    width: stdCol.width
                                    height: 10 + heading.height + 2

                                    Text {
                                        id: heading
                                        y: 10
                                        height: 16.5
                                        text: cardHolder.modelData.title
                                        color: Theme.text_secondary
                                        font.family: Theme.font_family
                                        font.pixelSize: 11
                                        font.weight: Font.DemiBold
                                        font.capitalization: Font.AllUppercase
                                        font.letterSpacing: 0.4
                                    }
                                }

                                // Backup card specialized content
                                Column {
                                    id: backupColumn
                                    visible: cardHolder.modelData.id === "backup"
                                    width: stdCol.width
                                    spacing: 0

                                RowLayout {
                                    width: backupColumn.width
                                    height: 44
                                    spacing: 12
                                    Column {
                                        Layout.fillWidth: true
                                        spacing: 0
                                        Text { width: parent.width; text: "Export settings"; color: Theme.text; font.family: Theme.font_family; font.pixelSize: 13; lineHeightMode: Text.FixedHeight; lineHeight: 19.5 }
                                        Text {
                                            width: parent.width
                                            wrapMode: Text.WordWrap
                                            lineHeightMode: Text.FixedHeight
                                            lineHeight: 14.3
                                            text: contentScroll.page.backupStatus || "Copies your settings as JSON to the clipboard"
                                            color: contentScroll.page.backupStatus ? Theme.primary : Theme.text_secondary
                                            font.family: Theme.font_family
                                            font.pixelSize: 11
                                        }
                                    }
                                    SettingsButton {
                                        text: "Copy JSON"
                                        inlineLink: true
                                        variant: "quiet"
                                        onClicked: {
                                            contentScroll.page.backupError = "";
                                            contentScroll.page.backupStatus = "";
                                            let jsonText = contentScroll.settingsModel.exportSettingsJson(contentScroll.page.settings, contentScroll.page.appearance);
                                            contentScroll.settingsIpc.invoke("terminal_copy", { text: jsonText }, function(ok, msg) {
                                                if (ok) contentScroll.page.backupStatus = "Copied settings JSON to the clipboard";
                                                else contentScroll.page.backupError = typeof msg === "string" ? msg : "Copy failed";
                                            });
                                        }
                                    }
                                }

                                RowLayout {
                                    width: backupColumn.width
                                    height: 44
                                    spacing: 12
                                    Column {
                                        Layout.fillWidth: true
                                        spacing: 0
                                        Text { width: parent.width; text: "Import settings"; color: Theme.text; font.family: Theme.font_family; font.pixelSize: 13; lineHeightMode: Text.FixedHeight; lineHeight: 19.5 }
                                        Text { width: parent.width; wrapMode: Text.WordWrap; text: "Paste exported JSON; applied all at once or not at all"; color: Theme.text_secondary; font.family: Theme.font_family; font.pixelSize: 11; lineHeightMode: Text.FixedHeight; lineHeight: 14.3 }
                                    }
                                    SettingsButton {
                                        text: contentScroll.page.importOpen ? "Close" : "Paste…"
                                        inlineLink: true
                                        variant: "quiet"
                                        onClicked: {
                                            contentScroll.page.importOpen = !contentScroll.page.importOpen;
                                            contentScroll.page.backupError = "";
                                        }
                                    }
                                }

                                ColumnLayout {
                                    visible: contentScroll.page.importOpen
                                    width: backupColumn.width
                                    spacing: 6

                                    Rectangle {
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 110
                                        radius: 8
                                        color: contentScroll.page.inputFill
                                        border.width: 1
                                        border.color: importEdit.activeFocus ? Theme.accent : Theme.v_stroke_hi

                                        Flickable {
                                            anchors.fill: parent
                                            anchors.margins: 6
                                            contentWidth: width
                                            contentHeight: importEdit.contentHeight
                                            clip: true

                                            TextEdit {
                                                id: importEdit
                                                width: parent.width
                                                height: Math.max(96, contentHeight)
                                                text: contentScroll.page.importDraft
                                                color: Theme.text
                                                font.family: Theme.mono_family
                                                font.pixelSize: 11
                                                onTextChanged: {
                                                    contentScroll.page.importDraft = text;
                                                    contentScroll.page.backupError = "";
                                                }
                                            }
                                        }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        Text {
                                            text: "Replaces the listed settings; apps and their layout are kept"
                                            color: Theme.text_hint
                                            font.family: Theme.font_family
                                            font.pixelSize: 11
                                            Layout.fillWidth: true
                                        }
                                        SettingsButton {
                                            text: "Import"
                                            variant: "primary"
                                            controlEnabled: !(contentScroll.page.importDraft.trim() === "")
                                            onClicked: {
                                                contentScroll.page.backupError = "";
                                                contentScroll.page.backupStatus = "";
                                                try {
                                                    let cat = ThemeCache.schemes(Theme);
                                                    let ids = cat.map(function(c) { return c.id; });
                                                    let parsed = contentScroll.settingsModel.parseImportJson(contentScroll.page.importDraft, ids);
                                                    let patchCount = Object.keys(parsed.patch).length;
                                                    contentScroll.page.patchSetting(parsed.patch, function(ok, msg) {
                                                        if (!ok) {
                                                            contentScroll.page.backupError = typeof msg === "string" ? msg : "Import rejected";
                                                            return;
                                                        }
                                                        if (parsed.appearance && parsed.appearance !== contentScroll.page.appearance) {
                                                            Theme.select_scheme(parsed.appearance);
                                                            contentScroll.settingsIpc.invoke("appearance_set", { appearance: parsed.appearance }, function(_a, _b) {});
                                                        }
                                                        contentScroll.page.backupStatus = "Imported " + patchCount + " settings";
                                                        contentScroll.page.importOpen = false;
                                                        contentScroll.page.importDraft = "";
                                                    });
                                                } catch (err) {
                                                    contentScroll.page.backupError = String(err.message || err);
                                                }
                                            }
                                        }
                                    }
                                }

                                Text {
                                    visible: contentScroll.page.backupError !== ""
                                    text: contentScroll.page.backupError
                                    color: Theme.error
                                    font.family: Theme.font_family
                                    font.pixelSize: 11
                                    wrapMode: Text.WordWrap
                                    Layout.fillWidth: true
                                }
                            }

                                // Regular & grouped rows
                                Loader {
                                    active: cardHolder.modelData.id !== "backup"
                                    visible: status === Loader.Ready
                                    width: stdCol.width
                                    sourceComponent: regularSegmentsComp
                                }

                                Component {
                                    id: regularSegmentsComp
                                    Column {
                                        id: segments
                                        spacing: 0

                                        Repeater {
                                            model: contentScroll.settingsModel.cardSegments(cardHolder.modelData)

                                            Loader {
                                                id: segHolder
                                                required property var modelData
                                                required property int index
                                                width: segments.width
                                                sourceComponent: modelData.isGroup ? groupSegmentComp : singleRowSegmentComp

                                                Component {
                                                    id: singleRowSegmentComp
                                                    Settings.SettingsRowItem {
                                                        page: contentScroll.page
                                                        ranges: contentScroll.settingsModel.ranges
                                                        showDivider: segHolder.index > 0
                                                        rowSpec: segHolder.modelData.row || { id: "", label: "", keys: [] }
                                                        rowDisabled: rId === "pageTransitionSpeed" && page.settings.pageTransition === "none"
                                                    }
                                                }

                                                Component {
                                                    id: groupSegmentComp
                                                    ColumnLayout {
                                                        spacing: 0

                                                        Rectangle {
                                                            visible: segHolder.index > 0
                                                            Layout.fillWidth: true
                                                            Layout.preferredHeight: 1
                                                            color: Theme.v_stroke
                                                        }

                                                        // Group parents
                                                        Repeater {
                                                            model: segHolder.modelData.parents
                                                            Settings.SettingsRowItem {
                                                                page: contentScroll.page
                                                                ranges: contentScroll.settingsModel.ranges
                                                                required property var modelData
                                                                required property int index
                                                                showDivider: index > 0
                                                                rowSpec: modelData
                                                            }
                                                        }

                                                        // Group indented dependent rows
                                                        Item {
                                                            id: grpCard
                                                            Layout.fillWidth: true
                                                            Layout.leftMargin: 12
                                                            implicitHeight: grpChildrenCol.implicitHeight + 4
                                                            readonly property bool grpActive: contentScroll.settingsModel.groupEnabled(segHolder.modelData.group.id, contentScroll.page.settings)

                                                            Rectangle {
                                                                anchors.left: parent.left
                                                                anchors.top: parent.top
                                                                anchors.bottom: parent.bottom
                                                                width: 1
                                                                color: Theme.v_stroke
                                                            }

                                                            ColumnLayout {
                                                                id: grpChildrenCol
                                                                anchors.left: parent.left
                                                                anchors.right: parent.right
                                                                anchors.top: parent.top
                                                                anchors.leftMargin: 13 // 12px fieldset padding plus its 1px border
                                                                spacing: 0

                                                                Repeater {
                                                                    model: segHolder.modelData.children
                                                                    Settings.SettingsRowItem {
                                                                        page: contentScroll.page
                                                                        ranges: contentScroll.settingsModel.ranges
                                                                        required property var modelData
                                                                        required property int index
                                                                        showDivider: true
                                                                        rowSpec: modelData
                                                                        rowDisabled: !grpCard.grpActive
                                                                    }
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
