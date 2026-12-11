import QtQuick
import QtTest
import "../../views"

// Top-edge strip (open the island over a fullscreen window): armed-only, dwell-gated, cancelled on exit.
Item {
    id: host
    width: 400
    height: 200

    EdgeStrip {
        id: strip
        armed: false
        stripX: 100
        stripW: 150
        dwellMs: 120
        onOpened: host.opens += 1
    }
    property int opens: 0

    TestCase {
        name: "EdgeStrip"
        when: windowShown

        function init() {
            host.opens = 0;
            strip.armed = false;
            mouseMove(host, 380, 150);
            wait(20);
        }

        function test_geometry_is_a_thin_strip_at_y0() {
            compare(strip.x, 100);
            compare(strip.y, 0);
            compare(strip.width, 150);
            compare(strip.height, 2);
            compare(strip.visible, false);
            strip.armed = true;
            compare(strip.visible, true);
        }

        function test_dwell_opens_once() {
            strip.armed = true;
            mouseMove(host, 170, 1);
            tryCompare(strip, "hovered", true, 1000);
            compare(host.opens, 0);
            tryCompare(host, "opens", 1, 1000);
            wait(300);
            compare(host.opens, 1);
        }

        function test_leaving_before_dwell_cancels() {
            strip.armed = true;
            mouseMove(host, 170, 1);
            tryCompare(strip, "hovered", true, 1000);
            mouseMove(host, 170, 100);
            tryCompare(strip, "hovered", false, 1000);
            wait(300);
            compare(host.opens, 0);
        }

        function test_unarmed_strip_never_opens() {
            mouseMove(host, 170, 1);
            wait(400);
            compare(host.opens, 0);
        }

        function test_pointer_below_the_strip_does_not_count() {
            strip.armed = true;
            mouseMove(host, 170, 3);
            wait(400);
            compare(strip.hovered, false);
            compare(host.opens, 0);
        }

        function test_disarming_while_hovered_cancels() {
            strip.armed = true;
            mouseMove(host, 170, 1);
            tryCompare(strip, "hovered", true, 1000);
            strip.armed = false;
            wait(300);
            compare(host.opens, 0);
        }
    }
}
