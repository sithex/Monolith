pragma ComponentBehavior: Bound
import QtQuick
import QtTest
import com.monolith.island 1.0
import "../../views"

Item {
    id: host
    width: 480
    height: 600

    function findAllTexts(item, out) {
        if (!item) return out;
        if (typeof item.text === "string" && typeof item.textFormat === "number")
            out.push(item);
        const kids = item.children || [];
        for (let i = 0; i < kids.length; i++)
            findAllTexts(kids[i], out);
        return out;
    }

    Text {
        id: plainBoldRef
        visible: false
        text: "<b>x</b>"
        textFormat: Text.PlainText
        font.family: Theme.font_family
        font.pixelSize: 13
    }

    Text {
        id: plainCharRef
        visible: false
        text: "x"
        textFormat: Text.PlainText
        font.family: Theme.font_family
        font.pixelSize: 13
    }

    TestCase {
        name: "ClipboardAndNotificationPlainText"
        when: windowShown

        function test_clipboard_renders_html_as_literal_plain_text() {
            const fakeViewData = {
                settings: { clipboardHistory: true },
                call: function(cmd, args, cb) {
                    if (cmd === "clipboard_list" && cb) {
                        cb(true, [{
                            id: 1,
                            kind: "text",
                            bytes: 8,
                            sourceApp: "<b>App</b>",
                            preview: "<b>x</b>",
                            pinned: false,
                        }]);
                    }
                }
            };
            const comp = Qt.createComponent("../../views/ClipboardView.qml");
            compare(comp.status, Component.Ready, comp.errorString());
            const view = createTemporaryObject(comp, host, {
                width: 440,
                height: 500,
                viewData: fakeViewData,
            });
            verify(view !== null);

            const texts = host.findAllTexts(view, []);
            const preview = texts.find(t => t.text === "<b>x</b>");
            verify(preview !== undefined, "preview Text with literal <b>x</b> rendered");
            compare(preview.textFormat, Text.PlainText);
            verify(preview.paintedWidth > plainCharRef.paintedWidth * 2,
                "literal <b>x</b> is wider than rendered bold x (" + preview.paintedWidth + " vs " + plainCharRef.paintedWidth + ")");
            compare(Math.round(preview.paintedWidth), Math.round(plainBoldRef.paintedWidth));

            const meta = texts.find(t => t.text.indexOf("<b>App</b>") !== -1);
            verify(meta !== undefined, "meta Text with literal <b>App</b> rendered");
            compare(meta.textFormat, Text.PlainText);
        }

        function test_notifications_view_renders_external_fields_as_plain_text() {
            const notifItem = {
                id: "n1",
                appName: "<b>App</b>",
                title: "<b>Title</b>",
                body: "<b>Body</b>",
                receivedAt: Date.now(),
                iconPng: null,
                urgency: "normal",
                progress: null,
                actions: [{ key: "act", label: "<b>Action</b>" }],
            };
            const fakeViewData = {
                settings: { redactBodies: false, dnd: false },
                notificationService: { available: true, detail: "" },
                notifications: [notifItem],
                call: function(cmd, args, cb) {
                    if (cmd === "notifications_list" && cb)
                        cb(true, [notifItem]);
                }
            };
            const comp = Qt.createComponent("../../views/NotificationsView.qml");
            compare(comp.status, Component.Ready, comp.errorString());
            const view = createTemporaryObject(comp, host, {
                width: 440,
                height: 500,
                viewData: fakeViewData,
            });
            verify(view !== null);

            const texts = host.findAllTexts(view, []);
            for (const literal of ["<b>App</b>", "<b>Title</b>", "<b>Body</b>", "<b>Action</b>"]) {
                const match = texts.find(t => t.text === literal);
                verify(match !== undefined, "found literal " + literal);
                compare(match.textFormat, Text.PlainText, literal + " must be PlainText");
            }
        }
    }
}
