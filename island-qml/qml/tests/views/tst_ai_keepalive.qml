pragma ComponentBehavior: Bound
import QtQuick
import QtTest
import com.monolith.island 1.0
import "../.." as Island
import "../../views" as Views

// The AI page stays loaded after you leave it (instant re-open); other pages still unload after the release delay.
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
        }
    }

    TestCase {
        name: "AiKeepAlive"
        when: windowShown

        function slotFor(root, name) {
            let found = null;
            (function walk(it) {
                if (found) return;
                if (it.viewName === name && it.keepAlive !== undefined) { found = it; return; }
                for (const c of it.children || []) walk(c);
            })(root);
            return found;
        }

        function test_ai_page_survives_leaving_it() {
            Shell.mode = "large";
            Shell.view = "ai";
            const scene = createTemporaryObject(fixture, host, { width: host.width, height: host.height });
            verify(scene);
            const ai = slotFor(scene.pager, "ai");
            verify(ai, "ai slot");
            compare(ai.keepAlive, true);
            tryVerify(() => ai.item !== null, 4000);
            const page = ai.item;
            Shell.view = "terminal";
            wait(4600); // longer than the 4 s release timer
            verify(ai.item !== null, "page stays loaded");
            compare(ai.item, page, "same instance, no reload");
            compare(page.active, false, "but it is inactive: no polling while away");
            const other = slotFor(scene.pager, "updates");
            if (other) compare(other.keepAlive, false);
            Shell.view = "launcher";
        }
    }
}
