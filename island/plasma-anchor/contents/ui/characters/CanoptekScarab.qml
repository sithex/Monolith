import QtQuick

// A Canoptek Scarab (Warhammer 40,000), hovering nose-on: a segmented green carapace split
// down the middle, one big round lens in a steel head, hooked mandibles, and two blade
// legs a side over the green glow that holds it up. The light in the lens follows the pointer.
//
// Hover: the lens floods and power runs down the seam of the shell. Habit: a green spark
// jumps between the mandibles. Dozing: it settles, the glow under it goes out and the lens
// narrows to an ember. Waiting: the mandibles part and the light shrinks to a point.
// The desktop events are a small machine's chores, drawn from `actFrame`.
HabitCharacter {
    id: art
    gazeScale: 1
    habitFrames: 6
    readonly property bool actsEvents: true

    readonly property string act: face && face.eventOf(face.reaction) ? face.reaction : ""
    readonly property int actFrame: act ? face.reactionFrame : 0
    readonly property bool startled: !!face && face.startled
    readonly property bool jumping: !!face && face.reaction === "jump"
    readonly property bool grooving: !!face && face.bobbing && face.bobPx > 0
    readonly property real open: face ? face.blink * face.lid : 1
    readonly property int sparking: act === "" && !happy ? habitFrame : 0

    // The value of the last [firstFrame, value] pair that has begun; `rest` before the first.
    function at(steps, rest) {
        let value = rest;
        for (const s of steps) {
            if (actFrame < s[0]) break;
            value = s[1];
        }
        return value;
    }
    // The other side of a left part; the light falls from the left, so it is a tone darker.
    function across(rows) {
        const shade = { "H": "V", "V": "v", "S": "s", "s": "d" };
        return rows.map(r => r.split("").reverse().map(c => shade[c] ?? c).join(""));
    }
    // On its back, a part is the same rows upside down.
    function turned(rows) {
        return over ? rows.slice().reverse() : rows;
    }
    // Slot-sized rows with one pixel per [x, y, colour letter].
    function plot(points) {
        const out = Array.from({ length: 26 }, () => Array(26).fill("."));
        for (const p of points)
            if (p[0] >= 0 && p[0] < 26 && p[1] >= 0 && p[1] < 26) out[p[1]][p[0]] = p[2];
        return out.map(r => r.join(""));
    }

    // error: tipped on edge, then on its back, then on edge again and upright.
    readonly property bool edgeOn: act === "error" && ((actFrame > 1 && actFrame < 4) || actFrame === 13)
    readonly property bool over: act === "error" && actFrame > 3 && actFrame < 13

    readonly property bool shellOpen: act === "done" ? (actFrame > 1 && actFrame < 5) || (actFrame > 7 && actFrame < 12) : act === "timer" && actFrame > 2 && actFrame < 22
    readonly property bool shellAjar: act === "done" ? [1, 5, 7, 12].includes(actFrame) : act === "timer" && [2, 22].includes(actFrame)

    // Which sides have their legs raised: the left (0), the right (1), both (2) or neither (-1).
    readonly property int legsUp: {
        switch (act) {
        // The second click of the shell lifts it off its legs.
        case "done": return actFrame > 7 && actFrame < 12 ? 2 : -1;
        case "error": return actFrame === 1 ? 2 : over ? actFrame % 2 : -1;
        case "soon": return actFrame < 15 ? actFrame % 2 : -1;
        case "files": return actFrame > 1 && actFrame < 15 ? (actFrame >> 1) % 2 : -1;
        case "timer": return actFrame > 2 && actFrame < 21 ? 2 : -1;
        case "drop": return actFrame < 3 ? 2 : -1;
        }
        return startled || jumping || grooving ? 2 : -1;
    }
    // How far each mandible stands from rest: 1 parted, -1 shut.
    readonly property int bite: {
        switch (act) {
        case "soon": return actFrame < 15 ? (actFrame % 2 ? 1 : -1) : 0;
        case "drop": return at([[1, 1], [4, -1], [5, 1], [6, -1], [7, 1], [8, -1], [9, 1], [10, -1], [12, 0]], 0);
        case "error": return over ? (actFrame % 4 > 1 ? 1 : 0) : 0;
        case "timer": return actFrame > 2 && actFrame < 21 ? 1 : 0;
        case "": return startled || mood === "waiting" || (sparking > 0 && sparking < 6) ? 1 : 0;
        }
        return 0;
    }
    readonly property int bodyX: act === "error" ? at([[1, -1], [2, 0], [5, 1], [6, 0], [7, -1], [8, 0], [9, 1], [10, 0], [14, 1], [15, 0]], 0) : 0
    readonly property int bodyY: {
        switch (act) {
        case "done": return at([[2, 1], [5, 0], [8, -1], [12, 0]], 0);
        case "files": return at([[1, 3], [2, 7], [14, 4], [15, 1], [16, 0]], 0);
        case "drop": return at([[1, -5], [2, -3], [3, 1], [4, -5], [5, -3], [6, -4], [7, -2], [8, -3], [9, -1], [10, 0]], 0);
        case "error": return at([[1, -1], [2, 0], [14, 1], [15, 0]], 0);
        }
        return asleep ? 1 : 0;
    }

    readonly property string lens: {
        switch (act) {
        case "done": return shellOpen ? "flood" : "open";
        case "error": return over ? (actFrame % 3 === 0 ? "ember" : "point") : at([[1, "flood"], [13, "point"], [15, "open"]], "open");
        case "timer": return at([[1, "point"], [3, "flood"], [22, "slit"], [23, "flood"], [24, "open"]], "open");
        // Blinks faster and faster, then holds bright.
        case "soon": return at([[1, "flood"], [4, "dark"], [6, "flood"], [8, "dark"], [9, "flood"], [10, "dark"], [11, "flood"], [12, "dark"], [13, "flood"], [16, "open"]], "open");
        case "files": return "open";
        case "drop": return at([[1, "point"], [3, "flood"], [4, "open"], [10, "slit"], [11, "flood"], [12, "open"]], "open");
        }
        if (startled) return "point";
        if (happy) return "flood";
        if (asleep) return "ember";
        if (open < 0.6) return "slit";
        return mood === "waiting" ? "point" : "open";
    }
    // Whole-pixel gaze. An act looks at its own business.
    readonly property int lookX: act === "" ? gazePx(gazeX, 0.6, -1, 1) : act === "files" ? at([[1, -1], [7, 0], [10, 1], [15, 0]], 0) : 0
    readonly property int lookY: act === "" ? (jumping ? -1 : gazePx(gazeY, 0.7, -1, 1)) : act === "files" ? (actFrame < 15 ? -1 : 0) : act === "drop" ? (actFrame < 10 ? 1 : 0) : 0

    readonly property var colors: ({
        "O": "#1c2622", "H": "#a8ebbd", "V": "#45a96f", "v": "#287049", "g": "#184a31",
        "S": "#d2dcd7", "s": "#87948f", "d": "#4c5955",
        "W": "#eaffea", "E": "#3cf56e", "e": "#159244", "f": "#0c5a2a", "x": "#06170d"
    })

    // The parent dims while its brood is out.
    readonly property var dimmed: Object.assign({}, colors, {
        "O": "#0d1512", "H": "#2f5b40", "V": "#1d4a31", "v": "#153723", "g": "#0e2719", "S": "#48534e", "s": "#333c38", "d": "#232b28"
    })
    readonly property var skin: act === "timer" && actFrame > 3 && actFrame < 21 ? dimmed : colors

    Item {
        width: 26
        height: 26
        clip: true

        // drop: the file, chewed away from the top. It lies under the jaws.
        PixelSprite {
            objectName: "scarabMeal"
            readonly property int eaten: art.at([[4, 2], [6, 4], [8, 7], [10, 9]], 0)
            visible: art.act === "drop" && eaten < 9
            x: 7
            y: 17 + eaten
            colors: ({ "K": "#34414f", "F": "#eef4fa", "f": "#8fa5ba" })
            rows: ["KKKKKKKKKK..", "KFFFFFFFKFK.", "KFFFFFFFKKKK", "KFffffffFFFK", "KFFFFFFFFFFK", "KFffffffffFK", "KFFFFFFFFFFK", "KFfffffFFFFK", "KKKKKKKKKKKK"]
                .slice(eaten).map((r, y) => eaten && y < 2 ? r.split("").map((c, x) => (y ? [4, 9] : [0, 3, 4, 5, 8, 9, 10]).includes(x) ? "." : c).join("") : r)
        }

        Item {
            objectName: "scarabBody"
            visible: !art.edgeOn
            x: art.bodyX
            y: art.bodyY
            width: 26
            height: 26

            // The glow that holds it up.
            PixelSprite {
                objectName: "scarabLift"
                visible: !art.asleep && !art.over && !(art.act === "drop" && art.actFrame < 10)
                x: 9
                y: 24
                colors: art.colors
                rows: art.grooving || art.jumping ? ["eEEEEEEe", ".eeeeee."] : [".eEEEEe."]
            }

            // Under the shell: the ribs of the reactor.
            PixelSprite {
                objectName: "scarabCore"
                visible: art.shellOpen || art.shellAjar
                x: 6
                colors: art.skin
                rows: ["...OOOOOOOO...", "..OxeEWWEexO..", ".OxxeEEEEexxO.", ".OxeEEWWEEexO.", ".OxxeEEEEexxO.", ".OxeEEWWEEexO.", ".OxxeEEEEexxO.", "..OOOOOOOOOO.."]
            }

            Repeater {
                model: 2
                Item {
                    id: side
                    required property int index
                    width: 26
                    height: 26

                    PixelSprite {
                        objectName: "scarabLegs" + side.index
                        readonly property bool up: art.legsUp === 2 || art.legsUp === side.index
                        readonly property var half: up ? [
                            ".OSSSO..",
                            "OSSOSSSO",
                            "SSO.OOss",
                            "SO..OSSS",
                            "S..OSSOO",
                            "S..SSO..",
                            "...SO...",
                            "...S...."
                        ] : [
                            "..OSSSSO",
                            ".OSSssOO",
                            "OSSOOOSS",
                            "SSO.OSSs",
                            "SsO.SSOO",
                            "SsO.SsO.",
                            "Ss..Ss..",
                            ".s..Ss..",
                            ".s...s..",
                            ".s...s..",
                            "......s."
                        ]
                        x: side.index ? 26 - implicitWidth : 0
                        y: art.over ? 14 - implicitHeight : 12
                        colors: art.skin
                        rows: art.turned(side.index ? art.across(half) : half)
                    }

                    PixelSprite {
                        objectName: "scarabShell" + side.index
                        readonly property var half: art.shellOpen ? [
                            "..OOO...",
                            ".OVVVO..",
                            "OVVHHVO.",
                            "OVHHVvO.",
                            "OVHVvvO.",
                            "OOVvvgO.",
                            "OVOOOOO.",
                            "OVHVvO..",
                            "OVVvgO..",
                            "OvvvgO..",
                            ".OvgO...",
                            "..OO...."
                        ] : [
                            "........OOOOO",
                            ".....OOOVVVVO",
                            "...OOVVHHVvvO",
                            "..OVVHHVvvvvO",
                            ".OVVHHVvvvvgO",
                            ".OVHHVvvvOOOO",
                            "OOOOOOvgO....",
                            "OVHHVvOO.....",
                            "OVHVvvgO.....",
                            "OVVvvgO......",
                            "OvvvggO......",
                            ".OOgggO......",
                            "....OgO......",
                            ".....OO......"
                        ]
                        readonly property int part: art.shellAjar ? 2 : 0
                        x: side.index ? 26 - implicitWidth + part : -part
                        y: art.over ? 26 - implicitHeight : 0
                        colors: art.skin
                        rows: art.turned(side.index ? art.across(half) : half)
                    }

                    PixelSprite {
                        objectName: "scarabMandible" + side.index
                        readonly property var half: ["SSO..", "SSO..", "SSO..", "OSSO.", ".OSSO", "..OSS", "...OS"]
                        x: side.index ? 26 - 7 - implicitWidth + art.bite : 7 - art.bite
                        y: art.over ? 3 : 16
                        colors: art.skin
                        rows: art.turned(side.index ? art.across(half) : half)
                    }
                }
            }

            // Hover: power runs down the seam of the shell.
            PixelSprite {
                objectName: "hoverMark"
                visible: art.happy && art.act === ""
                x: 11
                colors: art.colors
                rows: [".ee.", "eEEe", "eWWe", "eEEe", "eWWe", "eEEe"]
            }

            PixelSprite {
                objectName: "scarabHead"
                x: 7
                y: art.over ? 8 : 5
                colors: art.skin
                rows: art.turned([
                    "..OOOOOOOO..",
                    ".OSSSSSsssO.",
                    ".OSSOOOOssO.",
                    "OSSOxxxxOssO",
                    "OSOxxxxxxOsO",
                    "OSOxxxxxxOsO",
                    "OSOxxxxxxOsO",
                    "OSSOxxxxOssO",
                    ".OSSOOOOssO.",
                    "OOSSSSSsssOO",
                    "OSSOSSssOssO",
                    "SSOOOSsOOOss",
                    ".....OO....."
                ])
            }
            PixelSprite {
                objectName: "companionEye0"
                readonly property var look: ({
                    open: [11, 8, [".EE.", "EWWE", "EWEE", ".EE."]],
                    flood: [10, 8, [".EEEE.", "EWWWWE", "EWWWWE", "EWWWWE", ".EEEE."]],
                    point: [12, 9, ["EE", "WW", "EE"]],
                    slit: [10, 10, ["eEEEEe"]],
                    ember: [11, 11, ["feef"]],
                    dark: [12, 10, ["ff"]]
                })[art.lens]
                x: look[0] + (art.lens === "open" || art.lens === "point" ? art.lookX : 0)
                y: (art.over ? 26 - look[1] - implicitHeight : look[1]) + (art.lens === "open" ? art.lookY : 0)
                colors: art.colors
                rows: art.turned(look[2])
            }

            // Habit: a spark between the jaws.
            PixelSprite {
                objectName: "scarabSpark"
                visible: art.sparking > 1 && art.sparking < 6
                x: 9
                y: 17
                colors: art.colors
                rows: [[], [], ["........", "........", "...WW...", "........"], ["E......E", ".W.EW.W.", "..W..E..", "........"], ["........", "E.W..W.E", ".W.WE.E.", "........"], ["........", ".E....E.", "...EE...", "........"]][art.sparking] ?? []
            }
        }

        // error: seen on edge as it goes over.
        PixelSprite {
            objectName: "scarabEdge"
            visible: art.edgeOn
            y: art.actFrame === 2 ? 9 : 7
            colors: art.colors
            readonly property var half: [
                "........OOOOO",
                ".....OOOVVVVO",
                "..OOVVHHVvvgO",
                ".OVHHVvvOOOOO",
                "OVHVvvOOSSSSS",
                "OOOOOOSSOxxxx",
                "OSSSSOSSOxEEE",
                "SSOOSSOSSOOOO",
                "SO..OSSOOSSSS",
                "S...OS..OSSOO",
                "S...S...OSO..",
                "....S....S..."
            ]
            rows: {
                const whole = half.map((r, y) => r + art.across(half)[y]);
                return art.actFrame === 3 ? whole.reverse() : whole;
            }
        }

        // timer: a brood pours out of the shell, circles the parent and files back in.
        Repeater {
            model: 6
            PixelSprite {
                required property int index
                readonly property int age: art.act === "timer" ? art.actFrame - 3 - index % 3 : 0
                readonly property real spread: age < 1 ? 0 : [0, 0.35, 0.7, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 0.75, 0.45, 0.15][age] ?? 0
                readonly property real turn: index * Math.PI / 3 + art.actFrame * 0.3
                objectName: "scarabling" + index
                visible: spread > 0
                x: Math.round(9.5 + 9.5 * spread * Math.cos(turn))
                y: Math.round(10 + 10 * spread * Math.sin(turn))
                colors: art.colors
                rows: ["..OOO..", ".OHHVO.", "OHHVVvO", "OSSEssO", (age + index) % 2 ? "S.OOO.s" : ".S.O.s."]
            }
        }

        // files: a cube carried over its back from one side to the other.
        PixelSprite {
            objectName: "scarabCargo"
            visible: art.act === "files" && art.actFrame > 1 && art.actFrame < 15
            x: -10 + (art.actFrame - 1) * 3 - (art.actFrame > 5 ? 1 : 0)
            y: [6, 5, 3, 2, 1, 0, 0, 0, 0, 0, 1, 2, 3, 5, 6][art.actFrame] - (art.actFrame >> 1) % 2
            colors: ({ "O": "#33250a", "Y": "#ffe9a0", "G": "#e0a83a", "g": "#94641e" })
            rows: ["...OOO...", ".OOYYYOO.", "OYYYYYYYO", "OGGYYYggO", "OGGGYgggO", "OGGGGgggO", "OGGGGgggO", ".OGGGggO.", "..OOOOO.."]
        }

        // drop: crumbs.
        PixelSprite {
            objectName: "scarabCrumbs"
            visible: art.act === "drop" && art.actFrame > 3
            colors: ({ "F": "#eef4fa", "f": "#8fa5ba" })
            rows: visible ? art.plot([[6, 17, 4], [19, 18, 4], [4, 19, 5], [21, 17, 6], [7, 19, 6], [18, 19, 7], [5, 18, 8], [20, 19, 8], [10, 21, 9], [15, 20, 9], [12, 22, 10]].map((c, i) => {
                const age = art.actFrame - c[2];
                return age < 0 || age > 3 ? [-1, -1, ""] : [c[0] + (c[0] < 13 ? -1 : 1) * (age >> 1), c[1] + age * age - (age === 1 ? 2 : 0), i % 2 ? "f" : "F"];
            })) : []
        }
    }
}
