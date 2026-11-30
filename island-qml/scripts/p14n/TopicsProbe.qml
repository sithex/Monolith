import QtQuick
import QtQuick.Window
import com.monolith.island 1.0
import "views"

Window {
    width: 240; height: 120
    visible: true
    ViewData { id: data }
    function approvals(rev, id) {
        Backend.event("approval-changed", JSON.stringify({rev, prompt: id ? {id} : null, waitingUnknown: false}));
    }
    Component.onCompleted: {
        approvals(0xfffffffe, "older");
        approvals(0, "current");
        approvals(0xffffffff, "stale");
        if (data.approval?.prompt?.id !== "current") {
            console.log("P14N_TOPICS FAIL stale approval", JSON.stringify(data.approval));
            Qt.exit(1);
            return;
        }
        approvals(1, null);
        if (data.approval?.rev !== 1 || data.approval.prompt !== null) {
            console.log("P14N_TOPICS FAIL approval clear", JSON.stringify(data.approval));
            Qt.exit(1);
            return;
        }
        console.log("P14N_TOPICS PASS");
        Qt.exit(0);
    }
}
