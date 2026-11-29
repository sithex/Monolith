pragma ComponentBehavior: Bound
import QtQuick
import QtTest
import com.monolith.island 1.0
import "../../views"
import "../../views/settings"

// P13-M: Pixel probe for SettingsRange, SettingsColorField (svField, hueBar, RGB SettingsRange),
// and MixerView Fader slab corners.
Item {
    id: host
    width: 600
    height: 500

    Rectangle {
        anchors.fill: parent
        color: "#000000"
    }

    SettingsRange {
        id: sRange
        x: 20
        y: 20
        width: 200
        showOutput: false
        value: 100
    }

    SettingsColorField {
        id: colorField
        x: 20
        y: 60
        label: "Accent"
        value: "#FF0000"
        anchorRoot: host
    }

    QtObject {
        id: fakeViewData
        property var mixer: ({
            available: true,
            defaultSink: "alsa_output.0",
            sinks: [{ name: "alsa_output.0", description: "Speakers", volumePercent: 100, muted: false }],
            streams: [{ index: 7, appName: "Spotify", binary: "spotify", iconPng: "", volumePercent: 50, muted: false }]
        })
        function applyOp(_cmd, _op, _scope, _key, _sticky) {}
        function call(_cmd, _args) {}
    }

    MixerView {
        id: mixerView
        x: 20
        y: 110
        width: 500
        height: 360
        viewData: fakeViewData
    }

    TestCase {
        name: "SliderCorners"
        when: windowShown

        function px(img, x, y) {
            return [img.red(x, y), img.green(x, y), img.blue(x, y)];
        }
        function dark(c) {
            return c[0] + c[1] + c[2] < 60;
        }
        function dist(a, b) {
            return Math.abs(a[0] - b[0]) + Math.abs(a[1] - b[1]) + Math.abs(a[2] - b[2]);
        }

        function findBy(rootItem, pred) {
            if (!rootItem) return null;
            if (pred(rootItem)) return rootItem;
            const kids = rootItem.children || [];
            for (let i = 0; i < kids.length; ++i) {
                const r = findBy(kids[i], pred);
                if (r) return r;
            }
            return null;
        }

        function findAll(rootItem, pred, out) {
            if (!rootItem) return;
            if (pred(rootItem)) out.push(rootItem);
            const kids = rootItem.children || [];
            for (let i = 0; i < kids.length; ++i)
                findAll(kids[i], pred, out);
        }

        function initTestCase() {
            Theme.reduce_motion = true;
            wait(50);
        }

        function test_settings_range_corners_and_fill() {
            // 100% fill
            sRange.value = 100;
            sRange.draftValue = 100;
            waitForRendering(sRange);
            let img = grabImage(sRange);
            verify(!dark(px(img, 100, 10)), "SettingsRange 100% body painted: " + px(img, 100, 10));
            verify(dark(px(img, 0, 3)), "SettingsRange 100% top-left corner empty, got " + px(img, 0, 3));
            verify(dark(px(img, 0, 16)), "SettingsRange 100% bottom-left corner empty, got " + px(img, 0, 16));
            verify(dark(px(img, 199, 3)), "SettingsRange 100% top-right corner empty, got " + px(img, 199, 3));
            verify(dark(px(img, 199, 16)), "SettingsRange 100% bottom-right corner empty, got " + px(img, 199, 16));

            // 50% fill: straight vertical cut at x=100, round left end
            sRange.value = 50;
            sRange.draftValue = 50;
            waitForRendering(sRange);
            img = grabImage(sRange);
            verify(dark(px(img, 0, 3)), "SettingsRange 50% top-left empty, got " + px(img, 0, 3));
            verify(!dark(px(img, 98, 4)), "SettingsRange 50% cut edge top painted, got " + px(img, 98, 4));
            verify(!dark(px(img, 98, 15)), "SettingsRange 50% cut edge bottom painted, got " + px(img, 98, 15));

            // 2% tiny fill: must stay inside rounded cap (x=1, y=3 is outside r=7 circle of 14px pill)
            sRange.value = 2;
            sRange.draftValue = 2;
            waitForRendering(sRange);
            img = grabImage(sRange);
            verify(dark(px(img, 0, 3)), "SettingsRange 2% top-left corner (0,3) empty, got " + px(img, 0, 3));
            verify(dark(px(img, 1, 3)), "SettingsRange 2% top-left corner (1,3) empty, got " + px(img, 1, 3));
            verify(dark(px(img, 2, 3)), "SettingsRange 2% top-left corner (2,3) empty, got " + px(img, 2, 3));
        }

        function findPopup(item) {
            if (!item) return null;
            const d = item.data || [];
            for (let i = 0; i < d.length; ++i) {
                if (d[i] && d[i].hasOwnProperty("tabIndex") && d[i].hasOwnProperty("liveHex"))
                    return d[i];
            }
            return null;
        }

        function test_color_field_spectrum_and_sliders_corners() {
            colorField.openPicker();
            const popup = findPopup(colorField);
            verify(popup !== null, "pickerPopup found");
            tryCompare(popup, "visible", true, 1000);
            popup.tabIndex = 1; // Spectrum
            wait(100);

            const sv = findBy(popup.contentItem, it => it.radius === 8 && it.height === 124);
            verify(sv !== null, "svField found");
            const hue = findBy(popup.contentItem, it => it.radius === 7 && it.height === 14);
            verify(hue !== null, "hueBar found");

            // Grab popup's background+content wrapper (Overlay item) so background color is visible
            const ovItem = popup.background.parent;
            waitForRendering(ovItem);
            const img = grabImage(ovItem);
            const svPos = sv.mapToItem(ovItem, 0, 0);
            const sx = Math.round(svPos.x), sy = Math.round(svPos.y);
            const sw = Math.round(sv.width), sh = Math.round(sv.height);

            // Sample popup background just below svField (gap between svField and hueBar)
            const bg = px(img, sx + 10, sy + sh + 3);
            const tl = px(img, sx, sy);
            const tr = px(img, sx + sw - 1, sy);
            const bl = px(img, sx, sy + sh - 1);
            const br = px(img, sx + sw - 1, sy + sh - 1);
            console.log("SV", sx, sy, sw, sh, "bg", bg, "TL", tl, "TR", tr, "BL", bl, "BR", br);
            verify(dist(tl, bg) < 60, "svField top-left corner matches bg " + bg + ", got " + tl);
            verify(dist(tr, bg) < 60, "svField top-right corner matches bg " + bg + ", got " + tr);
            verify(dist(bl, bg) < 60, "svField bottom-left corner matches bg " + bg + ", got " + bl);
            verify(dist(br, bg) < 60, "svField bottom-right corner matches bg " + bg + ", got " + br);

            // Check hueBar corners (radius 7, height 14)
            const hPos = hue.mapToItem(ovItem, 0, 0);
            const hx = Math.round(hPos.x), hy = Math.round(hPos.y);
            const hw = Math.round(hue.width), hh = Math.round(hue.height);
            console.log("HUE", hx, hy, hw, hh, "bg", bg,
                "TL", px(img, hx, hy), "TR", px(img, hx + hw - 1, hy),
                "BL", px(img, hx, hy + hh - 1), "BR", px(img, hx + hw - 1, hy + hh - 1));
            verify(dist(px(img, hx, hy), bg) < 60, "hueBar top-left matches bg " + bg + ", got " + px(img, hx, hy));
            verify(dist(px(img, hx + hw - 1, hy), bg) < 60, "hueBar top-right matches bg " + bg + ", got " + px(img, hx + hw - 1, hy));
            verify(dist(px(img, hx, hy + hh - 1), bg) < 60, "hueBar bottom-left matches bg " + bg + ", got " + px(img, hx, hy + hh - 1));
            verify(dist(px(img, hx + hw - 1, hy + hh - 1), bg) < 60, "hueBar bottom-right matches bg " + bg + ", got " + px(img, hx + hw - 1, hy + hh - 1));

            popup.close();
        }

        function test_mixer_view_fader_slab_corners() {
            waitForRendering(mixerView);
            const slabs = [];
            findAll(mixerView, it => it.visible && it.width === 46 && it.radius === 16, slabs);
            verify(slabs.length >= 2, "found at least 2 fader slabs in MixerView, got " + slabs.length);
            const img = grabImage(mixerView);
            const bg = px(img, 2, 2);
            for (let i = 0; i < slabs.length; ++i) {
                const slab = slabs[i];
                const fader = slab.parent;
                if (!fader.visible) continue;
                const p = slab.mapToItem(mixerView, 0, 0);
                const x0 = Math.round(p.x), y0 = Math.round(p.y);
                const w = Math.round(slab.width), h = Math.round(slab.height);
                console.log("SLAB", i, "pos", p.x, p.y, "size", w, h,
                    "TL", px(img, x0 + 1, y0 + 1),
                    "TR", px(img, x0 + w - 2, y0 + 1),
                    "BL", px(img, x0 + 1, y0 + h - 2),
                    "BR", px(img, x0 + w - 2, y0 + h - 2),
                    "bg", bg);
                // radius 16: (1,1) is well outside the circle
                verify(dist(px(img, x0 + 1, y0 + 1), bg) < 80, "slab " + i + " TL rounded: " + px(img, x0 + 1, y0 + 1) + " vs " + bg);
                verify(dist(px(img, x0 + w - 2, y0 + 1), bg) < 80, "slab " + i + " TR rounded: " + px(img, x0 + w - 2, y0 + 1) + " vs " + bg);
                verify(dist(px(img, x0 + 1, y0 + h - 2), bg) < 80, "slab " + i + " BL rounded: " + px(img, x0 + 1, y0 + h - 2) + " vs " + bg);
                verify(dist(px(img, x0 + w - 2, y0 + h - 2), bg) < 80, "slab " + i + " BR rounded: " + px(img, x0 + w - 2, y0 + h - 2) + " vs " + bg);
            }
        }
    }
}
