pragma ComponentBehavior: Bound
import QtQuick
import QtTest
import com.monolith.island 1.0
import "../../views" as Views
import "../../views/settings" as Settings

Rectangle {
    id: host
    width: 620
    height: 940
    color: "black"

    Component {
        id: editorComponent
        Views.LayoutEditor {
            width: host.width
            height: implicitHeight
            anchorRoot: host
        }
    }

    TestCase {
        id: test
        name: "LayoutEditor"
        when: windowShown

        property var operations: []

        function init() {
            operations = [];
            Backend.invokeHook = function(id, command, args) {
                if (command === "layout_command") {
                    test.operations.push(JSON.parse(args).op);
                    Qt.callLater(() => Backend.result(id, true, "null"));
                }
            };
        }

        function cleanup() {
            Backend.invokeHook = null;
        }

        function findItem(item, predicate) {
            if (predicate(item))
                return item;
            for (const child of item.children) {
                const match = findItem(child, predicate);
                if (match)
                    return match;
            }
            return null;
        }

        function openEditor() {
            const editor = createTemporaryObject(editorComponent, host);
            verify(editor);
            editor.applySnapshot({
                preset: { type: "spacious" },
                buttons: [{ id: "apps", side: "left", slot: 0, action: { type: "appGrid" }, label: "App grid" }],
                buttonDiameter: 38,
                gap: 8
            });
            editor.geometry = {
                buttons: [{ id: "apps", rect: { x: 24, y: 75, width: 38, height: 38 } }],
                emptySlots: [{ side: "right", slot: 2, rect: { x: 720, y: 200, width: 38, height: 38 } }]
            };
            verify(waitForRendering(editor));
            return editor;
        }

        function test_previewAndChipSelectInspector() {
            const editor = openEditor();
            const sideCard = findChild(editor, "sideButtonsCard");
            const stage = findChild(sideCard, "le-host");
            const chips = findChild(sideCard, "le-chips");
            const placed = findItem(stage, item => item.modelData?.id === "apps");
            const chip = findItem(chips, item => item.modelData?.id === "apps");
            const remove = findItem(sideCard, item => item instanceof Settings.SettingsButton && item.text === "Remove");
            verify(placed && chip && remove);
            compare(chip.picked, false);
            compare(remove.visible, false);

            mouseClick(placed);
            compare(editor.selectedId, "apps");
            compare(chip.picked, true);
            tryCompare(remove, "visible", true);
            const point = placed.mapToItem(host, placed.width / 2, placed.height / 2);
            tryVerify(() => Qt.colorEqual(grabImage(host).pixel(Math.round(point.x), Math.round(point.y)), Theme.accent),
                      1000, "The selected button draws its accent fill");

            mouseClick(chip);
            compare(editor.selectedId, "");
            compare(remove.visible, false);
            mouseClick(chip);
            tryCompare(remove, "visible", true);

            mouseClick(remove);
            compare(operations, [{ type: "remove", id: "apps" }]);
            compare(editor.selectedId, "");
            compare(remove.visible, false);
        }

        function test_previewAddsButton() {
            const editor = openEditor();
            const stage = findChild(editor, "le-host");
            const empty = findItem(stage, item => item.modelData?.side === "right");
            verify(empty && empty.visible);
            mouseClick(empty);
            compare(operations.length, 1);
            const id = operations[0].button.id;
            verify(id.startsWith("button-"));
            compare(operations[0], { type: "add", button: {
                id: id, side: "right", slot: 2, action: { type: "appGrid" }, label: null
            } });
            tryCompare(editor, "selectedId", id);
        }

        function test_previewResizeDraftAndCommit() {
            const editor = openEditor();
            const stage = findChild(editor, "le-host");
            const handle = findItem(stage, item => item.cursorShape === Qt.SizeFDiagCursor);
            verify(handle && handle.visible);
            const start = handle.mapToItem(stage, handle.width / 2, handle.height / 2);
            const x = Math.round(start.x);
            const y = Math.round(start.y);
            const height = stage.height;
            mousePress(stage, x, y);
            verify(editor.frozenScale > 0);
            compare(editor.frozenStageH, height);

            mouseMove(stage, x - 24, y - 24);
            const size = {
                width: editor.snap(520 - 48 / editor.frozenScale, 300, 1800),
                maxHeight: editor.snap(640 - 24 / editor.frozenScale, 240, 1280)
            };
            compare(editor.draftSize, size);
            compare(stage.height, height);
            const pill = findItem(stage, item => item.text === size.width + " × " + size.maxHeight);
            verify(pill && pill.visible);

            mouseRelease(stage, x - 24, y - 24);
            compare(editor.draftSize, null);
            compare(editor.frozenScale, -1);
            compare(editor.frozenStageH, -1);
            compare(operations, [{ type: "preset", preset: Object.assign({ type: "custom" }, size) }]);
        }

        function test_presetTileSelectionAndCustomSize() {
            const editor = openEditor();
            const tiles = findChild(editor, "le-tiles");
            const spacious = findItem(tiles, item => item.modelData?.type === "spacious");
            const custom = findItem(tiles, item => item.modelData?.type === "custom");
            verify(spacious && spacious.visible && custom && custom.visible);
            compare(spacious.picked, true);
            compare(custom.picked, false);

            mouseClick(custom);
            const size = { type: "custom", width: 520, maxHeight: 640 };
            compare(operations, [{ type: "preset", preset: size }]);
            editor.applySnapshot(Object.assign({}, editor.layout, { preset: size }));
            const updatedCustom = findItem(tiles, item => item.modelData?.type === "custom");
            const updatedSpacious = findItem(tiles, item => item.modelData?.type === "spacious");
            verify(updatedCustom && updatedSpacious);
            compare(updatedCustom.picked, true);
            compare(updatedSpacious.picked, false);
            verify(findItem(updatedCustom, item => item.text === "520 × 640"));
        }
    }
}
