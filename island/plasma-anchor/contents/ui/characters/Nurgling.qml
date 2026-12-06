import QtQuick

// Nurgling (Warhammer 40k / Age of Sigmar daemon of Nurgle) at 26 px on HabitCharacter:
// a squat, round, pot-bellied little daemon with sickly pale yellow-green 4-tone skin,
// one crooked slate-bone horn, a heavy brow over small beady mischievous eyes, a huge
// curved grin full of pointy teeth, stubby arms and splayed feet, and a bloated paunch
// with a glowing chartreuse pustule/sore and navel.
//
// Pointer following: eyes follow L/R/U/D by whole pixels and the body leans ±1 px.
// Hover (hoverMark): happy squinted eyes and a gross pink tongue poked out.
// Idle habit: a giggle — body jiggles horizontally by whole pixels with happy squinted
// eyes while a little fly circles the crooked horn.
// Doze: eyes closed, peaceful sleeping mouth with a pale-green snot bubble, fly perched.
// Waiting: wide bright eyes staring straight at you.
// Reactions: music → eyes squeeze shut happily and grin widens on the up-beat;
// notification startle → eyes go wide, mouth makes an "o", and the fly zips off;
// jump → stubby arms fly up with a huge wide grin while airborne.
HabitCharacter {
    id: art
    slotSize: 26
    gazeScale: 1
    habitFrames: 8
    habitInterval: 110

    readonly property int eyeX: gazePx(gazeX, 0.7, -1, 1)
    readonly property int eyeY: gazePx(gazeY, 0.7, -1, 1)
    readonly property int leanX: gazePx(gazeX, 0.45, -1, 1)
    readonly property bool giggling: habitFrame > 0
    readonly property var laughSteps: [0, -1, 1, -1, 1, -1, 1, -1, 0]
    readonly property real open: face ? face.blink * face.lid : 1
    readonly property bool eyesShut: asleep || open < 0.5
    readonly property bool isWaiting: mood === "waiting"
    readonly property bool startled: !!face && face.startled
    readonly property bool jumping: !!face && face.reaction === "jump"
    readonly property bool musicBeat: !!face && face.bobbing && face.bobPx > 0
    readonly property bool squint: !eyesShut && !startled && !isWaiting && (happy || giggling || musicBeat)
    readonly property bool wideEyes: !happy && !eyesShut && !musicBeat && (startled || isWaiting)

    readonly property var colors: ({
        // 1 px dark outline & 4-tone sickly pale yellow-green skin
        "K": "#1d2414",
        "H": "#f2f7c8",
        "L": "#d6e290",
        "G": "#b2c466",
        "g": "#7f9442",
        "d": "#4f6026",
        // Crooked horn (slate-bone from Games Workshop miniature)
        "I": "#ece8cc",
        "B": "#bfc2a6",
        "b": "#7c887a",
        "J": "#4a564c",
        // Beady eyes & glint
        "Y": "#edf56a",
        "y": "#a8be3a",
        "E": "#12140c",
        "W": "#ffffff",
        // Grin, teeth, tongue & belly sore
        "M": "#230a12",
        "m": "#5c1f2e",
        "T": "#fff6dc",
        "t": "#d4c294",
        "r": "#9e3c52",
        "p": "#d86c82",
        "P": "#f49aa8",
        // Glowing pustule & sleeping snot bubble
        "Z": "#f4ff70",
        "z": "#a6ce38",
        "S": "#d4f69c",
        "s": "#82b444",
        // Nurgle fly
        "F": "#6e7a58",
        "w": "#d0e4e8"
    })

    readonly property var restRows: [
        "..........................",
        "................KK........",
        "...............KIBK.......",
        "..............KIBbK.......",
        "..............KBbJK.......",
        "........KKKKKKKJJbKK......",
        "......KKLLLLLLLLGGKK......",
        ".....KLddHHHLLLLHHddgK....",
        "....KLYYYYdGGGGdYYYYgK....",
        "....KLYYYYGGddGGYYYYgK....",
        "....KLyyyyGGGGGGyyyygK....",
        "....KGKMMGGGGGGGGMMKgK....",
        "....KGKMTMTMMMMTMTMKgK....",
        ".....KKMmmmmMMmmmmMKK.....",
        "...KLGKMtMMTMMTMMtMKgGK...",
        "..KLGGKdMMMMMMMMMMdKGGgK..",
        "..KGGgKGGGGLLLLGGGGKgGGK..",
        "..KKKKKGGLLHHHHHHLLGKKKK..",
        ".....KGGLLHHLLGrZzGLK.....",
        ".....KGLGGGGGGGrZzzrK.....",
        ".....KGGzGdGGGGgrrrgK.....",
        ".....KgGGGGGGGGGGGGdK.....",
        "......KdgGGGGGGGGgdK......",
        ".....KGgKddddddddKgGK.....",
        "....KLGgK..KKKK..KgGgK....",
        "....KKKKK........KKKKK...."
    ]

    // Airborne jump pose: stubby arms flung up (cols 1..4 & 21..24) and huge wide grin.
    readonly property var jumpRows: [
        "..........................",
        "................KK........",
        "...............KIBK.......",
        "..............KIBbK.......",
        "..............KBbJK.......",
        "........KKKKKKKJJbKK......",
        "......KKLLLLLLLLGGKK......",
        ".....KLddHHHLLLLHHddgK....",
        "....KLYYYYdGGGGdYYYYgK....",
        "....KLYYYYGGddGGYYYYgK....",
        ".KK.KLyyyyGGGGGGyyyygK.KK.",
        ".KLGKKGMMGGGGGGGGMMKKKgGK.",
        ".KGGKKTMTMMMMMMMMTMTKKGGK.",
        "..KGGKMmmmmmmmmmmmmMKGGK..",
        "..KKKMtMMTMMTMMTMMTMMKKK..",
        ".....KKdMMMMMMMMMMdKK.....",
        ".....KGGGGGLLLLGGGGGK.....",
        ".....KGGLLHHHHHHLLGGK.....",
        ".....KGGLLHHLLGrZzGLK.....",
        ".....KGLGGGGGGGrZzzrK.....",
        ".....KGGzGdGGGGgrrrgK.....",
        ".....KgGGGGGGGGGGGGdK.....",
        "......KdgGGGGGGGGgdK......",
        ".....KGgKddddddddKgGK.....",
        "....KLGgK..KKKK..KgGgK....",
        "....KKKKK........KKKKK...."
    ]

    Item {
        objectName: "nurglingBody"
        x: art.giggling ? art.laughSteps[art.habitFrame] : art.leanX
        width: art.slotSize
        height: art.slotSize

        PixelSprite {
            objectName: "companionBody"
            colors: art.colors
            rows: art.jumping ? art.jumpRows : art.restRows
        }

        // Left & right eye sockets + movable 2×2 beady pupils with white glint.
        Repeater {
            model: [6, 16]
            PixelSprite {
                required property int modelData
                required property int index
                x: modelData
                y: art.wideEyes ? 7 : 8
                colors: art.colors
                rows: art.eyesShut ? ["GGGG", "KKKK", "GGGG"]
                    : art.squint ? ["GGGG", ".EE.", "E..E"]
                    : art.wideEyes ? [".YY.", "YYYY", "YYYY", "yyyy"]
                    : ["YYYY", "YYYY", "yyyy"]

                PixelSprite {
                    objectName: "companionEye" + parent.index
                    visible: !art.eyesShut && !art.squint
                    x: 1 + art.eyeX
                    y: (art.wideEyes ? 1 : 0) + art.eyeY
                    colors: art.colors
                    rows: ["EW", "EE"]
                }
            }
        }

        // Mouth expressions layered cleanly over the lower face:
        // - startled: surprised "o"
        // - doze: peaceful closed sleep + pale-green snot bubble
        // - musicBeat: extra-wide gleeful grin
        // - giggling: wide laughing maw
        PixelSprite {
            objectName: "nurglingMouth"
            visible: !art.happy && !art.jumping && (art.startled || art.asleep || art.musicBeat || art.giggling)
            x: 6
            y: 11
            colors: art.colors
            rows: art.startled ? [
                "GGGGGGGGGGGGGG",
                "GGGGKKMMKKGGGG",
                "GGGKMmmmmMKGGG",
                "GGGKMmmmmMKGGG",
                "GGGGKKMMKKGGGG"
            ] : art.asleep ? [
                "GGGGGGGGGGGGGG",
                "GGGGGGKKGGGGGG",
                "GGGGGKWWSSGGGG",
                "GGGGGMKSsKGGGG",
                ".GGGGGGKKGGGG."
            ] : [
                "KMMGGGGGGGGMMK",
                "KMTMTMMMMTMTMK",
                "KMmmmmmmmmmmMK",
                "KMtMMTMMTMMtMK"
            ]
        }

        // Tongue poked out on hover (`hoverMark` per companion contract).
        PixelSprite {
            objectName: "hoverMark"
            visible: art.happy && !art.asleep
            x: 11
            y: 13
            colors: art.colors
            rows: [
                ".KK.",
                "KrpK",
                "KrPK",
                "KrpK",
                ".KK."
            ]
        }
    }

    // One of Nurgle's flies: circles the crooked horn while giggling,
    // rests on the horn while dozing, and zips off on notification startle.
    readonly property var flyPath: [[0, 0], [14, 1], [17, 0], [20, 1], [21, 3], [20, 5], [16, 4], [13, 3], [15, 1]]
    PixelSprite {
        objectName: "nurglingFly"
        readonly property var at: art.startled ? [23, 1]
            : art.asleep ? [17, 0]
            : art.flyPath[art.habitFrame]
        visible: art.startled || art.asleep || (art.giggling && !art.happy)
        x: at[0]
        y: at[1]
        colors: art.colors
        rows: art.asleep ? [".w.", "wEF"]
            : art.startled ? ["w.w", ".EF"]
            : art.habitFrame % 2 ? ["w.w", ".EF"] : [".w.", "FEw"]
    }
}
