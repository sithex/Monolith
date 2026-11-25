.pragma library

function bytes(value) {
    if (typeof value !== "number" || !Number.isFinite(value)) return "Unavailable";
    const units = ["B", "KiB", "MiB", "GiB", "TiB"];
    let i = 0;
    while (value >= 1024 && i < units.length - 1) { value /= 1024; i++; }
    return value.toFixed(i > 0 && value < 10 ? 1 : 0) + " " + units[i];
}

function percent(value) {
    return value == null ? "–" : value < 0.05 ? "0%" : value < 10 ? value.toFixed(1) + "%" : Math.round(value) + "%";
}

function groups(rows, query, grouped, sort) {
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
        : (b[sort] ?? -1) - (a[sort] ?? -1) || b.memory - a.memory || pid(a, b)).slice(0, 150);
}
