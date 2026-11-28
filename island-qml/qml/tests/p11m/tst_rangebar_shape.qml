import QtQuick
import QtTest
import com.monolith.island 1.0
import "../../views"

// P13-M: "The Now Playing volume slider is a box?". range.css:7-11 .pill-range-track is overflow:hidden over a
// rounded rect, so the accent fill must follow the stadium (round at 0 % and 100 %); a rectangular Qt clip
// painted square fill corners over the rounded rail.
Item {
    id: host
    width: 260
    height: 80

    Rectangle {
        anchors.fill: parent
        color: "#000000"
    }
    RangeBar {
        id: bar
        x: 30
        y: 30
        width: 200
        value: 100
    }

    TestCase {
        name: "RangeBarShape"
        when: windowShown

        function px(img, x, y) {
            return [img.red(x, y), img.green(x, y), img.blue(x, y)];
        }
        function dark(c) {
            return c[0] + c[1] + c[2] < 60;
        }
        function setRatio(v) {
            Theme.reduce_motion = true;
            bar.value = v;
            bar.draft = v;
            bar.shownRatio = v / 100;
            waitForRendering(bar);
        }

        // rail occupies y 3..17 of the 20 px bar: the rounded ends leave the four rect corners empty
        function test_full_fill_has_round_ends() {
            setRatio(100);
            const img = grabImage(bar);
            verify(!dark(px(img, 100, 10)), "fill body painted: " + px(img, 100, 10));
            verify(dark(px(img, 0, 3)), "top-left corner empty, got " + px(img, 0, 3));
            verify(dark(px(img, 0, 16)), "bottom-left corner empty, got " + px(img, 0, 16));
            verify(dark(px(img, 199, 3)), "top-right corner empty, got " + px(img, 199, 3));
            verify(dark(px(img, 199, 16)), "bottom-right corner empty, got " + px(img, 199, 16));
            verify(!dark(px(img, 3, 10)), "left cap centre painted");
        }
        function test_partial_fill_has_round_left_end_and_square_cut() {
            setRatio(50);
            const img = grabImage(bar);
            verify(dark(px(img, 0, 3)), "top-left corner empty, got " + px(img, 0, 3));
            verify(dark(px(img, 0, 16)), "bottom-left corner empty, got " + px(img, 0, 16));
            // the right edge of a partial fill is a straight cut at x = 100
            verify(!dark(px(img, 98, 4)), "cut edge top painted just left of x=100: " + px(img, 98, 4));
            verify(!dark(px(img, 98, 15)), "cut edge bottom painted");
        }
        function test_tiny_fill_stays_inside_rail() {
            setRatio(2);
            const img = grabImage(bar);
            verify(dark(px(img, 0, 3)), "sliver does not square the corner");
            verify(dark(px(img, 2, 3)), "sliver stays inside the circle");
        }
    }
}
