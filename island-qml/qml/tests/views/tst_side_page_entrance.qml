pragma ComponentBehavior: Bound
import QtQuick
import QtTest
import com.monolith.island 1.0
import "../.." as Island
import "../../views" as Views

Item {
    id: host
    width: 860
    height: 680

    Component {
        id: fixture
        Item {
            property alias pager: pager
            Views.ViewData { id: data }
            Island.ViewPager {
                id: pager
                x: 52
                width: 760
                height: 600
                outerChrome: 0
                viewData: data
            }
            Island.SideControls { viewData: data }
        }
    }

    TestCase {
        name: "SidePageEntrance"
        when: windowShown
        property Item scene
        property Item stage
        property real baseOpacity: 0.6
        readonly property var styles: ["iris", "push", "slide", "fade", "zoom", "wipe",
            "bands", "stack", "flow", "chop", "subtle", "none"]

        function init() {
            Theme.reduce_motion = false;
            Theme.animation_speed = 100;
            Theme.page_transition_speed = 100;
            Theme.page_transition = "subtle";
            Shell.mode = "large";
            Shell.animating = false;
            Shell.is_home = true;
            Shell.view = "terminal";
            Shell.side_buttons_json = JSON.stringify([
                { actionJson: '{"type":"settings"}', icon: "settings", side: "right", x: 817, y: 70, opacity: 1, interactive: true },
                { actionJson: '{"type":"openApp","view":"calendar"}', icon: "calendar", side: "left", x: 3, y: 120, opacity: 1, interactive: true },
                { actionJson: '{"type":"openApp","view":"scratchpad"}', icon: "scratchpad", side: "bottom", x: 425, y: 620, opacity: 1, interactive: true }
            ]);
            scene = createTemporaryObject(fixture, host, { width: host.width, height: host.height });
            verify(scene);
            stage = findChild(scene, "pageStage");
            verify(stage);
            verify(waitForItemPolished(stage));
        }

        function cleanup() {
            Shell.side_buttons_json = "[]";
            Shell.view = "launcher";
            Theme.reduce_motion = true;
            Theme.page_transition = "iris";
            Theme.page_transition_speed = 100;
        }

        function slot(view) {
            return stage.children.find(child => child.viewName === view);
        }

        function click(view) {
            const button = findChild(scene, "side-" + view);
            verify(button && button.enabled);
            mouseClick(button);
            compare(Shell.view, view);
        }

        function comparePose(opacity, y) {
            compare(stage.opacity, opacity);
            compare(stage.mapToItem(stage.parent, 0, 0).y, y);
        }

        function offset() {
            return stage.mapToItem(stage.parent, 0, 0).y;
        }

        function cards() {
            return slot("settings").item.sideEntranceSections().map(group => group[group.length - 1]);
        }

        function verifyRest(items) {
            comparePose(1, 0);
            compare(stage.mapToItem(stage.parent, 0, 0).x, 0);
            verify(!stage.clip);
            verify(!stage.transitionActive);
            compare(stage.transitionStyle, "none");
            compare(stage.transitionProgress, 1);
            compare(stage.incomingOffset, 0);
            compare(stage.outgoingPage, null);
            compare(stage.transitionMask, null);
            compare(stage.layer.enabled, false);
            tryCompare(findHost(), "retainedLoader", null);
            tryVerify(() => !findChild(scene, "pageIrisMask")
                      && !effectFor(stage, "pageIrisEffect") && !effectFor(stage, "pagePushEffect")
                      && !effectFor(stage, "pageFadeEffect") && !effectFor(stage, "pageFlowEffect")
                      && !findChild(scene, "pageTransitionRaster")
                      && findHost().children.length === (findHost().currentLoader ? 1 : 0));
            for (const page of [...stage.children.filter(child => child.viewName !== undefined),
                                ...findHost().children, stage.currentSlot]) {
                if (!page?.pose)
                    continue;
                compare(page.opacity, 1);
                compare(page.scale, 1);
                compare(page.z, 0);
                compare(page.pose.x ?? 0, 0);
                compare(page.pose.y ?? 0, 0);
                verify(!page.layer.enabled);
            }
            compare(stage.revealMode, 0);
            compare(stage.blurPeak, 0);
            for (const card of items)
                compare(card.opacity, 1);
        }

        function effectFor(item, name) {
            // QQuickItemLayer inserts the effect as a visual sibling of its source.
            return item.parent.children.find(child => child.objectName === name
                && (name !== "pageTransitionRaster" || child.page === item));
        }

        function findHost() {
            return stage.children.find(child => child instanceof Views.ViewHost);
        }

        function test_irisOriginAndMask() {
            Theme.page_transition = "iris";
            Theme.page_transition_speed = 50;
            Shell.animating = true;
            const button = findChild(scene, "side-settings");
            const expected = button.mapToItem(stage, button.width / 2, button.height / 2);
            click("settings");
            compare(stage.transitionStyle, "iris");
            compare(stage.irisOrigin, expected);
            compare(stage.irisRadius, 0);
            verify(stage.transitionMask && stage.transitionMask.layer.enabled && stage.layer.enabled);
            comparePose(1, 0);
            tryVerify(() => stage.irisRadius > 0, 120);
            verify(findChild(scene, "pageTitle").opacity >= 0.25);
            verify(Shell.animating);
            tryVerify(() => !stage.transitionActive);
            verifyRest(cards());
        }

        function test_pushDirection_data() {
            return [
                { tag: "right", from: "calendar", to: "settings", axis: "x", sign: 1 },
                { tag: "left", from: "settings", to: "calendar", axis: "x", sign: -1 },
                { tag: "bottom", from: "settings", to: "scratchpad", axis: "y", sign: 1 }
            ];
        }

        function test_pushDirection(data) {
            Theme.page_transition = "push";
            Theme.page_transition_speed = 50;
            Shell.view = data.from;
            const previous = stage.currentSlot;
            const oldBase = previous.mapToItem(stage, 0, 0)[data.axis];
            click(data.to);
            const incoming = stage.currentSlot;
            const distance = data.sign * (data.axis === "x" ? stage.width : stage.height);
            compare(stage.transitionStyle, "push");
            compare(stage.transitionMask, null);
            verify(stage.layer.enabled && previous.visible && !previous.enabled && incoming.enabled);
            compare(stage.outgoingPage, previous);
            compare(stage.incomingOffset, distance);
            compare(previous.mapToItem(stage, 0, 0)[data.axis], oldBase);
            const newBase = incoming.mapToItem(stage, 0, 0)[data.axis] - distance;
            tryVerify(() => Math.abs(stage.incomingOffset) < Math.abs(distance) && stage.transitionActive, 150);
            const arriving = incoming.mapToItem(stage, 0, 0)[data.axis] - newBase;
            const departing = previous.mapToItem(stage, 0, 0)[data.axis] - oldBase;
            verify(Number.isInteger(arriving) && Number.isInteger(departing));
            compare(arriving - departing, distance);
            tryVerify(() => !stage.transitionActive);
            verify(!previous.visible);
            compare(incoming.mapToItem(stage, 0, 0)[data.axis], newBase);
            verifyRest([]);
        }

        function test_rapidPushReleasesHostLoader() {
            Theme.page_transition = "push";
            Theme.page_transition_speed = 50;
            click("scratchpad");
            const oldLoader = stage.currentSlot;
            click("settings");
            compare(stage.outgoingPage, oldLoader);
            compare(findHost().retainedLoader, oldLoader);
            verify(oldLoader.visible && !oldLoader.enabled);
            click("calendar");
            compare(stage.outgoingPage, slot("settings"));
            verify(!oldLoader.visible);
            compare(stage.incomingOffset, -stage.width);
            click("scratchpad");
            compare(stage.outgoingPage, slot("calendar"));
            compare(stage.incomingOffset, stage.height);
            tryVerify(() => !stage.transitionActive);
            verifyRest([]);
        }

        function test_independentSpeed_data() {
            return styles.filter(style => style !== "none").map(style => ({ tag: style, style }));
        }

        function test_independentSpeed(data) {
            Theme.page_transition = data.style;
            Theme.page_transition_speed = 50;
            Theme.animation_speed = 200;
            click("settings");
            verify(stage.transitionActive);
            verify(findChild(scene, "pageTitle").opacity >= 0.25);
            compare(stage.activeDuration, 480);
            Theme.animation_speed = 125;
            compare(stage.activeDuration, 480);
            tryVerify(() => !stage.transitionActive);
            verifyRest(cards());

            Theme.page_transition_speed = 200;
            Theme.animation_speed = 50;
            click("calendar");
            verify(stage.transitionActive);
            compare(stage.activeDuration, 120);
            tryVerify(() => !stage.transitionActive);
            verifyRest([]);

            // Slow-motion end of the slider: 10 % = 2.4 s.
            Theme.page_transition_speed = 10;
            click("settings");
            verify(stage.transitionActive);
            compare(stage.activeDuration, 2400);
            Theme.page_transition_speed = 5;
            click("calendar");
            compare(stage.activeDuration, 2400);
            Theme.page_transition_speed = 100;
            tryVerify(() => !stage.transitionActive, 3000);
            verifyRest([]);
        }

        function test_newStyleDirection_data() {
            const cases = [
                { side: "right", from: "calendar", to: "settings", axis: "x", sign: 1, direction: 1 },
                { side: "left", from: "settings", to: "calendar", axis: "x", sign: -1, direction: -1 },
                { side: "bottom", from: "settings", to: "scratchpad", axis: "y", sign: 1, direction: 2 }
            ];
            const variants = [
                { style: "slide", distance: 60 }, { style: "wipe", reveal: 1 },
                { style: "bands", reveal: 2 }, { style: "stack", distance: 48 },
                { style: "flow", distance: 80 }, { style: "chop", reveal: 3 }
            ];
            return [].concat(...variants.map(variant => cases.map(side => Object.assign(
                { tag: variant.style + "-" + side.side }, variant, side))));
        }

        function test_newStyleDirection(data) {
            Theme.page_transition = data.style;
            Shell.view = data.from;
            const outgoing = stage.currentSlot;
            click(data.to);
            const incoming = stage.currentSlot;
            compare(stage.transitionStyle, data.style);
            compare(stage.transitionDirection, data.direction);
            compare(stage.outgoingPage, outgoing);
            verify(stage.layer.enabled && outgoing.visible && !outgoing.enabled && incoming.enabled);
            const initial = incoming.mapToItem(stage, 0, 0)[data.axis];
            if (data.reveal) {
                compare(stage.revealMode, data.reveal);
                verify(incoming.layer.enabled && outgoing.layer.enabled);
                const effect = effectFor(incoming, "pageTransitionRaster");
                verify(effect);
                compare(effect.mode, data.reveal);
                compare(effect.direction, data.direction);
                verify(!effect.exiting && effectFor(outgoing, "pageTransitionRaster").exiting);
            } else {
                compare(incoming.pose[data.axis], data.sign * data.distance);
                compare(incoming.opacity, 0);
                tryVerify(() => stage.transitionActive && Math.abs(incoming.pose[data.axis]) < data.distance);
                verify(Number.isInteger(incoming.pose[data.axis]));
            }
            tryVerify(() => !stage.transitionActive);
            const final = incoming.mapToItem(stage, 0, 0)[data.axis];
            compare(initial - final, data.distance ? data.sign * data.distance : 0);
            verifyRest([]);
        }

        function test_effectAndRetainedLoader_data() {
            return [{ tag: "fade", effect: "pageFadeEffect" },
                { tag: "flow", effect: "pageFlowEffect" },
                { tag: "zoom", effect: "pagePushEffect" }];
        }

        function test_effectAndRetainedLoader(data) {
            Theme.page_transition = data.tag;
            Theme.page_transition_speed = 50;
            Shell.view = "scratchpad";
            const old = stage.currentSlot;
            click("settings");
            verify(stage.transitionActive);
            compare(findHost().retainedLoader, old);
            const effect = effectFor(stage, data.effect);
            verify(effect);
            if (data.tag === "fade") {
                verify(effect.blurEnabled && !effect.autoPaddingEnabled);
                compare(effect.blur, 0);
                tryVerify(() => effect.blur > 0 && effect.blur < 1);
            } else if (data.tag === "flow") {
                compare(effect.stepPx, 0);
                tryVerify(() => effect.sampleStep.x > 0 && effect.sampleStep.y === 0);
            } else {
                const incoming = stage.currentSlot;
                compare(incoming.scale, 0.94);
                compare(old.scale, 1);
                verify(incoming.layer.enabled && old.layer.enabled);
                tryVerify(() => old.scale > 1 && incoming.scale > 0.94);
            }
            tryVerify(() => !stage.transitionActive);
            verifyRest(cards());
        }

        function test_rapidAcrossStyles() {
            failOnWarning(/Binding loop detected for property "currentSlot"/);
            Theme.page_transition_speed = 50;
            Theme.page_transition = "fade";
            Shell.view = "scratchpad";
            const old = stage.currentSlot;
            click("settings");
            compare(findHost().retainedLoader, old);
            Theme.page_transition = "bands";
            verifyRest(cards());
            click("calendar");
            compare(stage.revealMode, 2);
            Theme.page_transition = "zoom";
            verifyRest([]);
            click("scratchpad");
            verify(stage.currentSlot.layer.enabled);
            click("settings");
            compare(stage.transitionStyle, "zoom");
            verify(findHost().retainedLoader);
            tryVerify(() => !stage.transitionActive);
            verifyRest(cards());
        }

        function test_instantAndNavigation_data() {
            return styles.map(style => ({ tag: style, style }));
        }

        function test_instantAndNavigation(data) {
            Theme.page_transition = data.style;
            Shell.mode = "still";
            Shell.run_side_action('{"type":"settings"}');
            compare(Shell.mode, "large");
            verifyRest(cards());
            Shell.is_home = false;
            mouseClick(findChild(scene, "pageBack"));
            compare(Shell.view, "terminal");
            settle();
            mouseDrag(stage, 670, 270, -130, 0, Qt.LeftButton);
            compare(Shell.view, "scratchpad");
            settle();
            Shell.view = "terminal"; // A bare view change without a marker stays instant.
            verifyRest([]);
            if (data.style === "none") {
                click("settings");
                verifyRest(cards());
            }
            Theme.reduce_motion = true;
            click("calendar");
            verifyRest([]);
        }

        function test_liveStyleAndReduceMotionCancel() {
            Theme.page_transition = "iris";
            click("settings");
            verify(stage.transitionMask);
            Theme.page_transition = "push";
            verifyRest(cards());
            click("calendar");
            compare(stage.transitionStyle, "push");
            verify(stage.outgoingPage);
            Theme.reduce_motion = true;
            verifyRest([]);
        }

        function test_sideClick() {
            Theme.page_transition_speed = 50;
            click("settings");
            verify(!slot("terminal").visible && slot("settings").visible);
            comparePose(0, 12);
            const sections = cards();
            verify(sections.length >= 3);
            tryVerify(() => sections[0].opacity > 0 && sections[1].opacity === 0);
            compare(stage.opacity, 1);
            let previous = 12;
            while (stage.entranceActive) {
                const y = offset();
                verify(Number.isInteger(y) && y >= 0 && y <= previous);
                previous = y;
                wait(10);
            }
            verifyRest(sections);
        }

        function test_restoreBoundOpacity() {
            Shell.view = "settings";
            const card = cards()[0];
            baseOpacity = 0.6;
            card.opacity = Qt.binding(() => baseOpacity);
            Shell.view = "terminal";
            click("settings");
            tryVerify(() => card.opacity > 0 && card.opacity < 0.6);
            tryVerify(() => !stage.entranceActive);
            compare(card.opacity, 0.6);
            baseOpacity = 0.35;
            compare(card.opacity, 0.35);
        }

        function test_reduceMotion() {
            Theme.reduce_motion = true;
            click("settings");
            verifyRest(cards());
        }

        function test_reduceMotionDuringStagger() {
            click("settings");
            const sections = cards();
            tryVerify(() => sections[0].opacity > 0 && sections[0].opacity < 1);
            Theme.reduce_motion = true;
            verifyRest(sections);
        }

        function test_openWithPage() {
            Shell.mode = "still";
            Shell.run_side_action('{"type":"settings"}');
            compare(Shell.mode, "large");
            compare(Shell.view, "settings");
            verifyRest(cards());
        }

        function test_doesNotWaitForResizeOrHideTitle() {
            Shell.animating = true;
            const started = Date.now();
            click("settings");
            const sections = cards();
            tryVerify(() => sections[0].opacity > 0, 100);
            verify(Shell.animating);
            const title = findChild(scene, "pageTitle");
            verify(title && title.opacity >= 0.25);
            tryVerify(() => !stage.entranceActive, 400);
            verify(Date.now() - started < 400, "entrance must finish quickly");
            Shell.animating = false;
            verifyRest(sections);
        }

        function test_everyVisitAnimates() {
            for (let round = 0; round < 3; ++round) {
                click("settings");
                verify(stage.entranceActive, "settings visit " + round);
                const sections = cards();
                tryVerify(() => sections[0].opacity > 0 && sections[0].opacity < 1, 1000, "settings stagger " + round);
                tryVerify(() => !stage.entranceActive);
                verifyRest(sections);
                click("scratchpad");
                verify(stage.entranceActive, "scratchpad visit " + round);
                tryVerify(() => !stage.entranceActive);
                verifyRest([]);
            }
        }

        function settle() {
            tryVerify(() => !stage.transitionActive, 4000);
            verifyRest([]);
        }

        function test_swipeAndArrow() {
            mouseDrag(stage, 670, 270, -130, 0, Qt.LeftButton);
            compare(Shell.view, "scratchpad");
            settle();
            Shell.view = "settings";
            verifyRest(cards());
        }

        function test_backCancelsStagger() {
            click("settings");
            const sections = cards();
            tryVerify(() => sections[0].opacity > 0 && sections[0].opacity < 1);
            Shell.is_home = false;
            const back = findChild(scene, "pageBack");
            verify(back && back.visible);
            mouseClick(back);
            compare(Shell.view, "terminal");
            // Back is a navigation too: the running entrance is replaced by a fresh one.
            verify(stage.entranceActive);
            tryVerify(() => !stage.entranceActive, 2000);
            verifyRest(sections);
        }

        function test_rapidSwitch() {
            click("settings");
            const sections = cards();
            tryVerify(() => sections[0].opacity > 0 && sections[0].opacity < 1);
            click("scratchpad");
            const viewHost = stage.children.find(child => child instanceof Views.ViewHost);
            verify(!slot("settings").visible && viewHost.visible && viewHost.pageReady);
            for (const card of sections)
                compare(card.opacity, 1);
            comparePose(0, 12);
            click("settings");
            verify(!viewHost.visible && slot("settings").visible);
            comparePose(0, 12);
            tryVerify(() => !stage.entranceActive);
            verifyRest(cards());
        }

        function test_asyncPageWaitsForVisibilityNotSettle() {
            const page = slot("settings");
            page.asynchronous = true;
            stage.visible = false;
            Shell.animating = true;
            click("settings");
            compare(page.status, Loader.Loading);
            comparePose(0, 12);
            tryCompare(page, "status", Loader.Ready);
            comparePose(0, 12);
            stage.visible = true;
            // Starts as soon as the page is visible, while the island is still resizing.
            tryVerify(() => stage.opacity === 1 && stage.entranceActive);
            verify(Shell.animating);
            Shell.animating = false;
            tryVerify(() => !stage.entranceActive);
            verifyRest(cards());
        }
    }
}
