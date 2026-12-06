import QtQuick

// Isaac (The Binding of Isaac, Rebirth pixel-art style) at 26 px on HabitCharacter:
// a big round bald head (~2/3 of the height, wider than tall), tiny body below with
// stubby arms and legs, huge black eyes set wide apart with a white glint, sad angled
// eyebrows, small open wailing mouth, and two tear streams always flowing down his
// cheeks in whole pixels on the notch's shared 125 ms clock.
//
// Hover (hoverMark): tears dry up, rosy cheeks and a small smile appear.
// Idle habit: shoots a 2×2 tear in his gaze direction that travels and splashes.
// Reactions: music → eyes squeeze shut happily and tears pause on the up-beat;
// notification startle → eyes go wide (taller) and tears jump; jump → big open smile
// and tears fly up. Doze: eyes become closed lines and tears stop. Waiting: wide eyes.
HabitCharacter {
    id: art
    slotSize: 26
    gazeScale: 1
    habitFrames: 6
    habitInterval: 125

    readonly property int eyeX: gazePx(gazeX, 0.7, -1, 1)
    readonly property int eyeY: gazePx(gazeY, 0.7, -1, 1)
    readonly property real open: face ? face.blink * face.lid : 1
    readonly property bool eyesShut: asleep || open < 0.5
    readonly property bool isWaiting: mood === "waiting"
    readonly property bool startled: !!face && face.startled
    readonly property bool jumping: !!face && face.reaction === "jump"
    readonly property bool musicBeat: !!face && face.bobbing && face.bobPx > 0
    readonly property bool wideEyes: !happy && !eyesShut && !musicBeat && (startled || isWaiting)

    // Directional tear shot habit: aimed toward the pointer side when the burst begins.
    property int habitDirection: 1
    onHabitStarted: habitDirection = gazeX < 0 ? -1 : 1
    readonly property bool shooting: !happy && !asleep && habitFrame > 0

    function shoot() {
        lastHabitAt = 0;
        startHabit();
    }

    // Whole-pixel tear flow on the shared 125 ms notch clock (`face.frame`), <= 8 steps.
    // Pauses visually on the music up-beat while keeping `flowFrame` synced to the clock.
    readonly property bool flowing: true
    readonly property int flowSteps: 4
    property int flowFrame: 0
    property int pausedFlow: 0
    readonly property int shownFlow: musicBeat ? pausedFlow : flowFrame
    readonly property bool clockWanted: flowing && !!face && face.attended && face.visible && face.motion && !face.happy && !face.sleepy && !face.settled && !face.frozen

    Connections {
        target: art.face
        function onBobPxChanged() {
            if (art.face && art.face.bobbing && art.face.bobPx > 0)
                art.pausedFlow = art.flowFrame;
        }
        function onFrameChanged() {
            if (art.clockWanted)
                art.flowFrame = (art.flowFrame + 1) % art.flowSteps;
        }
    }

    readonly property var colors: ({
        "K": "#140606", // dark outline, eyes, mouth
        "H": "#f2dcdb", // forehead highlight
        "S": "#e3c6c5", // skin
        "R": "#cf9c9b", // rim / shade
        "D": "#b97371", // deep shade
        "W": "#ffffff", // eye glint / teeth
        "T": "#9cc8cc", // tear body
        "t": "#68989c", // tear edge
        "F": "#f2fbfc", // bright tear flow band
        "P": "#e88e94"  // hover cheek blush
    })

    // Big round bald head (22×18) + tiny body with stubby arms and legs (8 rows below).
    PixelSprite {
        objectName: "companionBody"
        colors: art.colors
        rows: [
            "........KKKKKKKKKK........",
            "......KKRRRRRRRRRRKK......",
            "....KKRRHHHHHHHHSSRRKK....",
            "...KRRHHHHSSSSSSSSSSRRK...",
            "..KRHHHHSSSSSSSSSSSSSSRK..",
            "..KRHHSSSSSSSSSSSSSSSSRK..",
            ".KRSSSSSSSSSSSSSSSSSSSSRK.",
            ".KRSSSSSSSSSSSSSSSSSSSSSK.",
            ".KSSSSSSSSSSSSSSSSSSSSSSK.",
            ".KSSSSSSSSSSSSSSSSSSSSSSK.",
            ".KSSSSSSSSSSSSSSSSSSSSSSK.",
            ".KRSSSSSSSSSSSSSSSSSSSSSK.",
            ".KRSSSSSSSSSSSSSSSSSSSSRK.",
            "..KRSSSSSSSSSSSSSSSSSSRK..",
            "..KDRSSSSSSSSSSSSSSSSRDK..",
            "...KDRRSSSSSSSSSSSSRRDK...",
            "....KKDRRRRRRRRRRRRDKK....",
            "......KKKKKKKKKKKKKK......",
            ".......KKDRRRRRRDKK.......",
            "......KRSSRRRRRRSSRK......",
            ".....KRSKSSSSSSSSKSRK.....",
            ".....KRSKSSSSSSSSKSRK.....",
            ".....KKK.KSSSSSSK.KKK.....",
            ".........KSSKKSSK.........",
            ".........KRRKKRRK.........",
            ".........KKK..KKK........."
        ]
    }

    // Cheek tear streams: attached to the eyes, always visible unless hovered or dozing.
    // On jump they fly up outside the temples; on notification startle they jump outward.
    Repeater {
        model: [0, 1]
        PixelSprite {
            required property int index
            objectName: "isaacStream"
            visible: !art.happy && !art.asleep
            readonly property bool isLeft: index === 0
            readonly property int streamTop: 12 + art.eyeY
            x: (art.jumping || art.startled)
                ? (isLeft ? 1 + art.eyeX : 23 + art.eyeX)
                : (isLeft ? 4 + art.eyeX : 19 + art.eyeX)
            y: art.jumping ? 4 + art.eyeY
                : art.startled ? 6 + art.eyeY
                : streamTop
            colors: art.colors
            rows: {
                if (art.jumping || art.startled) {
                    return isLeft ? ["Ft", "TT"] : ["tF", "TT"];
                }
                const out = [];
                const y0 = streamTop;
                const y1 = 15;
                for (let sy = y0; sy <= y1; sy++) {
                    const phase = ((sy - y0 - art.shownFlow) % 4 + 4) % 4;
                    const bottom = sy === y1;
                    if (phase === 0)
                        out.push(isLeft ? (bottom ? ".tF" : "tFF") : (bottom ? "Ft." : "FFt"));
                    else if (phase === 1)
                        out.push(isLeft ? (bottom ? ".tT" : "tFT") : (bottom ? "Tt." : "TFt"));
                    else
                        out.push(isLeft ? (bottom ? ".tT" : "tTT") : (bottom ? "Tt." : "TTt"));
                }
                return out;
            }
        }
    }

    // Startled cheek streams (paired with the jumped outer beads during notify startle).
    Repeater {
        model: [0, 1]
        PixelSprite {
            required property int index
            objectName: "isaacStartleStream"
            visible: !art.happy && !art.asleep && art.startled
            readonly property bool isLeft: index === 0
            x: isLeft ? 4 + art.eyeX : 19 + art.eyeX
            y: 12 + art.eyeY
            colors: art.colors
            rows: isLeft ? ["tFF", "tTT", ".tT"] : ["FFt", "TTt", "Tt."]
        }
    }

    // Sad angled eyebrows (/ \) above the eyes (relaxed on hover, hidden when eyes shut).
    Repeater {
        model: [0, 1]
        PixelSprite {
            required property int index
            objectName: "isaacBrow" + index
            visible: !art.eyesShut && !art.musicBeat
            readonly property bool isLeft: index === 0
            x: (isLeft ? 4 : 18) + art.eyeX
            y: (art.happy ? 6 : 5) + art.eyeY
            colors: art.colors
            rows: art.happy ? [".KK."]
                : (isLeft ? ["..KK", "KK.."] : ["KK..", "..KK"])
        }
    }

    // Huge black eyes set wide apart with a white glint each (taller when startled/waiting,
    // squeezed shut happily on the music up-beat, closed lines on blink/doze).
    Repeater {
        model: [0, 1]
        PixelSprite {
            required property int index
            objectName: "companionEye" + index
            readonly property bool isLeft: index === 0
            x: (isLeft ? 4 : 18) + art.eyeX
            y: (art.eyesShut ? 10 : art.wideEyes ? 7 : 8) + art.eyeY
            colors: art.colors
            rows: art.eyesShut ? ["KKKK"]
                : art.musicBeat ? (isLeft ? ["K...", ".KK.", "K..."] : ["...K", ".KK.", "...K"])
                : art.wideEyes ? [".KK.", "KWWK", "KWWK", "KKKK", ".KK."]
                : [".KK.", "KWWK", "KWKK", "KKKK"]
        }
    }

    // Small open wailing mouth with teeth (closed line on doze, big open smile on jump).
    PixelSprite {
        objectName: "isaacMouth"
        visible: !art.happy
        x: art.jumping ? 10 : 11
        y: art.asleep ? 13 : 11
        colors: art.colors
        rows: art.asleep ? ["KKKK"]
            : art.jumping ? ["KKKKKK", "KWWWWK", "KDDDDK", ".KKKK."]
            : [".KK.", "KWWK", "KKKK"]
    }

    // Hover cheer: rosy cheeks and a small smile (`hoverMark` per pack contract).
    PixelSprite {
        objectName: "hoverMark"
        visible: art.happy
        x: 4 + art.eyeX
        y: 12
        colors: art.colors
        rows: {
            const lx = 4 + art.eyeX;
            const rx = 20 + art.eyeX;
            const span = rx - lx + 2;
            function put(arr, idx, ch) { if (idx >= 0 && idx < span) arr[idx] = ch; }
            const r0 = Array(span).fill(".");
            const r1 = Array(span).fill(".");
            // Blush at outer cheeks
            put(r0, 0, "P"); put(r0, 1, "P");
            put(r0, span - 2, "P"); put(r0, span - 1, "P");
            // Small smile centered at x=10..15 in slot coords
            put(r0, 10 - lx, "K"); put(r0, 15 - lx, "K");
            for (let sx = 11; sx <= 14; sx++) put(r1, sx - lx, "K");
            return [r0.join(""), r1.join("")];
        }
    }

    // Idle habit: 2×2 tear shot flying in `habitDirection` (frames 1..4), then splashing (5..6).
    PixelSprite {
        objectName: "isaacShot"
        visible: art.shooting && art.habitFrame >= 1 && art.habitFrame <= 4
        readonly property int rx: [0, 21, 23, 24, 24][Math.min(4, art.habitFrame)]
        x: art.habitDirection > 0 ? rx : art.slotSize - rx - 2
        y: [0, 10, 10, 11, 13][Math.min(4, art.habitFrame)]
        colors: art.colors
        rows: art.habitDirection > 0 ? ["WT", "Tt"] : ["TW", "tT"]
    }

    PixelSprite {
        objectName: "isaacSplash"
        visible: art.shooting && art.habitFrame >= 5
        readonly property int rx: 23
        x: art.habitDirection > 0 ? rx : art.slotSize - rx - 3
        y: 13
        colors: art.colors
        rows: art.habitFrame === 5
            ? [".t.", "tFT", ".t."]
            : ["t.t", "...", "t.t"]
    }
}
