import QtQuick

// Drizzle, Monolith's own raincloud: a lopsided violet cloud with heavy lids who is always
// raining a little. The cloud holds still; his eyes and mouth slide over it toward the pointer.
//
// Rain falls on the notch's shared clock and rests when the pointer is parked. Hover: the rain
// stops, the sun peeks out behind him and he manages a smile. Habit: a long sigh that puffs
// mist out on the pointer's side. The desktop events are weather, drawn from `actFrame`.
HabitCharacter {
    id: art
    gazeScale: 1
    habitFrames: 6
    readonly property bool actsEvents: true

    property int habitDirection: 1
    onHabitStarted: habitDirection = gazeX < 0 ? -1 : 1

    readonly property string act: face && face.eventOf(face.reaction) ? face.reaction : ""
    readonly property int actFrame: act ? face.reactionFrame : 0
    readonly property bool startled: !!face && face.startled
    readonly property bool jumping: !!face && face.reaction === "jump"
    readonly property bool grooving: !!face && face.bobbing && face.bobPx > 0
    readonly property real open: face ? face.blink * face.lid : 1

    readonly property bool raining: act === "" && !happy
    readonly property bool clockWanted: raining && !!face && face.attended && face.visible && face.motion && !face.sleepy && !face.settled && !face.frozen
    readonly property int rainStep: clockWanted ? face.frame % 6 : 0

    // The value of the last [firstFrame, value] pair that has begun; `rest` before the first.
    function at(steps, rest) {
        let value = rest;
        for (const s of steps) {
            if (actFrame < s[0]) break;
            value = s[1];
        }
        return value;
    }

    readonly property string eyes: {
        switch (act) {
        case "done": return at([[1, "wide"], [4, "open"], [8, "happy"]], "open");
        case "error": return at([[1, "squeezed"], [4, "wide"], [6, "squeezed"], [8, "wide"], [10, "half"], [15, "open"]], "open");
        case "timer": return at([[1, "squeezed"], [7, "wide"], [18, "half"], [21, "happy"]], "open");
        case "soon": return at([[1, "wide"], [3, "squeezed"], [13, "half"], [15, "open"]], "open");
        case "files": return at([[1, "wide"], [4, "open"], [11, "happy"], [15, "open"]], "open");
        case "drop": return at([[1, "wide"], [4, "squeezed"], [6, "open"], [9, "happy"]], "open");
        }
        if (startled) return "wide";
        if (happy || jumping || grooving) return "happy";
        if (asleep) return "half";
        return open < 0.3 ? "shut" : open < 0.7 ? "half" : "open";
    }
    readonly property string mouth: {
        switch (act) {
        case "done": return at([[1, "small"], [8, "smile"]], "frown");
        case "error": return at([[1, "frown"], [4, "small"], [6, "frown"], [8, "small"], [10, "wobble"]], "frown");
        case "timer": return at([[1, "wobble"], [7, "small"], [18, "frown"], [21, "smile"]], "frown");
        case "soon": return at([[1, "small"], [3, "wobble"], [13, "frown"]], "frown");
        case "files": return at([[1, "small"], [11, "smile"], [15, "frown"]], "frown");
        case "drop": return at([[1, "small"], [4, "wobble"], [9, "smile"]], "frown");
        }
        if (startled || habitFrame > 1) return "small";
        if (happy || jumping || grooving) return "smile";
        return asleep ? "small" : mood === "waiting" ? "wobble" : "frown";
    }

    // Whole-pixel gaze. An act looks at its own weather.
    readonly property int lookX: act === "" ? gazePx(gazeX, 0.8, -2, 2) : act === "soon" && actFrame < 13 ? 1 : 0
    readonly property int lookY: {
        if (act === "") return gazePx(gazeY, 0.7, -1, 1);
        return act === "drop" ? (actFrame < 4 ? -1 : 0) : act === "timer" || act === "files" || act === "done" ? 1 : 0;
    }

    readonly property int cloudX: {
        switch (act) {
        case "error": return at([[1, -1], [2, 1], [3, 0], [4, 1], [5, -1], [6, 0], [8, -1], [9, 1], [10, 0]], 0);
        case "timer": return actFrame < 7 ? (actFrame % 2 ? -1 : 1) : 0;
        // Buffeted by each gust, but always whole inside the slot.
        case "soon": return actFrame > 2 && actFrame < 13 && actFrame % 4 > 1 ? 1 : 0;
        }
        return 0;
    }
    readonly property int cloudY: {
        switch (act) {
        case "timer": return at([[7, -1], [18, 0]], 0);
        case "drop": return at([[1, 4], [4, 6], [6, 2], [8, 0]], 0);
        }
        return asleep || (habitFrame > 1 && habitFrame < 6) ? 1 : 0;
    }

    readonly property var plain: ({
        "K": "#1d1a33", "H": "#c9c6ea", "L": "#a19dcd", "M": "#7d78ae", "D": "#5b568a", "B": "#4a4578",
        "E": "#15122a", "W": "#ffffff", "P": "#d58fb4"
    })
    readonly property var stormy: Object.assign({}, plain, { "K": "#2b2838", "H": "#6d6a82", "L": "#565369", "M": "#434054", "D": "#312e40", "B": "#25222f", "E": "#0d0b14" })
    readonly property var lit: Object.assign({}, plain, { "H": "#ffffff", "L": "#f3f0ff", "M": "#cdc8ee", "D": "#9a94c6" })
    readonly property bool struck: act === "error" && ((actFrame >= 4 && actFrame < 6) || (actFrame >= 8 && actFrame < 10))
    readonly property var skin: struck ? lit : (act === "error" && actFrame < 14) || (act === "timer" && actFrame < 18) ? stormy : plain
    readonly property var water: ({ "C": "#8be0e6", "c": "#4aa3bd", "d": "#2f7896", "W": "#e9fbfd" })

    Item {
        width: 26
        height: 26
        clip: true

        // Hover: the sun peeks out behind his shoulder.
        PixelSprite {
            objectName: "hoverMark"
            visible: art.happy && art.act === ""
            x: 17
            colors: ({ "S": "#ffd45e", "s": "#f2a53a" })
            rows: ["...S....", ".S...S..", "...SS...", "..SSSS.S", ".SSSSSS.", "sSSSSSS.", "sSSSSSSS"]
        }

        // drop: the file lands on his head and sinks in.
        PixelSprite {
            objectName: "drizzleFile"
            visible: art.act === "drop" && art.actFrame < 6
            x: 9
            y: [0, -5, -3, -1, 3, 7][art.actFrame] ?? 0
            colors: ({ "F": "#eef4fa", "f": "#9fb4c8", "K": "#2a3440" })
            rows: ["KKKKKK..", "KFFFFKK.", "KFFFFFFK", "KFffffFK", "KFFFFFFK", "KFffffFK", "KFFFFFFK", "KKKKKKKK"]
        }

        // Drizzle: four drops that fall forever on the shared clock.
        Repeater {
            model: [[5, 0], [10, 3], [15, 1], [20, 4]]
            PixelSprite {
                required property var modelData
                required property int index
                objectName: "drizzleDrop" + index
                visible: art.raining
                x: modelData[0]
                y: 18 + (art.rainStep + modelData[1]) % 6
                colors: art.water
                rows: ["c", "C"]
            }
        }

        // timer: a cloudburst. The rain comes down in sheets and the slot floods to his chin.
        PixelSprite {
            objectName: "drizzleBurst"
            visible: art.act === "timer" && art.actFrame < 18
            y: 17
            colors: art.water
            rows: {
                const sheet = ["..C..c..C..C..c..C..c..C..", "..C..C..c..C..C..c..C..C..", "c.c..C..C.....C..C..C..c..", "C....c..C..c..c..C.....C..", "C.c.....c..C.....c..c..C.c", "..C..c.....C..c.....C....C"];
                return Array.from({ length: 9 }, (_, y) => sheet[(y + 6 - art.actFrame % 6) % 6]);
            }
        }

        Item {
            objectName: "drizzleCloud"
            x: art.cloudX
            y: art.cloudY
            width: 26
            height: 26

            PixelSprite {
                colors: art.skin
                rows: [
                    "",
                    ".........KKKKKKK..........",
                    "........KHHHHHLLK.........",
                    ".......KHHHHLLLLLK........",
                    "......KHHHLLLLLLLLK.......",
                    "......KHHLLLLLLLLLKKKK....",
                    "....KKHHLLLLLLLLLLHHLLK...",
                    "...KHHHLLLLLLLLLLLHHLLLK..",
                    "..KHHLLLLLLLLLLLLLLLLLMMK.",
                    ".KLLLLLLLLLLLLLLLLLLMMMMK.",
                    ".KLLLLLLLLLLLLLLLLMMMMMMMK",
                    ".KLLLLLLLLLLLLMMMMMMMMMMMK",
                    ".KLLLLMMMMMMMMMMMMMMMMMMMK",
                    ".KMMMMMMMMMMMMMMMMMMMMMMK.",
                    ".KDMMDDDMMDDDMMDDDMMDDDMK.",
                    "..KDDDDDDDDDDDDDDDDDDDDK..",
                    "...KDDDDDDDDDDDDDDDDDDK...",
                    "....KKKKKKKKKKKKKKKKKK...."
                ]
            }

            // Eyes: lids that sag outward, so he looks sorry rather than cross.
            Repeater {
                model: 2
                PixelSprite {
                    required property int index
                    objectName: "companionEye" + index
                    x: (index ? 14 : 6) + art.lookX
                    y: 7 + art.lookY
                    colors: art.skin
                    readonly property var looks: ({
                        open: ["..BB", "BBEE", "EEWE", "EEEE", ".EE."],
                        half: ["", "..BB", "BBBB", "EEEE", ".EE."],
                        shut: ["", "", "", "EEEE", "B..B"],
                        wide: [".EE.", "EWWE", "EWWE", "EEEE", ".EE."],
                        happy: ["", ".EE.", "E..E", "E..E"],
                        squeezed: ["", "EE..", "..EE", "EE.."]
                    })
                    rows: index ? looks[art.eyes].map(r => r.split("").reverse().join("")) : looks[art.eyes]
                }
            }
            PixelSprite {
                visible: art.eyes === "happy"
                x: 4 + art.lookX
                y: 12 + art.lookY
                colors: art.skin
                rows: ["PP............PP"]
            }
            PixelSprite {
                objectName: "drizzleMouth"
                x: 10 + art.lookX
                y: 13
                colors: art.skin
                rows: ({
                    frown: [".EEE.", "E...E"],
                    small: [".EE..", ".EE.."],
                    wobble: [".E.E.", "E.E.E"],
                    smile: ["E...E", ".EEE."]
                })[art.mouth]
            }
        }

        // Habit: mist sighed out on the pointer's side.
        PixelSprite {
            objectName: "drizzleSigh"
            readonly property int puff: art.act === "" ? art.habitFrame - 2 : 0
            visible: puff > 0
            x: art.habitDirection > 0 ? 16 + puff : 10 - puff - implicitWidth + 1
            y: 19 + (puff > 2 ? 1 : 0)
            colors: ({ "m": "#e4e6f4", "n": "#8f93b0" })
            rows: puff < 2 ? [".m", "mm"] : puff < 4 ? [".mm.", "mmmm", ".nn."] : [".n.n", "n.n."]
        }

        // done: the rain clears and a rainbow is painted across under him.
        PixelSprite {
            objectName: "drizzleRainbow"
            visible: art.act === "done" && art.actFrame >= 4
            y: 19
            colors: art.actFrame < 15 ? ({ "R": "#f0686c", "Y": "#ffd45e", "G": "#69c98a", "V": "#7aa2f0" })
                : ({ "R": "#7a393d", "Y": "#806b34", "G": "#386647", "V": "#405378" })
            rows: [
                "....RRRRRRRRRRRRRRRRRR....",
                "..RRYYYYYYYYYYYYYYYYYYRR..",
                ".RYYGGGGGGGGGGGGGGGGGGYYR.",
                "RYGGVVVVVVVVVVVVVVVVVVGGYR",
                "RYGVV................VVGYR",
                "RYGV..................VGYR",
                "RYGV..................VGYR"
            ].map(r => r.slice(0, Math.max(0, (art.actFrame - 3) * 5)))
        }

        // error: he shorts out, twice, on alternate sides.
        PixelSprite {
            objectName: "drizzleBolt"
            visible: art.struck
            x: art.actFrame < 6 ? 5 : 15
            y: 17
            colors: ({ "Y": "#ffd45e", "W": "#fffbe0" })
            rows: ["...WWY", "..WWY.", ".WWYY.", "WWWWWY", "..WWY.", ".WWY..", ".WY...", "WY....", "Y....."]
        }

        // timer: the flood, over everything.
        PixelSprite {
            objectName: "drizzleFlood"
            readonly property int level: art.act === "timer" ? art.at([[6, 1], [7, 2], [8, 4], [9, 5], [10, 7], [11, 8], [12, 10], [13, 11], [17, 10], [18, 7], [19, 5], [20, 3], [21, 1], [22, 0]], 0) : 0
            visible: level > 0
            y: 26 - level
            colors: art.water
            rows: Array.from({ length: level }, (_, y) => y === 0 ? (art.actFrame % 2 ? "WWCCCWWWCCCCWWWCCCWWWCCCCW" : "CCWWWCCCCWWWCCCWWWCCCCWWWC")
                : (y < 3 ? "c" : "d").repeat(26))
        }

        // soon: a rising wind, with the rain driven sideways.
        PixelSprite {
            objectName: "drizzleWind"
            visible: art.act === "soon" && art.actFrame < 14
            colors: Object.assign({ "g": "#dfe6f2", "h": "#76809a" }, art.water)
            rows: {
                const gust = art.actFrame % 2 ? ["hggggg", "", "", "hggg", "", "", "", "", "", "", "hgg"] : ["..hgggggg", "", "", ".hggggg", "", "", "", "", "", "", ".hgggg"];
                const rain = [["c....c....c....c", ".C....C....C....C", "..C....C....C....C"], ["...c....c....c....c", "....C....C....C....C", ".....C....C....C....C"]][art.actFrame % 2];
                return [...gust, ...Array(8).fill(""), ...rain, "", ...rain.map(r => "..." + r)];
            }
        }

        // files: the rain turns to snow and settles into a drift.
        Item {
            objectName: "drizzleSnow"
            visible: art.act === "files"
            width: 26
            height: 26
            Repeater {
                model: [[4, 0], [9, 4], [13, 2], [18, 5], [22, 1]]
                PixelSprite {
                    required property var modelData
                    visible: art.actFrame < 13
                    x: modelData[0] + ((art.actFrame >> 1) + modelData[1]) % 2
                    y: 18 + (art.actFrame + modelData[1]) % 6
                    colors: ({ "W": "#ffffff", "w": "#b9cfe6" })
                    rows: modelData[1] % 2 ? ["W"] : ["Ww", "wW"]
                }
            }
            PixelSprite {
                objectName: "drizzleDrift"
                readonly property int depth: art.act === "files" ? art.at([[4, 1], [7, 2], [10, 3], [15, 2], [16, 1]], 0) : 0
                y: 26 - depth
                colors: ({ "W": "#ffffff", "w": "#b9cfe6" })
                rows: ["......WWWWW.....WWWW......", "..WWWWWWWWWWW.WWWWWWWWWW..", "WWWWwwWWWWWWWWWWWwwWWWWWWW"].slice(3 - depth)
            }
        }

        // drop: what is left of the file rains out as confetti.
        Repeater {
            model: [[5, 0, "F"], [8, 2, "c"], [11, 1, "f"], [14, 3, "F"], [17, 0, "c"], [20, 2, "f"]]
            PixelSprite {
                required property var modelData
                readonly property int fall: art.act === "drop" ? art.actFrame - 6 - modelData[1] : -1
                visible: fall >= 0 && fall < 4
                x: modelData[0]
                y: 18 + fall * 2
                colors: ({ "F": "#eef4fa", "f": "#9fb4c8", "c": "#8be0e6" })
                rows: [modelData[2].repeat(2), modelData[2]]
            }
        }
    }
}
