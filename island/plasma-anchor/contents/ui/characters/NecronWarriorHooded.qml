import QtQuick

// Necron Warrior (Warhammer 40,000) at 26 px on HabitCharacter:
// head-dominant composition so it reads immediately at 1× on #0b0b0c:
// pharaoh/tombstone silhouette — flat-topped raised ridged carapace crest with a bright
// central vertical highlight ridge and angular shoulders; straight flat metal hood plates
// with 3 horizontal ridge lines dropping from temples to below the jaw and flaring outward
// like a nemes at the bottom; inside the hood sits a narrow downward-pointing wedge face
// with an angry "\ /" brow, deep black angled eye sockets lit by bright green 3×2 eyes
// + 1 px OSL bleed, sharp angular cheekbones with dark hollow slots beneath, an inverted-V
// nasal cavity above a solid maxilla bar, and a long narrow jaw with vertical grille slats
// tapering to a narrow chin. Narrow neck cables and collar below; no arms and no gun at rest.
//
// Pointer following: eyes slide L/R/U/D inside the deep black angled sockets plus a 1 px head turn.
// Blink: eye glow narrows to a 1 px slit. Hover (hoverMark): eyes flare to fill the angled sockets.
// Idle habit: Gauss Flayer rises into view at the gaze side, charges, fires its beam, lowers out.
// Doze: stasis ember at the bottom of each socket.
// Waiting: static bright eyes straight at you.
// Reactions: music → eye glow brightens on the up-beat; notification startle → eyes flare
// white-green + 1 px green scan line across the face; jump → eyes full bright + green glow
// under the jaw while airborne.
HabitCharacter {
    id: art
    slotSize: 26
    gazeScale: 1
    habitFrames: 5
    habitInterval: 125

    readonly property int eyeX: (asleep || isWaiting || startled) ? 0 : gazePx(gazeX, 0.7, -1, 1)
    readonly property int eyeY: (asleep || isWaiting || startled) ? 0 : gazePx(gazeY, 0.7, -1, 1)
    readonly property int headX: (asleep || isWaiting || startled) ? 0 : gazePx(gazeX, 0.45, -1, 1)
    readonly property real open: face ? face.blink * face.lid : 1
    readonly property bool blinkDim: !asleep && !happy && !isWaiting && !startled && !jumping && open < 0.5
    readonly property bool isWaiting: mood === "waiting"
    readonly property bool startled: !!face && face.startled
    readonly property bool jumping: !!face && face.reaction === "jump"
    readonly property bool musicBeat: !!face && face.bobbing && face.bobPx > 0

    // Directional Gauss Flayer habit: rises into view at the gaze side, fires, and lowers out.
    property int habitDirection: 1
    onHabitStarted: habitDirection = gazeX < 0 ? -1 : 1
    readonly property bool firing: !happy && !asleep && habitFrame > 0

    // High-contrast living metal (#2a2e33 shadows -> #d6dde2 highlights) + deep #020303 voids;
    // Gauss green is the only saturated colour.
    readonly property var colors: ({
        "O": "#0c0e11", // 1 px dark outline
        "x": "#020303", // deepest black eye socket / nasal / cheek / grille void
        "D": "#2a2e33", // dark gunmetal shadow
        "M": "#535a64", // mid gunmetal steel
        "S": "#96a0ad", // living-metal silver
        "H": "#d6dde2", // bright silver highlight
        "k": "#1c2026", // Gauss flayer dark casing
        "b": "#1a5c30", // 1 px green OSL glow bleed onto cheek/brow
        "e": "#187038", // stasis dim ember
        "g": "#169c46", // darker green eye rim
        "G": "#46f580", // bright Gauss green
        "C": "#d8ffe0", // white-green core
        "W": "#f0fff4"  // startle / jump white-green flash
    })

    // Narrow strip of neck cables, collar, and top of the ribcage (no arms or gun at rest).
    PixelSprite {
        objectName: "warriorNeck"
        y: 20
        colors: art.colors
        rows: [
            "......OOMDxxxxxxDMOO......",
            ".....OMDMMOxxxxOMMDMO.....",
            "....OOMDMMDDDDDDMMDMOO....",
            "...OOMSDDMMxxxxMMDDSMOO...",
            "...OMDDxxxxxxxxxxxxDDMO...",
            "....OOOO..........OOOO...."
        ]
    }

    // Jump reaction: green glow under the jaw while airborne.
    PixelSprite {
        objectName: "warriorJumpGlow"
        visible: art.jumping
        x: 9
        y: 20
        colors: art.colors
        rows: [
            "GGCCCCGG",
            ".gGGGGg."
        ]
    }

    // Head-dominant pharaoh/tombstone Necron Warrior head (~20×20 px inside hood).
    Item {
        id: head
        objectName: "warriorHead"
        x: art.headX
        width: 26
        height: 20

        PixelSprite {
            objectName: "warriorSkull"
            colors: art.colors
            rows: [
                "........OOOOOOOOOO........",
                ".......OMSSSHHSSSMO.......",
                ".......OMSSSHHSSSMO.......",
                "......OOMSSSHHSSSMOO......",
                "....OOMMMSSSHHSSSMMMOO....",
                "...OOMSDDDSSHHSSDDDSMOO...",
                "...OMSMSMMSSHHSSMMSMSMO...",
                "...OMSHHSSMDHHDMSSHHSMO...",
                "...OMSOxxxSDHHDSxxxOSMO...",
                "...ODDOxxxxxHHxxxxxODDO...",
                "...OMSOxxxxxHHxxxxxOSMO...",
                "...OMSOHxxxxHHxxxxHOSMO...",
                "...OMSOHSSSSxxSSSSHOSMO...",
                "...ODDOxHSDDxxDDSHxODDO...",
                "...OMSOxxSHSHHSHSxxOSMO...",
                "..OOMSOxxDSxHHxSDxxOSMOO..",
                "..ODDSOxxDSxHHxSDxxOSDDO..",
                "..OMSMOxxxMxSSxMxxxOMSMO..",
                "..OMDDOxxDOMSSMODxxODDMO..",
                "..OOOOODDxOOOOOOxDDOOOOO.."
            ]
        }

        // Subtle 1 px green OSL bleed on the lower cheek rim directly below each eye.
        PixelSprite {
            objectName: "warriorOsl"
            visible: !art.asleep && !art.blinkDim
            x: 8
            y: 12
            colors: art.colors
            rows: (art.happy || art.musicBeat || art.jumping || art.startled)
                ? ["ggg....ggg"]
                : ["bbb....bbb"]
        }

        // Glowing green eyes inside the deep black angled sockets.
        Repeater {
            model: [0, 1]
            PixelSprite {
                required property int index
                objectName: "companionEye" + index
                visible: !art.happy
                readonly property int baseX: index === 0 ? 8 : 15
                x: art.asleep ? baseX + (index === 0 ? 0 : 1)
                    : art.blinkDim ? baseX
                    : (art.isWaiting || art.startled || art.jumping) ? baseX
                    : baseX + art.eyeX
                y: (art.asleep || art.blinkDim) ? 11
                    : (art.isWaiting || art.startled || art.jumping) ? 9
                    : 9 + art.eyeY
                colors: art.colors
                rows: art.asleep ? ["ee"]
                    : art.blinkDim ? ["gGg"]
                    : art.isWaiting ? ["GCC", "GCG"]
                    : art.startled ? ["gWW", "WCW"]
                    : art.jumping ? ["GWW", "CWC"]
                    : art.musicBeat ? ["GCG", "CGC"]
                    : ["gGg", "gCg"]
            }
        }

        // Hover: eyes flare bright green to fill the angled sockets.
        Item {
            objectName: "hoverMark"
            visible: art.happy
            width: 26
            height: 20

            Repeater {
                model: [0, 1]
                PixelSprite {
                    required property int index
                    x: index === 0 ? 7 : 14
                    y: 8
                    colors: art.colors
                    rows: index === 0
                        ? ["gGG..", "gGGGg", "GCCCG", ".gGGg"]
                        : ["..GGg", "gGGGg", "GCCCG", "gGGg."]
                }
            }
        }

        // Angry "\ /" slanted inner-brow overhang + sharp outer cheekbone pixels over the eye layer.
        PixelSprite {
            objectName: "warriorBrow"
            x: 7
            y: 8
            colors: art.colors
            rows: [
                "...SD..DS...",
                "............",
                "............",
                "H..........H"
            ]
        }

        // Notification startle: crisp 1 px green scan line across the face.
        PixelSprite {
            objectName: "warriorScanLine"
            visible: art.startled
            x: 7
            y: 12
            colors: art.colors
            rows: ["gGGGGGGGGGGg"]
        }
    }

    // Idle habit ONLY: Gauss Flayer rises into view at the gaze side, charges, fires beam, lowers out.
    PixelSprite {
        objectName: "warriorGauss"
        visible: art.firing
        readonly property var frames: [
            [],
            [
                "..............",
                "..............",
                "..............",
                "....OOOOOO....",
                "...OkkMMkkOO..",
                "..OkSSgGgSSkO.",
                "..OkDDgggDMkO.",
                "...OkkkkkkMMO.",
                "..........OO..",
                ".............."
            ],
            [
                ".OOOOOO.......",
                "OkkMMkkOO.....",
                "OkSSgGCCgkSO..",
                "OkDDggCCgkMDO.",
                ".OkkkkkkkMMO..",
                ".........OO...",
                "..............",
                "..............",
                "..............",
                ".............."
            ],
            [
                ".OOOOOO.......",
                "OkkMMkkO...g..",
                "OkSSGGCCGGGWCG",
                "OkDDggCCGGGWCG",
                ".Okkkkkkk..g..",
                "..............",
                "..............",
                "..............",
                "..............",
                ".............."
            ],
            [
                ".OOOOOO.......",
                "OkkMMkkO......",
                "OkSSGGgCGgGGGG",
                "OkDDggGCGgGGGG",
                ".Okkkkkkk.....",
                "..............",
                "..............",
                "..............",
                "..............",
                ".............."
            ],
            [
                "..............",
                "..............",
                "....OOOOOO....",
                "...OkkMMkkOO..",
                "..OkSSgGgSSkO.",
                "..OkDDgggDMkO.",
                "...OkkkkkkMMO.",
                "..........OO..",
                "..............",
                ".............."
            ]
        ]
        readonly property bool facesLeft: art.habitDirection < 0
        x: facesLeft ? 0 : 12
        y: 15
        colors: art.colors
        rows: !art.firing ? [] : facesLeft
            ? frames[art.habitFrame].map(r => r.split("").reverse().join(""))
            : frames[art.habitFrame]
    }
}
