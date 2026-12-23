pragma ComponentBehavior: Bound
import QtQuick
import QtTest
import com.monolith.island 1.0
import "../../views" as Views
import "../../views/settings" as Settings

Item {
    id: host
    width: 760
    height: 640

    Component {
        id: settingsPage
        Views.SettingsView {
            width: host.width
            height: 550
        }
    }

    TestCase {
        name: "SettingsRail"
        when: windowShown

        function cleanup() {
            Theme.reduce_motion = true;
            Theme.animation_speed = 100;
            mouseMove(host, 740, 630);
        }

        function page(properties = {}) {
            const view = createTemporaryObject(settingsPage, host, properties);
            verify(view);
            verify(waitForItemPolished(view));
            const viewport = part(view, "Viewport");
            const advanced = part(view, "Row-advanced");
            tryVerify(() => viewport.height > 0 && advanced.railY > 0);
            return view;
        }

        function part(view, suffix) {
            const item = findChild(view, "settingsRail" + suffix);
            verify(item, suffix);
            return item;
        }

        function clickAt(item, x = item.width / 2) {
            mouseClick(item, x, item.height / 2);
        }

        function test_selectionVisibleOnLoad() {
            for (const tab of ["general", "appearance", "advanced"]) {
                const view = page(tab === "general" ? {} : { persistedState: { currentTab: tab } });
                const sel = part(view, "Selection");
                const row = part(view, "Row-" + tab);
                verify(sel.visible, tab);
                compare(sel.row, row, tab);
                compare(sel.y, row.railY, tab);
                compare(sel.height, 36, tab);
                verify(sel.width > 100, tab);
            }
        }

        function test_hoverGlidesBetweenSectionAndCard() {
            Theme.reduce_motion = false;
            Theme.animation_speed = 50;
            const view = page();
            const general = part(view, "Row-general");
            const startup = part(view, "Card-startup");
            const clock = part(view, "Card-clock");
            const hover = part(view, "Hover");
            mouseMove(general, 60, 18);
            compare(hover.y, general.railY);
            compare(hover.height, 36);
            mouseMove(startup, 50, 12);
            tryVerify(() => hover.y > general.railY && hover.y < startup.railY);
            verify(hover.height < 36 && hover.height > 24);
            tryCompare(hover, "y", startup.railY);
            compare(hover.height, startup.height);
            compare(hover.opacity, 1);
            mouseMove(clock, 50, 12);
            tryVerify(() => hover.y > startup.railY && hover.y < clock.railY);
            tryCompare(hover, "y", clock.railY);
            mouseMove(host, 740, 630);
            verify(hover.opacity > 0);
            tryCompare(hover, "opacity", 0);
        }

        function test_accordionAndSelectionGlide() {
            Theme.reduce_motion = false;
            Theme.animation_speed = 50;
            const view = page();
            const general = part(view, "Submenu-general");
            const appearance = part(view, "Submenu-appearance");
            const selection = part(view, "Selection");
            const appearanceRow = part(view, "Row-appearance");
            const notchRow = part(view, "Row-notch");
            compare(general.height, 100);
            compare(appearance.height, 0);
            compare(selection.y, 0);
            clickAt(appearanceRow, 65);
            compare(view.currentTab, "appearance");
            verify(!general.enabled && appearance.enabled);
            tryVerify(() => general.height > 0 && general.height < 100 && appearance.height > 0 && appearance.height < 124);
            tryCompare(appearance, "height", 124);
            tryCompare(general, "height", 0);
            tryVerify(() => selection.y === appearanceRow.railY);
            fuzzyCompare(notchRow.railY, 204, 0.01);

            clickAt(part(view, "Chevron-appearance"));
            tryCompare(appearance, "height", 0);
            tryCompare(notchRow, "railY", 80);
            clickAt(notchRow, 65);
            tryVerify(() => selection.y > appearanceRow.railY && selection.y < notchRow.railY);
            tryCompare(selection, "y", notchRow.railY);
        }

        function test_rememberedSectionIsExpandedOnOpen() {
            Theme.reduce_motion = false;
            const view = createTemporaryObject(settingsPage, host, { persistedState: { currentTab: "appearance" } });
            verify(view);
            const submenu = part(view, "Submenu-appearance");
            compare(view.currentTab, "appearance");
            compare(submenu.height, 124);
            const chevron = part(view, "Chevron-appearance");
            verify(waitForItemPolished(view));
            tryCompare(part(view, "Row-appearance"), "railY", 40);
            tryVerify(() => part(view, "Viewport").height > 0);
            clickAt(chevron);
            tryCompare(submenu, "height", 0);
            view.active = false;
            view.active = true;
            compare(submenu.height, 124);
        }

        function test_chevronOnlyTogglesAndSingleCardSectionsHaveNone() {
            const view = page();
            const appearance = part(view, "Submenu-appearance");
            const chevron = part(view, "Chevron-appearance");
            clickAt(chevron);
            compare(view.currentTab, "general");
            compare(appearance.height, 124);
            compare(part(view, "Submenu-general").height, 0);
            clickAt(chevron);
            compare(view.currentTab, "general");
            compare(appearance.height, 0);
            for (const section of ["notch", "companion", "terminal"]) {
                verify(!findChild(view, "settingsRailChevron-" + section));
                compare(part(view, "Submenu-" + section).height, 0);
            }
        }

        function test_cardClickAndScrollSpy() {
            const view = page({ height: 290 });
            const pane = findChild(view, "settingsContentPane");
            verify(pane);
            clickAt(part(view, "Chevron-appearance"));
            const row = part(view, "Card-motion");
            tryCompare(row, "railY", 124);
            const viewport = part(view, "Viewport");
            viewport.contentY = row.railY - 50;
            clickAt(row);
            compare(view.currentTab, "appearance");
            compare(view.highlightCardId, "motion");
            compare(view.highlightRowId, "");
            tryVerify(() => pane.contentY > 0 && row.activeCard);
            tryCompare(view, "pendingScrollRow", "");
            const surface = pane.cardItem("surface");
            const y = surface.mapToItem(pane.contentItem, 0, 0).y;
            pane.contentY = y - 1;
            verify(part(view, "Card-scheme").activeCard);
            pane.contentY = y + 1;
            verify(part(view, "Card-surface").activeCard);
            verify(!row.activeCard);
        }

        function test_cardClickGlidesAndHighlightsWholeCard() {
            const view = page({ height: 290 });
            const pane = findChild(view, "settingsContentPane");
            clickAt(part(view, "Chevron-appearance"));
            const row = part(view, "Card-text");
            tryVerify(() => row.railY > 0);
            part(view, "Viewport").contentY = row.railY - 50;
            // Fold-out settles instantly (cleanup leaves Reduce Motion on); the glide runs with motion on.
            Theme.reduce_motion = false;
            Theme.animation_speed = 100;
            pane.contentY = 0;
            findChild(view, "settingsSectionRail").cardClicked(row.modelData.rows[0].id);
            // Glides instead of jumping: shortly after the click it is on its way, not there.
            tryVerify(() => pane.cardItem("text") !== null);
            wait(32);
            const target = pane.cardItem("text").mapToItem(pane.contentItem, 0, 0).y;
            verify(pane.contentY < target - 1, "contentY " + pane.contentY + " jumped to " + target);
            tryVerify(() => Math.abs(pane.contentY - pane.cardItem("text").mapToItem(pane.contentItem, 0, 0).y) < 0.5, 2000);
            // The whole card glows, not one row inside it; neighbours stay plain.
            const glow = findChild(pane.cardItem("text"), "settingsCardHighlight");
            verify(glow);
            tryVerify(() => glow.opacity > 0.9);
            compare(glow.width, pane.cardItem("text").width);
            compare(glow.height, pane.cardItem("text").height);
            compare(findChild(pane.cardItem("motion"), "settingsCardHighlight").opacity, 0);
            compare(view.highlightRowId, "");
            // Then it fades away by itself.
            tryVerify(() => glow.opacity === 0, 4000);
        }

        function test_wheelInterruptsCardGlide() {
            const view = page({ height: 290 });
            const pane = findChild(view, "settingsContentPane");
            clickAt(part(view, "Chevron-appearance"));
            const row = part(view, "Card-text");
            tryVerify(() => row.railY > 0);
            part(view, "Viewport").contentY = row.railY - 50;
            // Fold-out settles instantly (cleanup leaves Reduce Motion on); the glide runs with motion on.
            Theme.reduce_motion = false;
            Theme.animation_speed = 25;
            findChild(view, "settingsSectionRail").cardClicked(row.modelData.rows[0].id);
            tryVerify(() => pane.cardItem("text") !== null);
            tryVerify(() => pane.contentY > 0);
            mouseWheel(pane, 50, 50, 0, 120);
            const after = pane.contentY;
            wait(400);
            verify(pane.contentY <= after + 0.5, "glide kept pulling after wheel: " + after + " -> " + pane.contentY);
        }

        function test_reducedMotionSearchAndOverflow() {
            const view = page({ height: 220 });
            const viewport = part(view, "Viewport");
            const selection = part(view, "Selection");
            const apps = part(view, "Row-apps");
            verify(viewport.contentHeight > viewport.height);
            viewport.contentY = apps.railY - 20;
            clickAt(apps, 65);
            compare(part(view, "Submenu-apps").height, 148);
            tryVerify(() => selection.y === apps.railY);
            mouseMove(apps, 65, 18);
            const hover = part(view, "Hover");
            compare(hover.y, apps.railY);
            view.query = "backup";
            verify(!selection.visible);
            compare(hover.opacity, 1);
            view.jumpToSetting("displayId");
            compare(view.query, "");
            compare(view.currentTab, "advanced");
            verify(selection.visible);
            compare(part(view, "Submenu-advanced").height, 76);
            tryCompare(viewport, "contentHeight", 392);
            viewport.contentY = viewport.contentHeight - viewport.height;
            const last = part(view, "Card-backup");
            const bottom = last.mapToItem(viewport, 0, last.height).y;
            verify(bottom > 0 && bottom <= viewport.height);
            compare(apps.width, 150);
        }
    }
}
