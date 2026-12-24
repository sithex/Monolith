import QtQuick

// Nurgling (Warhammer 40k / Age of Sigmar daemon of Nurgle) at 26 px on HabitCharacter:
// a squat, round, pot-bellied little daemon with sickly pale yellow-green 4-tone skin,
// one crooked slate-bone horn, a heavy brow over small beady mischievous eyes, a huge
// curved grin full of pointy teeth, stubby arms and splayed feet, and a bloated paunch
// with a glowing chartreuse pustule/sore and navel.
//
// Pointer following: eyes follow L/R/U/D by whole pixels and the body leans ±1 px.
// Hover (hoverMark): happy squinted eyes and a gross pink tongue poked out.
// Idle habit: a giggle — body jiggles horizontally by whole pixels with happy squinted
// eyes while a little fly circles the crooked horn.
// Doze: eyes closed, peaceful sleeping mouth with a pale-green snot bubble, fly perched.
// Waiting: wide bright eyes staring straight at you.
// Reactions: music → eyes squeeze shut happily and grin widens on the up-beat;
// notification startle → eyes go wide, mouth makes an "o", and the fly zips off;
// jump → stubby arms fly up with a huge wide grin while airborne.
//
// Desktop events: done laughs until the belly slops from side to side; error heaves up a green
// stream that pools around the feet; timer swells the belly, a fly circling, until it bursts in
// slime and leaves the nurgling deflated; soon pokes, cross-eyed, at a boil that keeps swelling; files
// burps up a bubble that drifts off and pops; drop gobbles the file and licks the lips.
HabitCharacter {
    id: art
    slotSize: 26
    gazeScale: 1
    habitFrames: 8
    habitInterval: 110
    readonly property bool actsEvents: true

    readonly property int eyeX: gazePx(gazeX, 0.7, -1, 1)
    readonly property int eyeY: gazePx(gazeY, 0.7, -1, 1)
    readonly property int leanX: gazePx(gazeX, 0.45, -1, 1)
    readonly property bool giggling: habitFrame > 0
    readonly property var laughSteps: [0, -1, 1, -1, 1, -1, 1, -1, 0]
    readonly property real open: face ? face.blink * face.lid : 1
    readonly property bool eyesShut: asleep || open < 0.5
    readonly property bool isWaiting: mood === "waiting"
    readonly property bool startled: !!face && face.startled
    readonly property bool jumping: !!face && face.reaction === "jump"
    readonly property bool musicBeat: !!face && face.bobbing && face.bobPx > 0
    readonly property bool squint: !eyesShut && !startled && !isWaiting && (happy || giggling || musicBeat)
    readonly property bool wideEyes: !happy && !eyesShut && !musicBeat && (startled || isWaiting)

    readonly property var colors: ({
        // 1 px dark outline & 4-tone sickly pale yellow-green skin
        "K": "#1d2414",
        "H": "#f2f7c8",
        "L": "#d6e290",
        "G": "#b2c466",
        "g": "#7f9442",
        "d": "#4f6026",
        // Crooked horn (slate-bone from Games Workshop miniature)
        "I": "#ece8cc",
        "B": "#bfc2a6",
        "b": "#7c887a",
        "J": "#4a564c",
        // Beady eyes & glint
        "Y": "#edf56a",
        "y": "#a8be3a",
        "E": "#12140c",
        "W": "#ffffff",
        // Grin, teeth, tongue & belly sore
        "M": "#230a12",
        "m": "#5c1f2e",
        "T": "#fff6dc",
        "t": "#d4c294",
        "r": "#9e3c52",
        "p": "#d86c82",
        "P": "#f49aa8",
        // Glowing pustule & sleeping snot bubble
        "Z": "#f4ff70",
        "z": "#a6ce38",
        "S": "#d4f69c",
        "s": "#82b444",
        // Nurgle fly
        "F": "#6e7a58",
        "w": "#d0e4e8",
        // Paper
        "1": "#f7f4ea", "2": "#b9bdc9", "3": "#7f93b8"
    })

    // The desktop event being acted out; "" the rest of the time.
    readonly property string act: face && face.eventOf(face.reaction) ? face.reaction : ""

    readonly property var restRows: [
        "..........................",
        "................KK........",
        "...............KIBK.......",
        "..............KIBbK.......",
        "..............KBbJK.......",
        "........KKKKKKKJJbKK......",
        "......KKLLLLLLLLGGKK......",
        ".....KLddHHHLLLLHHddgK....",
        "....KLYYYYdGGGGdYYYYgK....",
        "....KLYYYYGGddGGYYYYgK....",
        "....KLyyyyGGGGGGyyyygK....",
        "....KGKMMGGGGGGGGMMKgK....",
        "....KGKMTMTMMMMTMTMKgK....",
        ".....KKMmmmmMMmmmmMKK.....",
        "...KLGKMtMMTMMTMMtMKgGK...",
        "..KLGGKdMMMMMMMMMMdKGGgK..",
        "..KGGgKGGGGLLLLGGGGKgGGK..",
        "..KKKKKGGLLHHHHHHLLGKKKK..",
        ".....KGGLLHHLLGrZzGLK.....",
        ".....KGLGGGGGGGrZzzrK.....",
        ".....KGGzGdGGGGgrrrgK.....",
        ".....KgGGGGGGGGGGGGdK.....",
        "......KdgGGGGGGGGgdK......",
        ".....KGgKddddddddKgGK.....",
        "....KLGgK..KKKK..KgGgK....",
        "....KKKKK........KKKKK...."
    ]

    // Airborne jump pose: stubby arms flung up (cols 1..4 & 21..24) and huge wide grin.
    readonly property var jumpRows: [
        "..........................",
        "................KK........",
        "...............KIBK.......",
        "..............KIBbK.......",
        "..............KBbJK.......",
        "........KKKKKKKJJbKK......",
        "......KKLLLLLLLLGGKK......",
        ".....KLddHHHLLLLHHddgK....",
        "....KLYYYYdGGGGdYYYYgK....",
        "....KLYYYYGGddGGYYYYgK....",
        ".KK.KLyyyyGGGGGGyyyygK.KK.",
        ".KLGKKGMMGGGGGGGGMMKKKgGK.",
        ".KGGKKTMTMMMMMMMMTMTKKGGK.",
        "..KGGKMmmmmmmmmmmmmMKGGK..",
        "..KKKMtMMTMMTMMTMMTMMKKK..",
        ".....KKdMMMMMMMMMMdKK.....",
        ".....KGGGGGLLLLGGGGGK.....",
        ".....KGGLLHHHHHHLLGGK.....",
        ".....KGGLLHHLLGrZzGLK.....",
        ".....KGLGGGGGGGrZzzrK.....",
        ".....KGGzGdGGGGgrrrgK.....",
        ".....KgGGGGGGGGGGGGdK.....",
        "......KdgGGGGGGGGgdK......",
        ".....KGgKddddddddKgGK.....",
        "....KLGgK..KKKK..KgGgK....",
        "....KKKKK........KKKKK...."
    ]

    Item {
        objectName: "nurglingBody"
        visible: art.act === ""
        x: art.giggling ? art.laughSteps[art.habitFrame] : art.leanX
        width: art.slotSize
        height: art.slotSize

        PixelSprite {
            objectName: "companionBody"
            colors: art.colors
            rows: art.jumping ? art.jumpRows : art.restRows
        }

        // Left & right eye sockets + movable 2×2 beady pupils with white glint.
        Repeater {
            model: [6, 16]
            PixelSprite {
                required property int modelData
                required property int index
                x: modelData
                y: art.wideEyes ? 7 : 8
                colors: art.colors
                rows: art.eyesShut ? ["GGGG", "KKKK", "GGGG"]
                    : art.squint ? ["GGGG", ".EE.", "E..E"]
                    : art.wideEyes ? [".YY.", "YYYY", "YYYY", "yyyy"]
                    : ["YYYY", "YYYY", "yyyy"]

                PixelSprite {
                    objectName: "companionEye" + parent.index
                    visible: !art.eyesShut && !art.squint
                    x: 1 + art.eyeX
                    y: (art.wideEyes ? 1 : 0) + art.eyeY
                    colors: art.colors
                    rows: ["EW", "EE"]
                }
            }
        }

        // Mouth expressions layered cleanly over the lower face:
        // - startled: surprised "o"
        // - doze: peaceful closed sleep + pale-green snot bubble
        // - musicBeat: extra-wide gleeful grin
        // - giggling: wide laughing maw
        PixelSprite {
            objectName: "nurglingMouth"
            visible: !art.happy && !art.jumping && (art.startled || art.asleep || art.musicBeat || art.giggling)
            x: 6
            y: 11
            colors: art.colors
            rows: art.startled ? [
                "GGGGGGGGGGGGGG",
                "GGGGKKMMKKGGGG",
                "GGGKMmmmmMKGGG",
                "GGGKMmmmmMKGGG",
                "GGGGKKMMKKGGGG"
            ] : art.asleep ? [
                "GGGGGGGGGGGGGG",
                "GGGGGGKKGGGGGG",
                "GGGGGKWWSSGGGG",
                "GGGGGMKSsKGGGG",
                ".GGGGGGKKGGGG."
            ] : [
                "KMMGGGGGGGGMMK",
                "KMTMTMMMMTMTMK",
                "KMmmmmmmmmmmMK",
                "KMtMMTMMTMMtMK"
            ]
        }

        // Tongue poked out on hover (`hoverMark` per companion contract).
        PixelSprite {
            objectName: "hoverMark"
            visible: art.happy && !art.asleep
            x: 11
            y: 13
            colors: art.colors
            rows: [
                ".KK.",
                "KrpK",
                "KrPK",
                "KrpK",
                ".KK."
            ]
        }
    }

    // One of Nurgle's flies: circles the crooked horn while giggling,
    // rests on the horn while dozing, and zips off on notification startle.
    readonly property var flyPath: [[0, 0], [14, 1], [17, 0], [20, 1], [21, 3], [20, 5], [16, 4], [13, 3], [15, 1]]
    PixelSprite {
        objectName: "nurglingFly"
        readonly property var at: art.startled ? [23, 1]
            : art.asleep ? [17, 0]
            : art.flyPath[art.habitFrame]
        visible: art.act === "" && (art.startled || art.asleep || (art.giggling && !art.happy))
        x: at[0]
        y: at[1]
        colors: art.colors
        rows: art.asleep ? [".w.", "wEF"]
            : art.startled ? ["w.w", ".EF"]
            : art.habitFrame % 2 ? ["w.w", ".EF"] : [".w.", "FEw"]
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

    // Both eyes on a head moved by (x, y): "squint", "shut", "wide", or a gaze per eye.
    function eyes(x, y, left, right = left) {
        const eye = (at, look) => {
            if (look === "squint") return [[["GGGG", ".EE.", "E..E"], at + x, 8 + y]];
            if (look === "shut") return [[["GGGG", "KKKK", "GGGG"], at + x, 8 + y]];
            if (look === "wide") return [[[".YY.", "YYYY", "YYYY", "yyyy"], at + x, 7 + y], [["EW", "EE"], at + 1 + x, 8 + y]];
            return [[["YYYY", "YYYY", "yyyy"], at + x, 8 + y], [["EW", "EE"], at + 1 + look[0] + x, 8 + look[1] + y]];
        };
        return eye(6, left).concat(eye(16, right));
    }
    readonly property var mouths: ({
        "laugh": ["KMMGGGGGGGGMMK", "KMTMTMMMMTMTMK", "KMmmmmmmmmmmMK", "KMtMMTMMTMMtMK"],
        "roar": ["KMMMGGGGGGMMMK", "KMTMTMTTMTMTMK", "KMmmmmmmmmmmMK", "KMmmrppppprmMK", "KMtMMTMMTMMtMK", ".KKMMMMMMMMKK."],
        "small": ["GGGGGGGGGGGGGG", "GGGGKKKKKKGGGG", "GGGKMmmmmMKGGG", "GGGKMmmmmMKGGG", "GGGGKKKKKKGGGG"],
        "sealed": ["GGGGGGGGGGGGGG", "LLGGGGGGGGGGLL", "HLLKMKMMKMKLLH", "LLGGKGKKGKGGLL", "gGGGGGGGGGGGGg"],
        "queasy": ["GGGGGGGGGGGGGG", "GGGGKKKKKKGGGG", "GGKKGGGGGGKKGG", "GKGGGGGGGGGGKG", "gGGGGGGGGGGGGg"]
    })
    function mouth(kind, x = 0, y = 0) { return [mouths[kind], 6 + x, 11 + y]; }

    // A shiny round gut with its middle at (cx, cy).
    function gut(cx, cy, rx, ry) {
        return [Array.from({ length: 26 }, (_, y) => Array.from({ length: 26 }, (_, x) => {
            const dx = (x - cx) / rx, dy = (y - cy) / ry, out = Math.hypot(dx, dy);
            if (out > 1) return ".";
            if (out > 1 - 1.1 / Math.min(rx, ry)) return "K";
            const light = Math.hypot(dx + 0.25, dy + 0.35);
            return light < 0.35 ? "H" : light < 0.62 ? "L" : light < 0.95 ? "G" : light < 1.15 ? "g" : "d";
        }).join("")), 0, 0];
    }
    // One of Nurgle's flies buzzing round (cx, cy).
    function fly(turn, cx, cy, rx, ry) {
        const angle = turn * 0.95;
        return [turn % 2 ? ["w.w", ".EF"] : [".w.", "FEw"], Math.round(cx + Math.cos(angle) * rx) - 1, Math.round(cy + Math.sin(angle) * ry) - 1];
    }

    // The acts, as layers for compose(). Tables are indexed by reactionFrame, which counts
    // from 1; entry 0 repeats entry 1.
    function doneAct(f) {
        if (f === 16) return [[restRows, 0, 0], ...eyes(0, 0, [0, 0])];
        // The belly swings ever wider, then settles; its lower folds lag behind.
        const swing = [0, 0, 1, 2, 3, 3, 3, 3, 3, 3, 3, 3, 2, 2, 1, 1][f];
        const slop = restRows.slice(18, 23).map((row, j) =>
            [[row], Math.round(swing * Math.sin(f * 1.57 + 0.9 - j * 0.3) * [0.7, 1, 1, 0.9, 0.4][j]), 18 + j]);
        const hop = f > 1 && f < 15 && f % 2 ? 1 : 0;
        return [
            [restRows.slice(23), 0, 23], ...slop, [restRows.slice(0, 18), 0, hop],
            ...eyes(0, hop, "squint"), mouth(f > 2 && f < 14 ? (hop ? "laugh" : "roar") : "laugh", 0, hop)
        ];
    }

    function errorAct(f) {
        if (f === 16) return [[restRows, 0, 0], ...eyes(0, 0, [0, 0])];
        const layers = [[restRows, 0, 0]];
        const pool = [0, 0, 0, 0, 0, 4, 7, 10, 12, 13, 13, 13, 12, 9, 5, 2][f];
        const puddle = pool ? [[
            ".".repeat(14 - pool) + Array.from({ length: pool * 2 - 2 }, (_, i) => "zZzzsZzzz"[(i * 5 + (f >> 1)) % 9]).join(""),
            ".".repeat(13 - pool) + Array.from({ length: pool * 2 }, (_, i) => i % 7 === 3 ? "z" : "s").join("")
        ], 0, 24] : [[], 0, 0];
        if (f < 4) return [...layers, ...eyes(0, 0, f === 1 ? [0, 1] : f === 2 ? "wide" : "shut"), mouth(f === 1 ? "queasy" : "sealed", 0, f === 3 ? 1 : 0)];
        if (f > 12) return [...layers, ...eyes(0, 0, f < 15 ? [0, 1] : [0, 0]), mouth("queasy"), puddle, ...(f === 13 ? [[["z", "Z", "z"], 11, 15]] : [])];
        // The stream leaves the mouth, runs down the belly and splashes at the feet.
        const from = f === 12 ? 18 : 14, to = Math.min(25, 11 + (f - 3) * 5), heave = f % 2;
        layers.push(...eyes(0, 1, "shut"), [mouths.roar.slice(0, 2).concat(["KMmmmmmmmmmmMK", "KMmmmmmmmmmmMK", ".KMmmmmmmmmMK.", "..KKMMMMMMKK.."]), 6, 11]);
        for (let y = from - 1; y <= to; y++) {
            const wide = (f === 12 ? 2 : 6) + (y > 21 ? 2 : 0) + ((y + f) % 4 === 0 ? 2 : 0), chunk = (y * 3 - f * 5 + 60) % 7;
            const row = Array.from({ length: wide }, (_, i) => i === 0 || i === wide - 1 ? "s" : i === 1 + chunk ? "S" : (i + y - f + 30) % 4 ? "Z" : "z").join("");
            layers.push([[row], 13 - wide / 2 + (y > 17 && (y + f) % 6 < 2 ? 1 : 0), y]);
        }
        if (to === 25 && f < 12) layers.push([heave ? ["Z...........Z", ".z.........z."] : [".Z.........Z.", "z...........z"], 6, 21 + heave]);
        return [...layers, puddle];
    }

    function blob(size, ink) {
        return [["o"], ["oo", "os"], [".o.", "ooo", "sos"], [".oo.", "oooo", "ooos", ".ss."]][size - 1].map(row => row.replace(/o/g, ink));
    }
    readonly property var splats: [[-1, -0.25], [-0.75, -0.8], [-0.2, -1], [0.35, -0.95], [0.85, -0.65], [1, 0], [0.8, 0.6], [0.2, 0.9], [-0.35, 0.85], [-0.9, 0.45]]
    function timerAct(f) {
        if (f === 24) return [[restRows, 0, 0], ...eyes(0, 0, [0, 0])];
        if (f < 16) {
            // Five gulps of gas, each swelling up and easing back a little.
            const size = [0, 0, 1, 2, 1.6, 3, 4, 3.6, 5, 6, 5.6, 7, 8, 8.6, 8.2, 8.8][f];
            const rx = 8 + size * 0.5, ry = 4 + size * 0.47, up = Math.min(2, Math.floor(size / 3));
            const shiver = f > 12 ? (f % 2 ? 1 : -1) : 0;
            const look = f > 12 ? "wide" : f % 3 === 1 ? [0, 1] : "squint";
            const layers = [[restRows, 0, 0]];
            if (size) {
                layers.push([restRows.slice(0, 16), shiver, -up], ...eyes(shiver, -up, look), mouth("sealed", shiver, -up - 1));
                layers.push(gut(12.5, 24.5 - ry, rx, ry), [restRows.slice(23), 0, 23]);
                // The sore on the skin stretches with it.
                const sore = size > 6 ? [".rrrr.", "rzZZzr", "rZWZZr", "rzZZzr", ".rrrr."] : size > 3 ? [".rrr.", "rZWzr", "rzzzr", ".rrr."] : ["rZzr", "rzzr", ".rr."];
                layers.push([sore, 14 + shiver, Math.round(22 - ry * 1.1)], [["d"], 11, Math.round(24 - ry * 0.7)]);
                // Both hands cling to the skin.
                if (size > 4) layers.push([["KKK.", "KLGK", "KGgK", ".KK."], 1, 13 - up], [["KKK.", "KLGK", "KGgK", ".KK."], 21, 13 - up]);
            } else {
                layers.push(...eyes(0, 0, [0, 1]), mouth("sealed"));
            }
            return [...layers, fly(f, 12.5, 12, 11, 10)];
        }
        const t = f - 16;
        const drops = (reach, ink) => splats.map(([x, y], n) => {
            const far = reach * (0.75 + (n * 3 % 4) * 0.1), size = Math.max(1, 4 - (t >> 1) - n % 2);
            return [blob(size, ink), Math.round(13 + x * far - size / 2), Math.round(13 + y * far + t * t * 0.4 - size / 2)];
        });
        if (t < 2) {
            // The burst: a star of slime over the whole slot.
            const star = Array.from({ length: 26 }, (_, y) => Array.from({ length: 26 }, (_, x) => {
                const dx = x - 12.5, dy = y - 12.5, angle = Math.atan2(dy, dx);
                const out = Math.hypot(dx, dy) / (9 + 4 * Math.cos(angle * 9 + t) + t * 2);
                return out > 1 || t && out < 0.45 ? "." : out > 0.85 ? "s" : out > 0.62 ? "z" : out > 0.35 ? "Z" : "W";
            }).join(""));
            return t ? [...flat(5, "shut"), [star, 0, 0], ...drops(13, "Z")] : [[star, 0, 0]];
        }
        const low = [5, 5, 5, 5, 5, 3, 2, 1][t];
        // Slime runs down the head and off it while the skin fills out again.
        const runs = [[8, 6, 5], [12, 5, 7], [17, 6, 4], [5, 9, 6], [20, 8, 7]].map(([x, y, long]) => {
            const left = Math.max(0, long - Math.max(0, t - 4) * 2);
            return [Array(left).fill("zZ").concat(left ? ["ss"] : []), x, y + low + Math.min(t, 4) - 2];
        });
        return [...flat(low, t < 5 ? (t % 2 ? [1, -1] : [-1, 0]) : "squint"), ...runs, ...(t < 5 ? drops(12 + t, t < 4 ? "z" : "s") : [])];
    }
    // The nurgling sagging by low pixels, its belly folded away.
    function flat(low, look) {
        const rows = restRows.slice(0, 17).concat(restRows.slice(17 + low - (low > 5 ? 1 : 0)));
        return [[rows, 0, low], ...eyes(0, low, look), ...(look === "squint" ? [] : [mouth("small", 0, low)])];
    }

    readonly property var boils: [
        ["r"],
        ["rr", "rr"],
        [".rr.", "rpZr", "rppr", ".rr."],
        [".rrr.", "rpppr", "rpZWr", "rpppr", ".rrr."],
        [".rrrr.", "rppppr", "rpZWpr", "rpZZpr", "rppppr", ".rrrr."],
        ["..rrrr..", ".rppppr.", "rppZZppr", "rpZWZZpr", "rpZZZZpr", "rppZZppr", ".rppppr.", "..rrrr.."]
    ]
    // The right arm lifted from its shoulder to a fingertip at (x, y).
    function arm(x, y) {
        const at = [0, 1, 2, 3, 4, 5].map(i => [Math.round(21 + (x - 21) * i / 5), Math.round(16 + (y - 16) * i / 5)]);
        return at.map(([ax, ay], i) => [i < 4 ? ["KKKK", "KKKK", "KKKK", "KKKK"] : ["KKK", "KKK", "KKK"], ax - 1, ay - 1])
            .concat(at.map(([ax, ay], i) => [i < 4 ? ["LG", "Gg"] : ["L"], ax, ay]));
    }
    readonly property var armlessRows: restRows.map((row, y) => y < 14 || y > 17 ? row : row.slice(0, y === 17 ? 21 : 20) + ".".repeat(y === 17 ? 5 : 6))
    function soonAct(f) {
        if (f === 16) return [[restRows, 0, 0], ...eyes(0, 0, [0, 0])];
        const size = [0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 5, 3, 1][f], boil = boils[size];
        const throb = f > 11 && f < 14 ? f % 2 : 0;
        const layers = [[armlessRows, 0, 0], ...eyes(0, 0, f < 3 ? [0, 0] : [1, 0], f < 3 ? [0, 0] : [-1, 0])];
        const half = Math.floor(boil.length / 2);
        // Tongue between the teeth: this takes care.
        layers.push(mouth("sealed"), [["PP", "pP", ".p"], 8, 13], [boil, 13 - half + throb, 10 - half]);
        const back = f < 2 || f > 13 ? 3 : f % 2 ? 0 : 2;
        layers.push(...arm(13 + half + back, 11 + (half >> 1) + back));
        if (f === 14) layers.push([["Z..Z", "....", ".WZ.", "Z...", "..Z."], 11, 4]);
        return layers;
    }

    function bubble(cx, cy, radius) {
        const span = Math.ceil(radius) * 2 + 1, mid = Math.ceil(radius);
        return [Array.from({ length: span }, (_, j) => Array.from({ length: span }, (_, i) => {
            const dx = i - mid, dy = j - mid, out = Math.hypot(dx, dy);
            if (out > radius + 0.3) return ".";
            if (out > radius - 0.7) return dx + dy < 0 ? "S" : "s";
            return radius > 1.5 && dx < 0 && dy < 0 && out > radius - 2.2 ? "W" : radius > 2 ? (dx + dy > radius - 1 ? "z" : ".") : "S";
        }).join("")), cx - mid, cy - mid];
    }
    function filesAct(f) {
        if (f === 16) return [[restRows, 0, 0], ...eyes(0, 0, [0, 0])];
        const layers = [[restRows, 0, 0]];
        if (f < 3) {
            // A gurgle works its way up from the belly.
            return [...layers, ...eyes(0, 0, f === 1 ? [0, 1] : "shut"), mouth("sealed"), [["HHHHHH", "HHHHHH"], 10, f === 1 ? 19 : 16]];
        }
        const [cx, cy, radius] = [[13, 14, 1.4], [13, 14, 2.4], [13, 13, 3.4], [14, 11, 4], [16, 9, 4], [18, 8, 4], [19, 6, 4], [21, 6, 4], [20, 5, 4], [21, 4, 4]][Math.min(9, f - 3)];
        const gaze = f < 6 ? [0, 1] : f < 8 ? [1, 0] : [1, -1];
        layers.push(...eyes(0, 0, f < 5 ? "shut" : f < 13 ? gaze : f === 13 ? "wide" : "squint"));
        if (f < 9) layers.push(mouth("small"));
        if (f < 13) layers.push(bubble(cx, cy, radius));
        else if (f < 15) {
            const far = f === 13 ? 1 : 1.5;
            layers.push(...[[-4, 0], [-3, -3], [0, -4], [3, -2], [3, 3], [0, 4], [-3, 3]].map(([x, y]) => [[f === 13 ? "S" : "s"], Math.round(21 + x * far), Math.round(4 + y * far)]));
        }
        return layers;
    }

    readonly property var paperRows: ["11112..", "111122.", "1333111", "1111111", "1333331", "1111111", "1333311", "1111111"]
    readonly property var mawRows: [
        "..KKKKKKKKKKKK..", ".KMTMTMTTMTMTMK.", "KMMTMTMTTMTMTMMK", "KMmmmmmmmmmmmmMK", "KMmmmmmmmmmmmmMK", "KMmmmmmmmmmmmmMK",
        "KMmmrpppppprmmMK", "KMMTrppPPpprTMMK", ".KMTMTMMMMTMTMK.", "..KKKKKKKKKKKK.."
    ]
    function dropAct(f) {
        if (f === 12) return [[restRows, 0, 0], ...eyes(0, 0, [0, 0])];
        const layers = [[restRows, 0, 0]];
        if (f <= 4) {
            layers.push(...eyes(0, -1, f < 4 ? [0, -1] : [0, 1]), f === 1 ? mouth("roar") : [mawRows, 5, 11]);
            const paper = [-5, -5, 0, 5, 13][f];
            return [...layers, [f === 4 ? paperRows.slice(0, 5) : paperRows, 10, paper], ...(f === 4 ? [[mawRows.slice(6), 5, 17]] : [])];
        }
        if (f < 9) {
            // Munches with one cheek full, then the other, scraps flying, and gulps.
            const side = f % 2, gulp = f === 8;
            layers.push(...eyes(0, 0, "squint"), mouth("sealed", 0, side));
            if (gulp) return [...layers, [["HHHHHH", "HHHHHH", "LHHHHL"], 10, 17]];
            layers.push([[".KKK", "KHHL", "KHLL", "KLLG", ".KKK"], side ? 2 : 20, 11].map((v, i) => i === 0 && !side ? v.map(row => Array.from(row).reverse().join("")) : v));
            return [...layers, [["1"], side ? 20 : 4, 10 + f % 3], [["2"], side ? 22 : 2, 14], [["1"], side ? 9 : 15, 18]];
        }
        const lick = [[7, 13], [11, 12], [15, 13]][f - 9];
        const tongue = [["PP..", "pPPp", ".rpp"], ["PPPP", "pPPp", ".rr."], ["..PP", "pPPp", "ppr."]][f - 9];
        return [...layers, ...eyes(0, 0, "squint"), mouth("laugh"), [tongue, ...lick]];
    }

    PixelSprite {
        objectName: "nurglingAct"
        visible: art.act !== ""
        colors: art.colors
        rows: art.act ? art.compose(art[art.act + "Act"](art.face.reactionFrame)) : []
    }
}
