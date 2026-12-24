import QtQuick

// Necron Warrior (Warhammer 40,000), rank and file: a bare, battered metal skull filling the
// slot. Flat-topped cranium with raised plates and a chipped corner, a heavy brow blade cutting
// down to the nose, green slivers of eye deep in black sockets, pinched cheeks and a narrow jaw
// of vertical slits over neck vertebrae and power cables.
//
// The skull is four shards (cranium left and right, mask, jaw), so he can nod, snap his head
// round and fall apart. Gaze: the mask turns 1 px and the eyes slide 1 px more. Blink: a slit.
// Hover (hoverMark): the eyes fill their sockets. Doze: head sunk, embers. Waiting: wide level
// eyes. Music: cables and eyes light on the up-beat. Startle: eyes flash white, jaw drops. Jump:
// cables at full power.
// Habit: the gauss flayer comes up, charges and fires toward the pointer.
// Events: done = a stiff deep nod; error = he falls to pieces and reanimates; timer = the flayer
// held upright charges coil by coil and blasts straight up; soon = the head snaps left, right,
// centre and the eyes narrow; files = a scan line passes down the skull; drop = the file is
// flayed layer by layer into motes his eyes absorb.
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
    readonly property bool powered: look === "music" || look === "jump"

    property int habitDirection: 1
    onHabitStarted: habitDirection = gazeX < 0 ? -1 : 1
    readonly property bool firing: look === "gaze" && habitFrame >= 4 && habitFrame <= 6

    // Head pose, in whole pixels.
    readonly property int headX: look === "soon" ? cue([-2, -2, -2, -2, 2, 2, 2, 2, 0])
        : gazing ? gazePx(gazeX, 0.45, -1, 1) : 0
    readonly property int headY: look === "done" ? cue([1, 3, 5, 5, 5, 5, 5, 3, 1, 0, 0, 1, 1, 0])
        : look === "doze" ? 1 : 0
    readonly property int maskTurn: look === "soon" ? Math.sign(headX) : 0
    readonly property int eyeX: look === "soon" ? Math.sign(headX) : gazing ? gazePx(gazeX, 0.7, -1, 1) : 0
    readonly property int eyeY: gazing ? gazePx(gazeY, 0.7, -1, 1) : look === "drop" && beat < 3 ? 1 : 0

    // Reanimation: where each shard lies, [x, y] per frame: cranium left, cranium right, mask, jaw.
    readonly property var fall: [
        [[0, 0], [0, 0], [0, 0], [0, 0]],
        [[-1, 0], [1, 1], [0, 0], [0, 1]],
        [[-2, 2], [2, 3], [0, 2], [-1, 2]],
        [[-3, 5], [3, 7], [0, 5], [-2, 2]],
        [[-3, 9], [3, 12], [1, 8], [-3, 2]],
        [[-3, 12], [3, 14], [1, 9], [-3, 2]],
        [[-3, 11], [3, 14], [1, 9], [-3, 2]],
        [[-3, 12], [3, 14], [1, 9], [-3, 2]],
        [[-3, 12], [3, 13], [1, 9], [-3, 2]],
        [[-3, 10], [3, 12], [0, 7], [-2, 2]],
        [[-3, 7], [3, 9], [0, 4], [0, 1]],
        [[-2, 4], [3, 6], [0, 2], [0, 0]],
        [[-1, 1], [2, 2], [0, 0], [0, 0]],
        [[0, 0], [0, 0], [0, 0], [0, 0]]
    ]
    function shardX(index) {
        return look === "error" ? cue(fall)[index][0] : 0;
    }
    function shardY(index) {
        return look === "error" ? cue(fall)[index][1] : 0;
    }

    readonly property var metal: ({
        "O": "#1d2328", // outline, a step above the island's black
        "x": "#040607", // socket, nose, mouth slit
        "d": "#3a434b", // recess
        "s": "#5f6a74", // shaded steel
        "S": "#8e99a4", // steel
        "H": "#c4ccd3", // lit steel
        "W": "#eef3f5", // edge highlight
        "r": "#6b4a33"  // rust in the chipped corner
    })
    // The same metal under gauss light.
    readonly property var litMetal: ({
        "O": "#0f3a1e", "x": "#04140a", "d": "#14592c", "s": "#1c8a42",
        "S": "#2fc765", "H": "#7dffa5", "W": "#e2ffe9", "r": "#14592c"
    })
    readonly property var gauss: ({
        "e": "#12622c", "g": "#1cab46", "G": "#4dff83", "C": "#e2ffe9", "W": "#ffffff"
    })
    readonly property bool blasting: look === "timer" && beat >= 16 && beat <= 20
    readonly property var skullColors: blasting ? litMetal : metal

    readonly property var craniumLeft: [
        ".......OOOOOO",
        "......OHWHHdW",
        ".....OSHHHHdW",
        ".....OSHHHSdH",
        "....OsSHHHSdH",
        "....OsSHHSSdH",
        "....OdSHSSSdS",
        "....OdsSSSsdS",
        "...OHsdddssds"
    ]
    readonly property var craniumRight: [
        "OOOOOO.......",
        "WdSdrSO......",
        "WdSSdrOO.....",
        "HdSdSSSO.....",
        "HddSSSssO....",
        "HdssSSssO....",
        "SdsssSsdO....",
        "SdsssssdO....",
        "sdssdddsHO..."
    ]
    readonly property var mask: [
        "...OWWHHsdddssdddsHHWWO...",
        "...OSxHWWHHssssHHWWHxSO...",
        "...OsxxxxHWWHHWWHxxxxsO...",
        "...OSxxxxxxHHHHxxxxxxSO...",
        "...OHxxxxxxSHHSxxxxxxHO...",
        "....OHHxxxSHxxHSxxxHHO....",
        ".....OWHSSSxxxxSSSHWO.....",
        "......OSHHSxxxxSHHSO......"
    ]
    readonly property var jaw: [
        ".......OdSSSHHSSSdO.......",
        ".......OHxHxHHxHxHO.......",
        ".......OSxSxSSxSxSO.......",
        "........OxSxSSxSxO........",
        "........OSHHHHHHSO........",
        "........OdSSHHSSdO........",
        ".........OOOOOOOO........."
    ]

    // Power cables and collar; the spine shows only while the head is off it.
    PixelSprite {
        objectName: "warriorNeck"
        y: 16
        colors: Object.assign({ "v": art.powered || art.blasting ? art.gauss.G : art.metal.x }, art.metal)
        rows: [
            "...OO.....OddddO.....OO...",
            "..OSsO....OHSSsO....OsSO..",
            "..OdvO....OddddO....OvdO..",
            ".OSsO.....OHSSsO.....OsSO.",
            ".OdvO.OS..OddddO..SO.OvdO.",
            ".OSsO.Os..OHSSsO..sO.OsSO.",
            ".OdvO.OvOSOddddOSOvO.OvdO.",
            ".OSsOOSsOsOHSSsOsOsSOOsSO.",
            "OSHHSOdvOxOddddOxOvdOSHHSO",
            "OsSSSsOOOOOHSSsOOOOOsSSSsO"
        ]
    }

    Item {
        objectName: "warriorHead"
        x: art.headX
        y: art.headY

        PixelSprite {
            objectName: "warriorJaw"
            // The chin tucks behind the mask in a nod, and slips below the slot rather than out of it.
            readonly property int tuck: art.headY > 1 ? 1 : 0
            x: art.shardX(3)
            y: 17 - tuck + (art.look === "startle" ? 1 : art.shardY(3))
            colors: art.skullColors
            rows: art.jaw.slice(0, 26 - 17 + tuck - art.headY)
        }

        PixelSprite {
            objectName: "warriorCraniumLeft"
            x: art.shardX(0)
            y: art.shardY(0)
            colors: art.skullColors
            rows: art.craniumLeft
        }

        PixelSprite {
            objectName: "warriorCraniumRight"
            x: 13 + art.shardX(1)
            y: art.shardY(1)
            colors: art.skullColors
            rows: art.craniumRight
        }

        Item {
            objectName: "warriorMask"
            x: art.maskTurn + art.shardX(2)
            y: 9 + art.shardY(2)

            PixelSprite {
                colors: art.skullColors
                rows: art.mask
            }

            Repeater {
                model: [0, 1]
                PixelSprite {
                    required property int index
                    objectName: "companionEye" + index
                    // Left eye; the right one mirrors it. [first row, rows]
                    readonly property var shapes: ({
                        "gaze": [2, ["GG..", "gCCG", "..gg"]],
                        "blink": [3, ["gGGg"]],
                        "ember": [4, [".ee."]],
                        "dim": [2, ["gg..", "eggg", "..ee"]],
                        "wide": [2, ["GGG.", "GCCG", ".GCG"]],
                        "flash": [2, ["WWG.", "WWWW", ".GWW"]],
                        "narrow": [3, ["GCCG", "..gg"]],
                        "slit": [3, ["gCCG"]],
                        "pin": [3, [".GCg"]],
                        "dark": [2, []]
                    })
                    readonly property string shape: ({
                        "blink": "blink", "doze": "ember", "waiting": "wide", "music": "wide",
                        "startle": "flash", "jump": "flash",
                        "done": art.cue(["slit", "slit", "dim", "wide", "flash", "flash", "wide", "dim", "gaze"]),
                        "error": art.cue(["dim", "ember", "dark", "dark", "dark", "dark", "dark", "ember", "dark",
                            "ember", "ember", "ember", "dim", "dark", "dim", "flash"]),
                        "timer": art.beat < 4 ? "narrow" : art.beat < 10 ? "gaze" : art.beat < 16 ? "wide"
                            : art.beat < 21 ? "flash" : "dim",
                        "soon": art.cue(["wide", "wide", "wide", "wide", "wide", "wide", "wide", "wide",
                            "gaze", "narrow", "slit", "slit", "pin", "pin", "slit", "narrow"]),
                        "files": art.beat < 7 ? "gaze" : art.beat < 13 ? "wide" : art.beat < 15 ? "flash" : "wide",
                        "drop": art.beat < 4 ? "gaze" : art.beat < 8 ? "wide" : art.beat < 12 ? "flash" : "wide"
                    })[art.look] || "gaze"
                    visible: art.look !== "hover"
                    x: (index === 0 ? 6 : 16) + art.eyeX
                    y: shapes[shape][0] + art.eyeY
                    colors: art.gauss
                    rows: index === 0 ? shapes[shape][1] : shapes[shape][1].map(art.mirrored)
                }
            }

            PixelSprite {
                objectName: "hoverMark"
                visible: art.look === "hover"
                x: 5 + art.eyeX
                y: 1 + art.eyeY
                colors: art.gauss
                rows: [
                    "g..............g",
                    "GGGG........GGGG",
                    "GCCCGG....GGCCCG",
                    "gGCCCG....GCCCGg",
                    "..gGg......gGg.."
                ]
            }
        }

        // The fracture: black as it opens, gauss green as it welds shut.
        PixelSprite {
            objectName: "warriorFracture"
            visible: art.look === "error" && (art.beat === 1 || art.beat >= 14)
            x: 3
            colors: ({ "x": art.beat === 1 ? art.metal.x : art.beat === 14 ? art.gauss.C : art.beat === 15 ? art.gauss.G : art.gauss.e })
            rows: [
                "",
                "..........x",
                "..........x",
                ".........x",
                ".........x",
                "..........x",
                "..........xx",
                "..........x",
                ".........xx",
                ".xx.xxxxxx.xxxxxx.xx",
                "..........x",
                "..........x",
                ".........x",
                ".........x",
                "",
                "",
                "....xxxx....xxxx"
            ]
        }
    }

    // Files: the metal just behind the scan line still glows.
    Item {
        id: scan
        objectName: "warriorScan"
        visible: art.look === "files" && art.beat <= 13
        readonly property int line: 2 * art.beat - 2
        readonly property var skull: art.craniumLeft.map((row, y) => row + art.craniumRight[y]).concat(art.mask, art.jaw)

        PixelSprite {
            y: Math.max(0, scan.line - 4)
            colors: art.litMetal
            rows: scan.visible ? scan.skull.slice(y, scan.line) : []
        }
        PixelSprite {
            objectName: "warriorScanLine"
            y: scan.line
            colors: art.gauss
            rows: ["gGGGGGGCCCCCCCCCCCCGGGGGGg"]
        }
    }

    // Drop: the file loses a layer from the top each step; each layer flies to the eyes as two motes.
    Item {
        id: flaying
        objectName: "warriorFlaying"
        visible: art.look === "drop" && art.beat <= 11
        readonly property var page: [
            "PPPPPPPP..",
            "PPPPPPPPp.",
            "PllllPPPPp",
            "PPPPPPPPPP",
            "PllllllllP",
            "PPPPPPPPPP",
            "PlllllllPP",
            "PPPPPPPPPP",
            "PllllllPPP",
            "PPPPPPPPPP",
            "pppppppppp"
        ]
        readonly property int gone: Math.min(page.length, Math.max(0, Math.round((art.beat - 1) * 1.5)))

        PixelSprite {
            x: 8
            y: 15 + flaying.gone
            colors: ({ "P": "#e6efe9", "p": "#9db3a6", "l": "#5c7467" })
            rows: flaying.page.slice(flaying.gone)
        }
        PixelSprite {
            visible: flaying.gone > 0 && flaying.gone < flaying.page.length
            x: 8
            y: 14 + flaying.gone
            colors: art.gauss
            rows: art.beat % 2 ? ["GCgGCCGgCG"] : ["CGGCgGCGGC"]
        }
        Repeater {
            model: 14
            Rectangle {
                required property int index
                readonly property int peel: index >> 1
                readonly property bool toLeftEye: index % 2 === 0
                // 0 at the page, 3 in the eye.
                readonly property int flight: art.beat - 2 - peel
                readonly property int fromX: toLeftEye ? 8 + peel % 3 : 16 - peel % 3
                visible: flight >= 0 && flight <= 3
                x: Math.round(fromX + ((toLeftEye ? 7 : 17) - fromX) * flight / 3)
                y: Math.round((15 + peel * 1.5) + (12 - 15 - peel * 1.5) * flight / 3)
                width: 2
                height: flight < 2 ? 2 : 1
                color: flight < 2 ? art.gauss.G : art.gauss.C
                antialiasing: false
            }
        }
    }

    // Colours of the flayer with its first `charge` coils lit: digits are coil rims, letters cores.
    function flayerColors(charge) {
        const colors = Object.assign({}, metal, { "k": "#20262b", "O": "#0a0d0f" });
        for (let coil = 1; coil <= 5; coil++) {
            colors[coil] = charge >= coil ? gauss.G : "#0d3a1c";
            colors["abcef"[coil - 1]] = charge >= coil ? gauss.C : gauss.e;
        }
        return colors;
    }
    function mirrored(row) {
        return row.split("").reverse().join("");
    }

    // Timer: the flayer upright, muzzle up, axe blade to the side.
    PixelSprite {
        id: raised
        objectName: "warriorFlayerRaised"
        visible: art.look === "timer" && art.beat < 24
        readonly property int charge: art.beat > 20 ? 0 : Math.max(0, Math.min(5, (art.beat >> 1) - 1))
        x: 8
        y: art.cue([20, 14, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 7, 10, 11, 10, 10, 9, 9, 13, 19])
        colors: art.flayerColors(charge)
        rows: [
            "..WO..OW....",
            "..HkOOkH....",
            ".Ok5ff5kO...",
            ".Ok5ff5kWO..",
            ".OSkSSkSHWO.",
            ".Ok4ee4kSHO.",
            ".Ok4ee4kOSO.",
            ".OSkSSkSOO..",
            ".Ok3cc3kO...",
            ".Ok3cc3kO...",
            ".OSkSSkSO...",
            ".Ok2bb2kO...",
            ".Ok2bb2kO...",
            ".OSkSSkSO...",
            ".Ok1aa1kO...",
            "OSk1aa1kSO..",
            "OSkkkkkkSO..",
            "OkSSSSSSkO..",
            "OkkkkkkkkO.."
        ].slice(0, 26 - y)
    }
    PixelSprite {
        objectName: "warriorBlast"
        visible: art.look === "timer" && art.beat >= 15 && art.beat <= 20
        x: 5
        colors: art.gauss
        readonly property var flames: [
            ["", "", "", "", "", "......GCCG", ".....GCWWCG", "......GCCG"],
            [
                "g..GCCWWWWCCG..g", ".g.GCCWWWWCCG.g.", "...GCCWWWWCCG...", "G..GCCWWWWCCG..G", ".G.GCCWWWWCCG.G.",
                "...GCCWWWWCCG...", "g.GCCCWWWWCCCG.g", ".GGCCWWWWWWCCGG.", "GCCCWWWWWWWWCCCG", ".GGCCWWWWWWCCGG.", "....GGCWWCGG...."
            ],
            [
                "..GCCWWWWWWCCG..", "g.GCCWWWWWWCCG.g", "..GCCWWWWWWCCG..", ".GGCCWWWWWWCCGG.", "..GCCWWWWWWCCG..",
                "g.GCCWWWWWWCCG.g", "..GCCWWWWWWCCG..", "GGCCWWWWWWWWCCGG", "CCCWWWWWWWWWWCCC", "GGCCWWWWWWWWCCGG", "..GGCCWWWWCCGG..", "....GGCWWCGG...."
            ],
            [
                "...GCCWWWWCCG...", ".g.GCCWWWWCCG.g.", "...GCCWWWWCCG...", "...GCCWWWWCCG...", "g..GCCWWWWCCG..g",
                "...GCCWWWWCCG...", "..GCCCWWWWCCCG..", ".GCCWWWWWWWWCCG.", ".GGCCWWWWWWCCGG.", "...GGCWWWWCGG...", ".....GCWWCG....."
            ],
            [
                "....GCCWWCCG....", "....GCCWWCCG....", "....GCCWWCCG....", "....GCCWWCCG....", "....GCCWWCCG....",
                "....GCCWWCCG....", "...GCCWWWWCCG...", "...GGCWWWWCGG...", ".....GCWWCG.....", "......GCCG......"
            ],
            [
                "......gGGg......", ".......GG.......", "......gGGg......", ".......GG.......", "......gGGg......",
                "......GCCG......", ".....gGCCGg.....", "......gGGg......", ".......gg......."
            ]
        ]
        rows: flames[art.beat - 15] || []
    }

    // Habit: the flayer levelled at the pointer.
    PixelSprite {
        id: levelled
        objectName: "warriorFlayer"
        visible: art.look === "gaze" && art.habitFrame > 0
        readonly property bool facesLeft: art.habitDirection < 0
        readonly property int recoil: art.habitFrame === 5 ? 0 : 1
        readonly property var side: [
            "..OOOOOOOOOO.....",
            ".OSkkSkkSkkSOO...",
            "OSkk11k22k33kkSO.",
            "OSkkaakbbkcckxHWO",
            ".OkkSkkSkkSkkSSO.",
            "..OOkOOOOHOOWO...",
            "....SO..OHHWWO...",
            "....OO...OOOO...."
        ]
        x: facesLeft ? 9 - recoil : recoil
        y: art.habitFrame === 1 || art.habitFrame === 8 ? 22 : 17
        colors: art.flayerColors([0, 0, 1, 3, 3, 3, 3, 1, 0][art.habitFrame])
        rows: (facesLeft ? side.map(art.mirrored) : side).slice(0, 26 - y)
    }
    PixelSprite {
        objectName: "warriorBeam"
        visible: art.firing
        readonly property var bolts: [
            ["..C......", "gCWC.....", "gCWC.....", "..C......"],
            [".G.C.....", "CWWWWCCCG", "CWWWWCCCG", ".G.C....."],
            ["......g..", "..GCCCWCG", "..gGGCCGg", "....g...."]
        ]
        x: levelled.facesLeft ? 0 : 17
        y: 18
        colors: art.gauss
        rows: !art.firing ? [] : levelled.facesLeft ? bolts[art.habitFrame - 4].map(art.mirrored) : bolts[art.habitFrame - 4]
    }
}
