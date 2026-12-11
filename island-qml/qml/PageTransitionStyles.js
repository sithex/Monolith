.pragma library

var rest = {};

var styles = {
    iris: { effect: "iris" },

    push: {
        directional: true, outgoing: true,
        pose(stage, exiting) {
            const offset = stage.incomingOffset - (exiting ? stage.pushDistance : 0);
            return stage.verticalPush ? { y: offset } : { x: offset };
        }
    },

    fade: {
        outgoing: true, incomingOnTop: true, effect: "fade",
        pose(stage, exiting) {
            const t = stage.transitionClock;
            return { opacity: exiting ? 1 - t : t };
        }
    },

    slide: {
        directional: true, outgoing: true, incomingOnTop: true,
        pose(stage, exiting) {
            const p = stage.transitionProgress;
            return exiting ? { opacity: 1 - p }
                : stage.travel(60 * (1 - p), p);
        }
    },

    zoom: {
        outgoing: true, incomingOnTop: true,
        pose(stage, exiting) {
            const p = stage.transitionProgress;
            return {
                opacity: exiting ? 1 - p : p,
                scale: exiting ? 1 + 0.06 * p : 0.94 + 0.06 * p,
                raster: true
            };
        }
    },

    wipe: { directional: true, outgoing: true, reveal: 1 },

    bands: { directional: true, outgoing: true, reveal: 2 },

    stack: {
        directional: true, outgoing: true, incomingOnTop: true,
        pose(stage, exiting) {
            const p = stage.transitionProgress;
            return exiting ? { scale: 1 - 0.05 * p, opacity: 1 - p, raster: true }
                : stage.travel(48 * (1 - p), Math.min(1, p * 1.4));
        }
    },

    flow: {
        directional: true, outgoing: true, incomingOnTop: true, effect: "flow",
        pose(stage, exiting) {
            const p = stage.transitionProgress;
            return exiting ? { opacity: 1 - p }
                : stage.travel(80 * (1 - p), p);
        }
    },

    chop: { directional: true, outgoing: true, reveal: 3 }
};
