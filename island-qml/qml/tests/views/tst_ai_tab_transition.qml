pragma ComponentBehavior: Bound
import QtQuick
import QtTest
import com.monolith.island 1.0
import "../../views"
import "../../views/P8Fixtures.js" as Fx

Item {
    id: host
    width: 760
    height: 900

    Component {
        id: statsComp
        P8AiStats { width: 738; height: 860; active: false }
    }

    TestCase {
        name: "AiTabTransition"
        when: windowShown

        property var savedStyle
        property real savedSpeed
        property bool savedReduce
        function initTestCase() { savedStyle = Theme.page_transition; savedSpeed = Theme.page_transition_speed; savedReduce = Theme.reduce_motion }
        function cleanup() { Theme.page_transition = savedStyle; Theme.page_transition_speed = savedSpeed; Theme.reduce_motion = savedReduce }

        function make() {
            const now = Date.now()
            const s = createTemporaryObject(statsComp, host, { fixture: Fx.ai(now), now })
            verify(s)
            waitForItemPolished(s)
            return s
        }
        function clickTab(s, label) {
            const bar = findChild(s, "aiTopTabs")
            const chip = (function find(i) {
                if (i.text === label) return i
                for (const c of i.children) { const r = find(c); if (r) return r }
                return null
            })(bar)
            verify(chip, label)
            mouseClick(chip)
        }
        function settled(st) {
            compare(st.transitionStyle, "none")
            verify(!st.pending)
            compare(findChild(st, "aiTabShot").active, false, "outgoing texture released")
            const body = findChild(st, "aiTabBody")
            compare(body.opacity, 1); compare(body.scale, 1)
            compare(body.layer.enabled, false, "no layer once settled")
        }

        function test_reduce_motion_and_none_are_instant() {
            for (const [reduce, style] of [[true, "iris"], [false, "none"]]) {
                Theme.reduce_motion = reduce
                Theme.page_transition = style
                const s = make()
                const st = findChild(s, "aiTabStage")
                clickTab(s, "Limits")
                compare(s.page, "limits", "switched in the same event")
                settled(st)
            }
        }

        function test_programmatic_page_change_does_not_animate() {
            Theme.reduce_motion = false
            Theme.page_transition = "push"
            const s = make()
            const st = findChild(s, "aiTabStage")
            s.page = "limits"
            compare(st.switching, false)
            settled(st)
        }

        function test_every_style_plays_and_releases() {
            Theme.reduce_motion = false
            Theme.page_transition_speed = 100
            for (const style of ["iris", "push", "subtle", "slide", "fade", "zoom", "wipe", "bands", "stack", "flow", "chop"]) {
                Theme.page_transition = style
                const s = make()
                const st = findChild(s, "aiTabStage")
                clickTab(s, "Limits")
                tryVerify(() => st.transitionStyle === style, 1000, style + " started")
                compare(s.page, "limits", style + ": incoming tab is live")
                compare(st.duration, 240)
                tryVerify(() => st.transitionClock > 0.2 && st.transitionClock < 0.8, 1000, style + " mid-flight")
                if (style === "push") {
                    verify(findChild(st, "aiTabShot").active, "outgoing texture during push")
                    verify(st.incomingOffset > 0, "incoming comes from the right going forward")
                }
                if (style === "iris") {
                    compare(findChild(st, "aiTabShot").active, false, "iris needs no texture")
                    const chip = findChild(s, "aiTopTabs").chipFor("limits")
                    const c = chip.mapToItem(st, chip.width / 2, chip.height / 2)
                    fuzzyCompare(st.irisOrigin.x, c.x, 1); fuzzyCompare(st.irisOrigin.y, c.y, 1)
                }
                tryVerify(() => st.transitionStyle === "none", 2000, style + " finished")
                settled(st)
                s.destroy()
            }
        }

        function test_direction_follows_tab_order_and_speed_setting() {
            Theme.reduce_motion = false
            Theme.page_transition = "push"
            Theme.page_transition_speed = 50
            const s = make()
            const st = findChild(s, "aiTabStage")
            compare(st.duration, 480)
            s.page = "limits"
            clickTab(s, "Stats")
            tryVerify(() => st.transitionStyle === "push", 1000)
            compare(st.transitionDirection, -1, "going back comes from the left")
            verify(st.incomingOffset < 0)
            tryVerify(() => st.transitionStyle === "none", 3000)
            clickTab(s, "Live")
            tryVerify(() => st.transitionStyle === "push", 1000)
            compare(st.transitionDirection, -1)
            Theme.reduce_motion = true
            settled(st)
            compare(s.page, "live")
        }

        function test_retrigger_mid_flight_lands_on_last_pick() {
            Theme.reduce_motion = false
            Theme.page_transition = "slide"
            const s = make()
            const st = findChild(s, "aiTabStage")
            clickTab(s, "Limits")
            tryVerify(() => st.transitionStyle === "slide", 1000)
            clickTab(s, "Live")
            tryVerify(() => s.page === "live", 1000)
            tryVerify(() => st.transitionStyle === "none", 2000)
            settled(st)
            compare(s.page, "live")
        }
    }
}
