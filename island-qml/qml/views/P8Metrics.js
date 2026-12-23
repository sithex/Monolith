.pragma library

function bytes(value) {
    if (typeof value !== "number" || !Number.isFinite(value)) return "Unavailable";
    const units = ["B", "KB", "MB", "GB", "TB"];
    let v = Math.max(0, value);
    let i = 0;
    while (v >= 1024 && i < units.length - 1) { v /= 1024; i++; }
    return (i > 0 ? (Math.floor(v * 10) / 10).toFixed(1) : String(v)) + " " + units[i];
}

function costCpu(n) {
    if (typeof n !== "number" || !Number.isFinite(n)) return "—";
    return (n < 10 ? n.toFixed(1) : String(Math.round(n))) + "%";
}

function costMemory(b) {
    if (typeof b !== "number" || !Number.isFinite(b) || b < 0) return "—";
    const mb = b / (1024 * 1024);
    return mb < 1024 ? Math.round(mb) + " MB" : (mb / 1024).toFixed(1) + " GB";
}

function costWakeups(n) {
    if (typeof n !== "number" || !Number.isFinite(n)) return "—";
    return (n < 100 ? n.toFixed(1) : String(Math.round(n))) + "/s";
}

function percent(value) {
    return value == null ? "–" : value < 0.05 ? "0%" : value < 10 ? value.toFixed(1) + "%" : Math.round(value) + "%";
}

function groups(rows, query, grouped, sort, limit = 150) {
    const q = query.trim().toLowerCase();
    const matching = rows.filter(r => !q || r.name.toLowerCase().includes(q) || r.command.toLowerCase().includes(q) || String(r.pid) === q);
    const byPid = new Map(matching.map(r => [r.pid, r]));
    const result = new Map();
    for (const row of matching) {
        let lead = row;
        for (let i = 0; grouped && i < 64; i++) {
            const parent = byPid.get(lead.ppid);
            if (!parent || parent.name !== row.name || parent.pid === lead.pid) break;
            lead = parent;
        }
        const key = lead.pid + ":" + lead.startTicks;
        if (!result.has(key)) result.set(key, { key, lead, members: [], own: false, cpu: null, gpu: null, memory: 0, vram: null });
        const g = result.get(key);
        g.members.push(row);
        g.own = g.own || row.own;
        g.memory += row.memoryBytes;
        for (const [field, value] of [["cpu", row.cpu], ["gpu", row.gpu], ["vram", row.vramBytes]]) {
            if (value != null) g[field] = (g[field] ?? 0) + value;
        }
    }
    const pid = (a, b) => a.lead.pid - b.lead.pid;
    return Array.from(result.values()).sort((a, b) => sort === "name" ? a.lead.name.localeCompare(b.lead.name) || pid(a, b)
        : (b[sort] ?? -1) - (a[sort] ?? -1) || b.memory - a.memory || pid(a, b)).slice(0, limit);
}
