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
    function service(rev, available, detail, name) {
        Backend.event("service-status", JSON.stringify({rev, service: name || "notifications", available, detail}));
    }
    Component.onCompleted: {
        let failed = false;
        service(4, false, "starting");
        if (data.notificationService?.detail !== "starting") {
            console.log("P14N_SERVICE_FAIL missing startup status");
            failed = true;
        }
        service(5, false, "No notification owner");
        service(4, true, "available");
        service(6, true, "available", "power");
        if (data.notificationService?.detail !== "No notification owner") {
            console.log("P14N_SERVICE_FAIL stale or unrelated status won");
            failed = true;
        }
        service(6, true, "available");
        if (data.notificationService?.available !== true) {
            console.log("P14N_SERVICE_FAIL recovery was lost");
            failed = true;
        }
        if (!failed) console.log("P14N_SERVICE_PASS");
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
        if (failed) {
            console.log("P14N_TOPICS FAIL service projection");
            Qt.exit(1);
        } else {
            console.log("P14N_TOPICS PASS");
            Qt.exit(0);
        }
    }
}
