import QtQuick

// A little frog, as crisp 1× pixel art: big bulging eyes whose pupils follow the pointer,
// a wide smile and a pale belly, sitting at the bottom of the slot.
//
// Hover: happy ^^ eyes and pink cheeks. Idle habit: a fly buzzes in on the side the
// pointer is on, the tongue snaps out and reels it in, then a gulp. Dozing: eyes shut
// and a sleepy bubble swells and pops.
//
// Desktop events: done puffs the throat sac in one proud croak; error goes belly-up and
// pale; timer leaps and croaks rings of sound; soon crouches to spring, eyes fixed up;
// files brings a flowering lily pad to sit on; drop is caught with the tongue and gulped.
HabitCharacter {
    id: art
    slotSize: 20 // pre-26 art; drop this line when redrawn
    gazeScale: 1
    habitFrames: 9
    readonly property bool actsEvents: true

    readonly property int pupilX: gazePx(gazeX, 0.55, -1, 1)
    readonly property int pupilY: gazePx(gazeY, 0.8, 0, 1)
    readonly property real open: face ? face.blink * face.lid : 1
    readonly property bool eyesShut: asleep || open < 0.5

    // Which side the fly comes from: chosen when the burst starts.
    property int habitDirection: 1
    onHabitStarted: habitDirection = gazeX < 0 ? -1 : 1
    readonly property bool hunting: !happy && habitFrame > 0
    // 1-2 fly buzzes, 3-4 tongue out, 5-6 reel in, 7-8 gulp, 9 blink.
    readonly property int tongueLength: [0, 0, 0, 3, 6, 3, 1, 0, 0, 0][habitFrame]
    readonly property var tonguePath: [[15, 14], [16, 13], [17, 12], [18, 11], [18, 10], [19, 9]]
    readonly property bool gulping: hunting && (habitFrame === 7 || habitFrame === 8)

    // The desktop event being acted out; "" the rest of the time.
    readonly property string act: face && face.eventOf(face.reaction) ? face.reaction : ""

    readonly property int frogX: 2
    readonly property int frogY: 7 + (gulping && habitFrame === 7 ? -1 : 0)

    readonly property var colors: ({
        "O": "#173018", "G": "#58b648", "g": "#3c8a36", "L": "#86d264", "B": "#d8e7a0",
        "W": "#f6f6ee", "E": "#101010", "M": "#1d3a1c", "s": "#2f6e2b", "P": "#f08aa0", "T": "#e0546c",
        "f": "#7d8a4a", "w": "#c8d6e0",
        // Desktop events: throat sac, pale skin, sound rings, lily pad and flower, paper
        "S": "#eef6b8", "h": "#ffffff", "1": "#a9bf9a", "2": "#7d9473", "3": "#c4d4b2",
        "R": "#f2f59a", "q": "#a3b455", "j": "#5f6f38",
        "D": "#12513f", "I": "#2a9d78", "i": "#1d7359", "F": "#ffd0e0", "Y": "#ffd257",
        "A": "#f7f4ea", "a": "#b9bdc9", "u": "#7f93b8"
    })

    readonly property var restRows: [
        "..OOO......OOO..",
        ".OWWWO....OWWWO.",
        "OWWWWWOOOOWWWWWO",
        "OWWWWWGGGGWWWWWO",
        "OGWWWGGLLGGWWWGO",
        "OGGGGGGLLGGGGGGO",
        "OGsGGGGGGGGGGsGO",
        "OGGMGGGGGGGGMGGO",
        ".OGGMMMMMMMMGGO.",
        ".OGGGBBBBBBGGGO.",
        "OGgOBBBBBBBBOgGO",
        "OgGgOBBBBBBOgGgO",
        ".OOOOOOOOOOOOOO."
    ]
    readonly property var happyLid: [".GGG.", "GGMGG", "GMGMG", "MGGGM"]
    readonly property var shutLid: [".GGG.", "GGGGG", "MMMMM", ".GGG."]

    Item {
        objectName: "frogBody"
        visible: art.act === ""
        x: art.frogX
        y: art.frogY
        width: 16
        height: 13
        PixelSprite {
            colors: art.colors
            rows: art.gulping ? art.restRows.map((r, i) => i === 9 ? "OGGGGBBBBBBGGGGO" : r) : art.restRows
        }
        // Pupils: 2×2, sliding inside the eye whites toward the pointer.
        Repeater {
            model: [2, 11]
            PixelSprite {
                required property int modelData
                required property int index
                objectName: "companionEye" + index
                visible: !art.eyesShut && !art.happy
                x: modelData + art.pupilX
                y: 2 + art.pupilY
                colors: art.colors
                rows: ["EE", "EE"]
            }
        }
        // Lids: shut (blink, doze) or happy ^^ on hover.
        Repeater {
            model: [1, 10]
            PixelSprite {
                required property int modelData
                visible: art.eyesShut || art.happy
                x: modelData
                y: 1
                colors: art.colors
                rows: art.happy ? art.happyLid : art.shutLid
            }
        }
        // Blush on hover.
        PixelSprite {
            objectName: "hoverMark"
            visible: art.happy
            x: 1
            y: 6
            colors: art.colors
            rows: ["PP..........PP"]
        }
        // Cheeks puffed while gulping.
        PixelSprite {
            visible: art.gulping
            x: 3
            y: 8
            colors: art.colors
            rows: ["L........L"]
        }
    }

    // Lays sprites [rows, x, y] over one another on the slot's pixel grid: "." shows what is
    // underneath, and whatever falls outside the slot is cut off.
    function compose(layers) {
        const grid = Array.from({ length: slotSize }, () => Array(slotSize).fill("."));
        for (const [rows, x, y] of layers)
            rows.forEach((row, j) => {
                for (let i = 0; i < row.length; i++)
                    if (row[i] !== "." && grid[y + j] && grid[y + j][x + i]) grid[y + j][x + i] = row[i];
            });
        return grid.map(row => row.join(""));
    }
    function pale(rows) { return rows.map(r => r.replace(/G/g, "1").replace(/g/g, "2").replace(/L/g, "3")); }

    // The frog with its feet on row `floor`. `tall` stretches it up on its legs, or squats it
    // down when negative. Eyes: "shut", "happy", or the pupils' [x, y] in the whites.
    function frog(floor, tall, eyes) {
        const squat = [[], [5], [5, 9], [5, 6, 9], [5, 6, 9, 10]][Math.max(0, -tall)];
        const rows = restRows.filter((r, i) => !squat.includes(i));
        for (let i = 0; i < tall; i++) rows.splice(9, 0, restRows[9]);
        const y = floor - rows.length + 1;
        const lids = eyes === "shut" ? shutLid : eyes === "happy" ? happyLid : null;
        return [[rows, 2, y]].concat(lids ? [[lids, 3, y + 1], [lids, 12, y + 1]]
            : [[["EE", "EE"], 4 + eyes[0], y + 2 + eyes[1]], [["EE", "EE"], 13 + eyes[0], y + 2 + eyes[1]]]);
    }
    readonly property var sacs: [
        [],
        [".SSSS.", "SSBBBS", ".gggg."],
        [".OOOOOOOO.", "OShSSSSSBO", "OSSSSSSBBO", "OBSSSSBBBO", ".OBBBBBBO.", "..OOOOOO.."],
        ["..OOOOOOOOOO..", ".OShhSSSSSSBO.", "OShhSSSSSSSBBO", "OShSSSSSSSSBBO", "OSSSSSSSSSBBBO", "OBSSSSSSSBBBBO", ".OBBSSSBBBBBO.", "..OOBBBBBBOO..", "....OOOOOO...."]
    ]
    function sac(size, mouth) { return [sacs[size], [0, 7, 5, 3][size], mouth + (size === 1 ? 1 : 0)]; }

    // The acts, as layers for compose(). Tables are indexed by reactionFrame, which counts
    // from 1; entry 0 repeats entry 1.
    function doneAct(f) {
        const size = [1, 1, 1, 2, 3, 3, 3, 3, 3, 3, 3, 2, 1, 0, 0, 0, 0][f];
        const tall = [1, 1, 1, 2, 3, 3, 4, 4, 4, 4, 3, 2, 1, 0, -1, 0, 0][f];
        const top = 19 - 12 - tall;
        return [...frog(19, tall, f < 3 ? [0, -1] : f < 16 ? "happy" : [0, 0]), sac(size, top + 8)];
    }

    readonly property var bellyUpRows: [
        "O.O..........O.O",
        "OgO..........OgO",
        ".OGO.OOOOOO.OGO.",
        "..OGOBBBBBBOGO..",
        ".OGGBBBBBBBBGGO.",
        "OGGBBBBBBBBBBGGO",
        "OGGGBBBBBBBBGGGO",
        "OGGMMMMMMMMMMGGO",
        "OGMGGGGGGGGGGMGO",
        "OGWWWGGLLGGWWWGO",
        "OWMWMWGGGGWMWMWO",
        "OWWMWWOOOOWWMWWO",
        ".OMWMO....OMWMO.",
        "..OOO......OOO.."
    ]
    function errorAct(f) {
        if (f <= 1) return frog(19, 1, [0, 0]).map(l => [pale(l[0]), l[1], l[2]]);
        if (f === 2) return frog(15, 0, "shut").map(l => [pale(l[0]), l[1], l[2]]);
        if (f === 3 || f === 13) return [[pale(bellyUpRows), 2, f === 3 ? 2 : 0]];
        if (f < 13) {
            const rows = pale(bellyUpRows);
            // One leg kicks three times, then hangs.
            if (f === 6 || f === 8 || f === 10) {
                rows[0] = rows[0].slice(0, 12) + "O1O.";
                rows[1] = rows[1].slice(0, 12) + "O1O.";
                rows[2] = rows[2].slice(0, 12) + "O1O.";
                rows.unshift("...........2.2.2", "...........O222O", "............O1O.");
            } else if (f > 10) {
                rows.splice(0, 2, "................", "O.O..........O.O");
            }
            return [[rows, 2, 20 - rows.length]];
        }
        return frog(f === 14 ? 14 : 19, f === 15 ? -2 : 0, f === 14 ? [0, 1] : f === 15 ? "shut" : [0, 0]);
    }

    // A ring of sound around the mouth, drawn behind the frog.
    function ring(radius, y, ink) {
        const rows = [];
        for (let j = -radius; j <= radius; j++) {
            let row = "";
            for (let i = -radius; i <= radius; i++) row += Math.round(Math.hypot(i, j)) === radius ? ink : ".";
            rows.push(row);
        }
        return [rows, 10 - radius, y - radius];
    }
    readonly property var leapRows: [
        "OGGGGBBBBBBGGGGO",
        ".OGOBBBBBBBBOGO.",
        ".OgOOBBBBBBOOgO.",
        ".OgO.OOOOOO.OgO.",
        "OGGO........OGGO",
        "OOO..........OOO"
    ]
    function timerAct(f) {
        const n = Math.max(0, f - 1), step = n % 6, last = n >= 18;
        if (step === 0) return [...frog(19, -2, "shut"), sac(1, 17)];
        if (step === 1) return [ring(9, 12, "R"), ...frog(19, 0, "shut"), sac(3, 11)];
        if (step === 5) return frog(19, last ? 0 : -1, [0, 0]);
        const y = last ? [0, 0, 2, 0, 3][step] : [0, 0, 3, 1, 4][step];
        const rows = restRows.slice(0, 7).concat(["OGGGMMMMMMMMGGGO", ".OGMTTTTTTTTMGO."], leapRows);
        return [
            ring([0, 0, 11, 13, 15][step], 12, step === 4 ? "j" : step === 3 ? "q" : "R"),
            step < 4 ? ring(step === 2 ? 8 : 10, 12, step === 2 ? "q" : "j") : [[], 0, 0],
            [rows, 2, y], [happyLid, 3, y + 1], [happyLid, 12, y + 1]
        ];
    }

    function soonAct(f) {
        const squat = [1, 1, 1, 2, 2, 3, 3, 3, 4, 4, 4, 4, 4, 4, 4, 2, 0][f];
        const wiggle = f >= 10 && f <= 14 ? f % 2 : 0;
        const layers = frog(19, -squat, [0, f === 16 ? 0 : -1]);
        // Folded thighs bulge out as it sinks; they wiggle while the eyes hold still.
        const thigh = [[], [], [".OO.", "OGGO", "OGgO", ".OO."], [".OO.", "OGGO", "OGgO", "OggO", ".OO."], [".OOO.", "OGGGO", "OGLgO", "OGggO", ".OOO."]][squat];
        return [[thigh, wiggle, 20 - thigh.length], [thigh, 20 - (squat === 4 ? 6 : 4) + wiggle, 20 - thigh.length], ...layers];
    }

    readonly property var padRows: [
        "..DDDDDDDDDDDDDDDD..",
        "DIIIIIIIIIIIIIIIIIID",
        ".DiiiiiiiiiiiiiiiiD."
    ]
    readonly property var lotusRows: [
        "..F..",
        "P.F.P",
        "PFYFP",
        ".PPP."
    ]
    function filesAct(f) {
        const pad = [14, 14, 9, 4, 0, 0, 0, 0, 0, 0, 0, 0, 0, -5, -10, -15, -20][f];
        const up = [0, 0, 2, 5, 4, 2, 3, 2, 2, 2, 2, 2, 2, 5, 5, 2, 0][f];
        // The pad gives under the landing, then rocks on the water.
        const dip = f === 5 || f === 8 || f === 9 ? 1 : 0;
        const eyes = f <= 2 ? [1, 1] : f >= 7 && f <= 12 ? "happy" : [0, f === 16 ? 0 : 1];
        return [...frog(19 - up + dip, f === 5 ? -1 : 0, eyes), [padRows, pad, 17 + dip], [lotusRows, pad + 14, 14 + dip]];
    }

    readonly property var paperRows: ["AAAa.", "AAAaa", "AuuuA", "AAAAA", "AuuuA", "AAAAA"]
    function dropAct(f) {
        const y = 7;
        if (f <= 5) {
            const paper = [-2, -2, 0, 0, 4, 10][f], sheet = f === 5 ? paperRows.slice(0, 4) : paperRows;
            const gape = ["OGGMMMMMMMMMMGGO", ".OMMMMTTTTMMMMO.", ".OGMMMTTTTMMMGO.", "OGgOMMMMMMMMOgGO"];
            const layers = [...frog(19, 0, [0, -1]), [gape, 2, y + 7]];
            if (f >= 3) for (let ty = paper + sheet.length; ty < y + 9; ty++) layers.push([["PT"], 9, ty]);
            return [...layers, [sheet, 8, paper]];
        }
        const swell = ["OGGGGBBBBBBGGGGO", "OGgBBBBBBBBBBgGO", "OgGBBBBBBBBBBGgO"];
        const layers = frog(19, f === 6 ? -1 : 0, f < 10 ? "shut" : f < 12 ? "happy" : [0, 0]);
        if (f === 6) layers.push([["LL..........LL", "LL..........LL"], 3, 14]);
        if (f === 7 || f === 8) layers.push([swell, 2, y + 9]);
        if (f === 10 || f === 11) layers.push([["TT", "PT"], f === 10 ? 8 : 11, y + 8]);
        return layers;
    }

    PixelSprite {
        objectName: "frogAct"
        visible: art.act !== ""
        colors: art.colors
        rows: art.act ? art.compose(art[art.act + "Act"](art.face.reactionFrame)) : []
    }

    // Tongue and fly. Drawn for a fly on the right and mirrored for the left.
    Item {
        objectName: "frogHunt"
        visible: art.hunting
        width: 20
        height: 20
        transform: Scale { origin.x: 10; xScale: art.habitDirection < 0 ? -1 : 1 }
        // Tongue: from the corner of the mouth up and out toward the fly.
        Repeater {
            model: art.tongueLength
            Rectangle {
                required property int index
                readonly property var p: art.tonguePath[index]
                x: p[0]
                y: p[1]
                width: 1
                height: 1
                antialiasing: false
                color: index === art.tongueLength - 1 ? "#e0546c" : "#f08aa0"
            }
        }
        PixelSprite {
            objectName: "frogFly"
            readonly property var at: [[0, 0], [16, 2], [18, 5], [18, 7], [0, 0], [16, 10], [14, 12]][Math.min(6, art.habitFrame)]
            visible: art.habitFrame >= 1 && art.habitFrame <= 6 && art.habitFrame !== 4
            x: at[0]
            y: at[1]
            colors: art.colors
            rows: art.habitFrame % 2 ? ["w.", ".f"] : [".w", "f."]
        }
    }

    // Sleepy bubble above the head while dozing (static: nothing animates during sleep).
    PixelSprite {
        objectName: "frogBubble"
        visible: art.asleep
        x: 8
        y: 3
        colors: ({ "b": "#bfe3ff", "c": "#ffffff" })
        rows: [".bb.", "bcbb", "bbbb", ".bb."]
    }
}
