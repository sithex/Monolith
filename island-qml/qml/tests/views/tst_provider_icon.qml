pragma ComponentBehavior: Bound
import QtQuick
import QtTest
import com.monolith.island 1.0
import "../../views"

Item {
    id: host
    width: 200
    height: 100

    // grabImage() captures the window, so icons sit on opaque black and
    // "drawn" means a pixel that differs from it.
    Rectangle { anchors.fill: parent; color: "black" }

    Component {
        id: iconC
        P8ProviderIcon { }
    }

    TestCase {
        name: "ProviderIcon"
        when: windowShown

        // n = pixels differing from the black backdrop; c = rgb (0..1) of the brightest.
        function measure(icon) {
            wait(60);
            const d = grabImage(icon);
            let n = 0, best = null, bestA = -1;
            for (let y = 0; y < d.height; y++)
                for (let x = 0; x < d.width; x++) {
                    const ca = d.red(x, y) + d.green(x, y) + d.blue(x, y);
                    if (ca > 0) n++;
                    if (ca > bestA) {
                        bestA = ca;
                        best = { r: d.red(x, y) / 255, g: d.green(x, y) / 255, b: d.blue(x, y) / 255 };
                    }
                }
            return { n: n, c: best, a: bestA };
        }
        function make(p, s) {
            const it = createTemporaryObject(iconC, host, { provider: p, size: s });
            verify(it);
            return it;
        }
        function near(a, b) { return Math.abs(a - b) < 0.03; }

        function test_every_provider_renders_pixels_at_each_size() {
            for (const p of ["claude", "codex", "antigravity", "other"])
                for (const s of [10, 12, 14]) {
                    const m = measure(make(p, s));
                    verify(m.n > 0, p + "@" + s + " has no pixels");
                }
        }
        function test_brand_colours() {
            const want = { claude: "#e88c72", antigravity: "#929eff", codex: "#f3f3f7" };
            for (const p in want) {
                const m = measure(make(p, 14));
                const w = Qt.color(want[p]);
                verify(near(m.c.r, w.r) && near(m.c.g, w.g) && near(m.c.b, w.b),
                       p + " colour " + JSON.stringify(m.c) + " != " + want[p]);
            }
        }
        function test_color_override() {
            const it = make("claude", 14);
            it.color = "#00ff00";
            const m = measure(it);
            verify(near(m.c.g, 1) && near(m.c.r, 0), "override ignored");
        }
        function test_openrouter_draws_in_its_orchid() {
            const m = measure(make("openrouter", 32));
            verify(m.n > 30, "openrouter pixels " + m.n);
            verify(m.c.b > m.c.g, "orchid is blue/red heavy over green");
        }
        function test_unknown_falls_back_to_other() {
            const u = make("nonsense", 12), o = make("other", 12);
            compare(u._key, "other");
            compare(u._glyph, false);
            compare(u.color, o.color);
            verify(measure(u).n > 0);
        }
        function test_size_drives_implicit_size() {
            const it = make("claude", 10);
            compare(it.implicitWidth, 10);
            compare(it.width, 10);
            it.size = 14;
            compare(it.implicitHeight, 14);
            compare(it.height, 14);
        }
    }
}
