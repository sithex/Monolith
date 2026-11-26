.pragma library

// Frames are [offset, glyph-unit x, glyph-unit y, degrees, scale].
const rest = [0, 0, 0, 0, 1];
const end = [1, 0, 0, 0, 1];
const scale = (t, s) => [t, 0, 0, 0, s];
const rotate = (t, r) => [t, 0, 0, r, 1];
const x = (t, dx) => [t, dx, 0, 0, 1];
const y = (t, dy) => [t, 0, dy, 0, 1];

// icon-motion.css:20–46. CSS uses the Bézier independently in each segment.
const pop = [460, [rest, scale(.4, 1.16), scale(.7, .96), end]];
const spin = [700, [rest, rotate(1, 360)]];
const quarter = [620, [rest, [.5, 0, 0, 45, 1.1], rotate(1, 90)]];
const wobble = [620, [rest, rotate(.18, 15), rotate(.36, -12), rotate(.54, 8), rotate(.72, -4), end]];
const left = [460, [rest, x(.45, -7), end]];
const right = [460, [rest, x(.45, 7), end]];
const leftRight = [460, [rest, x(.3, -5), x(.65, 5), end]];
const drop = [560, [rest, y(.4, 8), y(.7, -2.5), end]];
const rise = [460, [rest, y(.45, -7), end]];
const tilt = [560, [rest, rotate(.4, -16), rotate(.75, 5), end]];
const tap = [460, [rest, [.4, 3.5, 3.5, 0, .88], end]];
const pulse = [460, [rest, scale(.3, 1.12), scale(.6, .97), scale(.8, 1.04), end]];
const sip = [560, [rest, rotate(.4, -14), rotate(.75, 4), end]];
const gestures = {
    settings: spin, power: spin, sun: quarter, spark: quarter, snow: quarter,
    bell: wobble, timer: wobble, gamepad: wobble, music: wobble,
    back: left, prev: left, next: right, play: right, terminal: right, quote: right,
    download: drop, mic: rise, shelf: rise, cloud: rise, rain: rise, storm: rise, network: rise,
    moon: tilt, picker: tilt, note: tilt, clipboard: tilt,
    cursor: tap, volume: pulse, volumeOff: pulse, bluetooth: pulse, more: leftRight, coffee: sip
};
function hover(name) { return gestures[name] || pop; }

// Icon.tsx:20–45. Web Animations uses one Bézier for overall time, then linear segments.
const bounce = [rest, scale(.3, .8), scale(.65, 1.14), end];
const settle = [rest, scale(.4, .88), end];
const ring = [0, 16, -13, 9, -5, 2, 0].map((r, i) => rotate(i / 6, r));
const reactions = {
    bell: ring, gamepad: ring,
    moon: [rest, [.4, 0, 0, -28, .86], [.75, 0, 0, 8, 1.08], end],
    mic: [0, -5, 5, -3.5, 2, 0].map((dx, i) => x(i / 5, dx)),
    coffee: [rest, [.35, 0, -5, -6, 1], [.7, 0, 1, 2, 1], end],
    cursor: [rest, [.35, 3.5, 3.5, 0, .86], end],
    power: spin[1]
};
function reaction(name, effect) {
    if (effect === 'off') return settle;
    if (effect === 'on') return reactions[name] || bounce;
    if (name === 'bell') return ring;
    if (name === 'picker') return [rest, [.35, 2, -5, -14, 1], [.7, 0, 3.5, 4, 1], end];
    return bounce;
}
function origin(name) {
    switch (name) {
    case 'bell': return [28, 6];
    case 'picker': return [9, 47];
    case 'cursor': return [16, 14];
    case 'coffee': return [26, 46];
    default: return [28, 28];
    }
}
function ease(t, x1, y1, x2, y2) {
    if (t <= 0 || t >= 1) return Math.max(0, Math.min(1, t));
    let low = 0, high = 1;
    for (let i = 0; i < 14; ++i) {
        const p = (low + high) / 2, q = 1 - p;
        if (3 * q * q * p * x1 + 3 * q * p * p * x2 + p * p * p < t) low = p;
        else high = p;
    }
    const p = (low + high) / 2, q = 1 - p;
    return 3 * q * q * p * y1 + 3 * q * p * p * y2 + p * p * p;
}
function easeOut(t) { return ease(t, .23, 1, .32, 1); }
function sample(frames, t, perSegment) {
    if (!perSegment) t = easeOut(t);
    for (let i = 1; i < frames.length; ++i) {
        const a = frames[i - 1], b = frames[i];
        if (t > b[0]) continue;
        const p = (t - a[0]) / (b[0] - a[0]);
        const u = perSegment ? easeOut(p) : p;
        return [a[1] + (b[1] - a[1]) * u, a[2] + (b[2] - a[2]) * u,
                a[3] + (b[3] - a[3]) * u, a[4] + (b[4] - a[4]) * u];
    }
    return [0, 0, 0, 1];
}
