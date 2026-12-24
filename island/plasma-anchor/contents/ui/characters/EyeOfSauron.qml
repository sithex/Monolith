import QtQuick

// The Eye of Sauron (The Lord of the Rings), as crisp 1× pixel art (26 px):
// a lidless, horizontally stretched eye wreathed in roaring flame, held between
// the two curved dark-iron horn spires atop Barad-dûr.
//
// The cat-slit pupil and white-hot core track the pointer by whole pixels.
// Hover (hoverMark): the eye flares white-hot, pupil dilates, flames leap high — menacing, not cute.
// Blink: the eye narrows to a fierce horizontal fiery slit.
// Doze: flames die down to dark red and embers, slit smoulders.
// Idle habit: a searchlight sweep — a brilliant cone of white-gold glare flicking
// toward the pointer side and settling back exactly to the rest frame.
//
// Desktop events: done narrows the eye to a gloating crescent while the flames settle low;
// error gutters to embers in the dark spires and roars back; timer blazes up in three steps
// until eye and fire fill the slot; soon sweeps a searchlight over the tower from left to
// right; files draws the One Ring around the pupil, its letters glowing; drop burns the file
// up from corner to corner, ash rising.
HabitCharacter {
    id: art
    slotSize: 26
    gazeScale: 1
    habitFrames: 5
    habitInterval: 125
    readonly property bool actsEvents: true

    readonly property int pupilX: gazePx(gazeX, 1, -2, 2)
    readonly property int pupilY: gazePx(gazeY, 0.7, -1, 1)
    readonly property real open: face ? face.blink * face.lid : 1
    readonly property bool shut: asleep || open < 0.5

    // Directional searchlight habit: sweeps toward the pointer side
    property int habitDirection: 1
    onHabitStarted: habitDirection = gazeX < 0 ? -1 : 1
    readonly property bool searching: !happy && habitFrame > 0

    readonly property var colors: ({
        // Barad-dûr dark iron & gothic stone
        "K": "#0c0d12",
        "D": "#181a22",
        "I": "#2c2f3b",
        "L": "#585e70",
        "H": "#9097ac",
        "M": "#74200a",
        "m": "#b03610",

        // Eye of Sauron fire & iris
        "C": "#440602",
        "R": "#8c1204",
        "F": "#ca2c06",
        "O": "#fc5e08",
        "Y": "#ffa812",
        "E": "#ffd83c",
        "W": "#fff698",
        "w": "#ffffff",

        // Cat-slit pupil
        "X": "#040102",
        "P": "#280402",

        // Searchlight beam
        "B": "#fff8b0",
        "b": "#ffc820",
        "a": "#e07e10",

        // Desktop events: paper, ash and smoke, the One Ring
        "1": "#f7f4ea", "2": "#b9bdc9", "3": "#7f93b8",
        "S": "#9a938c", "s": "#55504e",
        "G": "#ffd24a", "g": "#a8660c", "j": "#ff3c14"
    })

    // The desktop event being acted out; "" the rest of the time.
    readonly property string act: face && face.eventOf(face.reaction) ? face.reaction : ""

    readonly property var towerRows: [
        "..........................",
        "..........................",
        "..H....................H..",
        "..LM..................ML..",
        ".LIDm................mDIL.",
        ".LIDm................mDIL.",
        ".LIDm................mDIL.",
        ".LIDm................mDIL.",
        "..LIDm..............mDIL..",
        "..LIDm..............mDIL..",
        "..LIDm..............mDIL..",
        "...LIDm............mDIL...",
        "...LIDm............mDIL...",
        "...LIDm............mDIL...",
        "....LIDm..........mDIL....",
        "....LIID..........DIIL....",
        "....LIIDD........DDIIL....",
        ".....LIDDDm....mDDDIL.....",
        ".....LIDDDKIDDIKDDDIL.....",
        "....LLIIDDKKKKKKDDILL.....",
        "....LIDDDKKKKKKKKDDDIL....",
        "...LLIDDDKKKIIKKKDDDIILL..",
        "...LIDDDKKKIIIIKKKDDDIL...",
        "..LLIDDDKKIIKKIIKKDDDIILL.",
        "..LIDDDKKKIIKKIIKKKDDDIL..",
        "..LIDDDKKKIIKKIIKKKDDDIL.."
    ]
    readonly property var irisRows: [
        "..........R....R..........",
        ".......F..O.RR.O..F.......",
        "......FO.FOY..YOF.OF......",
        "......FR.FOYEEEYOF.RF.....",
        ".....CFOOYEWWWWEYOOF......",
        "....CFOYEWYYYYYYWEYOFC....",
        "...CFOYEWYYYYYYYYWEYOFC...",
        "..CFOYEWYYYYYYYYYYWEYOFC..",
        ".CFOOYEWYYYYYYYYYYWEYOFC..",
        ".CFOOYEWYYYYYYYYYYWEYOFC..",
        "..CFOYEWYYYYYYYYYYWEYOFC..",
        "...CFOYEWYYYYYYYYWEYOFC...",
        "....CFOYEWYYYYYYWEYOFC....",
        ".....CFOOYEWWWWEYOOF......",
        "......FR.FOYEEEYOF.RF.....",
        "......FO.FOY..YOF.OF......",
        ".......F..O.CC.O..F.......",
        "..........C....C..........",
        "..........................",
        "..........................",
        "..........................",
        "..........................",
        "..........................",
        "..........................",
        "..........................",
        ".........................."
    ]

    // Barad-dûr: two curved gothic horn spires cradling the Eye over a tiered tower base.
    PixelSprite {
        objectName: "sauronTower"
        visible: art.act === ""
        colors: art.colors
        rows: art.towerRows
    }

    // Horizontally stretched fiery eye socket and flame wreath.
    PixelSprite {
        objectName: "sauronIris"
        visible: !art.shut && art.act === ""
        colors: art.colors
        rows: art.irisRows
    }

    // The pupil and white-hot core: tracks pointer by whole pixels;
    // flares wide on hover; darts in habit direction during searchlight sweep.
    PixelSprite {
        objectName: "companionEye0"
        visible: !art.shut && art.act === ""
        x: art.happy ? 9 : 9 + (art.searching ? art.habitDirection * (art.habitFrame === 1 ? 1 : art.habitFrame <= 4 ? 2 : 1) : art.pupilX)
        y: art.happy ? 5 : 5 + (art.searching ? 0 : art.pupilY)
        colors: art.colors
        rows: art.happy ? [
            "..WwwW..",
            ".WwXXwW.",
            "WwwXXwwW",
            "wwwXXwww",
            "wwwXXwww",
            "WwwXXwwW",
            ".WwXXwW.",
            "..WwwW.."
        ] : [
            "..EwwE..",
            ".EwXXwE.",
            "EwwXXwwE",
            "WwwXXwwW",
            "WwwXXwwW",
            "EwwXXwwE",
            ".EwXXwE.",
            "..EwwE.."
        ]
    }

    // Hover flare mark: flames leap high to the top edge when hovered.
    PixelSprite {
        objectName: "hoverMark"
        visible: art.happy && !art.asleep && art.act === ""
        colors: art.colors
        rows: [
            ".........F..OO..F.........",
            ".......F..O.YY.O..F.......",
            "......F.O.E.WW.E.O.F......",
            ".....FO..Y.EEEE.Y..OF....."
        ]
    }

    // Blink / Doze lid:
    // Narrow fiery slit during blink, dimmed embers when dozing.
    PixelSprite {
        objectName: "sauronLid"
        visible: art.shut && art.act === ""
        colors: art.colors
        rows: art.asleep ? [
            "..........................",
            "..........................",
            "..........................",
            "..........................",
            ".....C.RR....RR.C.........",
            "....CFR..RR..RR..RFC......",
            "...CFOO..RR..RR..OOFC.....",
            "..CFOORRRRRRRRRRRROOFC....",
            ".CFOORRROYYYYYYORRROOFC...",
            ".CFOORRROPPYYPPORRROOFC...",
            "..CFOORRRRRRRRRRRROOFC....",
            "...CFOO..RR..RR..OOFC.....",
            "....CFR..RR..RR..RFC......",
            ".....C.RR....RR.C.........",
            "..........................",
            "..........................",
            "..........................",
            "..........................",
            "..........................",
            "..........................",
            "..........................",
            "..........................",
            "..........................",
            "..........................",
            "..........................",
            ".........................."
        ] : [
            "..........R....R..........",
            ".......F..O.RR.O..F.......",
            "......FO.FOY..YOF.OF......",
            "......FR.FOYEEEYOF.RF.....",
            ".....CFOOYEWWWWEYOOF......",
            "....CFOOYEFFFFEEYOFC......",
            "...CFOOYEFFFFFFEEYOFC.....",
            "..CFOOYEFOOOOOOFEEYOFC....",
            ".CFOOYEWWwwXXwwWWEYOOFC...",
            ".CFOOYEWWwwXXwwWWEYOOFC...",
            "..CFOOYEFOOOOOOFEEYOFC....",
            "...CFOOYEFFFFFFEEYOFC.....",
            "....CFOOYEFFFFEEYOFC......",
            ".....CFOOYEWWWWEYOOF......",
            "......FR.FOYEEEYOF.RF.....",
            "......FO.FOY..YOF.OF......",
            ".......F..O.CC.O..F.......",
            "..........C....C..........",
            "..........................",
            "..........................",
            "..........................",
            "..........................",
            "..........................",
            "..........................",
            "..........................",
            ".........................."
        ]
    }

    // Searchlight beam: conical beam of brilliant light sweeping across the side
    PixelSprite {
        objectName: "sauronBeam"
        visible: art.searching && art.habitFrame >= 2 && art.habitFrame <= 4
        colors: art.colors
        rows: {
            if (art.habitDirection > 0) {
                if (art.habitFrame === 3) {
                    return [
                        "..........................",
                        "..........................",
                        "..........................",
                        "..........................",
                        "..........................",
                        "..........................",
                        ".................aaaaaaa..",
                        "................bbbbbbbbbb",
                        "...............BBBBBBBBBBB",
                        "...............BBBBBBBBBBB",
                        "................bbbbbbbbbb",
                        ".................aaaaaaa.."
                    ];
                } else {
                    return [
                        "..........................",
                        "..........................",
                        "..........................",
                        "..........................",
                        "..........................",
                        "..........................",
                        "..........................",
                        "................aaaaaa....",
                        "...............bbbbbbbbbbb",
                        "...............bbbbbbbbbbb",
                        "................aaaaaa...."
                    ];
                }
            } else {
                if (art.habitFrame === 3) {
                    return [
                        "..........................",
                        "..........................",
                        "..........................",
                        "..........................",
                        "..........................",
                        "..........................",
                        "..aaaaaaa.................",
                        "bbbbbbbbbb................",
                        "BBBBBBBBBBB...............",
                        "BBBBBBBBBBB...............",
                        "bbbbbbbbbb................",
                        "..aaaaaaa................."
                    ];
                } else {
                    return [
                        "..........................",
                        "..........................",
                        "..........................",
                        "..........................",
                        "..........................",
                        "..........................",
                        "..........................",
                        "....aaaaaa................",
                        "bbbbbbbbbbb...............",
                        "bbbbbbbbbbb...............",
                        "....aaaaaa................"
                    ];
                }
            }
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

    // A whole-slot layer whose pixels come from ink(dx, dy), measured from the eye's centre.
    function painted(ink, cy = 8.5) {
        return [Array.from({ length: 26 }, (_, y) => Array.from({ length: 26 }, (_, x) => ink(x - 12.5, y - cy)).join("")), 0, 0];
    }
    // Each step of cooling moves every fire colour one shade down, until it goes out.
    function cooled(layer, steps) {
        const heat = "wWEYOFRC.";
        return [layer[0].map(row => Array.from(row, c => heat.includes(c) ? heat[Math.min(8, heat.indexOf(c) + steps)] : c).join("")), layer[1], layer[2]];
    }
    // The burning eyeball, half as wide and high as given; a raised lower lid makes it gloat.
    function ball(halfWidth, halfHeight, lid = 0, cy = 8.5) {
        return painted((dx, dy) => {
            let edge = Math.pow(Math.abs(dx) / halfWidth, 1.5) + Math.pow(Math.abs(dy) / halfHeight, 1.8);
            if (lid) edge = Math.max(edge, 1 + (dy - halfHeight + lid - dx * dx * lid / 200) / 5);
            return edge > 1 ? "." : "CFOOYEWYYYYY"[Math.floor((1 - edge) * 11)] ?? "Y";
        }, cy);
    }
    // Tongues of fire around that eyeball, reaching this far, whipping sideways with beat.
    function flames(halfWidth, halfHeight, reach, beat, cy = 8.5) {
        const tongues = [0.3, 0.75, 1, 0.55, 0.2, 0.5, 0.85, 0.45, 0.15, 0.6, 0.95, 0.5, 0.25];
        return painted((dx, dy) => {
            const out = Math.abs(dy) - halfHeight * Math.sqrt(Math.max(0, 1 - Math.pow(dx / (halfWidth + 1), 2)));
            if (Math.abs(dx) > halfWidth + 1 || out < -2) return ".";
            const lean = Math.round(Math.max(0, out) * (beat % 2 ? 0.5 : -0.5));
            const tall = reach * tongues[(Math.round(dx + 12.5) + lean + beat * 5 + 26) % 13] * (dy > 0 ? 0.6 : 1);
            return out > tall ? "." : "YOFR"[Math.min(3, Math.floor(Math.max(0, out) / (tall + 0.1) * 4))];
        }, cy);
    }
    // The cat slit in its white-hot core.
    function slit(x, y, halfHeight, wide = 1, glow = 3) {
        return painted((dx, dy) => {
            const across = Math.abs(dx - x), up = Math.abs(dy - y) / halfHeight, out = Math.hypot(across / (wide + glow), up);
            if (out > 1) return ".";
            return across < wide && up < 0.8 ? "X" : out > 0.82 ? "E" : "w";
        });
    }
    readonly property var restCore: ["..EwwE..", ".EwXXwE.", "EwwXXwwE", "WwwXXwwW", "WwwXXwwW", "EwwXXwwE", ".EwXXwE.", "..EwwE.."]
    readonly property var tower: [towerRows, 0, 0]
    readonly property var darkTower: [towerRows.map(row => row.replace(/m/g, "D").replace(/M/g, "D")), 0, 0]
    function resting(x, y) { return [tower, [irisRows, 0, 0], [restCore, 9 + x, 5 + y]]; }

    // The acts, as layers for compose(). Tables are indexed by reactionFrame, which counts
    // from 1; entry 0 repeats entry 1.
    function doneAct(f) {
        if (f === 16) return resting(0, 0);
        const lid = [0, 0, 1, 2.5, 4, 5, 5, 5, 5, 5, 5, 5, 4, 2.5, 1, 0][f];
        const reach = [3, 3, 2, 1.4, 0.8, 0, 0, 0, 0, 0, 0, 0, 0.8, 2, 4, 5][f];
        const layers = [tower];
        // Once the lower lid is up, only the upper flames still show.
        if (reach) layers.push([flames(11, 5, reach, f)[0].slice(0, lid ? 9 : 26), 0, 0]);
        layers.push(ball(12, 5.6, lid));
        if (lid < 4) return [...layers, slit(0, -lid / 2, 4 - lid / 3)];
        // Gloating, it lets the narrowed slit slide slowly from one side to the other.
        const slide = f > 12 || f < 6 ? 0.5 : [-0.5, -1.5, -2.5, -1.5, 0.5, 1.5, 1.5][f - 6];
        return [...layers, slit(slide, -2, 3, 0.4, 2)];
    }

    readonly property var emberRows: [
        ["..R.......R..", "....CRRC.....", ".C.RFOOFR..R.", "....CRRC....."],
        ["...........C.", ".R...CC......", "....CRFRC.R..", "..C..CC......"]
    ]
    readonly property var smokeRows: [
        ["..s...", ".sS...", "..Ss..", "...s..", "..s..."],
        ["...s..", "..Ss..", ".sS...", "..s...", "...s.."]
    ]
    function errorAct(f) {
        if (f === 16) return resting(0, 0);
        if (f <= 6) {
            const [w, h, reach, cold] = [[], [12, 5.6, 1.5, 0], [11, 4.4, 1, 1], [9.5, 3.6, 1, 2], [8, 3, 0.8, 2], [6.5, 2.4, 0.8, 3], [5, 1.8, 0, 3]][f];
            return [f < 4 ? tower : darkTower, cooled(flames(w - 1, h - 0.6, reach, f), cold), cooled(ball(w, h), cold), cooled(slit(0, 0, h * 0.75, f < 4 ? 1 : 0.6, h * 0.5), cold)];
        }
        if (f <= 10) return [darkTower, [emberRows[f % 2], 6, 7], [smokeRows[f % 2], 10, [5, 3, 1, 0][f - 7] - 3], ...(f > 8 ? [[smokeRows[(f + 1) % 2], 7, 1]] : [])];
        if (f === 11) return [darkTower, [["...F...", "..FEF..", "FOEwEOF", "..FEF..", "...F..."], 9, 6]];
        const [w, h, reach] = [[7, 4, 9], [12, 6.5, 10], [12.5, 6, 7], [12, 5.6, 4]][f - 12];
        return [tower, flames(w - 1, h - 0.6, reach, f), ball(w, h), slit(0, 0, h * 0.75, f < 14 ? 2 : 1)];
    }

    function timerAct(f) {
        if (f === 24) return resting(0, 0);
        // Three surges, each cracking the flames higher and swelling the eye.
        const [w, h, reach, cy] = f <= 2 ? [12, 5.2, 2, 8.5]
            : f <= 7 ? [12, 5.8, [6, 5, 5, 4, 4][f - 3], 9.5]
            : f <= 12 ? [12.5, 7.2, [9, 7, 7, 6, 6][f - 8], 11.5]
            : f <= 20 ? [13.5, 9.5, [14, 12, 13, 12, 13, 12, 12, 10][f - 13], 13.5]
            : [[12.5, 7.2, 6, 11.5], [12, 5.8, 5, 9.5], [12, 5.6, 3, 8.5]][f - 21];
        const layers = [tower];
        if (f > 12 && f < 21) layers.push(painted((dx, dy) => Math.abs(dx) + Math.abs(dy) * 0.6 > 16 + (f + Math.round(dx)) % 3 ? "C" : "R"));
        layers.push(flames(w - 1, h - 0.8, reach, f, cy), ball(w, h, 0, cy));
        const wide = f > 12 && f < 21 ? (f % 2 ? 2 : 1) : 1;
        const jump = f === 3 || f === 8 || f === 13 ? 0 : [0, 1, 0, -1][f % 4] * (f > 7 ? 1 : 0);
        return [...layers, slit(jump, cy - 8.5, h * 0.75, wide, 2 + h * 0.2)];
    }

    function soonAct(f) {
        if (f === 16) return resting(0, 0);
        const aim = [-11, -11, -11, -11, -9, -7, -5, -3, 0, 3, 5, 7, 9, 11, 11, 11][f];
        const long = [0, 1, 6, 12, 12, 12, 12, 12, 12, 12, 12, 12, 12, 12, 8, 3][f];
        const look = Math.max(-2, Math.min(2, Math.round(aim / 4)));
        const beam = painted((dx, dy) => {
            const down = dy - 4;
            if (down < 0 || down > long) return ".";
            const off = Math.abs(dx - look - (aim - look) * down / 12.5), half = 1.1 + down * 0.24;
            return off > half + 1 ? "." : off > half ? "a" : off > half * 0.55 ? "b" : "B";
        });
        // The flames under the eye part for the beam.
        return [tower, [irisRows.slice(0, 14), 0, 0], beam, [restCore, 9 + look, 6]];
    }

    function filesAct(f) {
        if (f === 16) return resting(0, 0);
        const drawn = [0.12, 0.12, 0.35, 0.65, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 0][f];
        const hot = f >= 6 && f <= 11, fade = [0, 0, 1, 2][Math.max(0, f - 11)] ?? 0;
        const night = f === 1 || f >= 14 ? 2 : 4;
        const iris = cooled([irisRows, 0, 0], night - 1);
        const ring = painted((dx, dy) => {
            const r = Math.hypot(dx, dy), turn = (Math.atan2(dx, -dy) / (2 * Math.PI) + 1) % 1;
            if (turn > drawn || r < 5.4 || r > 8.6) return ".";
            if (fade && (Math.round(dx - 0.5) * 3 + Math.round(dy - 0.5) * 5 + 90) % 4 < fade) return ".";
            if (r > 8) return "g";
            if (r < 6.1) return "g";
            const mark = Math.floor(turn * 24);
            // Fiery letters run round the band behind a white glint.
            if (hot && r > 6.4 && r < 7.6 && (mark + f) % 3 === 0) return "j";
            return (mark + 24 - f * 2) % 12 < 2 ? "w" : "G";
        });
        const spark = f < 4 ? [[["w"], Math.round(12.5 + 7 * Math.sin(drawn * 6.28)), Math.round(8.5 - 7 * Math.cos(drawn * 6.28))]] : [];
        return [tower, iris, ...(drawn ? [ring] : []), slit(0, 0, 4.3, 1, 2), ...spark];
    }

    readonly property var paperRows: ["11111112..", "111111122.", "1333311122", "1111111111", "1333333331", "1111111111", "1333333331", "1111111111", "1333331111", "1111111111", "1111111111"]
    function dropAct(f) {
        if (f === 12) return resting(0, 0);
        const y = [-7, -7, -2, 3, 3, 3, 3, 3, 3, 3, 3, 3][f];
        const burnt = [0, 0, 0, 1, 4, 7, 10, 13, 17, 21, 30, 30][f];
        // The fire eats in from the lower left corner to the upper right one.
        const sheet = paperRows.map((row, j) => Array.from(row, (c, i) => {
            const left = i + 10 - j + (i * 3 + j) % 2 - burnt;
            return c === "." || left < -2 ? "." : !burnt ? c : left < -1 ? "K" : left < 0 ? "R" : left < 1 ? "O" : left < 2 ? "E" : c;
        }).join(""));
        const layers = [tower, flames(11, 5, f < 4 ? 3 : f < 10 ? 6 : 4, f), ball(12, 5.6), slit(0, f < 4 ? -1 : 0, 4, f > 9 ? 2 : 1), [sheet, 8, y]];
        for (let n = 0; f > 4 && n < 7; n++) {
            const up = f - 5 - n % 3;
            if (up >= 0 && up < 6) layers.push([[n % 2 ? "S" : "s"], 7 + (n * 5) % 12 + (up % 2), 9 - n % 4 - up * 2]);
        }
        return layers;
    }

    PixelSprite {
        objectName: "sauronAct"
        visible: art.act !== ""
        colors: art.colors
        rows: art.act ? art.compose(art[art.act + "Act"](art.face.reactionFrame)) : []
    }
}
