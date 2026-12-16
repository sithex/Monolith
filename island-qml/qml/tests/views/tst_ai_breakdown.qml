pragma ComponentBehavior: Bound
import QtQuick
import QtTest
import com.monolith.island 1.0
import "../../views"

Item {
    id: host
    width: 780; height: 1200

    Component { id: breakdownComp; P8AiUsageBreakdown { width: 738 } }
    Component { id: totalsComp; P8AiUsageTotals { width: 738 } }

    function findAll(item, pred, out) {
        out = out || []
        if (!item) return out
        if (pred(item)) out.push(item)
        const kids = item.children || []
        for (let i = 0; i < kids.length; ++i) findAll(kids[i], pred, out)
        return out
    }

    function findText(item, pred) {
        if (!item) return null
        if (typeof item.text === "string" && pred(item.text)) return item
        const kids = item.children || []
        for (let i = 0; i < kids.length; ++i) {
            const m = findText(kids[i], pred)
            if (m) return m
        }
        return null
    }

    function contractModel(opts) {
        opts = opts || ({})
        const models = [
            {
                model: "claude-opus-5", provider: "claude",
                a: { input: 1000, cacheRead: 20000, cacheWrite: 2000, output: 1500, prompt: 23000, tokens: 24500, uncached: 3000,
                    calls: 12, sessions: 3, priced: 3, included: 0, unpriced: 0, cost: 4.80, costPartial: false, onlyIncluded: false,
                    savings: 1.20, savingsPartial: false, cacheHit: 20000 / 23000, reasoning: 900, subagents: 1, messages: 18, tools: 9,
                    workSessions: 3, workKnown: true, workPartial: false },
                shareCost: 0.60, shareTokens: 0.25
            },
            {
                model: "claude-sonnet-5-5", provider: "claude",
                a: { input: 4000, cacheRead: 50000, cacheWrite: 5000, output: 4000, prompt: 59000, tokens: 63000, uncached: 9000,
                    calls: 40, sessions: 6, priced: 6, included: 0, unpriced: 0, cost: 2.40, costPartial: false, onlyIncluded: false,
                    savings: 2.50, savingsPartial: false, cacheHit: 50000 / 59000, reasoning: 300, subagents: 2, messages: 42, tools: 28,
                    workSessions: 6, workKnown: true, workPartial: false },
                shareCost: 0.30, shareTokens: 0.65
            },
            {
                model: "gpt-codex", provider: "codex",
                a: { input: 2000, cacheRead: 6000, cacheWrite: 0, output: 1800, prompt: 8000, tokens: 9800, uncached: 2000,
                    calls: 60, sessions: 9, priced: 0, included: 9, unpriced: 0, cost: 0.80, costPartial: false, onlyIncluded: false,
                    savings: 0.30, savingsPartial: false, cacheHit: 0.75, reasoning: 400, subagents: 0, messages: 0, tools: 0,
                    workSessions: 0, workKnown: false, workPartial: false },
                shareCost: 0.10, shareTokens: 0.10
            }
        ]
        const buckets = [
            {
                key: "2026-10-10", b: 0, ts: 1791590400, date: "2026-10-10", grain: "day", label: "Oct 10", axis: "Oct 10",
                total: { tokens: 20000, cost: 3.20, calls: 15, sessions: 2, costPartial: false, onlyIncluded: false }
            },
            {
                key: "2026-10-11", b: 1, ts: 1791676800, date: "2026-10-11", grain: "day", label: "Oct 11", axis: "Oct 11",
                total: { tokens: 77300, cost: 1.10, calls: 97, sessions: 16, costPartial: false, onlyIncluded: false }
            }
        ]
        const projects = [
            {
                key: "alpha", project: "alpha", label: "alpha",
                a: { tokens: 25000, cost: 5.00, calls: 10, sessions: 2, costPartial: false, onlyIncluded: false },
                shareCost: 0.625, shareTokens: 0.25
            },
            {
                key: "beta", project: "beta", label: "beta",
                a: { tokens: 65000, cost: 2.00, calls: 45, sessions: 5, costPartial: false, onlyIncluded: false },
                shareCost: 0.25, shareTokens: 0.65
            },
            {
                key: "", project: "", label: "No project",
                a: { tokens: 10000, cost: 1.00, calls: 80, sessions: 11, costPartial: false, onlyIncluded: false },
                shareCost: 0.125, shareTokens: 0.10
            }
        ]
        const sessions = [
            {
                key: "sess-1", id: "hermes-sess-001-abcdef",
                title: "Long session title for verifying full wrapped display inside inline detail drawer",
                project: "alpha", env: "hermes", envLabel: "Hermes", provider: "claude", source: "Hermes",
                model: "claude-opus-5", startedAtS: 1791676800, durationS: 1840, calls: 12,
                input: 1000, cacheRead: 6000, cacheWrite: 1000, output: 2000, reasoning: 900,
                tokens: 10000, cost: 4.80, costPartial: false, included: false,
                cacheSavings: 1.45, cacheHit: 0.75, costPerCall: 0.40,
                models: [
                    { model: "claude-opus-5", provider: "claude", calls: 10, tokens: 8000, costUsd: 4.50 },
                    { model: "claude-sonnet-5-5", provider: "claude", calls: 2, tokens: 2000, costUsd: 0.30 }
                ],
                subagent: true, messages: 24, tools: 18
            },
            {
                key: "sess-2", id: null,
                title: "Included Codex work",
                project: "beta", env: "cli", envLabel: "CLI", provider: "codex", source: "Codex",
                model: "gpt-codex", startedAtS: 1791673200, durationS: 620, calls: 40,
                input: 5000, cacheRead: 15000, cacheWrite: 0, output: 5000, reasoning: 200,
                tokens: 25000, cost: null, costPartial: false, included: true,
                cacheSavings: null, cacheHit: 0.75, costPerCall: null,
                models: [{ model: "gpt-codex", provider: "codex", calls: 40, tokens: 25000, costUsd: null }],
                subagent: false, messages: null, tools: null
            },
            {
                key: "sess-3", id: "sess-3-id",
                title: "Third session",
                project: "", env: "hermes", envLabel: "Hermes", provider: "claude", source: "Hermes",
                model: "claude-sonnet-5-5", startedAtS: 1791670000, durationS: 300, calls: 5,
                input: 500, cacheRead: 1000, cacheWrite: 200, output: 300, reasoning: 0,
                tokens: 2000, cost: 1.50, costPartial: false, included: false,
                cacheSavings: 0.25, cacheHit: 1000 / 1700, costPerCall: 0.30,
                models: [{ model: "claude-sonnet-5-5", provider: "claude", calls: 5, tokens: 2000, costUsd: 1.50 }],
                subagent: false, messages: 6, tools: 2
            }
        ]
        const heat = Array.from({ length: 90 }, (_, i) => ({
            date: "2026-08-01", label: "Day " + i, cost: i === 89 ? 4.8 : 0.1, tokens: i === 89 ? 5000 : 100, sessions: 1
        }))
        const total = {
            input: 7000, cacheRead: 76000, cacheWrite: 7000, output: 7300, prompt: 90000,
            tokens: 97300, uncached: 14000, calls: 112, sessions: 18, priced: 9, included: 9, unpriced: 0,
            cost: 8.00, costPartial: false, onlyIncluded: false, savings: 4.00, savingsPartial: false,
            cachedUnpriced: 0, cacheHit: 76000 / 90000,
            reasoning: 1600, subagents: opts.workKnown === false ? 0 : 3,
            messages: opts.workKnown === false ? 0 : 60, tools: opts.workKnown === false ? 0 : 37,
            workSessions: opts.workKnown === false ? 0 : (opts.workPartial ? 9 : 18),
            workKnown: opts.workKnown !== undefined ? opts.workKnown : true,
            workPartial: opts.workPartial !== undefined ? opts.workPartial : true
        }
        const sessionStats = {
            count: 3, avgCost: 3.15, medianCost: 1.50, maxCost: 4.80, priciest: sessions[0],
            avgDurationS: 920, totalActiveS: 2760, costPerCall: 8.00 / 112, costPerCallPartial: false,
            callsPerSession: 112 / 18, priced: 9, included: 9, unpriced: 0, empty: 2,
            subagents: total.subagents, truncated: opts.sessionsTruncated === true
        }
        return {
            filter: opts.filter || { env: "all", provider: "all", range: "7d", metric: "cost" },
            range: (opts.filter && opts.filter.range) || "7d",
            grain: "day",
            total,
            sessionStats,
            models,
            buckets,
            projects,
            projectsTruncated: opts.projectsTruncated === true,
            sessions,
            sessionsTruncated: opts.sessionsTruncated === true,
            heat,
            heatSummary: { activeDays: 90, busiest: heat[89], streak: 90, cost: 13.7, unpriced: 0, costPartial: false, maxCost: 4.8, maxTokens: 5000 }
        }
    }

    TestCase {
        name: "AiBreakdownAndTotals"
        when: windowShown

        function cleanup() {
            Theme.reduce_motion = true
            Theme.animation_speed = 100
            Backend.invokeHook = null
        }

        function test_tabs_and_heatmap_gated() {
            const c = createTemporaryObject(breakdownComp, host, { model: host.contractModel(), tab: "model" })
            waitForItemPolished(c)
            const tabs = findChild(c, "aiBreakdownTabs")
            compare(tabs.options.map(o => o[0]), ["model", "day", "projects", "sessions", "activity"])
            const rep = findChild(c, "aiHeatmapRepeater")
            verify(rep)
            compare(rep.count, 0, "heatmap has 0 delegates on Model tab")
            c.tab = "projects"
            waitForItemPolished(c)
            compare(rep.count, 0, "heatmap has 0 delegates on Projects tab")
            c.tab = "sessions"
            waitForItemPolished(c)
            compare(rep.count, 0, "heatmap has 0 delegates on Sessions tab")
            c.tab = "activity"
            waitForItemPolished(c)
            compare(rep.count, 90, "heatmap instantiates 90 cells on Activity tab")
        }

        function test_stable_keys_and_rank_y_and_no_anim_on_first_load_or_unchanged_refresh() {
            Theme.reduce_motion = false
            Theme.animation_speed = 100
            const c = createTemporaryObject(breakdownComp, host, { model: null, tab: "model" })
            waitForItemPolished(c)
            c.model = host.contractModel()
            waitForItemPolished(c)
            const rowsBefore = host.findAll(c, it => it.objectName === "aiAggRow" && it.visible)
            compare(rowsBefore.length, 3)
            const byKeyBefore = ({})
            for (const row of rowsBefore) {
                compare(row.y, row.rank * c.aggRowH, "first load snaps straight to rank*rowH")
                const badge = findChild(row, "aiRankDelta")
                verify(!badge.visible, "no delta badge on first load")
                byKeyBefore[row.rowKey] = row
            }

            // Data refresh with identical order produces no movement and no badges
            c.model = host.contractModel()
            waitForItemPolished(c)
            const rowsRefresh = host.findAll(c, it => it.objectName === "aiAggRow" && it.visible)
            for (const row of rowsRefresh) {
                verify(row === byKeyBefore[row.rowKey], "delegate identity kept across unchanged refresh")
                verify(!findChild(row, "aiRankDelta").visible, "no delta badge on unchanged refresh")
            }

            // Re-sort by calls descending: gpt-codex (60 calls) climbs from rank 2 -> 0, opus (12 calls) falls 0 -> 2
            const callsHdr = findChild(c, "sort-aggregate-calls")
            mouseClick(callsHdr)
            wait(120)
            const rowsMid = host.findAll(c, it => it.objectName === "aiAggRow" && it.visible)
            for (const row of rowsMid) {
                verify(row === byKeyBefore[row.rowKey], "delegate identity kept across re-sort: " + row.rowKey)
            }
            const codexRow = byKeyBefore["codex|gpt-codex"]
            const opusRow = byKeyBefore["claude|claude-opus-5"]
            compare(codexRow.rank, 0)
            compare(opusRow.rank, 2)
            verify(codexRow.y > 0 && codexRow.y < 2 * c.aggRowH, "climber mid-flight y: " + codexRow.y)
            compare(codexRow.z, 2, "climber elevated to z=2 during glide")
            compare(opusRow.z, 1, "faller stays at z=1")

            const codexBadge = findChild(codexRow, "aiRankDelta")
            const opusBadge = findChild(opusRow, "aiRankDelta")
            verify(codexBadge.visible && codexBadge.text === "+2", "climber badge: " + codexBadge.text)
            verify(opusBadge.visible && opusBadge.text === "-2", "faller badge: " + opusBadge.text)
            compare(codexBadge.color, Qt.color("#34d399"))
            compare(opusBadge.color, Qt.color("#f87171"))

            // Wait for glide and badge hold (~950ms + fade) to settle completely
            tryCompare(codexRow, "y", 0, 1200)
            compare(codexRow.z, 1, "z returns to 1 after glide settles")
            tryCompare(codexBadge, "visible", false, 1500)
            tryCompare(opusBadge, "visible", false, 1500)
        }

        function test_reduce_motion_suppresses_animation_and_badges() {
            Theme.reduce_motion = true
            const c = createTemporaryObject(breakdownComp, host, { model: host.contractModel(), tab: "model" })
            waitForItemPolished(c)
            const codexRow = host.findAll(c, it => it.objectName === "aiAggRow" && it.rowKey === "codex|gpt-codex")[0]
            compare(codexRow.rank, 2)
            mouseClick(findChild(c, "sort-aggregate-calls"))
            compare(codexRow.rank, 0)
            compare(codexRow.y, 0, "reduce_motion snaps y immediately")
            compare(codexRow.z, 1)
            verify(!findChild(codexRow, "aiRankDelta").visible, "reduce_motion suppresses rank delta badges")
        }

        function test_spotlight_and_share_bar_recalculates() {
            Theme.reduce_motion = true
            const c = createTemporaryObject(breakdownComp, host, { model: host.contractModel(), tab: "model", metric: "cost" })
            waitForItemPolished(c)
            const opusRow = host.findAll(c, it => it.objectName === "aiAggRow" && it.rowKey === "claude|claude-opus-5")[0]
            const bar = findChild(opusRow, "aiShareBar")
            const costBarW = bar.width
            const costTxt = host.findText(opusRow, t => t === "$4.80")
            const callsTxt = host.findText(opusRow, t => t === "12")
            compare(costTxt.font.weight, Font.Bold)
            compare(costTxt.dim, false)
            compare(callsTxt.dim, true)

            mouseClick(findChild(c, "sort-aggregate-calls"))
            waitForItemPolished(c)
            compare(callsTxt.font.weight, Font.Bold)
            compare(callsTxt.dim, false)
            compare(costTxt.dim, true)
            verify(bar.width < costBarW, "share bar shrinks from 60% cost share to 12/112 calls share")
        }

        function test_projects_tab_rows_sort_no_project_and_truncated() {
            Theme.reduce_motion = true
            const m = host.contractModel({ projectsTruncated: true })
            const c = createTemporaryObject(breakdownComp, host, { model: m, tab: "projects" })
            waitForItemPolished(c)
            compare(c.rows.length, 3)
            compare(c.rows[2].name, "No project")
            const trunc = findChild(c, "aiProjectsTruncated")
            verify(trunc && trunc.visible)
            mouseClick(findChild(c, "sort-aggregate-calls"))
            compare(c.rows[0].name, "No project", "80 calls ranks No project first")
            c.model = host.contractModel({ projectsTruncated: false })
            waitForItemPolished(c)
            verify(!trunc.visible)
            // Also verify QML fallback when project and label are both empty
            const bare = host.contractModel()
            bare.projects = [{ key: "", project: "", label: "", a: { tokens: 100, cost: 1, calls: 2, sessions: 1 } }]
            c.model = bare
            compare(c.rows[0].name, "No project")
        }

        function test_totals_summary_strip_collapsed_expanded_and_honesty() {
            Theme.reduce_motion = true
            const t = createTemporaryObject(totalsComp, host, { model: host.contractModel({ workKnown: true, workPartial: true, sessionsTruncated: true }) })
            waitForItemPolished(t)
            compare(t.detailsExpanded, false, "collapsed by default")
            const details = findChild(t, "aiTotalsDetails")
            compare(details.height, 0)

            const toggle = findChild(t, "aiTotalsMoreToggle")
            mouseClick(toggle)
            waitForItemPolished(t)
            compare(t.detailsExpanded, true)
            verify(details.height > 0)

            compare(findChild(t, "aiTotalsAvg").text, "$3.15")
            compare(findChild(t, "aiTotalsMedian").text, "$1.50")
            compare(findChild(t, "aiTotalsPriciest").text, "$4.80")
            verify(host.findText(t, x => x.indexOf("Long session title") >= 0))
            verify(findChild(t, "aiTotalsCostPerCall").text.indexOf("$0.07") === 0)
            compare(findChild(t, "aiTotalsPriced").text, "9")
            compare(findChild(t, "aiTotalsIncluded").text, "9")
            compare(findChild(t, "aiTotalsUnpriced").text, "0")
            compare(findChild(t, "aiTotalsEmpty").text, "2")
            compare(findChild(t, "aiTotalsSubagents").text, "3")
            compare(findChild(t, "aiTotalsApiCalls").text, "112")
            compare(findChild(t, "aiTotalsReasoning").text, "1.6k")
            compare(findChild(t, "aiTotalsTools").text, "37")
            compare(findChild(t, "aiTotalsMessages").text, "60")
            verify(findChild(t, "aiTotalsHermesOnlyNote").visible, "workPartial shows Hermes only")
            verify(findChild(t, "aiTotalsTruncatedNote").visible)
            verify(findChild(t, "aiTotalsTruncatedNote").text.indexOf("latest 3 sessions") >= 0)

            // Keyboard Space toggles back collapsed
            toggle.forceActiveFocus()
            keyClick(Qt.Key_Space)
            compare(t.detailsExpanded, false)

            // !workKnown: Hermes-only fields must show "—" and never 0
            t.model = host.contractModel({ workKnown: false, workPartial: false, sessionsTruncated: false })
            t.detailsExpanded = true
            waitForItemPolished(t)
            compare(findChild(t, "aiTotalsSubagents").text, "\u2014")
            compare(findChild(t, "aiTotalsTools").text, "\u2014")
            compare(findChild(t, "aiTotalsMessages").text, "\u2014")
            verify(!findChild(t, "aiTotalsHermesOnlyNote").visible)
            verify(!findChild(t, "aiTotalsTruncatedNote").visible)
        }

        function test_session_drawer_toggle_single_open_autocollapse_and_contents() {
            Theme.reduce_motion = true
            const m = host.contractModel()
            const c = createTemporaryObject(breakdownComp, host, { model: m, tab: "sessions" })
            waitForItemPolished(c)

            const rows = host.findAll(c, it => it.objectName === "aiSessionRow" && it.visible)
            compare(rows.length, 3)
            const r0 = rows[0], r1 = rows[1], r2 = rows[2]
            compare(r1.y, c.sessionRowH)

            // Click row 0 to open drawer
            mouseClick(r0, 40, 20)
            waitForItemPolished(c)
            compare(c.expandedKey, "sess-1")
            const box0 = findChild(r0, "aiSessionDrawerBox")
            verify(box0.height > 100, "drawer expanded height: " + box0.height)
            compare(r1.y, c.sessionRowH + box0.height, "row 1 glided below drawer")
            compare(r2.y, 2 * c.sessionRowH + box0.height, "row 2 glided below drawer")

            // Contents check on sess-1
            compare(findChild(r0, "aiDetailTitle").text, m.sessions[0].title)
            compare(findChild(r0, "aiDetailMedianRatio").text, "3.2\u00d7 median")
            verify(host.findText(r0, t => t === "$0.40"))
            verify(host.findText(r0, t => t === "$1.45"))
            verify(host.findText(r0, t => t === "75%"))
            verify(host.findText(r0, t => t === "900"))
            verify(host.findText(r0, t => t === "24"))
            verify(host.findText(r0, t => t === "18"))
            verify(host.findText(r0, t => t === "Sub-agent"))
            const mixBar = findChild(r0, "aiDetailMixBar")
            compare(Math.round(findChild(r0, "aiDetailMixPart0").width), Math.round(mixBar.width * 0.10))
            compare(Math.round(findChild(r0, "aiDetailMixPart1").width), Math.round(mixBar.width * 0.60))
            compare(Math.round(findChild(r0, "aiDetailMixPart2").width), Math.round(mixBar.width * 0.10))
            compare(Math.round(findChild(r0, "aiDetailMixPart3").width), Math.round(mixBar.width * 0.20))

            // Copy session ID action invokes terminal_copy
            const copyBtn = findChild(r0, "aiCopySessionId")
            verify(copyBtn && copyBtn.visible)
            tryVerify(() => findChild(c, "aiSessionRowsContainer").height > 400, 1000, "sc.h=" + findChild(c, "aiSessionRowsContainer").height + " impl=" + findChild(c, "aiSessionRowsContainer").implicitHeight + " totalDrawerH=" + findChild(c, "aiSessionRowsContainer").totalDrawerH)
            let copiedCmd = "", copiedText = ""
            Backend.invokeHook = function(id, cmd, jsonArgs) {
                copiedCmd = cmd
                copiedText = JSON.parse(jsonArgs).text
                Qt.callLater(() => Backend.result(id, true, '{"ok":true}'))
            }
            mouseClick(copyBtn)
            compare(copiedCmd, "terminal_copy")
            compare(copiedText, "hermes-sess-001-abcdef")
            tryCompare(copyBtn, "text", "Copied")

            // Click row 1 (id: null, included): single open switches, copy button hidden
            mouseClick(r1, 40, 20)
            waitForItemPolished(c)
            compare(c.expandedKey, "sess-2")
            compare(box0.height, 0, "first drawer collapsed")
            const box1 = findChild(r1, "aiSessionDrawerBox")
            verify(box1.height > 80)
            compare(r1.y, c.sessionRowH, "row 1 returns to rank 1 y")
            compare(r2.y, 2 * c.sessionRowH + box1.height)
            verify(!findChild(r1, "aiCopySessionId").visible, "copy hidden when id is null")
            verify(host.findText(r1, t => t === "included"))

            // Auto-collapse on sortKey change
            mouseClick(findChild(c, "sort-sessions-calls"))
            waitForItemPolished(c)
            compare(c.expandedKey, "", "sortKey change collapses open drawer")
            compare(box1.height, 0)

            // Re-open with keyboard Enter, then auto-collapse on filter change
            const topRow = host.findAll(c, it => it.objectName === "aiSessionRow" && it.rank === 0)[0]
            mouseClick(topRow, 40, 20)
            verify(c.expandedKey !== "")
            // Sort direction change collapses
            mouseClick(findChild(c, "sort-sessions-calls"))
            compare(c.expandedKey, "", "descending change collapses open drawer")

            // Keyboard Enter toggles open/closed
            const rowFocus = findChild(topRow, "rowBar") || topRow.children[1]
            rowFocus.forceActiveFocus()
            keyClick(Qt.Key_Return)
            verify(c.expandedKey !== "")
            keyClick(Qt.Key_Space)
            compare(c.expandedKey, "")

            // Filter change auto-collapses
            keyClick(Qt.Key_Return)
            verify(c.expandedKey !== "")
            c.model = host.contractModel({ filter: { env: "hermes", provider: "all", range: "7d", metric: "cost" } })
            compare(c.expandedKey, "", "filter change collapses open drawer")
        }

        function test_session_drawer_animates_height_when_motion_enabled() {
            Theme.reduce_motion = false
            Theme.animation_speed = 100
            const c = createTemporaryObject(breakdownComp, host, { model: host.contractModel(), tab: "sessions" })
            waitForItemPolished(c)
            const r0 = host.findAll(c, it => it.objectName === "aiSessionRow" && it.rank === 0)[0]
            const r1 = host.findAll(c, it => it.objectName === "aiSessionRow" && it.rank === 1)[0]
            const box0 = findChild(r0, "aiSessionDrawerBox")
            mouseClick(r0, 40, 20)
            const detailRoot = findChild(box0, "aiDetailCopyRow").parent.parent.parent
            const targetH = detailRoot.implicitHeight
            wait(80)
            verify(box0.height > 10 && box0.height < targetH, "drawer height mid-animation: " + box0.height + " vs " + targetH)
            verify(r1.y > c.sessionRowH, "row 1 glides along with drawer: " + r1.y)
            tryCompare(box0, "height", targetH, 600)
        }

        function test_narrow_498_no_clipping() {
            Theme.reduce_motion = true
            const m = host.contractModel({ projectsTruncated: true, sessionsTruncated: true })
            const bd = createTemporaryObject(breakdownComp, host, { model: m, width: 498, tab: "model" })
            const tot = createTemporaryObject(totalsComp, host, { model: m, width: 498, detailsExpanded: true })
            waitForItemPolished(bd)
            waitForItemPolished(tot)
            for (const tab of ["model", "day", "projects", "sessions"]) {
                bd.tab = tab
                waitForItemPolished(bd)
                if (tab === "sessions") {
                    const r0 = host.findAll(bd, it => it.objectName === "aiSessionRow" && it.rank === 0)[0]
                    mouseClick(r0, 40, 20)
                    waitForItemPolished(bd)
                }
                const headers = host.findAll(bd, it => it.objectName && it.objectName.indexOf("sort-") === 0 && it.visible)
                for (const h of headers) {
                    const p = h.mapToItem(bd, h.width, 0)
                    verify(p.x <= bd.width, tab + " header fits 498px: " + h.objectName + " right=" + p.x)
                }
            }
            const totCells = host.findAll(tot, it => it.objectName && it.objectName.indexOf("aiTotals") === 0 && it.visible)
            for (const cell of totCells) {
                const p = cell.mapToItem(tot, cell.width, 0)
                verify(p.x <= tot.width, "totals item fits 498px: " + cell.objectName + " right=" + p.x)
            }
        }
    }
}
