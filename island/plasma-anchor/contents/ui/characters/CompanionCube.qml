import QtQuick

// The Weighted Companion Cube (Portal), redrawn at 26 px as crisp 1× pixel art:
// chunky rounded light-grey corner blocks, darker recessed metal bands, four pink seams,
// and the iconic pink heart on a white circle, seen slightly from above/front (front face
// + thin top strip with top-edge highlight and 1 px dark outline).
//
// It has no eyes, so it turns to face the pointer: the front face slides by whole pixels
// toward the pointer and the side/top strip it turns away from appears cleanly.
// Hover (hoverMark): heart glows brighter and a tiny heart floats above the cube.
// Idle habit: heartbeat (thump-thump, heart grows by 1 px on two frames) with a tiny
// heart drifting up. Doze: heart dims. Waiting: heart turns amber (face.alertColor).
// Reactions: music → heart pulses big on the up-beat; notification startle → heart
// flashes white/bright with a tiny "!" spark; jump → heart turns bright pink and two
// tiny hearts pop out sideways while airborne.
//
// Desktop events: done lights the heart and winks the corner panels one after another; error
// runs into an Emancipation Grill, dissolves into rising dark flecks and is put back together;
// timer falls through an orange portal and out of a blue one, over and over, then lands; soon
// rocks on its base, each shake wider; files slides the four quarters apart and lets the light
// out; drop parts the heart into a slot that takes the file.
HabitCharacter {
    id: art
    slotSize: 26
    gazeScale: 1
    habitFrames: 7
    habitInterval: 125
    readonly property bool actsEvents: true

    // The desktop event being acted out; "" the rest of the time.
    readonly property string act: face && face.eventOf(face.reaction) ? face.reaction : ""

    // Facing in whole pixels: -2…2 horizontally and vertically.
    readonly property int turnX: gazePx(gazeX, 1, -2, 2)
    readonly property int turnY: gazePx(gazeY, 1, -2, 2)
    readonly property int fx: 3 + turnX
    readonly property int fy: 7 + turnY

    readonly property real open: face ? face.blink * face.lid : 1
    readonly property bool isWaiting: mood === "waiting"
    readonly property bool startled: !!face && face.startled
    readonly property bool jumping: !!face && face.reaction === "jump"
    readonly property bool musicBeat: !!face && face.bobbing && face.bobPx > 0
    readonly property bool beat: habitFrame === 1 || habitFrame === 3
    readonly property bool bigHeart: beat || jumping || musicBeat
    readonly property bool blinking: !happy && !asleep && !startled && !bigHeart && open < 0.5

    readonly property var shellColors: ({
        // Front face metal ramp (4 tones) + outline + bezel + pink seams + white circle
        "O": "#1a1b20",
        "H": "#f3f4f7",
        "W": "#dadce0",
        "w": "#b2b5be",
        "s": "#858892",
        "g": "#666972",
        "d": "#43464e",
        "B": "#292b32",
        "p": startled ? "#ffc8e4" : happy ? "#ff82be" : isWaiting ? "#d4943a" : jumping ? "#ff72b6" : musicBeat ? "#ff84bf" : asleep ? "#8a526e" : "#e27eb0",
        "D": startled ? "#c2c7d4" : "#f5f4f6",
        "C": startled ? "#9da4b4" : "#d4d5dd",
        // Top strip (brighter, top-edge highlight)
        "T": "#f7f8fa",
        "h": "#e6e8ec",
        "t": "#cacdd5",
        "u": "#9da0aa",
        "k": "#6c6f79",
        "e": "#4b4e57",
        "q": startled ? "#ffe6f3" : happy ? "#ffa6d2" : isWaiting ? "#e3a84f" : jumping ? "#ff99cb" : musicBeat ? "#ffa6d2" : asleep ? "#965e7a" : "#ef96c0",
        // Side strip (shaded)
        "o": "#141519",
        "V": "#9a9da6",
        "v": "#737680",
        "f": "#51545d",
        "a": "#35373f",
        "r": startled ? "#d992b6" : happy ? "#c46292" : isWaiting ? "#9a6824" : jumping ? "#bf5689" : musicBeat ? "#c46292" : asleep ? "#663c52" : "#aa5981"
    })

    // Expose `H` alongside `K/L/R` so waiting amber contract (`heartColors.H === face.alertColor`) holds.
    readonly property var heartColors: art.startled
        ? ({ "K": "#ffffff", "L": "#ffffff", "R": "#ff62b0", "H": "#ffffff" })
        : art.happy
        ? ({ "K": "#ff42a1", "L": "#ffe6f3", "R": "#d62982", "H": "#ff42a1" })
        : art.isWaiting
        ? ({ "K": String(art.face.alertColor), "L": "#ffd89a", "R": "#b87410", "H": String(art.face.alertColor) })
        : art.jumping
        ? ({ "K": "#ff3898", "L": "#ffe0f0", "R": "#cc2477", "H": "#ff3898" })
        : art.musicBeat
        ? ({ "K": "#ff4ca3", "L": "#ffe0f0", "R": "#cc2c7b", "H": "#ff4ca3" })
        : art.asleep
        ? ({ "K": "#854c68", "L": "#a6728c", "R": "#63364c", "H": "#854c68" })
        : ({ "K": "#eb4e98", "L": "#ffbadb", "R": "#b63472", "H": "#eb4e98" })

    readonly property var frontTemplate: [
        ".OOOOO.......OOOOO.",
        "OHHHHHOOOOOOOWWWWwO",
        "OHWWWWwggpggwWWWWsO",
        "OHWWWwgBBpBBggWWWsO",
        "OWwwgdBDDDDDBdgwwsO",
        "OwwgdBDDDDDDDBdgwsO",
        ".OgdBDDDDDDDDDBdgO.",
        ".OgdBDDDDDDDDDBdgO.",
        ".OppBDDDDDDDDDBppO.",
        ".OgdBDDDDDDDDDCdgO.",
        ".OgdBDDDDDDDDCCdgO.",
        "OwwgdBDDDDDDCCdgwsO",
        "OWwwgdBDDDDDCdgwwsO",
        "OWWWwggBBpBBggWWWsO",
        "OwwWWWwggpggwWWWssO",
        "OsssssOOOOOOosssssO".replace("o", "O"),
        ".OOOOO.......OOOOO."
    ]

    function buildShellRows(tx, ty) {
        const grid = [];
        for (let y = 0; y < 26; y++)
            grid.push(Array(26).fill("."));

        const frontX = 3 + tx;
        const frontY = 7 + ty;
        const topEdgeY = 4;
        const topRows = ty === -2 ? 0 : (frontY - topEdgeY);

        // 1. Front face
        for (let ry = 0; ry < frontTemplate.length; ry++) {
            const row = frontTemplate[ry];
            for (let rx = 0; rx < row.length; rx++) {
                const ch = row[rx];
                if (ch === ".") continue;
                let c = ch;
                if (ch === "O" && ry >= 1 && ry <= 15) {
                    if (tx > 0 && (rx === 0 || rx === 1))
                        c = rx === 0 ? "s" : "d";
                    else if (tx < 0 && (rx === 18 || rx === 17))
                        c = rx === 18 ? "s" : "d";
                }
                grid[frontY + ry][frontX + rx] = c;
            }
        }

        // 2. Top strip (or 1 px underside bevel when tilted fully up)
        if (topRows > 0) {
            for (let rx = 1; rx <= 17; rx++) {
                if ((rx >= 1 && rx <= 5) || (rx >= 13 && rx <= 17)) {
                    grid[frontY][frontX + rx] = "T";
                } else if (rx === 9) {
                    grid[frontY + 1][frontX + rx] = "p";
                    grid[frontY][frontX + rx] = "q";
                } else if (rx === 6 || rx === 12) {
                    grid[frontY + 1][frontX + rx] = "w";
                    grid[frontY][frontX + rx] = "u";
                } else {
                    grid[frontY + 1][frontX + rx] = "g";
                    grid[frontY][frontX + rx] = "k";
                }
            }
            if (tx > 0)
                grid[frontY][frontX] = "T";
            else if (tx < 0)
                grid[frontY][frontX + 18] = "T";

            for (let y = topEdgeY; y < frontY; y++) {
                const t = (y - topEdgeY) / Math.max(1, topRows);
                const rx0 = Math.round(3 + (frontX - 3) * t);
                for (let i = 0; i < 19; i++) {
                    const x = rx0 + i;
                    if (y === topEdgeY) {
                        if (i === 0 || i === 18) continue;
                        grid[y][x] = "O";
                    } else if (i === 0 || i === 18) {
                        grid[y][x] = "O";
                    } else if ((i >= 1 && i <= 5) || (i >= 13 && i <= 17)) {
                        grid[y][x] = y === topEdgeY + 1 ? "h" : "t";
                    } else if (i === 9) {
                        grid[y][x] = "q";
                    } else if (i >= 7 && i <= 11) {
                        grid[y][x] = y >= topEdgeY + 2 ? "e" : "k";
                    } else {
                        grid[y][x] = "u";
                    }
                }
            }
        } else {
            const uy = frontY + 17;
            for (let i = 6; i <= 12; i++)
                grid[uy - 1][frontX + i] = i !== 9 ? "a" : "r";
            for (let i = 1; i <= 17; i++)
                grid[uy][frontX + i] = "o";
        }

        // 3. Side strip when turned left or right
        if (tx !== 0) {
            const sw = Math.abs(tx);
            const sx0 = tx > 0 ? 3 : frontX + 19;
            for (let sy = 1; sy <= 15; sy++) {
                const y = frontY + sy;
                for (let sx = 0; sx < sw; sx++) {
                    const x = sx0 + sx;
                    const outer = (tx > 0 && sx === 0) || (tx < 0 && sx === sw - 1);
                    grid[y][x] = outer ? "o"
                        : (sy <= 4 || sy >= 12) ? "V"
                        : sy === 8 ? "r"
                        : (sy >= 6 && sy <= 10) ? "f"
                        : "v";
                }
            }
            const gapX = tx > 0 ? frontX : frontX + 18;
            for (let sy = 6; sy <= 10; sy++)
                grid[frontY + sy][gapX] = sy === 8 ? "r" : "a";

            for (let sx = 0; sx < sw; sx++) {
                const x = sx0 + sx;
                const outer = sx === (tx > 0 ? 0 : sw - 1);
                grid[frontY][x] = topRows === 0 ? "o" : (outer ? "o" : "V");
                grid[frontY + 16][x] = "o";
            }
            if (topRows > 0) {
                for (let y = topEdgeY; y < frontY; y++) {
                    const t = (y - topEdgeY) / Math.max(1, topRows);
                    const rx0 = Math.round(3 + (frontX - 3) * t);
                    if (tx > 0) {
                        for (let x = 3; x <= rx0; x++) {
                            if (y === topEdgeY && x === 3) continue;
                            const isEdge = x === 3 || y === topEdgeY;
                            grid[y][x] = isEdge ? "o" : (x === rx0 ? "u" : "V");
                        }
                    } else {
                        for (let x = rx0 + 18; x <= 21; x++) {
                            if (y === topEdgeY && x === 21) continue;
                            const isEdge = x === 21 || y === topEdgeY;
                            grid[y][x] = isEdge ? "o" : (x === rx0 + 18 ? "u" : "V");
                        }
                    }
                }
            }
        }

        return grid.map(r => r.join(""));
    }

    Item {
        id: cube
        objectName: "cubePose"
        visible: art.act === ""
        width: 26
        height: 26
        // First beat hops 1 px upward.
        y: art.habitFrame === 1 ? -1 : 0

        PixelSprite {
            objectName: "cubeShell"
            colors: art.shellColors
            rows: art.buildShellRows(art.turnX, art.turnY)
        }

        PixelSprite {
            objectName: "cubeHeart"
            x: art.fx + 9 - (art.bigHeart ? 4 : art.blinking ? 2 : 3)
            y: art.fy + (art.blinking ? 6 : 5)
            colors: art.heartColors
            rows: art.startled ? [
                ".RR.RR.",
                "RLLKLLR",
                "RLLLLLR",
                ".RLLLR.",
                "..RLR..",
                "...R..."
            ] : art.bigHeart ? [
                "..KK.KK..",
                ".KLKKKKR.",
                "KKKKKKKKR",
                "KKKKKKKKR",
                ".KKKKKRR.",
                "..KKKRR..",
                "...KRR...",
                "....R...."
            ] : art.blinking ? [
                "KK.KK",
                "LKKKK",
                "KKKRR",
                ".KKR.",
                "..R.."
            ] : [
                ".KK.KK.",
                "KLKKKKR",
                "KKKKKKR",
                ".KKKRR.",
                "..KRR..",
                "...R..."
            ]
        }
    }

    // Tiny heart: floats above cube on hover, drifts up after the heartbeat.
    PixelSprite {
        objectName: "hoverMark"
        readonly property int drift: art.habitFrame >= 3 && art.habitFrame <= 5 ? art.habitFrame - 3 : -1
        visible: art.act === "" && (art.happy || drift >= 0)
        x: art.happy ? 10 : 11
        y: art.happy ? 0 : 2 - drift
        colors: art.heartColors
        rows: art.happy ? [
            ".K.K.",
            "KKKKK",
            ".KKK.",
            "..K.."
        ] : [
            "K.K",
            "LKK",
            ".K."
        ]
    }

    // Notification startle: crisp white "!" spark near top-right corner.
    PixelSprite {
        objectName: "cubeStartleSpark"
        visible: art.startled
        x: Math.min(25, Math.max(23, art.fx + 20))
        y: 0
        colors: ({ "W": "#ffffff" })
        rows: ["W", "W", "W", ".", "W"]
    }

    // Jump celebration: two tiny hearts pop out sideways while airborne.
    Repeater {
        model: [0, 1]
        PixelSprite {
            required property int index
            objectName: "cubeJumpHeart" + index
            visible: art.jumping
            x: index === 0 ? Math.max(0, art.fx - 3) : Math.min(23, art.fx + 20)
            y: art.fy + 6
            colors: art.heartColors
            rows: ["K.K", "LKK", ".K."]
        }
    }

    // The resting cube's inks, whatever the mood, and those only the acts use.
    readonly property var actColors: Object.assign({}, shellColors, {
        "p": "#e27eb0", "D": "#f5f4f6", "C": "#d4d5dd", "q": "#ef96c0", "r": "#aa5981",
        "K": "#eb4e98", "L": "#ffbadb", "R": "#b63472",
        // Lit heart and panels
        "M": "#ff3fa0", "N": "#fff0f8", "P": "#ff9fd0",
        // Grill and blue portal, orange portal
        "b": "#2a86e0", "c": "#a6dcff", "y": "#ff8a1e", "Y": "#ffd08a",
        // Light from inside
        "E": "#fffbe0", "F": "#ffd95e",
        // Paper
        "1": "#ffffff", "2": "#c3c8d4", "3": "#5d73a3"
    })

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

    readonly property var heartRows: [".KK.KK.", "KLKKKKR", "KKKKKKR", ".KKKRR.", "..KRR..", "...R..."]
    readonly property var litHeartRows: ["..MM.MM..", ".MNMMMMK.", "MNNMMMMMK", "MNMMMMMMK", ".MMMMMKK.", "..MMMKK..", "...MKK...", "....K...."]
    readonly property var restRows: compose([[shellRows, 0, 0], [heartRows, 9, 12]])
    readonly property var shellRows: buildShellRows(0, 0)
    // The heartless cube with its pink seams lit.
    function seams(ink) { return shellRows.map(row => row.replace(/[pq]/g, ink)); }
    function litHeart(x = 0, y = 0) { return [litHeartRows, 8 + x, 12 + y]; }

    // Stable noise in 0…1 for the pixel (x, y).
    function noise(x, y) {
        const n = Math.sin(x * 12.99 + y * 78.23) * 43758.55;
        return n - Math.floor(n);
    }

    // The acts, as layers for compose(). Tables are indexed by reactionFrame, which counts
    // from 1; entry 0 repeats entry 1.
    function doneAct(f) {
        if (f === 16) return [[restRows, 0, 0]];
        // Corners clockwise from the top left, then all together.
        const lit = [[], [], [], [0], [0], [1], [1], [2], [2], [3], [3], [], [0, 1, 2, 3], [0, 1, 2, 3], [], []][f];
        const up = f === 12 || f === 13 ? 1 : 0;
        const glow = { "O": "R", "H": "N", "T": "N", "h": "N", "t": "P", "W": "P", "w": "M", "s": "M" };
        const shell = (f > 1 && f < 15 ? seams("M") : shellRows).map((row, y) => Array.from(row, (ink, x) => {
            const right = x > 12 ? 1 : 0, corner = y > 15 ? 3 - right : right;
            if ((x < 9 || x > 15) && (y < 12 || y > 18) && lit.includes(corner)) return glow[ink] || ink;
            return ink;
        }).join(""));
        return [[shell, 0, -up], f < 15 ? litHeart(0, -up) : [heartRows, 9, 12]];
    }

    function errorAct(f) {
        if (f === 16) return [[restRows, 0, 0]];
        const layers = [];
        // The grill: a shimmering field between two emitters.
        if (f < 11) {
            const field = Array.from({ length: 26 }, (_, y) => Array.from({ length: 26 }, (_, x) =>
                x < 1 || x > 24 ? (y % 6 < 4 ? "c" : "b") : (y * 2 + f * 3 + (x >> 2)) % 13 === 0 && (x * 3 + y + f) % 5 ? "b" : ".").join(""));
            layers.push([field, 0, 0]);
        }
        if (f === 1) return [...layers, [restRows, 0, 0]];
        const dark = { "H": "g", "W": "d", "w": "d", "s": "B", "g": "B", "d": "B", "T": "s", "h": "g", "t": "g", "u": "d", "k": "B", "e": "B", "D": "g", "C": "d", "p": "r", "q": "r", "O": "O", "B": "O" };
        const grid = Array.from({ length: 26 }, () => Array(26).fill("."));
        const put = (x, y, ink) => { if (grid[y] && grid[y][x]) grid[y][x] = ink; };
        restRows.forEach((row, y) => Array.from(row).forEach((ink, x) => {
            if (ink === ".") return;
            const n = noise(x, y), heart = "KLR".includes(ink);
            if (f < 11) {
                // The heart is the last thing to go.
                const age = f - (heart ? 8 : 2.5 + n * 2.5 + (y - 4) * 0.12);
                if (age <= 0) put(x, y, heart ? ink : f === 2 && n < 0.5 ? ink : dark[ink]);
                else if (age < 4 && n > 0.35) put(Math.round(x + Math.sin(y + age) * age * 0.6), Math.round(y - age * (1.5 + n * 2.5)), heart ? "R" : n > 0.9 ? "c" : n > 0.6 ? "g" : "d");
            } else {
                // Built again from the ground up behind a bright line.
                const line = 24 - (f - 10) * 4.6;
                if (y > line + 2) put(x, y, ink);
                else if (y > line) put(x, y, "c");
                else if (n > 0.9) put(x, y - 1, "b");
            }
        }));
        return [...layers, [grid.map(row => row.join("")), 0, 0]];
    }

    // The visible half of a portal lying at the edge row `y`; its bulge points to `inward`.
    function portal(half, y, inward, rim, core) {
        const bulge = Math.max(1, half - 3), glow = Math.max(0, half - 2);
        return [
            [[".".repeat(13 - half) + rim + (half > 3 ? rim : "") + core.repeat(Math.max(0, half * 2 - (half > 3 ? 4 : 2))) + rim + (half > 3 ? rim : "")], 0, y],
            [[".".repeat(13 - bulge) + rim.repeat(bulge * 2)], 0, y + inward],
            [half > 9 ? [".".repeat(13 - glow) + (rim + "...").repeat(6)] : [], 0, y + inward * 2]
        ];
    }
    function timerAct(f) {
        if (f === 24) return [[restRows, 0, 0]];
        // Pixels fallen; every 22 the cube is back where it began.
        const fallen = [0, 0, 0, 2, 5, 9, 14, 20, 27, 35, 43, 51, 59, 67, 75, 83, 91, 99, 107, 110, 108, 110, 109, 110][f];
        const falling = f > 2 && f < 19;
        const turn = falling && f > 4 ? [[0, 0], [1, 0], [2, 1], [1, 2], [0, 1], [-1, 0], [-2, -1], [-1, -1]][f % 8] : [0, 0];
        const cube = compose([[buildShellRows(turn[0], turn[1]), 0, 0], falling ? litHeart(turn[0], turn[1]) : [heartRows, 9, 12]]);
        const orange = [2, 4, 11, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 7, 2][f] || 0;
        const blue = [2, 4, 11, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 12, 8, 4, 2][f] || 0;
        const layers = [];
        if (falling && f > 4)
            // The wind of the fall.
            for (const [x, seed, long] of [[0, 3, 6], [2, 15, 4], [23, 9, 5], [25, 19, 7]])
                layers.push([Array(long).fill("c"), x, (seed + f * 11) % 24 - 2]);
        const drop = fallen % 22;
        // Below the orange rim the cube is already in the other portal.
        const inside = (rows, y) => [rows.map((row, j) => y + j > 1 && y + j < 24 ? row : ""), 0, y];
        if (f < 19) {
            if (f < 18) layers.push(inside(cube, drop));
            if (drop) layers.push(inside(cube, drop - 22));
        } else {
            layers.push([cube, 0, fallen - 110]);
        }
        if (blue) layers.push(...portal(blue, 0, 1, "b", "c"));
        if (orange) layers.push(...portal(orange, 25, -1, "y", "Y"));
        if (f > 18 && f < 23) {
            // It lands hard enough to throw up dust.
            const out = f - 19;
            layers.push([[[".tt", "tuu"], [".t.", "t.u"], ["t..", "..u"], ["u.."]][out], Math.max(0, 1 - out), 22 - out], [[["tt.", "uut"], [".t.", "u.t"], ["..t", "u.."], ["..u"]][out], Math.min(23, 21 + out), 22 - out]);
        }
        return layers;
    }

    function soonAct(f) {
        if (f === 16) return [[restRows, 0, 0]];
        const lean = [1, 1, -1, 0, 2, -2, 2, 0, 3, -3, 3, -3, 4, -3, 2, -1][f];
        // Upright at the base, off to one side at the top; wide shakes throw up grit.
        const rocked = restRows.map((row, y) => [[row], Math.round(lean * (23 - y) / 19), y]);
        const layers = [...rocked];
        if (Math.abs(lean) > 1) {
            const x = lean > 0 ? 0 : 23;
            layers.push([["u.t"], x, 23]);
            if (Math.abs(lean) > 2) layers.push([["t"], x + 1, 21]);
        }
        return layers;
    }

    function filesAct(f) {
        if (f === 16) return [[restRows, 0, 0]];
        const apart = [0, 0, 1, 1, 2, 3, 3, 3, 3, 3, 3, 3, 2, 2, 1, 0][f], down = Math.min(2, apart);
        if (!apart) return [[seams("F"), 0, 0], litHeart()];
        // Light fills the gap and fans out of its four ends, the tips flickering.
        const light = Array.from({ length: 26 }, (_, y) => Array.from({ length: 26 }, (_, x) => {
            const across = Math.abs(x - 11.5), along = Math.abs(y - 14.5 - (down - apart) / 2);
            const thin = Math.min(across, along), far = Math.max(across, along) - 9;
            if (far > 0 && thin > apart + far / 3) return ".";
            if (far > apart && thin > apart - 1 + f % 2) return ".";
            return thin < apart - 1 ? "E" : "F";
        }).join(""));
        const quarter = (left, top) => shellRows.slice(top ? 0 : 15, top ? 15 : 26).map(row => left ? row.slice(0, 12) : row.slice(12, 22));
        return [
            [light, 0, 0],
            [quarter(true, true), -apart, -apart], [quarter(false, true), 12 + apart, -apart],
            [quarter(true, false), -apart, 15 + down], [quarter(false, false), 12 + apart, 15 + down],
            litHeart(0, f > 4 && f < 12 && f % 4 > 1 ? -1 : 0)
        ];
    }

    readonly property var paperRows: ["33333..", "311133.", "3111133", "3122213", "3111113", "3122213", "3111113", "3122113", "3111113"]
    function dropAct(f) {
        if (f === 12) return [[restRows, 0, 0]];
        const parted = [1, 1, 2, 2, 2, 2, 2, 1][f] || 0;
        // Fed, it beats twice.
        if (!parted) return [[f === 11 ? shellRows : seams("M"), 0, 0], f % 2 ? [heartRows, 9, 12] : litHeart()];
        // The heart parts along its middle and the file sinks between the halves.
        const lip = 16 - (parted > 1 ? 1 : 0), top = [-7, -7, -3, 2, 6, 10, 13, 16][f];
        return [
            [shellRows, 0, 0],
            [litHeartRows.slice(0, 4), 8, lip - 4], [Array(parted).fill("OOOOOOOOO"), 8, lip], [litHeartRows.slice(4), 8, lip + parted],
            [f < 7 ? paperRows.slice(0, Math.max(0, lip + 1 - top)) : [], 9, top]
        ];
    }

    PixelSprite {
        objectName: "cubeAct"
        visible: art.act !== ""
        colors: art.actColors
        rows: art.act ? art.compose(art[art.act + "Act"](art.face.reactionFrame)) : []
    }
}
