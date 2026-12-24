.pragma library

// Command palette: typed commands, search ranking and the usage order. Pure logic, no Qt.

const SECOND = 1000;
const MINUTE = 60 * SECOND;
const HOUR = 60 * MINUTE;

// Ranges the services accept (timer core, mixer and brightness commands).
const TIMER_RANGE = { min: SECOND, max: 24 * HOUR };
const FOCUS_RANGE = { min: MINUTE, max: 4 * HOUR };
const VOLUME_MAX = 150;
const BRIGHTNESS_MAX = 100;
// The island only ever uses the standard pomodoro plan; `focus` changes its focus length.
const POMODORO_PLAN = { shortBreakMs: 5 * MINUTE, longBreakMs: 15 * MINUTE, rounds: 4, autoStart: false };

const TIER = { exact: 0, prefix: 1, phrase: 2, wordStarts: 3, inside: 4, extra: 5, scattered: 6 };
const RECENT_LIMIT = 8;

const TEMPLATES = [
    { id: "command:timer", label: "timer 15m", detail: "Start a countdown", fill: "timer " },
    { id: "command:focus", label: "focus 45m", detail: "Start a focus session", fill: "focus " },
    { id: "command:vol", label: "vol 35", detail: "Set the volume", fill: "vol " },
    { id: "command:brightness", label: "brightness 60", detail: "Set the screen brightness", fill: "brightness " },
    { id: "command:note", label: "note buy coffee", detail: "Save a note", fill: "note " },
    { id: "command:calc", label: "calc 128*4", detail: "Work out a sum and copy it", fill: "calc " },
    { id: "command:clip", label: "clip discord", detail: "Copy the newest clip with that text", fill: "clip " }
];
const WORDS = {
    timer: "timer", focus: "focus", vol: "vol", volume: "vol", brightness: "brightness",
    note: "note", calc: "calc", clip: "clip"
};

function templateItems() {
    return TEMPLATES.map(t => ({ id: t.id, label: t.label, detail: t.detail, fill: t.fill, group: "Command", kind: "template" }));
}

function oneLine(s) {
    return String(s === null || s === undefined ? "" : s).replace(/\s+/g, " ").trim();
}
function shorten(s, max) {
    const line = oneLine(s);
    return line.length > max ? line.slice(0, max - 1).replace(/\s+$/, "") + "…" : line;
}

// ---- durations ----

function unitOf(name) {
    if (/^(h|hr|hrs|hour|hours)$/.test(name)) return HOUR;
    if (/^(m|min|mins|minute|minutes)$/.test(name)) return MINUTE;
    if (/^(s|sec|secs|second|seconds)$/.test(name)) return SECOND;
    return 0;
}

// "15m", "90s", "1h30", "1h 5m 10s", "1.5h"; a bare number is minutes. Null when it is not a length.
function parseDuration(text) {
    const s = String(text).toLowerCase().trim();
    if (!s || s.replace(/\d+(\.\d+)?\s*[a-z]*\s*/g, "") !== "")
        return null;
    let total = 0;
    let last = 0;
    for (const part of s.match(/\d+(\.\d+)?\s*[a-z]*/g)) {
        const [, amount, , name] = /^(\d+(\.\d+)?)\s*([a-z]*)$/.exec(part);
        const unit = name ? unitOf(name) : last === 0 || last === HOUR ? MINUTE : last === MINUTE ? SECOND : 0;
        if (!unit || (last && unit >= last))
            return null;
        total += Number(amount) * unit;
        last = unit;
    }
    return Number.isFinite(total) ? Math.round(total) : null;
}

function formatDuration(ms) {
    const total = Math.round(ms / SECOND);
    const parts = [[Math.floor(total / 3600), "hour"], [Math.floor(total / 60) % 60, "minute"], [total % 60, "second"]];
    return parts.filter(p => p[0] > 0).map(p => p[0] + " " + p[1] + (p[0] === 1 ? "" : "s")).join(" ") || "0 seconds";
}

// ---- calculator ----

// Recursive descent over + - * / % and brackets. A percent after + or - is taken of the left side (200+10% is 220).
function calculate(text) {
    const s = String(text).replace(/×/g, "*").replace(/÷/g, "/").replace(/[−–]/g, "-")
        .replace(/([\d.)%])\s*x\s*(?=[\d.(+-])/gi, "$1*");
    let pos = 0;
    let error = "";

    function fail(message) {
        if (!error)
            error = message;
        return { value: 0, percent: false };
    }
    function peek() {
        while (pos < s.length && /\s/.test(s[pos]))
            pos++;
        return s[pos] || "";
    }
    function primary() {
        const c = peek();
        if (c === "(") {
            pos++;
            const inner = sum();
            if (error)
                return inner;
            if (peek() !== ")")
                return fail("Close the bracket");
            pos++;
            return { value: inner.value, percent: false };
        }
        const number = /^(\d+(\.\d*)?|\.\d+)/.exec(s.slice(pos));
        if (number) {
            pos += number[0].length;
            return { value: Number(number[0]), percent: false };
        }
        if (c === "")
            return fail("Finish the sum");
        if (c === ",")
            return fail("Use a point for decimals");
        return fail(/[+\-*/%)]/.test(c) ? "Check the sum near " + c : "Use numbers and + − * / % ( )");
    }
    function factor() {
        const c = peek();
        if (c === "-" || c === "+") {
            pos++;
            const inner = factor();
            return { value: c === "-" ? -inner.value : inner.value, percent: inner.percent };
        }
        let result = primary();
        while (!error && peek() === "%") {
            pos++;
            result = { value: result.value / 100, percent: true };
        }
        return result;
    }
    function product() {
        let left = factor();
        while (!error && /[*/]/.test(peek())) {
            const op = s[pos++];
            const right = factor();
            if (error)
                break;
            if (op === "/" && right.value === 0)
                return fail("Can't divide by zero");
            left = { value: op === "*" ? left.value * right.value : left.value / right.value, percent: false };
        }
        return left;
    }
    function sum() {
        let left = product();
        while (!error && /[+-]/.test(peek())) {
            const sign = s[pos++] === "-" ? -1 : 1;
            const right = product();
            if (error)
                break;
            const amount = right.percent ? left.value * right.value : right.value;
            const value = left.value + sign * amount;
            // What is left of 0.1 + 0.2 - 0.3 is rounding, not a result.
            const noise = 4 * Number.EPSILON * Math.max(Math.abs(left.value), Math.abs(amount));
            left = { value: Math.abs(value) < noise ? 0 : value, percent: false };
        }
        return left;
    }

    const result = sum();
    if (!error && peek() !== "") {
        const c = peek();
        fail(c === "," ? "Use a point for decimals" : c === ")" ? "There is a bracket too many"
            : /[\d.(]/.test(c) ? "Put + − * or / before " + c : "Use numbers and + − * / % ( )");
    }
    if (!error && !Number.isFinite(result.value))
        fail("That number is too large");
    return error ? { ok: false, error: error } : { ok: true, value: result.value, text: formatNumber(result.value) };
}

function formatNumber(value) {
    if (Number.isSafeInteger(value))
        return String(value === 0 ? 0 : value);
    return String(Number(value.toPrecision(15)));
}

// A sum typed without `calc`: only sum characters, and an operator after a number.
function looksLikeSum(text) {
    return /^[\d\s.,+\-−–*/×÷%()x]+$/i.test(text) && /[\d)%]\s*[+\-−–*/×÷x]/i.test(text);
}

// ---- typed commands ----

function hint(text) {
    return { id: "hint", kind: "hint", group: "Hint", label: text, detail: "" };
}
function command(name, label, detail, calls) {
    return { id: "command:" + name, kind: "command", group: "Command", label: label, detail: detail, calls: calls };
}
function timerCall(op) {
    return { command: "timer_command", args: { op: op } };
}
function isBusy(status) {
    return status === "running" || status === "paused";
}

function timerCommand(arg, timer) {
    const ms = parseDuration(arg);
    if (ms === null)
        return hint("Type a length, like timer 15m, 90s or 1h30");
    if (ms < TIMER_RANGE.min || ms > TIMER_RANGE.max)
        return hint("A timer can be 1 second to 24 hours");
    const status = timer ? timer.countdownStatus : "idle";
    const calls = status === "idle" ? [] : [timerCall({ type: "cancel", kind: "countdown" })];
    calls.push(timerCall({ type: "setCountdown", durationMs: ms }), timerCall({ type: "start", kind: "countdown" }));
    return command("timer", "Start a timer for " + formatDuration(ms), isBusy(status) ? "Replaces the timer you have now" : "", calls);
}

function focusCommand(arg, timer) {
    const ms = parseDuration(arg);
    if (ms === null)
        return hint("Type a length, like focus 45m or 1h30");
    if (ms < FOCUS_RANGE.min || ms > FOCUS_RANGE.max)
        return hint("A focus session can be 1 minute to 4 hours");
    const t = timer || {};
    // The service only changes the focus length while every timer is idle.
    if (isBusy(t.countdownStatus) || isBusy(t.stopwatchStatus))
        return hint("Stop the " + (isBusy(t.countdownStatus) ? "timer" : "stopwatch") + " before starting a focus session");
    const calls = [["countdown", t.countdownStatus], ["pomodoro", t.pomodoroStatus], ["stopwatch", t.stopwatchStatus]]
        .filter(k => k[1] && k[1] !== "idle").map(k => timerCall({ type: "cancel", kind: k[0] }));
    calls.push(timerCall(Object.assign({ type: "configurePomodoro", focusMs: ms }, POMODORO_PLAN)));
    calls.push(timerCall({ type: "start", kind: "pomodoro" }));
    return command("focus", "Focus for " + formatDuration(ms),
        isBusy(t.pomodoroStatus) ? "Replaces the focus session you have now" : "Then a 5 minute break", calls);
}

// A whole percentage held to 0..max, or null when it is not a plain number.
function parsePercent(arg, max) {
    const m = /^(\d+(\.\d+)?)\s*%?$/.exec(arg);
    return m ? { value: Math.min(max, Math.round(Number(m[1]))), capped: Number(m[1]) > max } : null;
}

function volumeCommand(arg, mixer) {
    const percent = parsePercent(arg, VOLUME_MAX);
    if (!percent)
        return hint("Type a number from 0 to " + VOLUME_MAX + ", like vol 35");
    const sink = mixer && mixer.available ? (mixer.sinks || []).find(s => s.name === mixer.defaultSink) : null;
    if (!sink)
        return hint("No sound output to change");
    const notes = [sink.description || sink.name];
    if (percent.capped)
        notes.push(VOLUME_MAX + "% is the highest");
    if (sink.muted)
        notes.push("still muted");
    return command("vol", "Set volume to " + percent.value + "%", notes.join(" · "),
        [{ command: "mixer_command", args: { op: { type: "sinkVolume", name: sink.name, percent: percent.value } } }]);
}

function brightnessCommand(arg, brightness) {
    const percent = parsePercent(arg, BRIGHTNESS_MAX);
    if (!percent)
        return hint("Type a number from 0 to " + BRIGHTNESS_MAX + ", like brightness 60");
    const displays = brightness && brightness.available
        ? (brightness.displays || []).filter(d => d.percent !== null && d.percent !== undefined) : [];
    if (!displays.length)
        return hint("No screen with adjustable brightness");
    const notes = [displays.length === 1 ? (displays[0].label || displays[0].name) : "All " + displays.length + " screens"];
    if (percent.capped)
        notes.push(BRIGHTNESS_MAX + "% is the highest");
    const calls = [];
    for (const d of displays) {
        calls.push({ command: "brightness_command", args: { op: { type: "drag", name: d.name, percent: percent.value } } });
        calls.push({ command: "brightness_command", args: { op: { type: "release", name: d.name } } });
    }
    return command("brightness", "Set brightness to " + percent.value + "%", notes.join(" · "), calls);
}

function noteCommand(arg, ctx) {
    if (!arg)
        return hint("Type the note, like note buy coffee");
    if (!ctx.scratchpad || !ctx.scratchpad.available)
        return hint("Notes are unavailable");
    return command("note", "Save note: " + shorten(arg, 160), "Goes to Scratchpad", [
        { command: "scratchpad_command", args: { op: { type: "create", id: ctx.newNoteId } } },
        { command: "scratchpad_command", args: { op: { type: "edit", id: ctx.newNoteId, body: arg } } }
    ]);
}

function calcCommand(arg) {
    if (!arg)
        return hint("Type a sum, like calc 128*4");
    const result = calculate(arg);
    return result.ok ? command("calc", "= " + result.text, "Copy the result", [{ command: "terminal_copy", args: { text: result.text } }])
        : hint(result.error);
}

function clipCommand(arg, ctx) {
    if (!arg)
        return hint("Type part of a clip, like clip discord");
    if (!ctx.clipsReady)
        return hint(ctx.clipsNote || "Loading clipboard history…");
    const q = fold(arg).text.trim();
    const found = (ctx.clips || []).find(c => fold(oneLine(c.preview) + " " + (c.sourceApp || "")).text.includes(q));
    if (!found)
        return hint("No clip contains “" + shorten(arg, 40) + "”");
    const row = command("clip", "Copy clip: " + (shorten(found.preview, 160) || found.kind), found.sourceApp ? "From " + found.sourceApp : "Clipboard history",
        [{ command: "clipboard_copy", args: { id: found.id } }]);
    row.clipId = found.id;
    return row;
}

// The row for a typed command: a command to run, a hint when it cannot run, or null when the text is a search.
function commandRow(text, ctx) {
    const s = String(text).replace(/^\s+/, "");
    const typed = /^([a-z]+)\s+([\s\S]*)$/i.exec(s);
    const word = typed && Object.prototype.hasOwnProperty.call(WORDS, typed[1].toLowerCase()) ? WORDS[typed[1].toLowerCase()] : "";
    const arg = word ? typed[2].trim() : "";
    switch (word) {
    case "timer": return timerCommand(arg, ctx.timer);
    case "focus": return focusCommand(arg, ctx.timer);
    case "vol": return volumeCommand(arg, ctx.mixer);
    case "brightness": return brightnessCommand(arg, ctx.brightness);
    case "note": return noteCommand(arg, ctx);
    case "calc": return calcCommand(arg);
    case "clip": return clipCommand(arg, ctx);
    }
    return looksLikeSum(s) ? calcCommand(s.trim()) : null;
}

// ---- matching ----

// Lower case without accents, plus where each folded letter came from (null when the positions are the same).
function fold(value) {
    const s = String(value);
    if (/^[\x00-\x7f]*$/.test(s))
        return { text: s.toLowerCase(), map: null };
    let text = "";
    const map = [];
    for (let i = 0; i < s.length; i++) {
        const c = s[i].toLowerCase().normalize("NFKD").replace(/[\u0300-\u036f]/g, "");
        for (let k = 0; k < c.length; k++)
            map.push(i);
        text += c;
    }
    return { text: text, map: map };
}
function wordsOf(query) {
    return fold(query).text.split(/\s+/).filter(w => w.length > 0);
}
function startsWord(text, at) {
    return at === 0 || !/[a-z0-9\u0080-\uffff]/.test(text[at - 1]);
}
function indexAtWordStart(text, word) {
    for (let at = text.indexOf(word); at >= 0; at = text.indexOf(word, at + 1)) {
        if (startsWord(text, at))
            return at;
    }
    return -1;
}
// The letters of `word` in order and close together, starting at the start of a word.
function scatter(text, word) {
    for (let start = text.indexOf(word[0]); start >= 0; start = text.indexOf(word[0], start + 1)) {
        if (!startsWord(text, start))
            continue;
        const hits = [start];
        while (hits.length < word.length) {
            const next = text.indexOf(word[hits.length], hits[hits.length - 1] + 1);
            if (next < 0)
                break;
            hits.push(next);
        }
        if (hits.length === word.length && hits[hits.length - 1] - start < word.length * 4)
            return hits;
    }
    return null;
}
// Matched letters of the folded label as [start, end) spans of the label itself.
function spans(folded, marks) {
    const hit = [];
    for (const m of marks) {
        for (let i = m[0]; i < m[1]; i++)
            hit[folded.map ? folded.map[i] : i] = true;
    }
    const out = [];
    for (let i = 0; i < hit.length; i++) {
        if (!hit[i])
            continue;
        if (out.length && out[out.length - 1][1] === i)
            out[out.length - 1][1] = i + 1;
        else
            out.push([i, i + 1]);
    }
    return out;
}

function matchFolded(label, extra, words) {
    const text = label.text;
    const phrase = words.join(" ");
    const at = text.indexOf(phrase);
    if (at === 0)
        return { tier: text.trim() === phrase ? TIER.exact : TIER.prefix, ranges: spans(label, [[0, phrase.length]]) };
    const atWord = at > 0 ? indexAtWordStart(text, phrase) : -1;
    if (atWord >= 0)
        return { tier: TIER.phrase, ranges: spans(label, [[atWord, atWord + phrase.length]]) };
    const starts = words.map(w => indexAtWordStart(text, w));
    if (starts.every(i => i >= 0))
        return { tier: TIER.wordStarts, ranges: spans(label, starts.map((i, n) => [i, i + words[n].length])) };
    const inside = words.map((w, n) => starts[n] >= 0 ? starts[n] : text.indexOf(w));
    if (inside.every(i => i >= 0))
        return { tier: TIER.inside, ranges: spans(label, inside.map((i, n) => [i, i + words[n].length])) };
    if (words.every((w, n) => inside[n] >= 0 || indexAtWordStart(extra.text, w) >= 0))
        return { tier: TIER.extra, ranges: spans(label, inside.map((i, n) => i >= 0 ? [i, i + words[n].length] : [0, 0])) };
    const marks = [];
    for (let n = 0; n < words.length; n++) {
        if (inside[n] >= 0) {
            marks.push([inside[n], inside[n] + words[n].length]);
            continue;
        }
        const hits = words[n].length > 1 ? scatter(text, words[n]) : null;
        if (!hits)
            return null;
        for (const h of hits)
            marks.push([h, h + 1]);
    }
    return { tier: TIER.scattered, ranges: spans(label, marks) };
}
function match(label, extra, query) {
    const words = wordsOf(query);
    return words.length ? matchFolded(fold(label), fold(extra || ""), words) : null;
}

// ---- lists ----

// `usage` is [{id, count}], newest first. Often used items hold their place against one newer use.
function usageScores(usage) {
    const scores = new Map();
    (usage || []).forEach((u, i) => scores.set(u.id, Math.log2(1 + u.count) - i * 0.35));
    return scores;
}

// Best tier first, then the items used most, then the list order, so equal hits never swap while typing.
function rank(items, query, usage) {
    const words = wordsOf(query);
    if (!words.length)
        return [];
    const scores = usageScores(usage);
    const found = [];
    items.forEach((item, index) => {
        if (!item.folded) {
            item.folded = {
                label: fold(item.label),
                extra: fold([item.group, item.detail, item.keywords].filter(Boolean).join(" ").slice(0, 2000))
            };
        }
        const m = matchFolded(item.folded.label, item.folded.extra, words);
        if (m)
            found.push({ item: item, ranges: m.ranges, tier: m.tier, used: scores.has(item.id) ? scores.get(item.id) : -Infinity, index: index });
    });
    return found.sort((a, b) => a.tier - b.tier || (a.used === b.used ? 0 : b.used - a.used) || a.index - b.index);
}

function startRows(items, usage, limit) {
    const scores = usageScores(usage);
    const used = items.filter(i => scores.has(i.id));
    used.sort((a, b) => scores.get(b.id) - scores.get(a.id));
    const first = used.slice(0, RECENT_LIMIT);
    const taken = new Set(first.map(i => i.id));
    const rest = items.filter(i => !taken.has(i.id));
    return first.concat(rest.filter(i => i.kind === "template"), rest.filter(i => i.kind !== "template"))
        .slice(0, limit).map(i => ({ item: i, ranges: [] }));
}

// The rows to show for `text`: [{item, ranges}].
function rowsFor(text, items, usage, ctx, limit) {
    if (!oneLine(text))
        return startRows(items.filter(i => !i.searchOnly), usage, limit);
    const typed = commandRow(text, ctx);
    const own = typed ? [{ item: typed, ranges: [] }] : [];
    if (typed && typed.id === "command:clip") {
        const others = rank(items.filter(i => i.kind === "clip" && i.clipId !== typed.clipId), text.replace(/^\s*\S+\s+/, ""), usage);
        return own.concat(others).slice(0, limit);
    }
    const found = rank(typed ? items.filter(i => i.kind !== "template") : items, text, usage);
    // "timer sound" is a search for a setting, not a timer with a bad length.
    const named = found.filter(r => r.tier <= TIER.wordStarts && (r.item.kind === "view" || r.item.kind === "setting" || r.item.kind === "quick"));
    if (typed && typed.kind === "hint" && named.length && /\S\s+\S/.test(text) && !/\d/.test(text))
        return found.slice(0, limit);
    return own.concat(found).slice(0, limit);
}

function indexOfId(rows, id) {
    return rows.findIndex(r => r.item.id === id);
}
function step(index, delta, count) {
    return count ? (index + delta + count) % count : 0;
}

function escapeText(s) {
    return s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
}
// The label as styled text with the matched letters in `color`.
function markup(label, ranges, color) {
    let out = "";
    let at = 0;
    for (const r of ranges) {
        out += escapeText(label.slice(at, r[0])) + "<font color=\"" + color + "\">" + escapeText(label.slice(r[0], r[1])) + "</font>";
        at = r[1];
    }
    return out + escapeText(label.slice(at));
}
