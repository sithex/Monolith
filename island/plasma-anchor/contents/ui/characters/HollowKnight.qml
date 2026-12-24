import QtQuick

// The Knight (Hollow Knight) at 26 px on HabitCharacter:
// an ivory/cool-white rounded bug-shell mask slightly wider at the cheeks with two tall
// curved horns, big pitch-black tall oval eye sockets with a single tiny white pinprick
// glint (no mouth), and a ragged dark slate-blue cloak with jagged hem and tiny dark
// legs peeking out.
//
// Pointer following: whole eye sockets move inside the mask (L/R/U/D visibly differ)
// plus a 1 px head/body lean toward the pointer.
// Blink: sockets narrow to 1 px slits.
// Hover (hoverMark): tilts head 1 px, brightens glints, and shows a glowing soul-wisp.
// Idle habit: draws its pale Nail and executes a directional whole-pixel white slash arc,
// then sheathes it.
// Doze: huddles down into the cloak with thin-line sockets (brain draws "z").
// Waiting: big tall sockets fixed straight on you.
// Reactions: music → mask bobs and cloak hem swishes on the up-beat; notification
// startle → sockets go wide/round, horns jolt up 1 px, and a white "!" spark pops;
// jump → cloak flares out wide at both sides while airborne.
//
// Desktop events: done is a bow, a glint running down the Nail planted beside them; error
// cracks the mask, soul leaking out until Focus draws it back in and heals it white; timer
// throws the head back for Howling Wraiths, each volley of screaming spirits bigger; soon
// raises the Dream Nail along a slow glowing arc to its peak; files lets geo bounce in to be
// collected; drop calls the void, whose tendrils take the file and sink away.
HabitCharacter {
    id: art
    slotSize: 26
    gazeScale: 1
    habitFrames: 6
    habitInterval: 125
    readonly property bool actsEvents: true

    readonly property int eyeX: gazePx(gazeX, 0.7, -1, 1)
    readonly property int eyeY: gazePx(gazeY, 0.7, -1, 1)
    readonly property int lean: gazePx(gazeX, 0.42, -1, 1)
    readonly property real open: face ? face.blink * face.lid : 1
    readonly property bool shut: open < 0.3
    readonly property bool heavyLids: asleep || open < 0.7
    readonly property bool ready: happy && !asleep
    readonly property bool isWaiting: mood === "waiting"
    readonly property bool startled: !!face && face.startled
    readonly property bool jumping: !!face && face.reaction === "jump"
    readonly property bool musicBeat: !!face && face.bobbing && face.bobPx > 0

    // Directional Nail slash: draw, wide arc, follow-through, fade, then settle.
    property int habitDirection: 1
    onHabitStarted: habitDirection = gazeX < 0 ? -1 : 1
    readonly property bool slashing: !happy && !asleep && habitFrame >= 1 && habitFrame <= 4
    readonly property int bodyShift: slashing && habitFrame === 1 ? -habitDirection : 0

    readonly property var shellColors: ({
        "K": "#14151e", // 1 px dark outline
        "W": "#ffffff", // cool white highlight
        "I": "#f1f0f5", // ivory shell base
        "L": "#d5d7e3", // light cool grey
        "S": "#9fa5ba"  // blue-grey shade
    })
    readonly property var cloakColors: ({
        "K": "#14151e", // 1 px dark outline
        "C": "#6c7692", // cloak highlight ridge
        "F": "#4d556e", // cloak mid slate-blue
        "D": "#2e3446", // cloak deep fold
        "d": "#1f2330", // inner cloak shadow
        "B": "#31374a", // tiny legs
        "b": "#1f2432"  // leg tip shade
    })
    readonly property var eyeColors: ({
        "E": "#060609",
        "G": "#ffffff"
    })
    readonly property var wispColors: ({
        "U": "#ffffff",
        "u": "#a8e0ff",
        "v": "#5ea8e6"
    })
    readonly property var nailColors: ({
        "A": "#ffffff",
        "a": "#d4e2ff",
        "f": "#7d94bd",
        "N": "#d8d6e4",
        "n": "#9490a6",
        "g": "#666278"
    })
    readonly property var actColors: Object.assign({
        "1": "#26304a", "2": "#5f7fa0", "3": "#b9e0f4", // geo
        "P": "#ffe3f8", "p": "#e79adf", "q": "#8c4f96", // Dream Nail
        "X": "#15112a", "x": "#463c74",                 // void
        "4": "#f7f4ea", "5": "#b9bdc9", "6": "#7f93b8"  // paper
    }, shellColors, cloakColors, eyeColors, wispColors, nailColors)

    // The desktop event being acted out; "" the rest of the time.
    readonly property string act: face && face.eventOf(face.reaction) ? face.reaction : ""

    readonly property var headRows: [
        ".....KKK..........KKK.....",
        "....KWIK..........KIWK....",
        "..KKWILK..........KLIWKK..",
        "..KWILK............KLIWK..",
        "..KWILK............KLIWK..",
        "...KWIK............KIWK...",
        "...KWILKKKKKKKKKKKKLIWK...",
        "....KWIIIIIIIIIIIIIIWK....",
        "....KWIIIIIIIIIIIIIILK....",
        "...KWIIIIIIIIIIIIIIILSK...",
        "...KWIIIIIIIIIIIIIIILSK...",
        "...KWIIIIIIIIIIIIIIILSK...",
        "...KWIIIIIIIIIIIIIIILSK...",
        "...KLIIIIIIIIIIIIIIISSK...",
        "....KLIIIIIIIIIIIIISSK....",
        ".....KLSSSSSSSSSSSSSK.....",
        "......KKKKKKKKKKKKKK......"
    ]

    readonly property var startleHeadRows: [
        ".....KKK..........KKK.....",
        "....KWIK..........KIWK....",
        "..KKWILK..........KLIWKK..",
        "..KWILK............KLIWK..",
        "..KWILK............KLIWK..",
        "...KWIK............KIWK...",
        "...KWILK..........KLIWK...",
        "...KWIIKKKKKKKKKKKKIIWK...",
        "....KWIIIIIIIIIIIIIIWK....",
        "....KWIIIIIIIIIIIIIILK....",
        "...KWIIIIIIIIIIIIIIILSK...",
        "...KWIIIIIIIIIIIIIIILSK...",
        "...KWIIIIIIIIIIIIIIILSK...",
        "...KWIIIIIIIIIIIIIIILSK...",
        "...KLIIIIIIIIIIIIIIISSK...",
        "....KLIIIIIIIIIIIIISSK....",
        ".....KLSSSSSSSSSSSSSK.....",
        "......KKKKKKKKKKKKKK......"
    ]

    readonly property var restCloakRows: [
        ".......KKDDDDDDDDKK.......",
        "......KCCFDFFDFDFDDK......",
        ".....KCCFDFFCFDFCDFDK.....",
        ".....KCFDCFCFDDCFDFFK.....",
        ".....KCFDdCFDdKDFdDFK.....",
        ".....KDK..KBBddBBK.KK.....",
        "..........KBb..bBK........",
        "...........KK..KK........."
    ]

    readonly property var bobCloakRows: [
        ".......KKDDDDDDDDKK.......",
        "......KCCFDFFDFDFDDK......",
        "......KCCFDFFCFDFCDFDK....",
        "......KCFDCFCFDDCFDFFK....",
        ".......KCFDdCFDdKDFdDFK...",
        ".......KDK.KBBddBBK..KK...",
        "..........KBb..bBK........",
        "...........KK..KK........."
    ]

    readonly property var sleepCloakRows: [
        ".....KKKKKKKKKKKKKKKK.....",
        "....KCCFDFFDFFDFCFDFDK....",
        "...KCCFDFFCFDFCDFDFFFDK...",
        "...KCFDCFCFDDCFDFCFFDFK...",
        "...KCFDdDFDdDFFDdCFdDFK...",
        "....KDK..KKdKKKdKK..KK...."
    ]

    readonly property var jumpCloakRows: [
        ".......KKDDDDDDDDKK.......",
        ".....KKCCFDFFDFDFDDKK.....",
        "...KKCCFDFFCFDFCDFDFFKK...",
        "..KCCFDCFCFDDCFDFCFFDFFK..",
        "..KCFDK.KCFDdKDFdK.KDFDK..",
        "..KDK....KBBd.dBBK...KDK..",
        ".........KBb...bBK........",
        "..........KK...KK........."
    ]

    PixelSprite {
        objectName: "knightCloak"
        visible: art.act === ""
        x: art.asleep || art.jumping || art.musicBeat || art.ready || art.startled || art.isWaiting ? 0
            : art.slashing ? art.bodyShift : art.lean
        y: art.asleep ? 19 : 18
        colors: art.cloakColors
        rows: art.asleep ? art.sleepCloakRows
            : art.jumping ? art.jumpCloakRows
            : art.musicBeat ? art.bobCloakRows
            : art.restCloakRows
    }

    // Hover: glowing pale-blue/white soul-wisp beside the tilted head.
    PixelSprite {
        objectName: "hoverMark"
        visible: art.ready && art.act === ""
        x: 22
        y: 16
        colors: art.wispColors
        rows: [
            ".u.",
            "uUu",
            "uUu",
            ".u.",
            ".v."
        ]
    }

    // Notification startle: crisp white "!" spark near top-right horn.
    PixelSprite {
        objectName: "knightStartleSpark"
        visible: art.startled
        x: 25
        y: 0
        colors: ({ "W": "#ffffff" })
        rows: ["W", "W", "W", ".", "W"]
    }

    Item {
        id: head
        objectName: "knightHead"
        visible: art.act === ""
        x: art.asleep ? 0
            : art.ready ? -1
            : art.startled || art.isWaiting ? 0
            : art.slashing ? art.bodyShift
            : art.lean
        y: art.asleep ? 3
            : art.ready ? 2
            : art.startled ? 0
            : 1
        width: 26
        height: art.startled ? 18 : 17

        PixelSprite {
            objectName: "knightMask"
            colors: art.shellColors
            rows: art.startled ? art.startleHeadRows : art.headRows
        }

        Repeater {
            model: [7, 15]
            PixelSprite {
                required property int index
                required property int modelData
                objectName: "companionEye" + index
                readonly property bool freezeGaze: art.asleep || art.slashing || art.startled || art.isWaiting
                readonly property int gx: freezeGaze ? 0 : art.eyeX
                readonly property int gy: freezeGaze ? 0 : art.eyeY
                x: (art.startled ? (index === 0 ? 6 : 15) : modelData) + gx + (art.slashing ? art.habitDirection : 0)
                y: (art.asleep || art.shut ? 11 : art.heavyLids ? 10 : art.startled ? 10 : art.isWaiting ? 8 : 9) + gy
                colors: art.eyeColors
                rows: art.asleep || art.shut ? ["EEEE"]
                    : art.heavyLids ? [".EE.", "EEEE", ".EE."]
                    : art.startled ? [".EEE.", "EEGEE", "EEEEE", "EEEEE", ".EEE."]
                    : art.isWaiting ? [".EE.", "EGEE", "EGEE", "EEEE", "EEEE", ".EE."]
                    : art.ready ? [".EE.", "EGGE", "EGEE", "EEEE", ".EE."]
                    : [".EE.", "EGEE", "EEEE", "EEEE", ".EE."]
            }
        }
    }

    // Idle habit: directional Nail draw + whole-pixel white slash arc + fade.
    PixelSprite {
        objectName: "knightSlash"
        visible: art.slashing
        readonly property var poses: [
            [],
            ["...A", "..AN", "..An", ".AN", ".An", "nNn", ".g", "g"],
            [".fa", "..aA", "...Aa", "....AA", "....AA", "n....A", "gNNAAA", "n....A", "...Aa", "..Aa", ".af", "f."],
            [".fa", "..aA", "...A", "....Aa", "....a", "....f", "....f", "n..f", "gNaf", "nAf", "ANa", "An"],
            [".f", "", "..a", "", "...f", "", "...a", "", "..f", "", ".a"]
        ]
        readonly property bool facesLeft: art.habitDirection < 0
        readonly property int rightX: art.habitFrame === 2 || art.habitFrame === 3 ? 20 : 21
        readonly property int span: rightX === 20 ? 6 : 4
        x: facesLeft ? art.slotSize - rightX - span : rightX
        y: art.habitFrame === 1 ? 10 : art.habitFrame === 2 ? 11 : 12
        colors: art.nailColors
        // Pad before flipping so the short rows stay aligned with the same pixel grid.
        rows: !art.slashing ? [] : facesLeft
            ? poses[art.habitFrame].map(row => row.padEnd(span, ".").split("").reverse().join(""))
            : poses[art.habitFrame]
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
    function inked(rows, map) { return rows.map(row => Array.from(row, c => map[c] ?? c).join("")); }
    // Single pixels of one ink, as layers.
    function dots(ink, points) { return points.map(([x, y]) => [[ink], x, y]); }

    readonly property var openEye: [".EE.", "EGEE", "EEEE", "EEEE", ".EE."]
    function eyes(x, y, rows) { return [[rows, 7 + x, y], [rows, 15 + x, y]]; }
    // The head with its top at y and its sockets moved by gaze [dx, dy], or "shut".
    function mask(x, y, gaze, rows = headRows) {
        return [[rows, x, y], ...(gaze === "shut" ? eyes(x, y + 11, ["EEEE"]) : eyes(x + gaze[0], y + 9 + gaze[1], openEye))];
    }
    function resting() { return [[restCloakRows, 0, 18], ...mask(0, 1, [0, 0])]; }

    // The acts, as layers for compose(). Tables are indexed by reactionFrame, which counts
    // from 1; entry 0 repeats entry 1.
    readonly property var nailRows: [".gg.", ".gg.", ".nn.", "gNng", "gNng", ".An.", ".An.", ".An.", ".An.", ".An.", ".An.", ".An.", ".An.", ".An.", ".An.", ".An.", ".An.", "..n."]
    function doneAct(f) {
        if (f === 16) return resting();
        const bow = [0, 0, 1, 3, 5, 6, 6, 6, 6, 6, 6, 5, 3, 1, 0, 0][f];
        const nail = [18, 18, 13, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 13, 18, 23][f];
        // Bent forward, the brow drops over the sockets and the crown of the mask shows.
        const bent = headRows.slice();
        if (bow >= 5) bent.splice(13, 2);
        const gaze = bow >= 5 ? eyes(0, bow + 11, ["EEEE", "EEEE", ".EE."]) : eyes(0, 10 + bow + (bow > 1 ? 1 : 0), openEye);
        const layers = [[restCloakRows, 0, 18], [bent, 0, 1 + bow], ...gaze, [nailRows, 22, nail]];
        const glint = f - 6;
        if (glint >= 0 && glint < 5) layers.push([["..U..", "..U..", "UUUUU", "..U..", "..U.."], 21, 9 + glint * 2]);
        return layers;
    }

    readonly property var cracks: [
        [[13, 7], [13, 8], [12, 9], [12, 10]],
        [[13, 11], [13, 12], [12, 13], [14, 9], [11, 10], [21, 9], [20, 10]],
        [[11, 14], [12, 14], [14, 12], [14, 13], [19, 11], [19, 12], [5, 13], [6, 14], [3, 3], [4, 3]],
        [[10, 15], [13, 15], [15, 14], [16, 15], [7, 14], [7, 15], [5, 3], [5, 12], [20, 13], [5, 8], [6, 7]]
    ]
    readonly property var grey: ({ "W": "L", "I": "L", "L": "S", "S": "g" })
    function errorAct(f) {
        if (f === 16) return resting();
        const broken = [1, 1, 2, 3, 4, 4, 4, 4, 4, 4, 3, 2, 1, 0, 0, 0][f];
        const shake = [1, 1, -1, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0][f];
        const down = f > 3 && f < 14 ? 2 : 1, focus = f > 9 && f < 14;
        const shell = f > 3 && f < 12 ? inked(headRows, grey) : f === 13 || f === 14 ? inked(headRows, { "K": "u", "I": "W", "L": "W", "S": "I" }) : headRows;
        const layers = [[restCloakRows, 0, 18], ...mask(shake, down, focus || f === 14 ? "shut" : [0, f > 3 && f < 10 ? 1 : 0], shell)];
        for (const group of cracks.slice(0, broken)) layers.push(...dots("K", group.map(([x, y]) => [x + shake, y + down])));
        if (f > 3 && f < 10) {
            // Soul wells out of the cracks and drips away.
            const drip = (x, y, start) => { const t = f - start; return t < 0 ? [] : [[["U", "u", "v"].slice(0, 1 + Math.min(2, t)), x, y + t * 2]]; };
            layers.push(...drip(12, 12, 3), ...drip(5, 14, 4), ...drip(20, 13, 5), ...drip(14, 15, 5), ...drip(4, 5, 4), ...drip(10, 17, 6));
        }
        if (focus) {
            // Focus: motes of soul stream in from every side.
            for (let n = 0; n < 10; n++) {
                const far = 16 - ((f - 9) * 4 + n * 5) % 13, turn = n * 0.628 + 0.3;
                layers.push([[n % 2 ? "U" : "u"], Math.round(12.5 + Math.cos(turn) * far), Math.round(12 + Math.sin(turn) * far)]);
            }
        }
        return layers;
    }

    readonly property var headBackRows: [
        "..KKK................KKK..",
        ".KWIIKKKKKKKKKKKKKKKKIIWK.",
        "..KKWIIIIIIIIIIIIIIIIWKK..",
        "...KWIIIIIIIIIIIIIIILSK...",
        "...KWIIIIIIIIIIIIIIILSK...",
        "...KWIIIIIIIIIIIIIIILSK...",
        "...KWIIIIIIIIIIIIIIILSK...",
        "...KLIIIIIIIIIIIIIIISSK...",
        "....KLIIIIIIIIIIIIISSK....",
        ".....KLSSSSSSSSSSSSSK.....",
        "......KKKKKKKKKKKKKK......"
    ]
    readonly property var wraiths: [
        ["..UUU..", ".UUUUU.", "UEEUEEU", "UEEUEEU", "UUUUUUU", ".UEEEU.", ".UEEEU.", "..UUU..", "..u.u..", ".v...v."],
        [
            "...UUUU...", ".UUUUUUUU.", "UUEEUUEEUU", "UUEEUUEEUU", "UUUEUUEUUU", "uUUUUUUUUu", ".UUEEEEUU.",
            ".UUEEEEUU.", ".uUEEEEUu.", "..uUEEUu..", "..u.UU.u..", ".v..uu..v.", "....v....."
        ]
    ]
    function timerAct(f) {
        if (f === 24) return resting();
        if (f <= 4 || f === 23) {
            // Gathers itself, soul motes sinking into the cloak.
            const low = [0, 1, 3, 5, 6][f] ?? 2;
            const motes = f === 23 ? [] : [[2, 12], [23, 10], [4, 20], [22, 19], [12, 3], [1, 5]].map(([x, y]) => [x + Math.round((12 - x) * f / 9), y + Math.round((20 - y) * f / 9)]);
            return [[restCloakRows, 0, 18], ...mask(0, 1 + low, f === 23 ? [0, -1] : "shut"), ...dots("U", motes)];
        }
        const scream = [[restCloakRows, 0, 18], [headBackRows, f % 2 && f < 22 ? 1 : 0, 12], ...eyes(f % 2 && f < 22 ? 1 : 0, 13, openEye)];
        // One spirit, then two, then three big ones: [size, x, y] in each frame of a volley.
        const [start, spirits] = f < 10 ? [5, [[0, 9, 0]]] : f < 15 ? [10, [[0, 1, 1], [0, 17, -1]]] : [15, [[1, 8, 0], [1, -1, 4], [1, 17, 3]]];
        const t = f - start, layers = [];
        for (const [size, x, y] of spirits) {
            const rise = [8, 4, 1, 0, -4, -9, -13, -16][start === 15 ? [0, 1, 2, 3, 3, 4, 5, 6][t] : t];
            const spread = x < 8 ? -1 : x > 9 ? 1 : 0, sway = t % 2 ? 1 : 0;
            layers.push([wraiths[size], x + (rise > 3 ? -spread * 3 : 0) + (spread || 1) * sway * (size ? 1 : 0), y + rise]);
        }
        return start === 15 && t < 5 ? [...scream, ...layers.reverse()] : [...layers, ...scream];
    }

    readonly property var hiltRows: ["..pPp..", ".P.q.P.", "p.qPq.p", ".P.q.P.", "..pPp.."]
    function soonAct(f) {
        if (f === 16) return resting();
        // Turned from pointing left (0) to straight up (1), ever slower towards the peak.
        const turned = [0.02, 0.02, 0.12, 0.24, 0.36, 0.47, 0.57, 0.66, 0.74, 0.81, 0.87, 0.93, 1, 1, 1, 1][f];
        const at = (part, reach) => {
            const angle = part * Math.PI / 2;
            return [Math.round(12.5 - Math.cos(angle) * 12 * reach), Math.round(20 - Math.sin(angle) * 19 * reach)];
        };
        const layers = [[restCloakRows, 0, 18], ...mask(0, 1, turned < 0.4 ? [-1, 1] : turned < 0.8 ? [-1, 0] : [0, -1])];
        if (f < 15) {
            for (let part = 0; part <= turned; part += 0.02) {
                const age = turned - part, ink = age < 0.2 ? "P" : age < 0.5 ? "p" : "q";
                for (const reach of age < 0.35 ? [1, 0.93, 0.86] : [1, 0.93]) layers.push([[ink], ...at(part, reach)]);
            }
            for (let reach = 0.2; reach <= 1; reach += 0.03) {
                const [x, y] = at(turned, reach);
                layers.push([reach > 0.8 ? ["P"] : turned > 0.5 ? ["pPp"] : ["p", "P", "p"], x - (turned > 0.5 && reach <= 0.8 ? 1 : 0), y - (turned <= 0.5 && reach <= 0.8 ? 1 : 0)]);
            }
        }
        layers.push([hiltRows, 9, 18]);
        if (f === 12 || f === 14) layers.push([["...U...", "...U...", "UUUUUUU", "...U...", "...U..."], 10, 0]);
        if (f === 13) layers.push([["U..U..U", ".U.U.U.", "..UUU..", "UUUUUUU", "..UUU..", ".U.U.U.", "U..U..U"], 9, 0]);
        if (f === 15) layers.push(...dots("p", [[12, 3], [10, 7], [14, 10], [11, 14], [5, 6], [2, 12]]));
        return layers;
    }

    // A piece of geo tumbling: its face, then edge on.
    readonly property var geoRows: [
        [".222.", "2W332", "23132", "23132", ".222."],
        ["..2..", ".2W2.", ".212.", ".232.", "..2.."]
    ]
    // Where each piece of geo is, frame by frame from its first; the last spot is the cloak.
    readonly property var geoPaths: [
        [1, [[0, 2], [0, 12], [0, 21], [0, 15], [0, 12], [0, 16], [0, 21], [3, 18], [7, 19]]],
        [3, [[21, 0], [21, 10], [21, 21], [21, 14], [21, 12], [21, 16], [21, 21], [17, 18], [13, 19]]],
        [4, [[10, -3], [10, 3], [10, -1], [10, 3], [7, 0], [3, 6], [0, 14], [0, 21], [3, 18], [8, 19]]]
    ]
    function filesAct(f) {
        const landed = geoPaths.map(([start, path]) => start + path.length);
        const gaze = [[-1, 0], [-1, 0], [-1, 1], [-1, 1], [1, -1], [1, 1], [0, -1], [0, -1], [-1, 0], [-1, 0], [-1, 1], [0, 1], [0, 1], [0, 1], [0, 0], [0, 0], [0, 0]][f];
        const layers = [[restCloakRows, 0, 18], ...mask(0, f === 5 || f === 7 ? 2 : 1, gaze)];
        geoPaths.forEach(([start, path], n) => {
            const at = path[f - start];
            if (at) layers.push([geoRows[(f + n) % 2], ...at]);
        });
        if (landed.includes(f)) layers.push([["..U..", ".uUu.", "UUUUU", ".uUu.", "..U.."], 10, 19]);
        if (landed.includes(f - 1)) layers.push(...dots("u", [[9, 18], [15, 18], [9, 24], [15, 24], [12, 20]]));
        return layers;
    }

    readonly property var paperRows: ["4444..", "44445.", "466444", "444444", "466664", "444444", "466644", "444444"]
    // The left tendril's spine from the floor up to the file; the right one mirrors it.
    readonly property var tendril: [
        [3, 25], [2, 24], [2, 23], [1, 22], [1, 21], [1, 20], [2, 19], [2, 18], [3, 17], [3, 16], [3, 15], [2, 14], [2, 13], [1, 12],
        [1, 11], [1, 10], [2, 9], [2, 8], [3, 7], [3, 6], [4, 5], [5, 4], [6, 3], [7, 3], [8, 4], [9, 4]
    ]
    function dropAct(f) {
        if (f === 12) return resting();
        const paper = [-4, -4, 0, 1, 0, 0, 3, 6, 9, 26, 26, 26][f];
        const long = [3, 3, 10, 18, 24, 26, 26, 24, 20, 14, 8, 3][f];
        const pull = f === 6 ? 2 : f === 7 ? 4 : f === 8 ? 5 : 0;
        const layers = [[restCloakRows, 0, 18], [paperRows, 10, paper], ...mask(0, 1, f < 9 ? [0, -1] : [0, f < 11 ? 1 : 0])];
        const spine = tendril.slice(0, long).map(([x, y], n) => [x + (n > 5 && n < 19 && (n + f) % 6 < 2 ? 1 : 0), y + (y < 10 ? pull : 0)]);
        for (const ink of ["x", "X"])
            for (const [n, [x, y]] of spine.entries()) {
                const wide = n < 10 ? 2 : 1;
                const rows = ink === "x" ? Array(3).fill("x".repeat(wide + 2)) : ["X".repeat(wide)];
                const shift = ink === "x" ? 1 : 0;
                layers.push([rows, x - shift, y - shift], [rows, 26 - x - wide - shift, y - shift]);
            }
        // The pool of void they rise from.
        const pool = Math.min(9, Math.ceil(long / 2) + 1), rim = "x".repeat(pool), black = "X".repeat(pool);
        return [...layers, [[rim, black], 0, 24], [[rim, black], 26 - pool, 24]];
    }

    PixelSprite {
        objectName: "knightAct"
        visible: art.act !== ""
        colors: art.actColors
        rows: art.act ? art.compose(art[art.act + "Act"](art.face.reactionFrame)) : []
    }
}
