import QtQuick

// A Necron Overlord (Warhammer 40,000): a long steel death mask under the crescent crest of
// his dynasty, gold and teal around a green jewel, above a high gold collar. The cold light
// in his sockets follows the pointer.
//
// Hover: the sockets blaze and light his cheekbones. Habit: a resurrection orb rises from
// behind the collar on the pointer's side and sinks again. Dozing (stasis): the head sinks,
// the jewel goes dark and an ember is left in each socket. Waiting: the lids lower and the
// sign on his brow lights up. The desktop events are a king's answers, drawn from `actFrame`.
HabitCharacter {
    id: art
    gazeScale: 1
    habitFrames: 6
    readonly property bool actsEvents: true

    property int habitDirection: 1
    onHabitStarted: habitDirection = gazeX < 0 ? -1 : 1
    readonly property int orbiting: act === "" && !happy ? habitFrame : 0

    readonly property string act: face && face.eventOf(face.reaction) ? face.reaction : ""
    readonly property int actFrame: act ? face.reactionFrame : 0
    readonly property bool startled: !!face && face.startled
    readonly property bool jumping: !!face && face.reaction === "jump"
    readonly property bool grooving: !!face && face.bobbing && face.bobPx > 0
    readonly property real open: face ? face.blink * face.lid : 1

    // The value of the last [firstFrame, value] pair that has begun; `rest` before the first.
    function at(steps, rest) {
        let value = rest;
        for (const s of steps) {
            if (actFrame < s[0]) break;
            value = s[1];
        }
        return value;
    }
    // Left half to whole; the light falls from the left, so the right half is a tone darker.
    function both(half) {
        const shade = { "H": "S", "S": "s", "s": "d", "Y": "G", "G": "g", "T": "t" };
        return half.map(r => r + r.split("").reverse().map(c => shade[c] ?? c).join(""));
    }
    // Slot-sized rows with one pixel per [x, y, colour letter].
    function plot(points) {
        const out = Array.from({ length: 26 }, () => Array(26).fill("."));
        for (const p of points)
            if (p[0] >= 0 && p[0] < 26 && p[1] >= 0 && p[1] < 26) out[p[1]][p[0]] = p[2];
        return out.map(r => r.join(""));
    }

    readonly property string eyes: {
        switch (act) {
        case "done": return at([[1, "open"], [3, "half"], [6, "slit"], [11, "half"], [15, "open"]], "open");
        case "error": return at([[1, "wide"], [2, "blaze"], [13, "half"], [15, "open"]], "open");
        case "timer": return at([[1, "half"], [5, "open"], [9, "wide"], [13, "blaze"], [22, "half"], [24, "open"]], "open");
        case "soon": return at([[1, "open"], [5, "half"], [13, "slit"], [14, "open"]], "open");
        case "files": return at([[1, "open"], [10, "slit"], [12, "half"], [16, "open"]], "open");
        case "drop": return at([[1, "open"], [4, "blaze"], [6, "half"], [11, "slit"], [12, "half"]], "open");
        }
        if (startled) return "wide";
        if (happy) return "blaze";
        if (asleep) return "ember";
        if (open < 0.6) return "slit";
        return mood === "waiting" || grooving ? "half" : "open";
    }

    // Whole-pixel gaze. An act looks at its own business.
    readonly property int lookX: {
        switch (act) {
        case "": return orbiting > 1 && orbiting < 6 ? habitDirection : gazePx(gazeX, 0.6, -1, 1);
        case "soon": return actFrame < 14 ? 1 : 0;
        case "drop": return actFrame < 12 ? 1 : 0;
        }
        return 0;
    }
    readonly property int lookY: {
        switch (act) {
        case "": return jumping ? -1 : gazePx(gazeY, 0.7, -1, 1);
        case "timer": return actFrame < 8 ? 1 : 0;
        case "files": return actFrame < 14 ? 1 : 0;
        case "drop": return at([[1, -1], [3, 0], [8, 1], [12, 0]], 0);
        }
        return 0;
    }
    readonly property int headX: {
        switch (act) {
        case "error": return at([[1, 1], [2, -1], [3, 0]], 0);
        case "soon": return at([[2, -1], [3, -2], [14, -1], [15, 0]], 0);
        case "drop": return at([[1, -1], [2, -2], [11, -1], [12, 0]], 0);
        }
        return 0;
    }
    readonly property int headY: {
        switch (act) {
        case "done": return at([[1, -1], [3, 0], [5, 1], [6, 2], [7, 3], [11, 2], [13, 1], [15, 0]], 0);
        case "files": return at([[10, 1], [12, 0]], 0);
        }
        return asleep ? 1 : 0;
    }

    readonly property var plain: ({
        "O": "#20262c", "Y": "#ffe38a", "G": "#dca63a", "g": "#8f6320", "T": "#25aa9c", "t": "#136a66",
        "H": "#eef3f0", "S": "#aeb8b8", "s": "#738084", "d": "#454f55", "x": "#07130d"
    })
    readonly property var gloom: Object.assign({}, plain, { "Y": "#7d6a3c", "G": "#5a4520", "g": "#3a2b16", "T": "#1a4a48", "t": "#123332" })
    readonly property var shadow: ({
        "O": "#04140a", "Y": "#0f4a26", "G": "#0b371c", "g": "#082814", "T": "#0b371c", "t": "#082814",
        "H": "#17663a", "S": "#0f4a26", "s": "#0b371c", "d": "#082814", "x": "#020a05"
    })
    readonly property var lit: ({
        "O": "#10301c", "Y": "#f2ffc9", "G": "#a5d95a", "g": "#4f8a30", "T": "#46e0a0", "t": "#1c8f63",
        "H": "#f4fff6", "S": "#a9f0bc", "s": "#5dba7a", "d": "#2b6b41", "x": "#052212"
    })
    readonly property var skin: act !== "timer" ? plain : at([[13, shadow], [18, lit], [22, plain]], plain)
    readonly property var crest: act === "error" && actFrame > 1 && actFrame < 15 ? gloom : skin
    readonly property var glow: ({ "W": "#e4ffe6", "E": "#35f06a", "e": "#138a3e", "f": "#0c5a2a" })
    readonly property var ember: ({ "W": "#138a3e", "E": "#0c5a2a", "e": "#0c5a2a" })

    // The resurrection orb and the light it throws: a disc of radius `r` around (13, 16) in
    // 3 px steps, hollow inside `hole`.
    function rings(r, hole) {
        const steps = "eEWEeE";
        return Array.from({ length: 26 }, (_, y) => Array.from({ length: 26 }, (_, x) => {
            const d = Math.hypot(x - 12.5, y - 15.5);
            return d > r || d < hole ? "." : steps[Math.floor((r - d) / 3) % 6];
        }).join(""));
    }

    Item {
        width: 26
        height: 26
        clip: true

        // timer: once the light has filled the slot he stands dark in front of it.
        PixelSprite {
            objectName: "overlordRings"
            readonly property real reach: art.act === "timer" ? art.at([[8, 7], [9, 10], [10, 13], [11, 16], [12, 20], [14, 23], [16, 26], [18, 29], [22, 0]], 0) : 0
            visible: reach > 0
            z: art.actFrame < 13 ? 1 : 0
            colors: art.glow
            rows: reach > 0 ? art.rings(reach, art.at([[16, 9], [17, 12], [18, 15], [19, 18], [20, 21], [21, 23]], 0)) : []
        }

        // Habit: the orb, from behind the collar on the pointer's side.
        PixelSprite {
            objectName: "overlordOrb"
            visible: art.orbiting > 0
            x: art.habitDirection > 0 ? 21 : 0
            y: [0, 17, 14, 12, 12, 14, 17][art.orbiting]
            colors: art.glow
            rows: [".eEe.", "eEWEe", "EWWEe", "eEEEe", ".eee."]
        }

        Item {
            objectName: "overlordHead"
            x: art.headX
            y: art.headY
            width: 26
            height: 26

            PixelSprite {
                objectName: "overlordSkull"
                y: 11
                colors: art.skin
                rows: art.both([
                    "..........OHS",
                    "....OOOOOHSSS",
                    "....OSSHSSSSS",
                    "....OSddddSSS",
                    "....OSxxxdddS",
                    "....OSxxxxxdS",
                    "....OSxxxxxdS",
                    "....OOdxxxxsS",
                    ".....OSsdssSx",
                    "......OSssSdx",
                    ".......OsSSSs",
                    ".......OSxSxS",
                    "........OsSsS",
                    ".........Odss"
                ])
            }
            PixelSprite {
                objectName: "overlordCrest"
                colors: art.crest
                rows: art.both([
                    ".....OOO.....",
                    "....OYGO.OOOO",
                    "...OYGO.OOYYG",
                    "..OYGgO.OYGtt",
                    "..OYTgO.OYtxx",
                    ".OYGTgO.OGtxx",
                    ".OYGTgOOOOGtt",
                    "OYGTTgGOOOOGG",
                    "OYGTTtGGOOGOY",
                    "OYYGTTtGGGYGG",
                    ".OOYGGttTGYGO",
                    "..OOOYGGGGO.G",
                    "............G",
                    "............G"
                ])
            }
            PixelSprite {
                objectName: "overlordJewel"
                x: 11
                y: 4
                readonly property bool bright: art.act === "" ? art.happy || art.jumping || art.grooving || art.startled : (art.act === "done" && art.actFrame > 6 && art.actFrame < 11)
                colors: art.asleep || art.crest === art.gloom ? art.ember : art.glow
                rows: bright ? ["WWWE", "WWEE"] : ["EWEE", "EEEe"]
            }
            // Waiting: the sign on his brow.
            PixelSprite {
                objectName: "overlordSign"
                visible: art.act === "" && art.mood === "waiting"
                x: 11
                y: 11
                colors: art.glow
                rows: [".EE.", "EWWE", ".EE."]
            }

            // Light in the sockets, slanting down toward the nose.
            Repeater {
                model: 2
                PixelSprite {
                    required property int index
                    readonly property var look: ({
                        open: [7, 16, ["EW.", "eEE"]],
                        half: [7, 17, ["EWE"]],
                        slit: [7, 17, ["eee"]],
                        ember: [8, 18, ["ff"]],
                        wide: [6, 15, ["EEE.", "EWWE", "EWWE", ".EEE"]],
                        blaze: [6, 15, ["EEE..", "WWWEE", "EWWWE", ".EEEE"]]
                    })[art.eyes]
                    readonly property int shift: art.eyes === "blaze" || art.eyes === "ember" ? 0 : art.eyes === "wide" ? Math.max(0, art.lookX * (index ? -1 : 1)) * (index ? -1 : 1) : art.lookX
                    objectName: "companionEye" + index
                    x: (index ? 26 - look[0] - implicitWidth : look[0]) + shift
                    y: look[1] + (art.eyes === "open" ? art.lookY : 0)
                    colors: art.glow
                    rows: index ? look[2].map(r => r.split("").reverse().join("")) : look[2]
                }
            }
            // The blaze lights the bone around it.
            PixelSprite {
                objectName: "hoverMark"
                visible: art.eyes === "blaze"
                x: 5
                y: 14
                colors: art.glow
                rows: [".eeee......eeee.", "e..............e", "e..............e", "e..............e", ".e............e.", "..eee......eee.."]
            }

            // error: green lightning crawls along the crest from horn to horn.
            PixelSprite {
                objectName: "overlordLightning"
                readonly property var half: [[6, 0], [6, 1], [5, 1], [4, 2], [5, 3], [4, 4], [3, 4], [2, 5], [3, 6], [4, 6], [3, 7], [2, 8], [3, 9], [4, 9], [5, 8], [6, 9], [7, 10], [8, 9], [9, 8], [10, 9], [11, 10], [12, 9]]
                readonly property var path: half.concat(half.slice().reverse().map(p => [25 - p[0], p[1]]))
                readonly property int head: art.act === "error" ? (art.actFrame - 2) * 5 : 0
                visible: head > 0 && head < path.length + 14
                colors: art.glow
                rows: visible ? art.plot(path.slice(Math.max(0, head - 14), head)
                    .reduce((out, p, i) => out.concat([[p[0] - 1, p[1], "E"], [p[0] + 1, p[1], "E"], [p[0], p[1] + (i % 2 ? 1 : -1), "E"]]), [])
                    .concat(path.slice(Math.max(0, head - 12), head).map(p => [p[0], p[1], "W"]))) : []
            }
        }

        PixelSprite {
            objectName: "overlordCollar"
            y: 19
            colors: art.skin
            rows: art.both([
                "OOO..........",
                "OYYOO........",
                "OGGYGOO......",
                "OggGYGOO.....",
                "OdsgGYGOO....",
                "OSsdgGGYOO...",
                "OOSsdggGGYYOO"
            ])
        }

        // timer: the orb rises before him and swells.
        PixelSprite {
            objectName: "overlordResurrection"
            readonly property int size: art.act === "timer" ? art.at([[1, 1], [4, 2], [6, 3], [8, 0]], 0) : 0
            visible: size > 0
            x: 13 - implicitWidth / 2
            y: art.at([[1, 22], [2, 20], [3, 18], [4, 16], [5, 14], [6, 11]], 0)
            colors: art.glow
            rows: size === 1 ? [".eEEe.", "eEWWEe", "EWWWEE", "EWWEEe", "eEEEee", ".eeee."]
                : size === 2 ? ["..eEEe..", ".EEWWEE.", "eEWWWWEe", "EWWWWEEE", "EWWWEEEe", "eEEEEEee", ".eEEeee.", "..eeee.."]
                : ["...eEEEEe...", "..EEWWWWEE..", ".EEWWWWWWEE.", "eEWWWWWWWEEe", "EWWWWWWWEEEE", "EWWWWWWEEEEE", "EWWWWWEEEEEe", "EEWWWEEEEEEe", "eEEEEEEEEEee", ".EEEEEEEeee.", "..eEEEeeee..", "...eeeeee..."]
        }

        // soon: the warscythe slides in beside his face and light climbs its edge.
        Item {
            objectName: "overlordScythe"
            visible: art.act === "soon" && art.actFrame < 16
            x: art.at([[1, 23], [2, 19], [3, 16], [14, 19], [15, 23]], 26)
            y: 1

            PixelSprite {
                id: blade
                colors: Object.assign({}, art.plain, art.glow)
                rows: [
                    ".....OSO...",
                    "....OESO...",
                    "...OEeSO...",
                    "..OEeSSO...",
                    "..OEeSSsO..",
                    ".OEeHSSsO..",
                    ".OEeHSSsdO.",
                    "OEeHSSSsdO.",
                    "OEeHSSssdOO",
                    "OEeHSSssdGO",
                    "OEeHSSsddGY",
                    "OEeSSSsdOGY",
                    "OEeSSSsdOGY",
                    "OEeSSssdOGY",
                    "OEeSSssddGY",
                    "OEeSSssdOGO",
                    ".OEeSssdOO.",
                    ".OEeSSsdO..",
                    "..OEeSsdO..",
                    "..OEeSsO...",
                    "...OEeSO...",
                    "....OEeO...",
                    ".....OEO...",
                    "......O...."
                ]
            }
            PixelSprite {
                objectName: "overlordGlint"
                readonly property int climb: art.actFrame > 3 && art.actFrame < 14 ? (art.actFrame - 3) * 3 : 0
                visible: climb > 0
                colors: art.glow
                rows: blade.rows.map((r, y) => {
                    const edge = r.indexOf("E"), d = Math.abs(y - 25 + climb);
                    return edge < 0 || d > 3 ? "" : ".".repeat(Math.max(0, edge - (d < 1 ? 1 : 0))) + (d < 1 ? "WWWW" : d < 3 ? "WW" : "W");
                })
            }
        }

        // files: a gold bar is raised to him, then set into his collar.
        PixelSprite {
            objectName: "overlordTribute"
            visible: art.act === "files" && art.actFrame < 16
            x: 7
            y: art.at([[1, 23], [2, 20], [3, 18], [8, 19], [9, 21], [15, 24]], 26)
            colors: ({ "O": "#3a2708", "W": "#fffbe0", "Y": "#ffe38a", "G": "#dca63a", "g": "#8f6320" })
            rows: ["..OOOOOOOO..", ".OWYYYYYYYO.", "OYGGGOOGGGgO", "OYGGOGGOGGgO", "OgggggggggGO", "OOOOOOOOOOOO"]
        }
        PixelSprite {
            objectName: "overlordGleam"
            readonly property var trim: [[11, 25], [10, 25], [9, 24], [8, 24], [7, 24], [6, 23], [5, 23], [5, 22], [4, 22], [4, 21], [3, 21], [2, 20], [1, 20]]
            readonly property int head: art.act === "files" && art.actFrame > 9 ? (art.actFrame - 9) * 3 : 0
            visible: head > 0 && head < trim.length + 6
            colors: ({ "W": "#fffbe0" })
            rows: visible ? art.plot(trim.slice(Math.max(0, head - 6), head).reduce((out, p) => out.concat([[p[0], p[1], "W"], [25 - p[0], p[1], "W"]]), [])) : []
        }

        // drop: the file hovers beside him and falls to dust, top first, under his stare.
        PixelSprite {
            objectName: "overlordOffering"
            readonly property int gone: art.at([[5, 2], [6, 4], [7, 6], [8, 8], [9, 9], [10, 11]], 0)
            visible: art.act === "drop" && gone < 11
            x: art.at([[1, 21], [2, 17]], 26)
            y: 7 + gone - (art.actFrame === 3 ? 1 : 0)
            colors: ({ "K": "#2a3440", "F": "#eef4fa", "f": "#8fa5ba" })
            rows: ["KKKKKK...", "KFFFFKK..", "KFFFFKFK.", "KFFFFKKKK", "KFffffFFK", "KFFFFFFFK", "KFffffffK", "KFFFFFFFK", "KFffffFFK", "KFFFFFFFK", "KKKKKKKKK"]
                .slice(gone).map((r, y) => gone && y === 0 ? r.split("").map((c, x) => (x + gone) % 3 ? "." : c).join("") : r)
        }
        PixelSprite {
            objectName: "overlordDust"
            visible: art.act === "drop" && art.actFrame > 4
            colors: ({ "F": "#cfd9e2", "f": "#8fa5ba", "E": "#35f06a" })
            rows: visible ? art.plot([[0, 0], [3, 0], [6, 1], [1, 2], [5, 3], [8, 3], [2, 4], [7, 5], [4, 6], [0, 6], [6, 7], [3, 8], [8, 8], [1, 9], [5, 9], [7, 10]].map(p => {
                const age = art.actFrame - 5 - (p[1] >> 1);
                return age < 0 || age > 3 ? [-1, -1, ""] : [17 + p[0] + (p[0] % 2 ? age >> 1 : -(age >> 1)), 7 + p[1] + age * 3, age === 0 ? "E" : age < 3 ? "F" : "f"];
            })) : []
        }
    }
}
