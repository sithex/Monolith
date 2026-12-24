import QtQuick

// Sonichu, the electric hedgehog Pokemon: a yellow head with side quills, black-tipped ears,
// Sonic's joined white eyes under an angry brow, a salmon muzzle, a lopsided toothy smirk and
// red cheeks that spark. Proportions and colours follow Chris Chandler's own drawings.
//
// The head stays put; pupils, nose and mouth slide over it toward the pointer. Hover: closed
// happy eyes, full grin and sparking cheeks. Habit: a spark leaps from the cheek on the
// pointer's side. The desktop events are acted out frame by frame from `actFrame`.
HabitCharacter {
    id: art
    readonly property bool actsEvents: true
    gazeScale: 1
    habitFrames: 4
    property int habitDirection: 1
    onHabitStarted: habitDirection = gazeX < 0 ? -1 : 1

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

    readonly property string eyes: {
        switch (act) {
        case "done": return at([[1, "wink"], [6, "open"], [8, "wink"], [12, "open"]], "open");
        case "error": return at([[1, "wide"], [6, "dazed"], [13, "half"], [15, "open"]], "open");
        case "timer": return at([[1, "half"], [8, "wide"], [21, "happy"]], "open");
        case "soon": return at([[1, "open"], [4, "half"], [13, "open"]], "open");
        case "files": return at([[1, "half"], [3, "open"], [11, "happy"], [15, "open"]], "open");
        case "drop": return at([[1, "wide"], [4, "open"], [5, "half"], [9, "happy"], [12, "open"]], "open");
        }
        if (asleep) return "half";
        if (startled) return "wide";
        if (happy || jumping || grooving) return "happy";
        return open < 0.3 ? "shut" : open < 0.7 ? "half" : "open";
    }
    readonly property string mouth: {
        switch (act) {
        case "done": return at([[6, "grin"], [12, "smirk"]], "smirk");
        case "error": return at([[1, "gritted"], [6, "agape"], [12, "flat"], [15, "smirk"]], "smirk");
        case "timer": return at([[1, "gritted"], [8, "agape"], [21, "grin"]], "smirk");
        case "soon": return at([[4, "gritted"], [13, "smirk"]], "smirk");
        case "files": return at([[1, "gritted"], [3, "smirk"], [11, "grin"], [15, "smirk"]], "smirk");
        case "drop": return at([[1, "agape"], [4, "gritted"], [9, "grin"], [12, "smirk"]], "smirk");
        }
        if (startled) return "agape";
        if (happy || jumping) return "grin";
        return asleep || mood === "waiting" ? "flat" : "smirk";
    }
    // Pupils in whole pixels. An act looks where the act is.
    readonly property int lookX: act === "" ? gazePx(gazeX, 1.2, -2, 2) : act === "soon" ? 2 : 0
    readonly property int lookY: act === "" ? gazePx(gazeY, 1, -1, 1) : act === "drop" && actFrame < 4 ? -1 : 0
    readonly property int noseX: act === "" ? gazePx(gazeX, 0.5, -1, 1) : act === "soon" ? 1 : 0
    readonly property int noseY: act === "" ? gazePx(gazeY, 0.5, -1, 1) : 0

    readonly property int headX: {
        switch (act) {
        case "error": return actFrame < 6 ? (actFrame % 2 ? -1 : 1) : at([[12, -1], [13, 1], [14, 0]], 0);
        case "timer": return actFrame >= 5 && actFrame < 9 ? (actFrame % 2 ? 0 : 1) : 0;
        // Leans back a pixel at a time, trembles at full stretch, then lets go.
        case "soon": return actFrame < 6 ? -Math.ceil(actFrame / 2) : actFrame < 13 ? -3 - actFrame % 2 : at([[13, 2], [14, 1], [15, 0]], 0);
        // Out of the right side and back in from the left.
        case "files": return at([[1, -2], [3, 6], [4, 17], [5, 27], [7, -27], [8, -17], [9, -7], [10, 2], [11, 0]], 0);
        }
        return 0;
    }
    readonly property int headY: {
        switch (act) {
        case "done": return actFrame >= 6 && actFrame < 8 ? 1 : 0;
        case "timer": return at([[1, 1], [5, 2], [9, 0]], 0);
        case "drop": return at([[4, 2], [6, 0]], 0);
        }
        return asleep ? 2 : mood === "waiting" ? 1 : 0;
    }
    readonly property bool struck: act === "timer" && actFrame >= 9 && actFrame < 21
    readonly property bool frazzled: act === "error" && actFrame < 14
    readonly property int cheekGlow: {
        if (act === "timer") return actFrame < 9 ? Math.ceil(actFrame / 3) : actFrame < 21 ? 3 : 1;
        if (act === "drop") return actFrame >= 5 && actFrame < 9 ? 2 : 0;
        return act === "" && happy ? 1 : 0;
    }

    readonly property var plain: ({
        "K": "#2a1a08", "k": "#221c26", "e": "#6a6078", "Y": "#fedb22", "L": "#fff08a", "y": "#d79a12",
        "W": "#ffffff", "w": "#cfd6dc", "G": "#2fae4a", "g": "#17702c", "T": "#ffffff",
        "P": "#f0957c", "p": "#c9674f", "R": "#e8262a", "r": "#7c1512"
    })
    readonly property var flash: Object.assign({}, plain, { "Y": "#fff6b8", "L": "#ffffff", "y": "#fedb22", "K": "#8a5c10", "P": "#ffc9b4", "p": "#f0957c" })
    readonly property var burnt: Object.assign({}, plain, { "Y": "#6b5a34", "L": "#8d7a4c", "y": "#453a22", "P": "#8f6253", "p": "#6a463b", "R": "#8a3230" })
    readonly property var skin: {
        if (act === "error") return actFrame < 6 ? (actFrame % 2 ? flash : plain) : actFrame < 14 ? burnt : plain;
        return struck && actFrame % 4 < 2 ? flash : plain;
    }
    readonly property var electric: ({ "Y": "#fedb22", "S": "#fff6a8", "T": "#ffffff", "o": "#f39a1c" })

    Item {
        width: 26
        height: 26
        clip: true

        Item {
            objectName: "sonichuHead"
            x: art.headX
            y: art.headY
            width: 26
            height: 26

            // Quills blown upright by the short circuit.
            PixelSprite {
                visible: art.frazzled
                x: 7
                colors: art.skin
                rows: [
                    ".K....K....K",
                    "KYK..KYK..KYK",
                    "KYYK.KYK.KYYK",
                    ".KYYKYYYKYYK.",
                    ".KYYYYYYYYYK."
                ]
            }
            PixelSprite {
                colors: art.skin
                rows: [
                    "KeeK..................KeeK",
                    "KeeeK................KeeeK",
                    ".KkkeK..............KekkK.",
                    ".KkkkeK.....KK.....KekkkK.",
                    "..KYYYLK..KKLLKK..KYYYyK..",
                    "..KyYYYLKKLLYYLLKKYYYYyK..",
                    "...KyYYYLLYYYYYYLYYYYyK...",
                    "....KYYYYYYYYYYYYYYYyK....",
                    "...KLYYYYYYYYYYYYYYYYyK...",
                    "...KYYYYYYYYYYYYYYYYYyK...",
                    "..KLYYYYYYYYYYYYYYYYYYyK..",
                    "..KYYYYYYYYYYYYYYYYYYYyK..",
                    ".KLYYYYYYYYYYYYYYYYYYYYyK.",
                    "KyyyYYYYYYYYYYYYYYYYYYyyyK",
                    ".KKKYYYYYYYYYYYYYYYYYyKKK.",
                    "..KLYYYYYYYYYYYYYYYYYYyK..",
                    "..KYYYYYYYYYYYYYYYYYYYyK..",
                    ".KLYYYYYYYYYYYYYYYYYYYYyK.",
                    "KyyyYYYYYYYYYYYYYYYYYYyyyK",
                    ".KKKyYYYYYYYYYYYYYYYYyKKK.",
                    "....KyYYYYYYYYYYYYYYyK....",
                    ".....KyyYYYYYYYYYYyyK.....",
                    "......KKyyyyyyyyyyKK......",
                    "........KKKKKKKKKK........"
                ]
            }

            // Eye whites, then pupils, then brow and muzzle over them, so pupils slide behind both.
            PixelSprite {
                x: 4
                y: 7
                colors: art.skin
                rows: [
                    "..................",
                    ".WWW..........WWW.",
                    ".WWWWWW....WWWWWW.",
                    ".WWWWWWWWWWWWWWWW.",
                    ".WWWWWWWWWWWWWWWW.",
                    ".WWWWWWWWWWWWWWWW.",
                    "..wWWWWWWWWWWWWw.."
                ]
            }
            Repeater {
                model: [8, 15]
                PixelSprite {
                    required property int modelData
                    required property int index
                    objectName: "companionEye" + index
                    visible: art.eyes === "open" || art.eyes === "half" || art.eyes === "wide" || (art.eyes === "wink" && index === 0)
                    x: modelData + art.lookX
                    y: 10 + art.lookY
                    colors: art.plain
                    rows: art.eyes === "wide" ? ["...", ".k.", ".k."] : ["TGG", "GkG", "GkG", "ggg"]
                }
            }
            PixelSprite {
                x: 4
                y: 14
                colors: art.skin
                rows: [
                    "RR.PPPPPPPPPPPP.RR",
                    "RRPPPPPPPPPPPPPPRR",
                    ".PPPPPPPPPPPPPPPP.",
                    ".PPPPPPPPPPPPPPPP.",
                    ".pPPPPPPPPPPPPPPp.",
                    "..pPPPPPPPPPPPPp..",
                    "...ppPPPPPPPPpp...",
                    ".....pppppppp....."
                ]
            }
            PixelSprite {
                objectName: "sonichuBrow"
                x: 4
                y: 6
                colors: art.skin
                rows: {
                    switch (art.eyes) {
                    case "wide": return [
                        ".KKKK........KKKK.",
                        ".WWWWK......KWWWW.",
                        ".WWWWWK....KWWWWW.",
                        ".WWWWWWKKKKWWWWWW."
                    ];
                    case "half": return [
                        "",
                        ".KKK..........KKK.",
                        ".YYYKK......KKYYY.",
                        ".YYYYYKK..KKYYYYY.",
                        ".yyyyyyyKKyyyyyyy.",
                        ".KKKKKKKWWKKKKKKK."
                    ];
                    case "shut": return [
                        "",
                        ".KKK..........KKK.",
                        ".YYYKK......KKYYY.",
                        ".YYYYYKK..KKYYYYY.",
                        ".YYYYYYYKKYYYYYYY.",
                        ".YYYYYYYYYYYYYYYY.",
                        ".KKKKKKYYYYKKKKKK.",
                        "..yyyyyYYYYyyyyy.."
                    ];
                    case "happy": return [
                        "",
                        "..................",
                        ".YYYYYYYYYYYYYYYY.",
                        ".YYKKKYYYYYYKKKYY.",
                        ".YKYYYKYYYYKYYYKY.",
                        ".KYYYYYKYYKYYYYYK.",
                        ".YYYYYYYYYYYYYYYY.",
                        "..yyyyyYYYYyyyyy.."
                    ];
                    case "wink": return [
                        "",
                        ".KKK........YYYYY.",
                        "....KK....YYYYYYY.",
                        "......KK.YYYKKKYY.",
                        "........KYYKYYYKY.",
                        ".........YKYYYYYK.",
                        ".........YYYYYYYY.",
                        ".........YYyyyyy.."
                    ];
                    case "dazed": return [
                        "",
                        ".KKKKK......KKKKK.",
                        ".WWWWWK....KWWWWW.",
                        ".WkWWWkWKKWkWWWkW.",
                        ".WWkWkWWWWWWkWkWW.",
                        ".WWWkWWWWWWWWkWWW.",
                        ".WWkWkWWWWWWkWkWW.",
                        "..kWWWkWWWWkWWWk.."
                    ];
                    }
                    return [
                        "",
                        ".KKK..........KKK.",
                        "....KK......KK....",
                        "......KK..KK......",
                        "........KK........"
                    ];
                }
            }
            PixelSprite {
                x: 10 + art.noseX
                y: 13 + art.noseY
                colors: art.plain
                rows: [".kkkk.", "kTkkkk", ".kkkk."]
            }
            PixelSprite {
                objectName: art.happy ? "hoverMark" : "sonichuMouth"
                x: 6 + (art.mouth === "smirk" ? art.noseX : 0)
                y: 17
                colors: art.plain
                rows: {
                    switch (art.mouth) {
                    case "grin": return [
                        "KKKKKKKKKKKKKK",
                        ".KWWWKWWWKWWK.",
                        "..KWWWWWWWWK..",
                        "...KKKKKKKK..."
                    ];
                    case "gritted": return [
                        ".KKKKKKKKKKKK.",
                        ".KWWKWWKWWKWK.",
                        ".KWWKWWKWWKWK.",
                        ".KKKKKKKKKKKK."
                    ];
                    case "agape": return [
                        "...KKKKKKKK...",
                        "..KrrrrrrrrK..",
                        "..KrrrrrrrrK..",
                        "..KrrRRRRrrK..",
                        "...KKKKKKKK..."
                    ];
                    case "flat": return ["", "....KKKKKKK..."];
                    }
                    return [
                        "............KK",
                        ".........KKWK.",
                        ".....KKKKWWWK.",
                        "....KWWWWWKK..",
                        ".....KKKKK...."
                    ];
                }
            }
            Repeater {
                model: 2
                PixelSprite {
                    required property int index
                    visible: art.cheekGlow > 0
                    x: (index ? 21 : 5) - (implicitWidth >> 1)
                    y: 15 - (implicitHeight >> 1)
                    colors: art.electric
                    rows: art.cheekGlow > 2 ? ["..S.S..", ".SYTYS.", "SYTTTYS", ".YTTTY.", "SYTTTYS", ".SYTYS.", "..S.S.."]
                        : art.cheekGlow > 1 ? ["S.Y.S", ".YTY.", "YTTTY", ".YTY.", "S.Y.S"]
                        : ["S.S", ".T.", "S.S"]
                }
            }
        }

        // Habit: a spark leaps from the cheek on the pointer's side.
        PixelSprite {
            objectName: "sonichuSpark"
            readonly property var hop: [null, [20, 12], [21, 7], [22, 3], [23, 0]][art.habitFrame] ?? null
            visible: hop !== null && !art.happy && art.act === ""
            x: hop ? (art.habitDirection > 0 ? hop[0] : 26 - hop[0] - implicitWidth) : 0
            y: hop ? hop[1] : 0
            colors: art.electric
            rows: art.habitFrame === 1 ? ["S.S", ".T.", "S.S"] : art.habitFrame === 2 ? [".YS", "YT.", ".TY", "SY."] : art.habitFrame === 3 ? ["S.Y", ".T.", "Y.S"] : ["S", ".Y"]
        }

        // done: a spark pops off the winking side's ear.
        PixelSprite {
            readonly property int pop: art.act === "done" ? (art.actFrame < 6 ? art.actFrame : art.actFrame >= 8 && art.actFrame < 13 ? art.actFrame - 7 : 0) : 0
            visible: pop > 0
            x: [0, 20, 19, 17, 16, 15][pop]
            y: [0, 0, 0, 1, 0, 0][pop]
            colors: art.electric
            rows: pop < 3 ? ["S.S.S", ".STS.", "STTTS", ".STS.", "S.S.S"] : pop < 5 ? ["S.S", ".T.", "S.S"] : ["S"]
        }

        // error: smoke curls off the scorched quills.
        PixelSprite {
            visible: art.act === "error" && art.actFrame >= 6 && art.actFrame < 15
            x: 10 + art.actFrame % 2
            y: Math.max(0, 9 - art.actFrame)
            colors: ({ "m": "#e4e1ea", "n": "#a5a1b0" })
            rows: art.actFrame % 4 < 2 ? [".mmm..", "mmn...", ".mmn..", "..mmm.", "..nmm.", ".mmn.."] : ["..mmm.", "..nmm.", ".mmn..", "mmn...", ".mmm..", "..mmn."]
        }

        // timer: Thunderbolt down both sides of the head.
        Repeater {
            model: 2
            PixelSprite {
                required property int index
                readonly property bool swapped: (art.actFrame >> 1) % 2 === 1
                visible: art.struck
                x: index ? 26 - implicitWidth : 0
                colors: art.electric
                rows: {
                    const bolt = swapped ? [
                        "..YTY.", "..YTY.", ".YTY..", ".YTY..", "YTTTTY", ".YYTTY", "..YTY.", "..YTY.", ".YTY..", ".YTY..", "YTTTY.", ".YYTTY", "...YTY",
                        "..YTY.", "..YTY.", ".YTY..", "YTTTTY", ".YYTTY", "...YTY", "..YTY.", "..YTY.", ".YTY..", ".YTY..", "YTY...", "YSYS.S", "SYTYS."
                    ] : [
                        "YTY...", "YTY...", ".YTY..", "..YTY.", ".YTTTY", "YTTYY.", "YTY...", ".YTY..", "..YTY.", "..YTY.", ".YTTTY", "YTTYY.", "YTY...",
                        ".YTY..", "..YTY.", ".YTTTY", "YTTYY.", "YTY...", ".YTY..", "..YTY.", "...YTY", "..YTY.", ".YTY..", ".YTY..", "S.YSYS", ".SYTYS"
                    ];
                    const falling = art.actFrame === 9 ? bolt.slice(0, 13) : bolt;
                    return index ? falling.map(r => r.split("").reverse().join("")) : falling;
                }
            }
        }

        // soon: speed lines stream off the back while he revs.
        PixelSprite {
            visible: art.act === "soon" && art.actFrame >= 4 && art.actFrame < 14
            x: 18
            y: 3 + (art.actFrame % 2)
            colors: ({ "c": "#d8f3ff", "d": "#6fa7c4" })
            rows: art.actFrame % 2 ? ["....cccc", "", "", "", "", ".....ccd", "", "", "", "...ccccd", "", "", "", "", "", "", "", "..ccccdd"]
                : ["..ccccd.", "", "", "", "", "...ccccd", "", "", "", ".....cc.", "", "", "", "", "", "", "", "....cccc"]
        }

        // files: the streak a dash leaves behind him.
        PixelSprite {
            readonly property int run: art.act === "files" ? art.actFrame : 0
            visible: run >= 3 && run < 11
            x: run < 7 ? Math.max(0, (run - 5) * 8) : 0
            y: 6
            colors: run === 6 || run === 10 ? ({ "Y": "#a6780a", "S": "#d79a12", "P": "#8a4a3c" }) : ({ "Y": "#fedb22", "S": "#fff08a", "P": "#f0957c" })
            rows: {
                const length = [0, 0, 0, 6, 17, 26, 20, 5, 9, 14, 3][run] ?? 0;
                return ["S", "", "YY", "YY", "", "S", "PP", "PP", "", "YY", "YY", "", "S"].map((c, i) => c ? c[0].repeat(Math.max(1, length - (i % 3) * 2)) : "");
            }
        }

        // drop: the file falls into his teeth and is zapped to sparks.
        PixelSprite {
            readonly property int bite: art.act === "drop" ? art.actFrame : 0
            visible: bite > 0 && bite < 11
            x: bite < 8 ? 9 : 7
            y: [0, 0, 5, 11, 17, 17, 15, 15, 13, 12, 11][bite] ?? 0
            colors: Object.assign({ "F": "#eef4fa", "f": "#9fb4c8", "K": "#2a3440" }, art.electric)
            rows: bite < 6 ? ["KKKKKK..", "KFFFFKK.", "KFFFFFFK", "KFffffFK", "KFFFFFFK", "KFffffFK", "KFFFFFFK", "KKKKKKKK"]
                : bite === 6 ? ["S..YY..S", ".YTTTTY.", "YTTTTTTY", "TTTTTTTT", "TTTTTTTT", "YTTTTTTY", ".YTTTTY.", "S..YY..S"]
                : bite === 7 ? ["Y..S...Y", ".STTTTS.", "..TYYT..", "STTYYTTS", "STTYYTTS", "..TYYT..", ".STTTTS.", "Y...S..Y"]
                : bite === 8 ? ["S....Y....S", "..T.....T..", "...Y.S.Y...", "", "S..T...T..S", "", "...Y.S.Y...", "..T.....T..", "S....Y....S"]
                : bite === 9 ? ["Y.........S", "", "..S.....Y..", "", "", "", "..Y.....S..", "", "S.........Y"]
                : ["S.........", "", "", "", "..........S"]
        }
    }
}
