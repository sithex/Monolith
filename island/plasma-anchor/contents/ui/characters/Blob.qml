import QtQuick
import QtQuick.Shapes

// The round companion: an ivory ball in the notch's text colour
// with two upright eyes. Draws itself from `face`, the brain in ../Companion.qml.
//
// Desktop events, all by changing shape: done squashes flat and springs up smiling; error
// melts into a puddle, eyes adrift, and pulls itself together; timer splits into two blobs
// that bounce in turn; soon sinks until only its eyes peek out and looks both ways; files
// grows a second lump on top and absorbs it; drop wraps itself round the file and digests it.
Item {
    id: art
    property Item face
    readonly property real preferredSize: 16
    readonly property real gazeScale: 1
    readonly property bool actsEvents: true
    readonly property real size: face ? face.size : 0
    // The desktop event being acted out; "" the rest of the time.
    readonly property string act: face && face.eventOf(face.reaction) ? face.reaction : ""

    Item {
        id: head
        visible: art.act === ""
        width: art.size
        height: art.size
        anchors.centerIn: parent
        // The whole head leans a little toward the pointer, the eyes a lot more.
        transform: Translate { x: art.face.quarter(art.face.shownX * .25); y: art.face.quarter(art.face.shownY * .2) }

        Rectangle {
            id: body
            objectName: "companionBody"
            x: art.size * .06
            y: art.size * .06
            width: art.size * .88
            height: art.size * .88
            radius: width / 2
            color: art.face.bodyColor
            antialiasing: true
        }

        Repeater {
            model: [.36, .64]
            Rectangle {
                required property real modelData
                required property int index
                objectName: "companionEye" + index
                readonly property real eyeH: art.size * .24 * art.face.lid * art.face.blink
                width: art.size * .12
                height: Math.max(1, eyeH)
                radius: width / 2
                x: art.size * modelData - width / 2 + art.face.shownX
                y: art.size * .52 - height / 2 + art.face.shownY + (1 - art.face.lid) * art.size * .1
                color: art.face.eyeColor
                antialiasing: true
                opacity: art.face.happy ? 0 : 1
                Behavior on opacity { NumberAnimation { duration: 140 } }
            }
        }

        // Pleased: the eyes turn into little arches while the pointer is on the notch.
        Shape {
            anchors.fill: parent
            opacity: art.face.happy ? 1 : 0
            visible: opacity > 0
            preferredRendererType: Shape.CurveRenderer
            Behavior on opacity { NumberAnimation { duration: 140 } }
            ShapePath {
                id: leftArch
                strokeColor: art.face.eyeColor
                strokeWidth: Math.max(1.2, art.size * .1)
                fillColor: "transparent"
                capStyle: ShapePath.RoundCap
                // Follows the gaze only while shown, so hidden arches never re-tessellate.
                readonly property real cx: art.size * .36 + (art.face.happy ? art.face.quarter(art.face.shownX * .5) : 0)
                readonly property real cy: art.size * .55
                readonly property real span: art.size * .085
                startX: cx - span
                startY: cy
                PathQuad { x: leftArch.cx + leftArch.span; y: leftArch.cy; controlX: leftArch.cx; controlY: leftArch.cy - art.size * .2 }
            }
            ShapePath {
                id: rightArch
                strokeColor: art.face.eyeColor
                strokeWidth: Math.max(1.2, art.size * .1)
                fillColor: "transparent"
                capStyle: ShapePath.RoundCap
                readonly property real cx: art.size * .64 + (art.face.happy ? art.face.quarter(art.face.shownX * .5) : 0)
                readonly property real cy: art.size * .55
                readonly property real span: art.size * .085
                startX: cx - span
                startY: cy
                PathQuad { x: rightArch.cx + rightArch.span; y: rightArch.cy; controlX: rightArch.cx; controlY: rightArch.cy - art.size * .2 }
            }
        }
    }

    // The acts are drawn on a 16-unit square the size of the slot, one pose per event frame:
    //   body   lumps [centre x, top, bottom, width, sag]; they flow together where they overlap
    //   eyes   open eyes [centre x, centre y, width, height]
    //   smiles closed, smiling eyes [centre x, foot y]
    //   sheet, bits, inside   the dropped file: its top y, or its crumbs, and how far digested
    // Table rows are always full length: in Qt's JavaScript engine, destructuring past an
    // array's end yields leftovers of an earlier call, not undefined.
    readonly property var pose: act ? art[act + "Pose"](Math.max(1, face.reactionFrame) - 1) : ({})

    // A drop of blob: round when `sag` is 0, slumped onto a flat foot as it nears 1.
    function lump(cx, top, bottom, width, sag) {
        const r = width / 2, waist = top + (bottom - top) * (.5 + .3 * sag);
        const foot = .552 + .4 * sag, up = waist - (waist - top) * .552, down = waist + (bottom - waist) * foot;
        return `M${cx - r} ${waist}C${cx - r} ${up} ${cx - r * .552} ${top} ${cx} ${top}`
            + `C${cx + r * .552} ${top} ${cx + r} ${up} ${cx + r} ${waist}`
            + `C${cx + r} ${down} ${cx + r * foot} ${bottom} ${cx} ${bottom}`
            + `C${cx - r * foot} ${bottom} ${cx - r} ${down} ${cx - r} ${waist}Z`;
    }
    readonly property var roundBody: [8, .96, 15.04, 14.08, 0]
    function pair(cx, y, height) { return [[cx - 2.24, y, 1.92, height], [cx + 2.24, y, 1.92, height]]; }
    function smile(cx, y) { return [[cx - 2.24, y], [cx + 2.24, y]]; }
    readonly property var restPose: ({ body: [roundBody], eyes: pair(8, 8.32, 3.84) })

    function donePose(i) {
        if (i === 15) return restPose;
        const [top, bottom, width, sag, eyeY, eyeH] = [
            [4.6, 15.2, 15.4, .3, 10, 2.4], [9.6, 15.6, 16, .6, 13, 1], [10.4, 15.6, 16, .7, 13.4, 1],
            [0, 15.6, 9, .2, 5.6, 4.6], [0, 13.4, 11, 0, 6.8, 0], [0, 13, 13, 0, 6.8, 0],
            [5.8, 15.4, 15.8, .4, 10.8, 0], [.2, 15.2, 12.2, .1, 7.8, 0], [2.8, 15.1, 15, .2, 9.8, 0], [.5, 15.04, 13.4, 0, 8.8, 0]
        ][i] || [...roundBody.slice(1), 8.8, 0];
        return { body: [[8, top, bottom, width, sag]], eyes: eyeH ? pair(8, eyeY, eyeH) : [], smiles: eyeH ? [] : smile(8, eyeY) };
    }

    function errorPose(i) {
        if (i === 15) return restPose;
        const [body, left, right] = [
            [[[8, 1.8, 15.2, 14.6, .35]], [5.6, 9.2, 3.2], [10.7, 8.2, 4]],
            [[[8, 4.2, 15.4, 15.2, .6]], [4.9, 10.8, 2.8], [11.2, 9.2, 3.6]],
            [[[8, 7.2, 15.6, 15.8, .8]], [4.2, 12.4, 2.4], [11.9, 10.6, 3.2]],
            [[[8, 9, 15.7, 16, .85]], [4, 13, 2], [12, 11.8, 2.8]],
            [[[6, 11.2, 15.8, 12, .85], [11, 10, 15.8, 10, .85]], [4, 13.6, 1.6], [12, 12.6, 2.4]],
            [[[6, 11.2, 15.8, 12, .85], [11, 10, 15.8, 10, .85]], [4, 13.6, 1.6], [12, 12.6, 2.4]],
            [[[5, 10, 15.8, 10, .85], [10, 11.2, 15.8, 12, .85]], [4, 12.6, 2.4], [12, 13.6, 1.6]],
            [[[5, 10, 15.8, 10, .85], [10, 11.2, 15.8, 12, .85]], [4, 12.6, 2.4], [12, 13.6, 1.6]],
            [[[6, 11.2, 15.8, 12, .85], [11, 10, 15.8, 10, .85]], [4, 13.6, 1.6], [12, 12.6, 2.4]],
            [[[8, 11, 15.8, 16, .85], [8, 9, 15.8, 9, .6]], [5, 13, 2], [11, 13, 2]],
            [[[8, 11, 15.7, 14.6, .85], [8, 5.6, 15.6, 9.6, .4]], [6, 11, 2.8], [10, 11, 2.8]],
            [[[8, 1.6, 15.4, 10.4, .4]], [6, 7.6, 3.4], [10, 7.4, 3.4]],
            [[[8, .1, 15.1, 12.2, .1]], [5.8, 7.2, 4.6], [10.2, 7.2, 4.6]],
            [[[8, 2.4, 15.1, 15.2, .15]], [5.7, 9.2, 3], [10.3, 9.2, 3]],
            [[[8, .7, 15.04, 13.6, 0]], [5.76, 8.2, 3.84], [10.24, 8.2, 3.84]]
        ][i];
        return { body: body, eyes: [left, right].map(e => [e[0], e[1], 1.92, e[2]]) };
    }

    // One of the two small blobs, bouncing: squashed, rising, at the top, falling.
    function bouncer(cx, beat) {
        const [top, bottom, width] = [[9.4, 15.4, 8], [4, 12, 6.6], [0, 7.2, 7.4], [3, 11, 6.6]][beat % 4];
        const y = [12.5, 8, 3.5, 7][beat % 4], tall = [1, 3, 3, 3][beat % 4];
        return { body: [cx, top, bottom, width, 0], eyes: [[cx - 1.5, y, 1, tall], [cx + 1.5, y, 1, tall]] };
    }
    function timerPose(i) {
        if (i === 23) return restPose;
        if (i >= 4 && i < 20) {
            const left = bouncer(4, i + 1), right = bouncer(12, i + 3);
            return { body: [left.body, right.body], eyes: [...left.eyes, ...right.eyes] };
        }
        // Pulling apart, and the same backwards to merge.
        const stage = Math.min(i, 23 - i);
        const [apart, top, width] = [[0, 2.6, 15.8], [2.8, 3.4, 10], [3.7, 5.2, 8.6], [4, 7.6, 7.6]][stage];
        const body = [-apart, apart].map(x => [8 + x, top, 15.2, width, .1]);
        if (stage === 3) body.push([8, 10.6, 13.6, 4, 0]);
        return { body: body, eyes: stage < 2 ? pair(8, 9, 4.6 - stage).map(e => [e[0] + (e[0] < 8 ? -1 : 1) * stage, ...e.slice(1)])
            : [2.5, 5.5, 10.5, 13.5].map(x => [x, stage === 2 ? 10 : 11.5, 1, 3]) };
    }

    function soonPose(i) {
        if (i === 15) return restPose;
        if (i >= 3 && i <= 11) {
            const look = [0, -1, -1, -1, 0, 1, 1, 1, 0][i - 3], shut = i === 7;
            return {
                body: [5, 11].map(x => [x + look * 2, shut ? 9.8 : 9, 20, 6, 0]),
                eyes: [5, 11].map(x => [x + look * 3, shut ? 13.5 : 12.5, 1.92, shut ? 1 : 3])
            };
        }
        const down = i < 3 ? [3, 6, 8.6][i] : [7.4, 3, -.9][i - 12];
        return { body: [[8, .96 + down, 15.04 + Math.max(0, down), down < 0 ? 13.2 : 14.08, 0]], eyes: pair(8, Math.min(8.32 + down, 12.6), down > 5 ? 3 : 3.84) };
    }

    function filesPose(i) {
        if (i === 15) return restPose;
        const [bodyTop, bodyWidth, budTop, budWidth, lean] = [
            [4.4, 15.4, 0, 0, 0], [6.4, 15, 4, 6.4, 0], [7.4, 14.8, 1.6, 8, 0], [7.6, 14.8, 0, 8.8, 0], [7.8, 14.8, .4, 9.4, 0],
            [7.6, 14.8, 0, 8.8, -1], [7.6, 14.8, 0, 8.8, -1], [7.6, 14.8, 0, 8.8, 1], [7.6, 14.8, 0, 8.8, 1], [7.6, 15.2, 1.8, 10, 0],
            [6.6, 15.8, 3.6, 11.6, 0], [5.2, 16, 0, 0, 0], [0, 16, 0, 0, 0], [.2, 15.6, 0, 0, 0], [1.6, 14.8, 0, 0, 0]
        ][i];
        const body = [[8, bodyTop, 15.3, bodyWidth, .15]];
        if (budWidth) body.push([8 + lean, budTop, bodyTop + 1.4, budWidth, 0]);
        return i < 10 ? { body: body, eyes: pair(8 + lean, i < 3 ? 11.6 : 11, 3) }
            : { body: body, smiles: smile(8, [12.8, 11.8, 8.8, 8.8, 9.8][i - 10]) };
    }

    function dropPose(i) {
        if (i === 11) return restPose;
        if (i < 3) {
            const reach = [8, 4.6, .6][i];
            return {
                body: [[8, [8.4, 8.6, 9.2][i], 15.4, 15.2, .3], [2, reach, 14, 4, 0], [14, reach, 14, 4, 0]],
                eyes: pair(8, [11.5, 11.5, 12][i], 3), sheet: [-2, 0, 1][i], inside: 0
            };
        }
        const [top, width] = [[.2, 15], [.6, 12.6], [1, 14.6], [.6, 13.4], [1.2, 14.6], [.96, 14.08], [4.4, 15.8], [.96, 14.08]][i - 3];
        const body = [[8, top, 15.04, width, 0]];
        if (i < 6) return { body: body, eyes: pair(8, 12, 3), sheet: 2, inside: [.75, .65, .55][i - 3] };
        const bits = [[[5, 3], [9, 3], [7, 5], [10, 6], [5, 7]], [[6, 3], [10, 4], [8, 6]]][i - 6] || [];
        return { body: body, smiles: smile(8, [11.8, 10.8, 8.8, 10.8, 8.8][i - 6]), bits: bits, inside: [.45, .32][i - 6] || 0 };
    }

    Item {
        objectName: "blobAct"
        visible: art.act !== ""
        width: 16
        height: 16
        clip: true
        scale: art.size / 16
        transformOrigin: Item.TopLeft

        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeWidth: -1
                fillColor: art.face.bodyColor
                fillRule: ShapePath.WindingFill
                PathSvg { path: (art.pose.body || []).map(l => art.lump(...l)).join("") }
            }
            // The file: paper in the notch's text colour, then a shadow inside the body.
            ShapePath {
                strokeWidth: -1
                fillColor: Qt.tint(art.face.bodyColor, Qt.alpha(art.face.eyeColor, art.pose.inside || 0))
                PathSvg {
                    path: art.pose.sheet !== undefined ? `M5 ${art.pose.sheet}h4l2 2v5h-6z`
                        : (art.pose.bits || []).map(([x, y]) => `M${x} ${y}h2v2h-2z`).join("")
                }
            }
            ShapePath {
                strokeWidth: 1
                strokeColor: art.pose.inside ? art.face.bodyColor : art.face.eyeColor
                fillColor: "transparent"
                PathSvg { path: art.pose.sheet !== undefined ? `M6 ${art.pose.sheet + 2.5}h3M6 ${art.pose.sheet + 4.5}h4` : "" }
            }
            ShapePath {
                strokeWidth: 1.6
                strokeColor: art.face.eyeColor
                fillColor: "transparent"
                capStyle: ShapePath.RoundCap
                PathSvg { path: (art.pose.smiles || []).map(([x, y]) => `M${x - 1.36} ${y}Q${x} ${y - 3.2} ${x + 1.36} ${y}`).join("") }
            }
        }
        Repeater {
            model: 4
            Rectangle {
                required property int index
                readonly property var eye: (art.pose.eyes || [])[index] || [0, 0, 0, 0]
                visible: width > 0
                x: eye[0] - width / 2
                y: eye[1] - height / 2
                width: eye[2]
                height: eye[3]
                radius: width / 2
                color: art.face.eyeColor
                antialiasing: true
            }
        }
    }
}
