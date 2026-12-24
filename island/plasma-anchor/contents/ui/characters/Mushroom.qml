import QtQuick

// Nick's approved 26 px rendition: low, lopsided spotted dome and a wide peach body.
// An idle blink starts eight 200 ms reference-style bob steps, never a continuous loop.
//
// Desktop events: done tips the cap like a hat; error wilts, the cap sagging over the eyes
// as its spots fade; timer shakes ever bigger clouds of spores out of the cap; soon sinks
// into the soil and peeks out from under the cap; files sprouts a tiny mushroom beside it;
// drop bounces off the cap, then soaks in as a new spot.
HabitCharacter {
    id: art
    slotSize: 26
    gazeScale: 1
    habitFrames: 8
    habitInterval: 200
    readonly property bool actsEvents: true

    readonly property int pupilX: gazePx(gazeX, 0.55, -1, 1)
    readonly property int pupilY: gazePx(gazeY, 0.8, -1, 1)
    readonly property real open: face ? face.blink * face.lid : 1
    readonly property bool eyesShut: open < 0.3 || habitFrame === 8
    readonly property bool dozing: asleep || (face ? face.lid < 0.6 : false)
    readonly property int dip: [0, 1, 1, 1, 0, 0, 1, 0, 0][habitFrame]
    readonly property bool squashed: habitFrame === 2 || habitFrame === 3 || habitFrame === 6

    readonly property var colors: ({
        "K": "#3b1410", "R": "#ef4b31", "r": "#cf3523", "d": "#a8261b",
        "O": "#ff8a5c", "o": "#ffb48c", "W": "#fffaf0", "w": "#ffd2c2",
        "P": "#ff9a86", "p": "#f27a66", "U": "#7e1d14", "B": "#ffe6c2",
        "L": "#fff5e2", "b": "#ffcc94", "n": "#f2a05a", "N": "#d97c3c",
        "E": "#1e1414", "H": "#ffffff", "M": "#e86a5c",
        // Desktop events: wilted cap and spots, spores, soil, paper
        "1": "#b5604a", "2": "#96493a", "3": "#6f3229", "4": "#c98a6c", "5": "#d6ab90", "6": "#dcc2ae",
        "S": "#f6f7c4", "s": "#cfd98a", "z": "#8f9c56",
        "G": "#8a5c36", "g": "#5f3d24", "j": "#b98350",
        "A": "#f7f4ea", "a": "#b9bdc9", "u": "#7f93b8"
    })

    // The desktop event being acted out; "" the rest of the time.
    readonly property string act: face && face.eventOf(face.reaction) ? face.reaction : ""

    // The settled cap and body are pixel-for-pixel the controller's approved concept.
    readonly property var capRows: [
        "..........KKKKKK..........",
        "........KKooooRRKK........",
        "......KKOoooRRWWRKK.......",
        ".....KOOooOORRWWWRRK......",
        "....KOOooOOORRRWWRRRK.....",
        "...KROOOOOORRRRRRRRRRK....",
        "..KRROOOOORRRRRRRRWWRRRK..",
        "..KRRRRRRRRRRRRRRWWWRRRK..",
        ".KRRPPPRRRRRRRRRRRWWRRRRK.",
        ".KRPPPPPRRRRRRRRRRRRRRRrK.",
        "KRRPPPPPRRRRRRRRRRRRRWWrrK",
        "KRRRPPPRRRRRRRRRRPPRRWWrrK",
        "KrRRRRRRRRRRRRRRPPPPRRRrrK",
        "KrrRRRRRRRRRRRRRRPPRRRrrrK",
        ".KdrrrrrRRRRRRRRRRRRrrrdK.",
        "..KKdUUUUUUUUUUUUUUUUdKK.."
    ]

    PixelSprite {
        objectName: "mushroomCap"
        visible: art.act === ""
        y: art.dip
        colors: art.colors
        rows: art.capRows
    }

    Item {
        id: body
        objectName: "mushroomBody"
        visible: art.act === ""
        y: 16 + art.dip
        width: 26
        height: art.squashed ? 8 : 9

        PixelSprite {
            id: skin
            objectName: "mushroomSkin"
            colors: art.colors
            readonly property var settledRows: [
                "...KBLLBBBBBBBBBBBBBBbK...",
                "..KBLLBBBBBBBBBBBBBBBbnK..",
                "..KBLBBBBBBBBBBBBBBBbbnK..",
                "..KBBBBBBBBBBBBBBBBBbbnK..",
                "..KBBBBBBBBBBBBBBBBBbbnK..",
                "..KbBBBBBBBBBBBBBBBbbnNK..",
                "...KbBBBBBBBBBBBBbbbnNK...",
                "....KKbbbbbbbbbbbbnnKK....",
                "......KKKKKKKKKKKKKK......"
            ]
            // Remove one plain belly row and duplicate two central columns, not a Scale:
            // every outline/shading run remains an integer pixel; width grows on both sides.
            rows: art.squashed ? settledRows.filter((r, i) => i !== 3).map(
                r => r.slice(1, 13) + r.slice(12, 14) + r.slice(13, 25)) : settledRows
        }

        Repeater {
            model: [7, 17]
            PixelSprite {
                required property int modelData
                required property int index
                objectName: "companionEye" + index
                visible: !art.happy
                x: modelData + art.pupilX
                y: 1 + art.pupilY + (art.eyesShut ? 1 : 0)
                colors: art.colors
                rows: art.eyesShut ? ["EE"] : art.dozing ? ["bb", "EE", "EE"]
                    : ["EH", "EE", "EE"]
            }
        }

        PixelSprite {
            objectName: "mushroomMouth"
            visible: !art.happy
            x: 11
            y: art.squashed ? 3 : 4
            colors: art.colors
            rows: ["M.M.M", ".M.M."]
        }

        PixelSprite {
            objectName: "hoverMark"
            visible: art.happy
            x: 5
            y: 1
            colors: art.colors
            rows: [
                "..E.........E...",
                ".E.E.......E.E..",
                "pp............pp",
                ".....M.....M....",
                "......MMMMM....."
            ]
        }
    }

    // Stacks [rows, x, y] layers into one slot-sized picture; "." lets the lower layer through.
    function compose(layers) {
        const grid = Array.from({ length: slotSize }, () => Array(slotSize).fill("."));
        for (const [rows, x, y] of layers)
            rows.forEach((row, j) => {
                for (let i = 0; i < row.length; i++)
                    if (row[i] !== "." && grid[y + j] && grid[y + j][x + i]) grid[y + j][x + i] = row[i];
            });
        return grid.map(row => row.join(""));
    }

    readonly property var blankRow: ".".repeat(26)
    // Moves each column of the rows down by drop(column), as whole pixels.
    function bend(rows, drop) {
        const shifts = Array.from({ length: 26 }, (_, i) => Math.round(drop(i)) + 8);
        return Array.from({ length: rows.length + 16 }, (_, j) => shifts.map((d, i) => (rows[j - d] ?? blankRow)[i]).join(""));
    }
    function tipped(slope, y) { return [bend(capRows, i => (12.5 - i) * slope), 0, y - 8]; }
    // The cap pressed flatter by leaving out plain rows, its brim staying at y 15 + drop.
    function pressed(rows, by, drop) {
        const out = [4, 12, 6, 10, 5].slice(0, by);
        return [rows.filter((row, j) => !out.includes(j)), 0, by + drop];
    }
    function inked(rows, map) { return rows.map(row => Array.from(row, c => map[c] ?? c).join("")); }

    readonly property var smile: [
        "..E.........E...", ".E.E.......E.E..", "pp............pp", ".....M.....M....", "......MMMMM....."
    ]
    // The stalk at y with its face: a gaze [dx, dy], "happy", "shut" or "none".
    function stalk(y, eyes) {
        const mouth = [["M.M.M", ".M.M."], 11, y + 4];
        if (eyes === "none") return [[skin.settledRows, 0, y]];
        if (eyes === "happy") return [[skin.settledRows, 0, y], [smile, 5, y + 1]];
        if (eyes === "shut") return [[skin.settledRows, 0, y], [["EE"], 7, y + 3], [["EE"], 17, y + 3], mouth];
        return [[skin.settledRows, 0, y], mouth, ...[7, 17].map(x => [["EH", "EE", "EE"], x + eyes[0], y + 1 + eyes[1]])];
    }

    // The acts, as layers for compose(). Tables are indexed by reactionFrame, which counts
    // from 1; entry 0 repeats entry 1.
    readonly property var crownRows: [
        ".......KKKKKKKKKKKK.......",
        ".....KKLLLLBBBBBBBBKK.....",
        "....KLLLLBBBBBBBBBBBbK....",
        "...KBLLBBBBBBBBBBBBBBbK...",
        "...KBLLBBBBBBBBBBBBBBbK...",
        "...KBLLBBBBBBBBBBBBBBbK..."
    ]
    function doneAct(f) {
        const slope = [-0.09, -0.09, 0.1, 0.25, 0.42, 0.42, 0.42, 0.42, 0.34, 0.42, 0.42, 0.42, 0.25, 0.1, -0.09, 0, 0][f];
        const y = [0, 0, 0, 1, 1, 1, 1, 1, 2, 1, 1, 1, 1, 0, 0, 0, 0][f];
        return [[crownRows, 0, 11], ...stalk(16, f < 3 ? [0, -1] : f < 15 ? "happy" : [0, 0]), tipped(slope, y)];
    }

    readonly property var wilts: [
        {},
        { "o": "O", "O": "R", "W": "6", "w": "5", "P": "p" },
        { "o": "4", "O": "4", "R": "1", "r": "2", "d": "3", "W": "5", "w": "4", "P": "4", "p": "1" },
        { "o": "1", "O": "1", "R": "1", "r": "2", "d": "3", "W": "4", "w": "1", "P": "1", "p": "1" }
    ]
    function errorAct(f) {
        const sag = [1, 1, 2, 3, 5, 6, 6, 6, 6, 6, 6, 6, 4, 2, 0, -1, 0][f];
        const sink = [0, 0, 1, 2, 3, 4, 4, 4, 3, 4, 4, 4, 3, 1, 1, 0, 0][f];
        const fade = [1, 1, 1, 2, 2, 2, 3, 3, 3, 3, 3, 2, 2, 1, 0, 0, 0][f];
        const eyes = f < 3 ? [0, 1] : f < 14 ? "none" : f === 14 ? "shut" : [0, 0];
        const layers = [...stalk(16, eyes), [bend(inked(capRows, wilts[fade]), i => sag * Math.pow((i - 12.5) / 12.5, 2)), 0, sink - 8]];
        if (f > 3 && f < 14) layers.push([[".MMM.", "M...M"], 11, 22]);
        return layers;
    }

    // A billowing cloud of spores, thinning out to loose specks as it ages from 0 to 4.
    function puff(cx, cy, radius, age) {
        const lumps = [[0, 0, radius], [-radius * 0.8, radius * 0.45, radius * 0.65], [radius * 0.85, radius * 0.3, radius * 0.7], [radius * 0.3, -radius * 0.6, radius * 0.6]];
        const rows = [], reach = Math.ceil(radius * 1.6);
        for (let j = -reach; j <= reach; j++) {
            let row = "";
            for (let i = -reach; i <= reach; i++) {
                const lump = lumps.filter(([x, y, r]) => Math.hypot(i - x, j - y) <= r + 0.2).pop();
                const speck = Math.abs(Math.sin(i * 12.9898 + j * 78.233) * 43758.5453) % 1;
                const light = lump ? (i - lump[0] + (j - lump[1]) * 1.6) / lump[2] : 0;
                row += !lump || speck < [0, 0.15, 0.45, 0.7, 0.88][age] ? "." : light < -0.5 ? "S" : light < 0.9 ? "s" : "z";
            }
            rows.push(row);
        }
        return [rows, cx - reach, cy - reach];
    }
    function timerAct(f) {
        if (f >= 23) return [...stalk(16, f === 23 ? "happy" : [0, 0]), pressed(capRows, f === 23 ? 1 : 0, 0)];
        // Three shakes of four, four and five frames, each letting go a bigger cloud.
        const [start, size] = f < 6 ? [1, 0] : f < 12 ? [6, 1] : [12, 2];
        const n = f - start, shaking = n < 2 + size;
        const press = shaking ? 2 + size : [5, 5, 4, 3, 3, 3, 2, 2, 2, 2, 2][n - 2 - size];
        const lean = shaking ? (n % 2 ? 1 : -1) : 0;
        const [rows, , y] = pressed(capRows, press, 1);
        const cap = rows.map((row, j) => {
            const by = lean * Math.max(0, 2 - Math.floor(j / 4));
            return by > 0 ? blankRow.slice(26 - by) + row.slice(0, 26 - by) : row.slice(-by) + blankRow.slice(26 + by);
        });
        const layers = [...stalk(17, shaking ? "shut" : size === 2 ? "happy" : [0, -1]), [cap, 0, y]];
        if (shaking) return layers;
        const t = n - 2 - size, rise = [0, 2, 4, 6, 8, 10, 12, 14][t];
        const age = Math.min(4, Math.max(0, t - [0, 0, 1][size]));
        const clouds = [
            [[13, 6, 2]],
            [[6, 9, 2], [19, 9, 2]],
            [[13, 6, 4], [5, 11, 3], [21, 11, 3]]
        ][size];
        for (const [cx, cy, r] of clouds)
            layers.push(puff(cx + (cx < 13 ? -1 : cx > 13 ? 1 : 0) * Math.min(t, 1), cy - rise, r + (t > 0 ? 1 : 0), age));
        return layers;
    }

    readonly property var soilRows: [
        "...ggg.............gggg...",
        ".ggGjGgggggggggggggGjGGgg.",
        "gGGGGGGGjGGGGGGGjGGGGGGGGg",
        "ggggggggggggggggggggggggg."
    ]
    function soonAct(f) {
        const y = [0, 0, 2, 4, 6, 8, 9, 9, 6, 3, 3, 3, 3, 8, 9, 2, 0][f];
        if (f === 16) return [...stalk(16, [0, 0]), [capRows, 0, 0]];
        const eyes = f >= 9 && f < 11 ? [-2, 0] : f === 11 || f === 12 ? [2, 0] : f < 3 ? [0, 1] : f === 15 ? "happy" : "shut";
        const layers = [...stalk(16 + y, eyes), [capRows, 0, y], [soilRows, 0, f === 1 || f === 15 ? 23 : 22]];
        // Crumbs hop off the soil while it digs down and when it pops back up.
        if (f > 1 && f < 6 || f === 13 || f === 15) {
            const up = f % 2;
            layers.push([["j.", "Gg"], 0, 18 - up], [[".j", "gG"], 24, 17 + up]);
        }
        return layers;
    }

    // The mushroom drawn in to 18 columns, making room on its right.
    function narrowed(rows, by) {
        const out = [12, 13, 10, 15, 11, 14, 3, 22].slice(0, by);
        return rows.map(row => Array.from(row).filter((c, i) => !out.includes(i)).join(""));
    }
    readonly property var sproutRows: [
        "...KKK...",
        ".KKRWRKK.",
        "KRRRRRWRK",
        "KWRRRRRrK",
        "KrrrrrrrK",
        ".KUUUUUK.",
        ".KBBBBbK.",
        ".KBBBBbK.",
        ".KBBBbbK.",
        "..KKKKK.."
    ]
    function filesAct(f) {
        const by = [2, 2, 5, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 5, 2, 0][f];
        if (!by) return [...stalk(16, [0, 0]), [capRows, 0, 0]];
        const nod = f === 9 || f === 11 ? 1 : 0, answer = f === 10 || f === 12 ? 1 : 0;
        const right = 17 - by, look = by > 2 ? 1 : 0;
        const layers = [
            [narrowed(skin.settledRows, by), 0, 16],
            ...[Math.max(5, 7 - (by >> 2)), right].map(x => [answer ? ["EE"] : ["EH", "EE", "EE"], x + look, 17 + (answer ? 2 : f > 3 ? 1 : 0)]),
            [by === 8 ? ["M.M", ".M."] : ["M.M.M", ".M.M."], by === 8 ? 9 : 11 - (by >> 1), 21],
            [narrowed(capRows, by), 0, answer]
        ];
        const tall = [0, 0, 0, 1, 4, 8, 11, 10, 10, 10, 10, 10, 10, 6, 2, 0, 0][f];
        if (tall) {
            const cap = sproutRows.slice(0, 6), base = [...sproutRows.slice(6, 9), sproutRows[8]].slice(0, tall === 11 ? 4 : 3);
            layers.push([[...base, sproutRows[9]], 17, 26 - tall + 6], [["E.E", "E.E"], 20, 26 - tall + 6 + nod], [cap, 17, 26 - tall + nod]);
        }
        return layers;
    }

    readonly property var paperRows: ["AAAa.", "AAAaa", "AuuuA", "AAAAA", "AuuuA", "AAAAA"]
    readonly property var soakedRows: [
        [".AAAA.", "AAAAAA", "AuuuuA", "AAAAAA", ".AAAA."],
        [".WWWW.", "WWWWWW", "WWWWWW", "wWWWWw", ".wwww."],
        [".PPPP.", "PwwwwP", "PwwwwP", "pPPPPp", ".pppp."],
        ["......", ".pppp.", ".pPPp.", ".pppp.", "......"]
    ]
    function dropAct(f) {
        const press = [3, 3, 4, 5, 4, 5, 5, 4, 3, 2, 1, 0, 0][f];
        const eyes = f < 6 ? [0, -1] : f < 8 ? "shut" : f < 11 ? "happy" : [0, 0];
        const cap = pressed(capRows, press, press > 1 ? 1 : 0), layers = [...stalk(press > 1 ? 17 : 16, eyes), cap];
        const top = cap[2];
        if (f <= 6) layers.push([f === 6 ? paperRows.slice(0, 3) : paperRows, 10, [-3, -3, -1, 2, -2, 2, 4][f]]);
        else if (f < 12) layers.push([soakedRows[[0, 1, 1, 2, 3][f - 7]], 10, top + (f < 9 ? 1 : 3)]);
        return layers;
    }

    PixelSprite {
        objectName: "mushroomAct"
        visible: art.act !== ""
        colors: art.colors
        rows: art.act ? art.compose(art[art.act + "Act"](art.face.reactionFrame)) : []
    }
}
