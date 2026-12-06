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
HabitCharacter {
    id: art
    slotSize: 26
    gazeScale: 1
    habitFrames: 6
    habitInterval: 125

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
        visible: art.ready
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
}
