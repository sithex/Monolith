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
HabitCharacter {
    id: art
    slotSize: 26
    gazeScale: 1
    habitFrames: 7
    habitInterval: 125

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
        visible: art.happy || drift >= 0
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
}
