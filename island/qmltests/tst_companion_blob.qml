import "../plasma-anchor/contents/ui" as Panel
import QtQuick
import QtTest

// The blob's six desktop-event acts: what each one shows, that it keeps to the notch's own
// two colours, and that nothing of it is left behind.
TestCase {
    id: suite
    name: "CompanionBlob"
    width: 120
    height: 120
    visible: true
    when: windowShown

    Component {
        id: factory
        Panel.Companion {
            x: 40
            y: 40
            width: preferredSize
            height: preferredSize
            character: "blob"
            motion: true
        }
    }

    function setup() {
        const face = createTemporaryObject(factory, suite);
        compare(face.shownCharacter, "blob");
        return { face: face, art: face.art, layer: findChild(face, "blobAct"), ball: findChild(face, "companionBody") };
    }
    // Every pose of an act, in order; poses[0] is frame 1.
    function poses(s, kind) {
        s.face.react(kind);
        findChild(s.face, "companionReactionTimer").stop();
        const out = [];
        for (let f = 1; f <= s.face.events[kind].frames; f++) {
            s.face.reactionFrame = f;
            out.push(s.art.pose);
        }
        return out;
    }
    function highest(pose) { return Math.min(...pose.body.map(l => l[1])); }

    function test_every_pose_is_complete() {
        const s = setup();
        for (const kind of Object.keys(s.face.events)) {
            poses(s, kind).forEach((pose, i) => {
                const what = kind + " " + (i + 1);
                verify(pose.body.length > 0, what);
                for (const [rows, size] of [[pose.body, 5], [pose.eyes || [], 4], [pose.smiles || [], 2]])
                    for (const row of rows) {
                        compare(row.length, size, what);
                        verify(row.every(v => typeof v === "number" && isFinite(v)), what + ": " + JSON.stringify(row));
                    }
                const eyes = pose.eyes || [], smiles = pose.smiles || [];
                verify(eyes.length + smiles.length >= 2 && eyes.length <= 4, what + ": it always has a face");
                for (const [x, y, w, h] of eyes)
                    verify(x - w / 2 >= 0 && x + w / 2 <= 16 && y - h / 2 >= 0 && y + h / 2 <= 16, what + ": eyes inside the slot");
                for (const [x, y] of smiles) verify(x >= 2 && x <= 14 && y >= 4 && y <= 15, what + ": smile inside the slot");
            });
            compare(s.art.pose, s.art.restPose, kind + " ends as the resting ball");
            s.face.stopReaction();
        }
    }

    function test_done_squashes_then_springs_up_smiling() {
        const p = poses(setup(), "done");
        verify(highest(p[2]) > 10, "flat");
        compare(highest(p[3]), 0, "then at full stretch");
        verify(p[5].body[0][2] < 14, "and off the ground");
        verify(p.slice(4, 15).every(q => q.smiles.length === 2), "smiling");
    }

    function test_error_melts_with_drifting_eyes_and_re_forms() {
        const p = poses(setup(), "error");
        for (let i = 1; i < 5; i++) verify(highest(p[i]) > highest(p[i - 1]), "sinking at frame " + (i + 1));
        const side = q => Math.sign(q.eyes[0][1] - q.eyes[1][1]);
        compare(side(p[5]), 1, "left eye low");
        compare(side(p[6]), -1, "then the right one");
        verify(p[4].eyes[1][0] - p[4].eyes[0][0] > 6, "eyes slid apart");
        verify(highest(p[12]) < 1, "back up");
    }

    function test_timer_splits_bounces_in_turn_and_merges() {
        const p = poses(setup(), "timer");
        let turns = "";
        for (let i = 4; i < 20; i++) {
            const [left, right] = p[i].body;
            compare(p[i].body.length, 2);
            compare(p[i].eyes.length, 4);
            verify(left[0] + left[3] / 2 <= right[0] - right[3] / 2, "two separate blobs");
            if (left[1] === 0) turns += "L";
            if (right[1] === 0) turns += "R";
        }
        compare(turns, "LRLRLRLR");
        compare(p[22].body[0][0], 8 - 2.8, "merging again");
    }

    function test_soon_hides_and_looks_both_ways() {
        const p = poses(setup(), "soon");
        for (let i = 3; i < 12; i++) verify(highest(p[i]) >= 9, "hidden at frame " + (i + 1));
        const middle = q => (q.eyes[0][0] + q.eyes[1][0]) / 2;
        verify(middle(p[5]) < 6, "looks left");
        verify(middle(p[9]) > 10, "looks right");
    }

    function test_files_grows_a_lump_and_absorbs_it() {
        const p = poses(setup(), "files");
        compare(p[0].body.length, 1);
        for (let i = 1; i < 11; i++) {
            const [body, bud] = p[i].body;
            verify(bud[1] < body[1] && bud[2] > body[1] && bud[3] < body[3], "a smaller lump sits on top at frame " + (i + 1));
        }
        verify(p.slice(11, 15).every(q => q.body.length === 1 && q.smiles.length === 2), "absorbed, and pleased");
    }

    function test_drop_wraps_round_the_file_and_digests_it() {
        const p = poses(setup(), "drop");
        verify(p[1].body.length === 3 && highest(p[2]) < highest(p[1]), "two arms reach up round the file");
        let last = 1;
        for (let i = 3; i < 8; i++) {
            verify(p[i].inside > 0 && p[i].inside < last, "the file fades at frame " + (i + 1));
            last = p[i].inside;
        }
        verify(p[5].sheet !== undefined && p[6].sheet === undefined && p[6].bits.length > p[7].bits.length, "crumbles");
        verify(p.slice(8, 11).every(q => !q.bits.length && !q.inside), "gone");
    }

    // The act is painted in the notch's two colours and blends of them, and follows a new scheme.
    function test_colours_are_the_notch_own() {
        const s = setup();
        const ink = (x, y) => grabImage(s.face).pixel(x, y).toString();
        for (const scheme of [["#f0ebe3", "#141414"], ["#102040", "#ffd0a0"]]) {
            s.face.bodyColor = scheme[0];
            s.face.eyeColor = scheme[1];
            s.face.react("soon");
            findChild(s.face, "companionReactionTimer").stop();
            s.face.reactionFrame = 1;
            compare(ink(8, 7), scheme[0], "body");
            compare(ink(5, 11), scheme[1], "eye");
            s.face.stopReaction();
        }
    }

    function test_act_replaces_the_ball_even_while_hovered() {
        const s = setup();
        for (const hovered of [false, true]) {
            s.face.happy = hovered;
            compare(s.layer.visible, false);
            compare(s.ball.visible, true);
            for (const kind of Object.keys(s.face.events)) {
                s.face.react(kind);
                compare(s.layer.visible, true, kind);
                compare(s.ball.visible, false, kind);
                s.face.stopReaction();
                compare(s.layer.visible, false, kind + " leaves nothing behind");
                compare(s.ball.visible, true);
            }
        }
        s.face.react("jump");
        compare(s.ball.visible, true, "other reactions keep the resting art");
        s.face.stopReaction();
    }
}
