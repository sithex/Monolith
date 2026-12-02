pragma ComponentBehavior: Bound
import QtQuick
import QtTest
import com.monolith.island 1.0
import "../../views"

Item {
    id: host
    width: 640
    height: 420

    Component { id: dataComponent; ViewData {} }
    Component { id: scratchpadComponent; ScratchpadView { width: host.width } }
    SignalSpy { id: requests; target: Backend; signalName: "invoked" }

    TestCase {
        name: "Scratchpad"
        when: windowShown

        function snapshot(rev, body, dirty) {
            return { rev, available: true, detail: "ready", dirty, notes: [
                { id: "first", body, title: "Existing", updatedMs: 2, pinned: false },
                { id: "other", body: "Other note", title: "Other", updatedMs: 1, pinned: false },
            ] };
        }
        function deliver(value) {
            Backend.event("scratchpad-changed", JSON.stringify(value));
        }
        function reply(index, ok, value) {
            Backend.result(requests.signalArguments[index][0], ok, JSON.stringify(value));
        }
        function open(data) {
            const view = createTemporaryObject(scratchpadComponent, host, { viewData: data });
            verify(view);
            return view;
        }
        function test_edits_survive_delayed_replies_and_view_reopen() {
            requests.clear();
            const data = createTemporaryObject(dataComponent, host);
            const initial = "<b>Existing</b>";
            deliver(snapshot(1, initial, false));
            const view = open(data);
            const editor = findChild(view, "scratchpadEditor");
            compare(editor.textFormat, TextEdit.PlainText);
            compare(editor.text, initial);
            mouseClick(editor);
            verify(editor.activeFocus);
            editor.cursorPosition = editor.length;
            keyClick(Qt.Key_A);
            keyClick(Qt.Key_B);
            keyClick(Qt.Key_C);
            compare(editor.text, initial + "abc");
            compare(requests.count, 1);
            compare(requests.signalArguments[0][1], "scratchpad_command");
            compare(requests.signalArguments[0][2].op, { type: "edit", id: "first", body: initial + "a" });
            deliver(snapshot(2, initial + "a", true));
            compare(editor.text, initial + "abc");
            compare(editor.cursorPosition, editor.length);

            view.visible = false;
            view.destroy();
            const reopened = open(data);
            const reopenedEditor = findChild(reopened, "scratchpadEditor");
            compare(reopenedEditor.text, initial + "abc");
            reply(0, true, snapshot(2, initial + "a", true));
            compare(requests.count, 2);
            compare(requests.signalArguments[1][2].op, { type: "edit", id: "first", body: initial + "abc" });
            reply(1, true, snapshot(3, initial + "abc", true));
            reopenedEditor.cursorPosition = 2;
            deliver(snapshot(2, initial + "a", true));
            deliver(snapshot(4, initial + "abc", false));
            compare(reopenedEditor.text, initial + "abc");
            compare(reopenedEditor.cursorPosition, 2);
            verify(!data.scratchpad.dirty && !data.scratchpadBusy);

            reopened.pickedId = "other";
            compare(reopenedEditor.text, "Other note");
            reopened.pickedId = "first";
            compare(reopenedEditor.text, initial + "abc");
            compare(requests.count, 2);
        }

        function test_rejected_edit_keeps_the_draft() {
            requests.clear();
            const data = createTemporaryObject(dataComponent, host);
            deliver(snapshot(1, "Existing", false));
            const view = open(data);
            const editor = findChild(view, "scratchpadEditor");
            mouseClick(editor);
            editor.cursorPosition = editor.length;
            keyClick(Qt.Key_A);
            reply(0, false, { message: "Fixture refused edit" });
            compare(editor.text, "Existinga");
            compare(data.scratchpadEditError, "Fixture refused edit");
            keyClick(Qt.Key_B);
            reply(1, true, snapshot(2, "Existingab", false));
            compare(editor.text, "Existingab");
            compare(data.scratchpadEditError, "");
        }
    }
}
