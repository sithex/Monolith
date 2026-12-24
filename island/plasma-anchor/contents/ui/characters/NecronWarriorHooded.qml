import QtQuick

// Necron Warrior (Hooded), Warhammer 40,000: a tomb guardian under a long plated headdress. A
// gold-rimmed crest with a gauss gem on the brow, five steel plates a side that widen past the
// jaw to gold hems, and deep inside them a gaunt mask: brow cut down to the nose, hollow cheeks,
// a narrow slitted jaw and a gold-banded chin.
//
// The plates, crest, mask and jaw all move apart, and he acts with the headdress where the bare
// Warrior acts with his skull. Gaze: the mask turns and tilts 1 px inside the hood and the eyes
// slide 1 px more behind the brow. Blink: a slit. Hover (hoverMark): the eyes fill their sockets.
// Doze: mask in shadow, embers, gem dim. Waiting: gem lit, wide level eyes. Music: lower plates
// lift and the seams glow on the up-beat. Startle: the plates flare, eyes flash. Jump: seams at
// full power.
// Habit: the brow gem sweeps a scan plane across him toward the pointer.
// Events: done = the plates lift and settle in a ripple, top to bottom; error = a tomb-glitch
// shears his rows sideways with one eye out; timer = the headdress spreads like a cobra and a
// glyph burns on the brow; soon = the eyes go dark, then ignite one after the other; files =
// glyphs run down the plates; drop = the jaw falls open and draws the file in as a stream.
HabitCharacter {
    id: art
    readonly property bool actsEvents: true

    gazeScale: 1
    habitFrames: 8

    readonly property string act: face && face.events[face.reaction] ? face.reaction : ""
    readonly property int beat: act !== "" ? face.reactionFrame : 0
    // This frame's entry in an act's table.
    function cue(table) {
        return table[Math.max(0, Math.min(table.length, beat) - 1)];
    }
    readonly property string look: act !== "" ? act
        : asleep ? "doze"
        : happy ? "hover"
        : face && face.startled ? "startle"
        : face && face.reaction === "jump" ? "jump"
        : mood === "waiting" ? "waiting"
        : face && face.blink * face.lid < 0.5 ? "blink"
        : face && face.bobbing && face.bobPx > 0 ? "music"
        : "gaze"
    readonly property bool gazing: look === "gaze" || look === "music" || look === "blink" || look === "hover"
    readonly property bool scanning: look === "gaze" && habitFrame > 0

    property int habitDirection: 1
    onHabitStarted: habitDirection = gazeX < 0 ? -1 : 1

    // Poses, in whole pixels.
    readonly property int maskX: gazing ? gazePx(gazeX, 0.45, -1, 1) : 0
    readonly property int eyeX: gazing ? gazePx(gazeX, 0.7, -1, 1)
        : look === "files" ? cue([0, -1, -1, 1, 1, -1, -1, 1, 1, -1, -1, 1, 1, 0]) : 0
    readonly property int maskY: gazing ? gazePx(gazeY, 0.7, -1, 1) : 0
    // The brow would hide eyes that slid up, so looking up is the mask's tilt alone.
    readonly property int eyeY: gazing ? Math.max(0, maskY) : look === "drop" ? cue([1, 1, 1, 1, 1, 1, 0]) : 0
    readonly property int gape: look === "drop" ? cue([1, 3, 4, 4, 4, 4, 4, 4, 3, 0]) : 0

    // The headdress opening: -1 drawn in, 1 half spread, 2 a full cobra hood.
    readonly property int spread: look === "timer" ? cue([-1, -1, 1, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 1, 1, 0]) : 0
    // Done: how far the ripple has passed each plate, 0..3 while it moves.
    function ripple(level) {
        return look === "done" ? beat - 1 - 2 * level : -1;
    }
    function plateOut(level) {
        if (look === "startle" || spread < 0) return level > 3 ? 0 : look === "startle" ? 1 : -1;
        return ripple(level) === 1 || ripple(level) === 2 ? (level > 3 ? 0 : 1) : Math.round([2, 2, 1, -1, -2][level] * spread / 2);
    }
    function plateLift(level) {
        if (level > 4) return 0;
        if (look === "music") return level > 2 ? 1 : 0;
        return [1, 2, 1][ripple(level)] || Math.round([2, 2, 1, 1, 0][level] * Math.max(0, spread) / 2);
    }

    readonly property var gauss: ({
        "e": "#12622c", "g": "#1cab46", "G": "#4dff83", "C": "#e2ffe9", "W": "#ffffff"
    })
    readonly property var metal: ({
        "O": "#1a1f24", // outline, a step above the island's black
        "x": "#030506", // socket, mouth, the dark inside the hood
        "d": "#2b333b", // recess
        "s": "#46515c", // shaded steel
        "S": "#73808d", // steel
        "H": "#b4bfc9", // lit steel
        "W": "#edf3f6", // edge highlight
        "y": "#7a5a22", // aged gold, shaded
        "Y": "#c99a3f", // aged gold
        "L": "#f2d589"  // lit gold
    })
    // The same metal catching the light, in shadow, and under gauss light.
    readonly property var brightMetal: ({
        "O": "#2b333b", "x": "#030506", "d": "#6b7783", "s": "#93a0ac", "S": "#c3cdd6",
        "H": "#edf3f6", "W": "#ffffff", "y": "#c99a3f", "Y": "#f2d589", "L": "#fff2c4"
    })
    readonly property var shadedMetal: ({
        "O": "#14191d", "x": "#030506", "d": "#171d22", "s": "#242c33", "S": "#38434c",
        "H": "#505c66", "W": "#697580", "y": "#3a2b12", "Y": "#5e4a20", "L": "#7a6a42"
    })
    readonly property var gaussMetal: ({
        "O": "#0f3a1e", "x": "#04140a", "d": "#14592c", "s": "#1c8a42", "S": "#2fc765",
        "H": "#7dffa5", "W": "#e2ffe9", "y": "#1c8a42", "Y": "#4dff83", "L": "#e2ffe9"
    })

    readonly property bool burning: look === "timer" && beat >= 15 && beat <= 20
    readonly property bool flaring: burning && beat % 2 === 1
    // Lamps set in the metal: v seams between plates, m and n the hood's lining, j and k the gem.
    readonly property var lamps: {
        const gem = look === "doze" || look === "error" || (look === "soon" && beat < 11) ? ["e", "e"]
            : look === "gaze" && !scanning || look === "blink" ? ["g", "e"] : ["C", "G"];
        const lining = burning ? ["G", "g"] : spread === 2 ? ["g", "e"] : spread === 1 ? ["e", "e"] : null;
        return {
            "v": look === "jump" ? gauss.G : look === "music" ? gauss.g : burning ? gauss.G : metal.x,
            "m": lining ? gauss[lining[0]] : metal.x,
            "n": lining ? gauss[lining[1]] : metal.x,
            "j": gauss[gem[0]],
            "k": gauss[gem[1]],
            "e": gauss.e, "g": gauss.g, "G": gauss.G, "C": gauss.C
        };
    }
    function lamped(tones) {
        return Object.assign({}, tones, lamps);
    }
    // Soon: each half of him is lit by its own eye.
    function sideMetal(side) {
        if (look !== "soon") return metal;
        const lit = beat - (side === 0 ? 6 : 10);
        return beat < 3 ? metal : lit < 0 ? shadedMetal : lit < 3 ? gaussMetal : metal;
    }
    function plateMetal(level, side) {
        return look === "done" && ripple(level) >= 0 && ripple(level) <= 2 ? brightMetal
            : look === "files" && beat < 15 ? shadedMetal
            : flaring ? gaussMetal
            : sideMetal(side);
    }

    function mirrored(row) {
        return row.split("").reverse().join("");
    }

    readonly property var lining: [
        "mmmxxxxxxxxxxmmm", "nnnxxxxxxxxxxnnn", "mmmxxxxxxxxxxmmm", "nnnxxxxxxxxxxnnn", "mmmxxxxxxxxxxmmm",
        "nnnxxxxxxxxxxnnn", "mmmxxxxxxxxxxmmm", "nnnxxxxxxxxxxnnn", "mmmxxxxxxxxxxmmm", "nnnxxxxxxxxxxnnn",
        "mmmxxxxxxxxxxmmm", "nnnxxxxxxxxxxnnn", "mmmxxxxxxxxxxmmm", "nnnxxxxxxxxxxnnn", "mmmxxxxxxxxxxmmm",
        "nnnxxxxxxxxxxnnn", "mmmxxxxxxxxxxmmm", "xxxxxxxxxxxxxxxx", "xxxxxxxxxxxxxxxx", "xxxxxxxxxxxxxxxx",
        "....xxxxxxxx....", ".....xxxxxx....."
    ]
    // Left plates, top to bottom: resting place and rows, the last row being the seam beneath.
    readonly property var plates: [
        { x: 2, y: 3, rows: ["..OOO.", ".OHHO.", ".OSSO.", "OdsssO", "Ovvvvv"] },
        { x: 2, y: 8, rows: ["OHHHS", "OSSSs", "Osssd", "Ovvvv"] },
        { x: 1, y: 12, rows: [".OHHHS", "OSSSSs", "Ossssd", "Ovvvvv"] },
        { x: 1, y: 16, rows: ["OHHHHS", "OSSSSs", "Ossssd", "Ovvvvv"] },
        { x: 0, y: 20, rows: ["OHHHHHS.", "OSSSSSs.", "OsssssdO", "OYYYYYYO", "OyyyyyyO", "OOOOOOOO"] }
    ]
    readonly property var crest: [
        ".OOOOOOOOOOOO.",
        "OYSSsHWWHsSSYO",
        "OYSSsHWWHsSSYO",
        "OYSSsSHHSsSSYO",
        "OYSsssHHsssSYO",
        "OyYSssSSssSYyO",
        ".OyYYSssSYYyO.",
        "..OyyYjjYyyO..",
        ".....YkkY....."
    ]
    // Left half; the sockets are holes the eyes shine through.
    readonly property var mask: [
        "HHSds",
        "SHHHs",
        "..SHW",
        "....W",
        "S...H",
        "WHxSx",
        "HWHxx",
        "sSHHS",
        ".sHHH"
    ]
    readonly property var jaw: [
        "HxHxxHxH",
        "SxHxxHxS",
        "xxSxxSxx",
        ".SHHHHS.",
        "..SHHS..",
        "..YLLY..",
        "..sSSs..",
        "..YLLY..",
        "..OOOO.."
    ]
    // Left eye; the right one mirrors it. [first row, rows]
    readonly property var eyes: ({
        "gaze": [10, ["GG..", "GCG."]],
        "blink": [11, ["gGG."]],
        "ember": [12, [".ee."]],
        "dim": [10, ["gg..", "egg."]],
        "wide": [10, ["GG..", "GCCG", ".GG."]],
        "flash": [10, ["GG..", "GWWG", ".GWG"]],
        "slit": [11, ["GCCG"]],
        "spark": [11, [".GC."]],
        "dark": [10, []]
    })
    function eyeShape(side) {
        return ({
            "blink": "blink", "doze": "ember", "waiting": "wide", "music": "wide", "startle": "flash", "jump": "flash",
            "done": cue(["wide", "gaze", "gaze", "gaze", "gaze", "gaze", "gaze", "gaze", "gaze", "gaze", "wide", "flash",
                "flash", "wide", "wide", "gaze"]),
            "error": side === 0 ? cue(["dim", "flash", "gaze", "wide", "dim", "wide", "gaze", "flash", "gaze", "wide", "gaze"])
                : cue(["flash", "dim", "dark", "dark", "ember", "dark", "dark", "dark", "ember", "dark", "dark", "ember",
                    "dim", "flash", "wide", "gaze"]),
            "timer": beat < 3 ? "slit" : beat < 7 ? "gaze" : beat < 15 ? "wide" : beat < 21 ? "flash" : "gaze",
            "soon": side === 0 ? cue(["dim", "ember", "dark", "dark", "spark", "flash", "flash", "wide", "wide", "wide",
                    "wide", "flash", "flash", "wide", "wide", "gaze"])
                : cue(["dim", "ember", "dark", "dark", "dark", "dark", "dark", "dark", "spark", "flash", "flash", "flash",
                    "flash", "wide", "wide", "gaze"]),
            "files": beat < 14 ? "gaze" : "wide",
            "drop": cue(["gaze", "gaze", "gaze", "wide", "wide", "wide", "wide", "wide", "wide", "flash", "flash", "wide"])
        })[look] || "gaze";
    }

    // The whole head at its resting place as one picture, for the acts that cut across its parts.
    readonly property var whole: look === "error" || scanning ? flattened() : []
    function flattened() {
        const grid = Array.from({ length: 26 }, () => Array(26).fill("."));
        const paint = (x, y, rows) => rows.forEach((row, j) => row.split("").forEach((c, i) => {
            if (c !== ".") grid[y + j][x + i] = c;
        }));
        paint(5, 4, lining);
        for (const side of [0, 1]) {
            const eye = eyes[eyeShape(side)];
            paint((side === 0 ? 8 : 14) + maskX + eyeX, eye[0] + maskY + eyeY, side === 0 ? eye[1] : eye[1].map(mirrored));
        }
        paint(8 + maskX, 8 + maskY, mask.map(row => row + mirrored(row)));
        paint(9 + maskX, 17 + maskY, jaw.slice(0, 9 - maskY));
        for (const plate of plates) {
            paint(plate.x, plate.y, plate.rows);
            paint(26 - plate.x - plate.rows[0].length, plate.y, plate.rows.map(mirrored));
        }
        paint(6, 0, crest);
        return grid.map(row => row.join(""));
    }

    Item {
        objectName: "hoodedHead"
        visible: art.look !== "error"

        PixelSprite {
            objectName: "hoodedLining"
            x: 5
            y: 4
            colors: art.lamped(art.metal)
            rows: art.lining
        }

        // Drop: the open mouth, lit from within as it feeds.
        PixelSprite {
            objectName: "hoodedMaw"
            visible: art.gape > 0
            x: 9
            y: 17
            colors: art.gauss
            rows: art.beat < 3 ? [] : (art.beat < 8 ? [".eeeeee.", ".eggggge", "..gGGg..", "..gGGg.."]
                : [".gGCCGg.", ".GCWWCG.", ".gCWWCg.", "..GCCG.."]).slice(0, art.gape)
        }

        Repeater {
            model: [0, 1]
            PixelSprite {
                required property int index
                objectName: "companionEye" + index
                readonly property var shape: art.eyes[art.eyeShape(index)]
                visible: art.look !== "hover"
                x: (index === 0 ? 8 : 14) + art.maskX + art.eyeX
                y: shape[0] + art.maskY + art.eyeY
                colors: art.gauss
                rows: index === 0 ? shape[1] : shape[1].map(art.mirrored)
            }
        }
        PixelSprite {
            objectName: "hoverMark"
            visible: art.look === "hover"
            x: 7 + art.maskX
            y: 10 + art.maskY
            colors: art.gauss
            rows: [
                "gGG......GGg",
                "GCCCG..GCCCG",
                "..GGg..gGG.."
            ]
        }

        Item {
            objectName: "hoodedMask"
            x: art.maskX
            y: art.maskY

            PixelSprite {
                objectName: "hoodedJaw"
                x: 9
                y: 17 + art.gape
                colors: art.look === "soon" && art.beat >= 3 && art.beat < 13 ? art.shadedMetal
                    : art.look === "drop" && (art.beat === 10 || art.beat === 11) || art.flaring ? art.gaussMetal : art.metal
                rows: art.jaw.slice(0, 26 - y - art.maskY)
            }
            Repeater {
                model: [0, 1]
                PixelSprite {
                    required property int index
                    objectName: "hoodedMask" + index
                    x: index === 0 ? 8 : 13
                    y: 8
                    colors: art.look === "doze" ? art.shadedMetal : art.flaring ? art.gaussMetal : art.sideMetal(index)
                    rows: index === 0 ? art.mask : art.mask.map(art.mirrored)
                }
            }
        }

        Repeater {
            model: 10
            PixelSprite {
                required property int index
                readonly property int level: index >> 1
                readonly property int side: index % 2
                readonly property var plate: art.plates[level]
                // A plate that rises further than the one below it draws the seam out longer.
                readonly property int stretch: Math.max(0, art.plateLift(level) - art.plateLift(level + 1))
                objectName: (side === 0 ? "hoodedPlateLeft" : "hoodedPlateRight") + level
                x: side === 0 ? plate.x - art.plateOut(level) : 26 - plate.x - plate.rows[0].length + art.plateOut(level)
                y: plate.y - art.plateLift(level)
                colors: art.lamped(art.plateMetal(level, side))
                rows: {
                    const drawn = level < 4 ? plate.rows.concat(Array(stretch).fill(plate.rows[plate.rows.length - 1])) : plate.rows;
                    return side === 0 ? drawn : drawn.map(art.mirrored);
                }
            }
        }

        PixelSprite {
            objectName: "hoodedCrest"
            x: 6
            colors: art.lamped(art.look === "done" && art.beat < 3 ? art.brightMetal
                : art.look === "timer" && art.beat >= 6 && art.beat < 21 || art.look === "soon" && art.beat >= 3 && art.beat < 12
                ? art.shadedMetal : art.metal)
            rows: art.crest
        }
    }

    // Habit: the scan plane, with the metal it has just passed still glowing.
    PixelSprite {
        objectName: "hoodedAfterglow"
        visible: art.scanning
        x: Math.max(0, art.habitDirection > 0 ? scanLine.x - 4 : scanLine.x + 1)
        colors: Object.assign({}, art.gaussMetal, { "v": art.gaussMetal.x, "m": art.gaussMetal.x, "n": art.gaussMetal.x,
            "j": art.gauss.C, "k": art.gauss.G, "g": art.gauss.G, "G": art.gauss.C, "C": art.gauss.W })
        rows: art.whole.map(row => row.slice(x, art.habitDirection > 0 ? scanLine.x : scanLine.x + 5))
    }
    PixelSprite {
        id: scanLine
        objectName: "hoodedScanLine"
        visible: art.scanning
        readonly property int sweep: [0, 1, 4, 8, 12, 16, 20, 23, 25][art.habitFrame]
        x: art.habitDirection > 0 ? sweep : 25 - sweep
        colors: art.gauss
        rows: ["g", "g", "G", "G", "G", "G", "C", "C", "C", "C", "C", "C", "C", "C", "C", "C", "C", "C", "C", "G", "G", "G", "G", "G", "g", "g"]
    }

    // Error: bands of rows thrown sideways, [first row, shift], and rows burnt to static.
    PixelSprite {
        objectName: "hoodedGlitch"
        visible: art.look === "error"
        readonly property var faults: [
            [[[9, 2], [12, 0]], [12]],
            [[[0, -1], [5, 2], [9, -2], [13, 1], [18, 0]], [5, 13]],
            [[[0, 3], [4, -2], [9, 4], [12, -3], [17, 2], [21, -1]], [4, 12, 21]],
            [[[0, -2], [3, 3], [8, -4], [13, 4], [18, -2], [22, 2]], [3, 8, 18]],
            [[[0, 1], [6, -3], [10, 3], [15, -4], [20, 3]], [6, 10, 11, 20]],
            [[[0, 4], [5, -1], [8, 2], [11, -4], [16, 3], [22, -3]], [5, 16, 17]],
            [[[0, -3], [4, 2], [10, -3], [14, 4], [19, -2]], [4, 14, 19]],
            [[[0, 2], [7, -4], [12, 3], [17, -3], [21, 2]], [7, 8, 17]],
            [[[0, 0], [4, -2], [9, 4], [15, -2], [20, 3]], [4, 15]],
            [[[0, 0], [8, -3], [13, 2], [18, -3]], [8, 18]],
            [[[0, 0], [12, 3], [17, -2], [22, 2]], [12, 22]],
            [[[0, 0], [16, -2], [21, 1]], [16]],
            [[[0, 0], [20, 1]], [20]]
        ]
        colors: art.lamped(art.metal)
        rows: {
            const fault = faults[art.beat - 1] || [[[0, 0]], []];
            return art.whole.map((row, y) => {
                const band = fault[0].filter(b => b[0] <= y).pop();
                const shift = band ? band[1] : 0;
                const moved = shift > 0 ? ".".repeat(shift) + row.slice(0, 26 - shift) : row.slice(-shift) + ".".repeat(-shift);
                return fault[1].includes(y) ? moved.replace(/[^.]/g, (c, x) => x % 5 < 3 ? "G" : "g") : moved;
            });
        }
    }

    // Timer: a glyph cut into the brow stroke by stroke (1 to 7), then burning.
    PixelSprite {
        objectName: "hoodedGlyph"
        visible: art.look === "timer" && art.beat >= 7 && art.beat <= 21
        x: 7
        colors: {
            const strokes = art.burning ? { "h": art.flaring ? art.gauss.g : art.gauss.e } : {};
            for (let stroke = 1; stroke <= 7; stroke++) {
                if (art.beat - 6 >= stroke)
                    strokes[stroke] = art.beat === 21 ? art.gauss.g : art.burning ? art.gauss.W
                        : art.beat - 6 === stroke ? art.gauss.C : art.gauss.G;
            }
            return strokes;
        }
        rows: [
            ".hhh1122hhh.",
            "hhh1hhhh2hhh",
            "3hh1hhhh2hh4",
            "3hhh1122hhh4",
            "33hhh55hhh44",
            "h333h55h444h",
            ".hh335544hh.",
            "..hhh66hhh..",
            "...776677..."
        ]
    }

    // Files: one column of glyphs a side runs down the darkened plates.
    Repeater {
        model: [0, 1]
        PixelSprite {
            required property int index
            objectName: "hoodedGlyphs" + index
            visible: art.look === "files" && art.beat <= 14
            readonly property var script: [
                ["g.g", ".g.", "g.g", "", "ggg", "g.g", ".g.", "", "G.G", "GGG", ".G.", "", "GG.", ".GG", "GG.", "", "CCC", "C.C", "CCC"],
                [".g.", "ggg", "g.g", "", "g.g", "ggg", ".g.", "", "GGG", "..G", "GG.", "", "G.G", ".G.", "GGG", "", "C.C", "CCC", ".C."]
            ][index]
            readonly property int head: 4 + 3 * art.beat - 2 * index
            readonly property int tail: head - script.length
            x: index === 0 ? 3 : 20
            y: Math.max(4, tail)
            colors: art.gauss
            rows: visible ? script.slice(y - tail, Math.max(0, 25 - tail)) : []
        }
    }

    // Drop: the file goes from its top edge up, a row at a time, into the open mouth.
    Item {
        id: feeding
        objectName: "hoodedFeeding"
        visible: art.look === "drop" && art.beat <= 8
        readonly property var page: ["PPPPPPPp..", "PPPPPPPPp.", "PlllllPPPP", "PPPPPPPPPP", "PllllllllP", "PPPPPPPPPP"]
        readonly property int gone: art.cue([0, 0, 1, 2, 3, 4, 5, 6])
        readonly property int edge: (art.beat < 2 ? 22 : 20) + gone

        PixelSprite {
            objectName: "hoodedPage"
            x: 8
            y: feeding.edge
            colors: ({ "P": "#e6efe9", "p": "#9db3a6", "l": "#5c7467" })
            rows: feeding.page.slice(feeding.gone, feeding.gone + 26 - feeding.edge)
        }
        PixelSprite {
            objectName: "hoodedStream"
            visible: feeding.gone > 0
            x: 8
            y: 17
            colors: art.gauss
            rows: Array.from({ length: feeding.edge - 17 }, (unused, row) => {
                const last = row === feeding.edge - 18;
                return (row + art.beat) % 2 ? (last ? "GCgCCCGCgG" : "..GCWCG...") : (last ? "gGCGCWCGCG" : "...GCWCG..");
            })
        }
    }
}
