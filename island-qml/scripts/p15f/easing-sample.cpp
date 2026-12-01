// Numeric preflight for migrating IconMotion.js to native QML BezierSpline.
#include <QEasingCurve>
#include <QPointF>
#include <algorithm>
#include <cmath>
#include <cstdio>

static double bezier(double p, double a, double b) {
    const double q = 1 - p;
    return 3*q*q*p*a + 3*q*p*p*b + p*p*p;
}

static double sample(double t, double x1, double y1, double x2, double y2, int iters) {
    if (t <= 0 || t >= 1) return std::clamp(t, 0., 1.);
    double lo = 0, hi = 1;
    for (int i = 0; i < iters; ++i) {
        const double p = (lo + hi) / 2;
        if (bezier(p, x1, x2) < t) lo = p;
        else hi = p;
    }
    return bezier((lo + hi) / 2, y1, y2);
}

static bool check(const char *name, double x1, double y1, double x2, double y2, bool opacity) {
    QEasingCurve native(QEasingCurve::BezierSpline);
    native.addCubicBezierSegment(QPointF(x1, y1), QPointF(x2, y2), QPointF(1, 1));
    double errOld = 0, errExact = 0, at = 0;
    for (int i = 0; i <= 10000; ++i) {
        const double t = i / 10000.;
        const double n = native.valueForProgress(t);
        const double q = sample(t, x1, y1, x2, y2, 14); // IconMotion.js
        const double r = sample(t, x1, y1, x2, y2, 52); // mathematical/CSS reference
        auto convert = [=](double value) { return opacity ? std::clamp(value, 0., 1.) : value; };
        const double e = std::abs(convert(n) - convert(q));
        if (e > errOld) { errOld = e; at = t; }
        errExact = std::max(errExact, std::abs(convert(n) - convert(r)));
    }
    std::printf("%s: 10001 samples, max delta vs JS=%.9f at %.4f; vs cubic=%.9f\n",
                name, errOld, at, errExact);
    return std::max(errOld, errExact) <= 1./255.;
}

int main() {
    bool pass = check("state/hover progress", .23, 1, .32, 1, false);
    pass &= check("appear/scale progress", .34, 1.4, .64, 1, false);
    pass &= check("appear/opacity after clamp", .34, 1.4, .64, 1, true);
    return pass ? 0 : 1;
}
