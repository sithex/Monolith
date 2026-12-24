import QtQuick

// Isaac (The Binding of Isaac) as just his head, 26 px on HabitCharacter: a big round bald
// head, huge wet black eyes set wide apart, sad slanted brows, a toothy wail and two tear
// streams that always run, stepped in whole pixels on the notch's shared 125 ms clock.
//
// Hover dries the tears: a smile (hoverMark) and a blush. Idle habit: he recoils and shoots
// a tear toward the pointer. Desktop events are poses looked up from `reactionFrame`:
//   done   shakes his face dry, then a gap-toothed grin    error  bawls a puddle
//   timer  Brimstone: black eyes, a charge, a red beam     soon   darting eyes, chattering teeth
//   files  a coin rises over his head                      drop   swallows the file whole
HabitCharacter {
    id: art
    readonly property bool actsEvents: true
    slotSize: 26
    gazeScale: 1
    habitFrames: 6
    habitInterval: 125

    readonly property real open: face ? face.blink * face.lid : 1
    readonly property bool eyesShut: asleep || open < 0.5
    readonly property bool startled: !!face && face.startled
    readonly property bool jumping: !!face && face.reaction === "jump"
    readonly property bool musicBeat: !!face && face.bobbing && face.bobPx > 0

    // The running desktop event and its frame ("" and 0 between events).
    readonly property string act: face && face.eventOf(face.reaction) ? face.reaction : ""
    readonly property int beat: act !== "" ? face.reactionFrame : 0
    readonly property bool cheered: happy && act === ""

    // What the face does now: `squash` drops forehead rows, `dx`/`dy` move the whole head.
    readonly property var pose: Object.assign({ dx: 0, dy: 0, squash: 0, ex: 0, ey: 0, eyes: "open", mouth: "wail", brows: false, blush: false, tears: false, stuffed: false },
        act !== "" ? actPose(act, beat) : restPose())
    readonly property int eyeX: pose.ex
    readonly property int eyeY: pose.ey

    function restPose() {
        return {
            dx: shooting && habitFrame <= 2 ? -habitDirection : 0,
            ex: gazePx(gazeX, 0.7, -2, 2),
            ey: gazePx(gazeY, 0.7, -1, 1),
            eyes: eyesShut ? "shut" : happy ? "bright" : musicBeat ? "arc" : startled || mood === "waiting" ? "wide" : "open",
            mouth: asleep ? "flat" : jumping ? "laugh" : "wail",
            brows: !happy && !eyesShut && !musicBeat,
            blush: happy,
            tears: !happy && !asleep
        };
    }

    function actPose(kind, f) {
        const odd = f % 2 === 1;
        switch (kind) {
        case "done":
            if (f <= 2) return { eyes: "wide", mouth: "oh", tears: true, dy: f === 2 ? -1 : 0 };
            if (f <= 6) return { eyes: "squeeze", mouth: "flat", dx: odd ? -1 : 1 };
            if (f === 7) return { eyes: "wide", mouth: "oh" };
            if (f === 16) return { eyes: "bright", mouth: "smile", blush: true };
            return { eyes: "arc", mouth: "grin", blush: true, dy: f < 13 && odd ? -1 : 0 };
        case "error":
            if (f <= 2) return { eyes: f === 1 ? "open" : "wide", mouth: "wobble", brows: true, tears: true };
            if (f <= 13) return { eyes: "squeeze", mouth: odd ? "bawl" : "bawlWide", dx: [0, -1, 0, 1][f % 4] };
            return { eyes: f === 14 ? "shut" : "open", mouth: f === 14 ? "wail" : "wobble", brows: true, tears: true };
        case "timer":
            if (f <= 2) return { eyes: "wide", mouth: "oh" };
            if (f <= 4) return { eyes: "black", mouth: "flat" };
            if (f <= 10) return { eyes: "black", mouth: f <= 6 ? "ember" : f <= 8 ? "glow" : "blaze", dy: 1, dx: odd ? -1 : 1 };
            if (f <= 21) return { eyes: "black", mouth: "blaze", squash: 4, dy: -6, dx: f < 20 ? [0, 1, 0, -1][f % 4] : 0 };
            return { eyes: f === 22 ? "black" : f === 23 ? "shut" : "open", mouth: "oh", brows: f === 24 };
        case "soon":
            if (f <= 6) return { eyes: "wide", mouth: "wobble", brows: true, ex: f <= 2 || f > 4 ? -2 : 2 };
            if (f <= 15) return { eyes: "wide", mouth: odd ? "teeth" : "teethApart", brows: true, dx: odd ? 0 : 1 };
            return { mouth: "wobble", brows: true };
        case "files": {
            const squash = [0, 1, 3, 5][Math.min(3, f)] - (f === 15 ? 2 : f === 16 ? 4 : 0);
            return { eyes: f < 15 ? "lookUp" : "bright", mouth: f <= 3 ? "oh" : f < 15 ? "laugh" : "smile", blush: f > 3, squash: squash };
        }
        case "drop":
            if (f <= 4) return { eyes: "lookUp", mouth: "gape", ey: -1 };
            if (f <= 8) return { eyes: "squeeze", mouth: odd ? "chew" : "flat", stuffed: true, squash: odd ? 0 : 1 };
            if (f <= 10) return { eyes: "shut", mouth: "oh", dy: f === 9 ? 1 : 0 };
            return { eyes: "bright", mouth: "smile", blush: true };
        }
        return {};
    }

    // Directional tear shot habit: aimed toward the pointer side when the burst begins.
    property int habitDirection: 1
    onHabitStarted: habitDirection = gazeX < 0 ? -1 : 1
    readonly property bool shooting: !happy && !asleep && habitFrame > 0

    function shoot() {
        lastHabitAt = 0;
        startHabit();
    }

    // Whole-pixel tear flow on the shared 125 ms notch clock (`face.frame`).
    // Pauses visually on the music up-beat while keeping `flowFrame` synced to the clock.
    readonly property int flowSteps: 4
    property int flowFrame: 0
    property int pausedFlow: 0
    readonly property int shownFlow: musicBeat ? pausedFlow : flowFrame
    readonly property bool clockWanted: !!face && face.attended && face.visible && face.motion && !face.happy && !face.sleepy && !face.settled && !face.frozen && act === ""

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
        "P": "#e88e94", // blush, tongue
        "M": "#7d2b30", // inside of the mouth
        "B": "#e0212b", // Brimstone red
        "b": "#8e0f1a", // Brimstone edge
        "L": "#ff8a80", // Brimstone glow
        "G": "#f7cf4a", // coin gold
        "g": "#b97a1c", // coin shade
        "Y": "#fff3b0", // coin shine
        "w": "#c9d2e0", // paper fold
        "n": "#6f7d96"  // writing on the paper
    })

    readonly property var headRows: [
        "........KKKKKKKK........",
        ".....KKKRRRRRRRRKKK.....",
        "...KKRRHHHHHHHSSSRRKK...",
        "..KRRHHHHHSSSSSSSSSRRK..",
        ".KRRHHHSSSSSSSSSSSSSRRK.",
        ".KRHHSSSSSSSSSSSSSSSSRK.",
        "KRHHSSSSSSSSSSSSSSSSSSRK",
        "KRHSSSSSSSSSSSSSSSSSSSRK",
        "KRSSSSSSSSSSSSSSSSSSSSRK",
        "KRSSSSSSSSSSSSSSSSSSSSRK",
        "KRSSSSSSSSSSSSSSSSSSSSRK",
        "KRSSSSSSSSSSSSSSSSSSSSRK",
        "KRSSSSSSSSSSSSSSSSSSSSRK",
        "KRSSSSSSSSSSSSSSSSSSSSRK",
        "KRSSSSSSSSSSSSSSSSSSSSDK",
        "KDRSSSSSSSSSSSSSSSSSSRDK",
        ".KRSSSSSSSSSSSSSSSSSSRK.",
        ".KDRSSSSSSSSSSSSSSSSRDK.",
        "..KDRRSSSSSSSSSSSSRRDK..",
        "...KKDRRRRRRRRRRRRDKK...",
        ".....KKKDDDDDDDDKKK.....",
        "........KKKKKKKK........"
    ]

    // Cheeks full of file: a narrow skull over jowls as wide as the slot.
    readonly property var stuffedRows: [
        ".........KKKKKKKK.........",
        "......KKKRRRRRRRRKKK......",
        "....KKRRHHHHHHHHHSRRKK....",
        "...KRRHHHSSSSSSSSSSSRRK...",
        "...KRHHHSSSSSSSSSSSSSRK...",
        "...KRHHSSSSSSSSSSSSSSRK...",
        "...KRHSSSSSSSSSSSSSSSRK...",
        "...KRHSSSSSSSSSSSSSSSRK...",
        "..KRHSSSSSSSSSSSSSSSSSRK..",
        "..KRHSSSSSSSSSSSSSSSSSRK..",
        ".KRHSSSSSSSSSSSSSSSSSSSRK.",
        ".KRHHSSSSSSSSSSSSSSSSSSRK.",
        "KRHHHSSSSSSSSSSSSSSSSSSSRK",
        "KRHHPPPSSSSSSSSSSSSSPPPSRK",
        "KRHPPPPPSSSSSSSSSSSPPPPPRK",
        "KRSPPPPPSSSSSSSSSSSPPPPPRK",
        "KRSSPPPSSSSSSSSSSSSSPPPSDK",
        "KDRSSSSRSSSSSSSSSSSRSSSRDK",
        ".KDRSSRDSSSSSSSSSSDRSSRDK.",
        "..KKDRRDRRRRRRRRRRDRRDKK..",
        "....KKKKDDDDDDDDDDKKKK....",
        ".......KKKKKKKKKKKK......."
    ]

    // Left-eye rows; the right eye mirrors only "squeeze", so both glints share one light.
    readonly property var eyeRows: ({
        open: [".KKKK.", "KWWKKK", "KWWKKK", "KKKKKK", "KKKKWK", ".KKKK."],
        bright: [".KKKK.", "KWWWKK", "KWWWKK", "KWWKKK", "KKKKWK", ".KKKK."],
        wide: [".KKKK.", "KWWWKK", "KWWWKK", "KWWKKK", "KKKKKK", "KKKWWK", ".KKKK."],
        lookUp: [".KWWK.", "KKWWKK", "KKKKKK", "KKKKKK", "KKKKWK", ".KKKK."],
        black: [".KKKK.", "KKKKKK", "KKKKKK", "KKKKKK", "KKKKKK", "KKKKKK", ".KKKK."],
        arc: ["..KK..", ".KKKK.", "KK..KK", "K....K"],
        squeeze: ["KK....", ".KKK..", "...KKK", ".KKK..", "KK...."],
        shut: ["KKKKKK"]
    })
    readonly property var eyeTop: ({ open: 10, bright: 10, wide: 9, lookUp: 10, black: 9, arc: 11, squeeze: 10, shut: 13 })

    readonly property var mouthRows: ({
        wail: ["..KKKK..", ".KWWWWK.", "KMMMMMMK", "KKKKKKKK"],
        wobble: [".KK..KK.", "K..KK..K"],
        flat: ["KKKK"],
        oh: [".KK.", "KMMK", "KMMK", ".KK."],
        smile: ["K......K", ".K....K.", "..KKKK.."],
        laugh: ["KKKKKKKK", "KWWWWWWK", "KMPPPPMK", ".KKKKKK."],
        grin: ["KKKKKKKKKKKK", "KWWWWKKWWWWK", "KWWWWKKWWWWK", ".KMMPPPPMMK.", "..KKKKKKKK.."],
        bawl: ["..KKKKKKKK..", ".KWWWWWWWWK.", "KMMMMMMMMMMK", "KMMMMMMMMMMK", "KMMPPPPPPMMK", "KMPPPPPPPPMK", ".KKKKKKKKKK."],
        bawlWide: ["...KKKKKK...", "..KWWWWWWK..", ".KMMMMMMMMK.", "KMMMMMMMMMMK", "KMMMMMMMMMMK", "KMMMPPPPMMMK", "KMPPPPPPPPMK", ".KKKKKKKKKK."],
        teeth: ["KKKKKKKKKK", "KWWKWWKWWK", "KKKKKKKKKK", "KWWKWWKWWK", "KKKKKKKKKK"],
        teethApart: ["KKKKKKKKKK", "KWWKWWKWWK", "KMMMMMMMMK", "KMMMMMMMMK", "KWWKWWKWWK", "KKKKKKKKKK"],
        ember: [".KKKK.", "KbBBbK", ".KKKK."],
        glow: [".KKKKKK.", "KbBLLBbK", "KbBLLBbK", ".KKKKKK."],
        blaze: [".KKKKKKKK.", "KbBLWWLBbK", "KbBLWWLBbK", "KbBLWWLBbK", ".KKKKKKKK."],
        gape: ["...KKKKKK...", ".KKMMMMMMKK.", "KMMMMMMMMMMK", "KMMMMMMMMMMK", "KMMMMMMMMMMK", "KMMPPPPPPMMK", ".KKPPPPPPKK.", "...KKKKKK..."],
        chew: [".KKKK.", "KK..KK"]
    })
    readonly property var mouthTop: ({
        wail: 17, wobble: 18, flat: 18, oh: 17, smile: 17, laugh: 17, grin: 16, bawl: 15, bawlWide: 14,
        teeth: 16, teethApart: 16, ember: 17, glow: 17, blaze: 17, gape: 14, chew: 17
    })

    function mirrored(rows) {
        return rows.map(row => row.split("").reverse().join(""));
    }

    // files: the coin rises from behind his head, turning, and vanishes in a twinkle.
    PixelSprite {
        objectName: "isaacItem"
        visible: art.act === "files" && art.beat >= 3 && art.beat <= 14
        x: 7
        y: [6, 3, 1][art.beat - 3] || 0
        colors: art.colors
        rows: {
            if (art.beat === 14)
                return ["Y....Y....Y", "...........", "....Y.Y....", "Y....W....Y", "....Y.Y....", "...........", "Y....Y....Y"];
            const spin = art.beat % 4;
            const coin = spin === 0 ? ["....KK....", "...KYGK...", "...KYGK...", "...KYGK...", "...KYgK...", "...KGgK...", "....KK...."]
                : ["...KKKK...", "..KGGGGK..", ".KGYYGGgK.", ".KGYGGGgK.", ".KGGGGggK.", "..KggggK..", "...KKKK..."];
            if (art.beat < 6)
                return coin;
            const rays = art.beat % 2 === 0 ? ["Y........Y", "", "", "Y........Y"] : ["", "Y........Y", "", "", "", "Y........Y"];
            return coin.map((row, i) => rays[i] ? "Y" + row.slice(1, -1) + "Y" : row);
        }
    }

    Item {
        objectName: "isaacHead"
        x: 1 + art.pose.dx
        y: 2 + art.pose.dy
        width: 24
        height: 22

        PixelSprite {
            objectName: "companionBody"
            x: art.pose.stuffed ? -1 : 0
            y: art.pose.squash
            colors: art.colors
            rows: (art.pose.stuffed ? art.stuffedRows : art.headRows).filter((row, i) => i < 7 || i >= 7 + art.pose.squash)
        }

        // Tear streams hang from the eyes and stop at the edge of the face. A startle or a
        // jump throws them up as loose drops at the temples.
        Repeater {
            model: [0, 1]
            PixelSprite {
                required property int index
                objectName: "isaacStream"
                visible: art.pose.tears
                readonly property bool isLeft: index === 0
                readonly property bool thrown: art.jumping || art.startled
                x: thrown ? (isLeft ? 0 : 21) : (isLeft ? 4 : 16) + art.eyeX
                y: art.jumping ? 2 : art.startled ? 4 : 14 + art.eyeY
                colors: art.colors
                rows: {
                    if (thrown)
                        return isLeft ? ["FT.", "TTt", ".tt"] : [".TF", "tTT", "tt."];
                    const out = [];
                    for (let row = y; row < 20; row++) {
                        const band = ((row - y - art.shownFlow) % 4 + 4) % 4;
                        const line = band === 0 ? "tFFT" : band === 1 ? "tTFT" : "tTTT";
                        const skin = art.headRows[row].slice(x, x + 4);
                        out.push((isLeft ? line : art.mirrored([line])[0]).split("").map((c, i) => ".K".includes(skin[i]) ? "." : c).join(""));
                    }
                    return out;
                }
            }
        }

        Repeater {
            model: [0, 1]
            PixelSprite {
                required property int index
                objectName: "isaacStartleStream"
                visible: art.startled && art.pose.tears
                x: (index === 0 ? 4 : 16) + art.eyeX
                y: 14 + art.eyeY
                colors: art.colors
                rows: index === 0 ? ["tFFT", "tTTT", ".tT."] : ["TFFt", "TTTt", ".Tt."]
            }
        }

        Repeater {
            model: [0, 1]
            PixelSprite {
                required property int index
                objectName: "isaacBrow" + index
                visible: art.pose.brows
                x: (index === 0 ? 3 : 16) + art.eyeX
                y: 4 + art.eyeY
                colors: art.colors
                rows: index === 0 ? ["...KK", ".KKK.", "KK..."] : ["KK...", ".KKK.", "...KK"]
            }
        }

        Repeater {
            model: [0, 1]
            PixelSprite {
                required property int index
                objectName: "companionEye" + index
                x: (index === 0 ? 3 : 15) + art.eyeX
                y: art.eyeTop[art.pose.eyes] - 2 + art.eyeY
                colors: art.colors
                rows: index === 1 && art.pose.eyes === "squeeze" ? art.mirrored(art.eyeRows.squeeze) : art.eyeRows[art.pose.eyes]
            }
        }

        Repeater {
            model: [2, 19]
            PixelSprite {
                required property int modelData
                objectName: "isaacBlush"
                visible: art.pose.blush
                x: modelData
                y: 15
                colors: art.colors
                rows: ["PPP", "PPP"]
            }
        }

        PixelSprite {
            objectName: "isaacMouth"
            visible: !art.cheered
            x: 12 - width / 2
            y: art.mouthTop[art.pose.mouth] - 2
            colors: art.colors
            rows: art.mouthRows[art.pose.mouth]
        }

        PixelSprite {
            objectName: "hoverMark"
            visible: art.cheered
            x: 8
            y: 15
            colors: art.colors
            rows: art.mouthRows.smile
        }
    }

    // done: the last tears fly off as he shakes his head.
    PixelSprite {
        objectName: "isaacFling"
        visible: art.act === "done" && art.beat >= 3 && art.beat <= 6
        y: art.beat <= 4 ? 7 : 12
        x: art.beat % 2 === 1 ? 22 : 0
        colors: art.colors
        rows: art.beat % 2 === 1 ? ["..FT", "..Tt", "....", "FT..", "Tt..", "....", "...T"] : ["FT..", "Tt..", "....", "..FT", "..Tt", "....", "T..."]
    }

    // error: tears burst out sideways and pool under his chin.
    Repeater {
        model: [0, 1]
        PixelSprite {
            required property int index
            objectName: "isaacBurst"
            visible: art.act === "error" && art.beat >= 3 && art.beat <= 13
            x: index === 0 ? 0 : 20
            y: 12
            colors: art.colors
            rows: {
                const gush = [
                    ["..tTFF", ".tFTTT", "tFTTt.", "FTt...", "Tt....", "......", "FT....", "Tt...."],
                    ["..tFTT", ".tTTFF", "tTFTt.", "TFt...", "Tt....", "FT....", "Tt....", "......"],
                    ["FT.tTT", "TttTFT", ".tTFTt", "tTFt..", "TFt...", "Tt....", "......", ".FT..."]
                ][art.beat % 3];
                return index === 0 ? gush : art.mirrored(gush);
            }
        }
    }

    PixelSprite {
        objectName: "isaacPuddle"
        visible: art.act === "error" && art.beat >= 4
        readonly property int half: art.beat <= 13 ? Math.min(13, 4 + art.beat) : [10, 7, 4][Math.min(2, art.beat - 14)]
        x: 13 - half
        y: 23
        colors: art.colors
        rows: {
            const wide = 2 * half;
            const shine = art.beat % 2 === 0 ? "FFTT" : "TFFT";
            return ["..t" + "T".repeat(wide - 6) + "t..",
                    ".t" + shine.repeat(7).slice(0, wide - 4) + "t.",
                    "t".repeat(wide)];
        }
    }

    // timer: red motes are drawn into his mouth, then the beam pours out of it.
    PixelSprite {
        objectName: "isaacMotes"
        visible: art.act === "timer" && art.beat >= 5 && art.beat <= 10
        x: 3
        y: 15
        colors: art.colors
        rows: [
            ["B..................B", "", "", "", "", "", "", "", "B..................B"],
            ["", "", "..L..............L..", "", "", "", "..L..............L.."],
            ["", "", "", "....BL........LB....", "", "....BL........LB...."]
        ][art.beat % 3].map(row => row || ".")
    }

    PixelSprite {
        objectName: "isaacBeam"
        visible: art.act === "timer" && art.beat >= 11 && art.beat <= 21
        readonly property bool fading: art.beat >= 20
        x: 2
        y: 13
        colors: art.colors
        rows: {
            if (art.beat === 21)
                return Array(13).fill("..........BB..........");
            if (fading)
                return Array(13).fill("........bBLLBb........");
            const odd = art.beat % 2 === 1;
            const shaft = odd ? "......bBLWWWWLBb......" : ".....bBBLWWWWLBBb.....";
            const reach = art.beat === 11 ? 6 : 10;
            const rows = Array(reach).fill(shaft);
            if (reach === 10)
                rows.push(odd ? "....bBBLWWWWWWLBBb...." : "...bBBLLWWWWWWLLBBb...",
                          odd ? "B.bBBLLWWWWWWWWLLBBb.B" : ".bBBLLWWWWWWWWLLBBb.",
                          "bBBLLLWWWWWWWWWWLLLBBb");
            return rows;
        }
    }

    // soon: sweat rolls down both temples.
    Repeater {
        model: [0, 1]
        PixelSprite {
            required property int index
            objectName: "isaacSweat"
            visible: art.act === "soon" && art.beat >= 3 && art.beat <= 15
            x: index === 0 ? 1 : 22
            y: 2 + (art.beat + index * 5) % 8
            colors: art.colors
            rows: [".T.", "TFT", "TTt", ".t."]
        }
    }

    // drop: the file falls between his eyes into his mouth, and sinks behind the lower lip.
    PixelSprite {
        objectName: "isaacFile"
        visible: art.act === "drop" && art.beat <= 4
        x: 10
        y: [0, 5, 11, 15][art.beat - 1] || 0
        colors: art.colors
        rows: ["WWWWw.", "WWWWww", "WnnnnW", "WWWWWW", "WnnnWW", "WWWWWW", "wwwwww"].slice(0, art.beat === 4 ? 4 : 7)
    }

    // Idle habit: the tear flies in `habitDirection` (frames 1..4), then splashes (5..6).
    PixelSprite {
        objectName: "isaacShot"
        visible: art.shooting && art.habitFrame <= 4
        readonly property int reach: [0, 15, 17, 19, 20][Math.min(4, art.habitFrame)]
        x: art.habitDirection > 0 ? reach : art.slotSize - reach - width
        y: [0, 12, 11, 11, 13][Math.min(4, art.habitFrame)]
        colors: art.colors
        rows: art.habitDirection > 0 ? [".KKKK.", "KTTFFK", "KTTFFK", "KtTTTK", ".KKKK."] : [".KKKK.", "KFFTTK", "KFFTTK", "KTTTtK", ".KKKK."]
    }

    PixelSprite {
        objectName: "isaacSplash"
        visible: art.shooting && art.habitFrame >= 5
        x: art.habitDirection > 0 ? 21 : 0
        y: 13
        colors: art.colors
        rows: art.habitFrame === 5 ? ["..T..", ".TFT.", "TFFFT", ".TFT.", "..T.."] : ["T...T", ".....", "..F..", ".....", "T...T"]
    }
}
