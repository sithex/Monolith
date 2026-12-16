pragma ComponentBehavior: Bound
import QtQuick
import QtTest
import "../../views"

Item {
    id: host
    width: 780; height: 700
    Component { id: card; P8AiUsageBreakdown { tab: 'sessions' } }
    TestCase {
        name: 'AiSort'
        when: windowShown
        function test_aggregate() {
            const a = {sessions:2, calls:9, cost:10, tokens:1}
            const b = {sessions:1, calls:10, cost:2, tokens:9}
            const c = createTemporaryObject(card, host, {width:738, tab:'model', model:{sessions:[], heat:[], heatSummary:{},
                models:[a,b].map((x, i) => ({model:'test-' + i, provider:'claude', a:x, shareCost:.5, shareTokens:.5})),
                buckets:[a,b].map((x, i) => ({key:'2026-10-0' + (i+1), label:'Oct ' + (i+1), total:x})),
                projects:[a,b].map((x, i) => ({key:'proj-' + i, project:'proj-' + i, label:'Proj ' + i, a:x, shareCost:.5, shareTokens:.5})),
                total:{tokens:10,cost:12}}})
            for (const tab of ['model','day','projects']) {
                c.tab = tab
                waitForItemPolished(c)
                for (const key of ['cost','calls','tokens','sessions']) {
                    const h = findChild(c,'sort-aggregate-'+key)
                    mouseClick(h)
                    compare(c.rows[0].raw[key], Math.max(a[key], b[key]))
                    mouseClick(h)
                    compare(c.rows[0].raw[key], Math.min(a[key], b[key]))
                }
            }
        }
        function test_sort_data() { return [{tag:'compact', w:498}, {tag:'wide', w:738}] }
        function test_sort(data) {
            const sessions = []
            for (let i = 0; i <= 60; ++i)
                sessions.push({title:'Test '+i, project:'Work', envLabel:'CLI', model:'test', provider:'claude', cost:i, tokens:60-i, calls:i*2, durationS:60-i, startedAtS:100-i})
            sessions.push(Object.assign({}, sessions[0], {cost:null, durationS:null}))
            const c = createTemporaryObject(card, host, {width:data.w, model:{sessions, models:[], projects:[], heat:[], heatSummary:{}}})
            waitForItemPolished(c)
            for (const k of ['cost','tokens','calls','durationS']) {
                const h = findChild(c,'sort-sessions-'+k)
                verify(h && h.visible, k)
                for (const desc of [true,false]) {
                    mouseClick(h)
                    compare(c.descending,desc)
                    compare(c.sessionRows[0][k], desc ? (k==='calls'?120:60) : 0)
                    if (k==='cost'||k==='durationS') compare(c.sessionRows[61][k],null)
                    compare(sessions[0].title,'Test 0')
                }
            }
        }
    }
}
