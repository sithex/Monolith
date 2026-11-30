// Profiling ONLY: loaded by the benchmark into its own KWin 6.8.3 --virtual process.
// The screencast plugin renders a *separate* scene on its own VsyncSource. Instead,
// pair the primary output texture with the virtual vblank for the SAME OutputFrame.
// No nearest-time joins. No app hooks. No frames from the desktop compositor.
#include <QImage>
#include <algorithm>
#include <atomic>
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <dlfcn.h>
#include <unistd.h>

namespace KWin {
class OutputFrame;
class Region;
enum class PresentationMode;
class GLTexture { public: QImage toImage(); };
class VirtualEglLayer { public: GLTexture *texture() const; };
}
namespace {
using namespace KWin;
using Ns = std::chrono::nanoseconds;
long long now() { return std::chrono::steady_clock::now().time_since_epoch() / Ns(1); }
template<typename T> T next(const char *name) {
    auto f = reinterpret_cast<T>(dlsym(RTLD_NEXT, name));
    if (!f) { std::fprintf(stderr, "p13h: missing %s\n", name); std::abort(); }
    return f;
}
struct Sample { OutputFrame *frame; int w, h, content, wy; long long cost; int changed_px; QImage dump_img; };
Sample sample{};
uint8_t prev_frame[1280 * 800 * 4];
bool have_prev = false;
FILE *logfile() {
    static FILE *fp = [] {
        const char *rt = std::getenv("XDG_RUNTIME_DIR");
        const char *log = std::getenv("P13C_OUTPUT_LOG");
        if (!rt || (!std::strstr(rt, "/p13h-") && !std::strstr(rt, "/p13c-") &&
                    !std::strstr(rt, "/p14s-")) || !log) std::abort();
        FILE *f = std::fopen(log, "wx");
        if (!f) std::abort();
        setvbuf(f, nullptr, _IOLBF, 0);
        return f;
    }();
    return fp;
}
}
#define END "_ZN4KWin15VirtualEglLayer8endFrameERKNS_6RegionES3_PNS_11OutputFrameE"
#define SHOW "_ZN4KWin11OutputFrame9presentedENSt6chrono8durationIlSt5ratioILl1ELl1000000000EEEENS_16PresentationModeE"
extern "C" bool output_end(VirtualEglLayer *, const Region &, const Region &, OutputFrame *) asm(END);
extern "C" bool output_end(VirtualEglLayer *layer, const Region &rendered, const Region &damage, OutputFrame *frame) {
    static auto real = next<decltype(&output_end)>(END);
    long long begin = now();
    QImage im = layer->texture()->toImage(); // OpenGL origin is bottom-left; confirm with the backdrop marker below
    if (im.size() != QSize(1280,800) || im.format() != QImage::Format_RGBA8888_Premultiplied) std::abort();
    auto red = [&](int y) { auto p=im.constScanLine(y)+4*8; return p[0]>240 && p[1]<10 && p[2]<10; };
    const bool top=red(8), bottom=red(791);
    static unsigned probes;
    if (probes++ < 12) std::fprintf(stderr,"probe end %p orientation %d %d pixel %08x / %08x\n", (void*)frame,top,bottom,im.pixel(8,8),im.pixel(8,791));
    sample = {};
    if (top != bottom) {
        auto row = [&](int y) { return im.constScanLine(top ? y : 799-y); };
        auto island = [&](int x,int y) { auto p=row(y)+4*x; return p[0]>=4 || p[2]>=4 || p[1]<=100; };
        // Scan 3 central columns (615, 640, 665) and pick the tallest contiguous span so a
        // ~24 px pointer cursor parked at (640, 29) never splits the central body height.
        int t = 800, b = 800, h = 0;
        for (int cx : {640, 615, 665}) {
            int ct = 0;
            while (ct < 800 && !island(cx, ct)) ++ct;
            int cb = ct;
            while (cb < 800 && island(cx, cb)) ++cb;
            if (cb - ct > h) {
                t = ct;
                b = cb;
                h = cb - ct;
            }
        }
        int w = 0, content = 0, wy = 0;
        if (t < 800 && h > 0) {
            // Measure width on a row where side controls (slot 0: t..t+40, slot 1: t+50..t+90)
            // cannot merge into the central body during withdrawal, and clear of rounded corners:
            //   h < 70   : closed pill / tail (side controls already gone) -> vertical midpoint
            //   70..129  : hover / late close -> gap between slot 0 and slot 1 (t+45)
            //   >= 130   : below all side buttons (t+100)
            wy = std::clamp((h >= 130) ? (t + 100) : (h >= 70) ? (t + 45) : (t + b) / 2, 0, 799);
            int l=640, r=640;
            // If cursor sits right on (640, wy), seed scan from the first island pixel near 640.
            if (!island(640, wy)) {
                for (int dx = 1; dx <= 28; ++dx) {
                    if (640 - dx >= 0 && island(640 - dx, wy)) { l = r = 640 - dx; break; }
                    if (640 + dx < 1280 && island(640 + dx, wy)) { l = r = 640 + dx; break; }
                }
            }
            if (island(l, wy)) {
                while (l>0 && island(l-1,wy)) --l;
                while (r<1280 && island(r,wy)) ++r;
                w = r - l;
            }
            // Only horizontal contrast INSIDE the actually drawn central body, inset past
            // the 28px corner radius and 1px border (x in [l+32, r-32]), below the 42px
            // topline + top margin (y >= t+52) and above the 10px bottom padding (y < b-14).
            // Use dx=3 px stride so subpixel filtering on odd/half-pixel FBO widths does not
            // halve thin-glyph contrast.
            if (w > 64) {
                const int y0 = std::max(0, t + 52), y1 = std::min(800, b - 14);
                const int x0 = std::max(0, l + 32), x1 = std::min(1277, r - 32);
                for (int y=y0; y<y1; y+=2) {
                    const auto *line=row(y);
                    for (int x=x0; x<x1; ++x) {
                        auto p=line+4*x;
                        content+=std::max(0,std::abs(p[0]-p[12])+std::abs(p[1]-p[13])+std::abs(p[2]-p[14])-12);
                    }
                }
            }
        }
        static const char *dump_dir = [] {
            const char *d = std::getenv("P13H_DUMP_DIR");
            return (d && *d && (std::strstr(d, "/p13h-") || std::strstr(d, "/p13h/") ||
                                std::strstr(d, "/p14s-") || std::strstr(d, "/p14s/"))) ? d : nullptr;
        }();
        int changed_px = -1;
        if (!have_prev) {
            for (int y = 0; y < 800; ++y) {
                std::memcpy(prev_frame + static_cast<size_t>(y) * 1280 * 4, row(y), 1280 * 4);
            }
            have_prev = true;
        } else {
            changed_px = 0;
            for (int y = 0; y < 800; ++y) {
                const uint8_t *cur = row(y);
                uint8_t *prv = prev_frame + static_cast<size_t>(y) * 1280 * 4;
                if (std::memcmp(cur, prv, 1280 * 4) != 0) {
                    for (int x = 0; x < 1280; ++x) {
                        const uint8_t *a = cur + x * 4;
                        const uint8_t *b = prv + x * 4;
                        if (std::abs(a[0] - b[0]) + std::abs(a[1] - b[1]) + std::abs(a[2] - b[2]) > 4) {
                            ++changed_px;
                        }
                    }
                    std::memcpy(prv, cur, 1280 * 4);
                }
            }
        }
        QImage dump_img;
        if (dump_dir) {
            dump_img = top ? im : im.flipped(Qt::Vertical);
        }
        sample = {frame,w,h,content,wy,now()-begin,changed_px,std::move(dump_img)};
    }
    return real(layer,rendered,damage,frame);
}
extern "C" void output_show(OutputFrame *, Ns, PresentationMode) asm(SHOW);
extern "C" void output_show(OutputFrame *frame, Ns t, PresentationMode mode) {
    static auto real = next<decltype(&output_show)>(SHOW);
    static unsigned probes;
    if (probes++ < 12) std::fprintf(stderr,"probe present %p pending %p\n",(void*)frame,(void*)sample.frame);
    if (sample.frame == frame && frame) {
        std::fprintf(logfile(), "%lld %lld %d %d %d %lld %d %d\n",
                     (long long)t.count(),now(),sample.w,sample.h,sample.content,sample.cost,sample.wy,sample.changed_px);
        if (const char *dump_dir = std::getenv("P13H_DUMP_DIR")) {
            if (!sample.dump_img.isNull()) {
                char buf[512];
                // Uncompressed captures avoid spending a refresh slot encoding a PNG.
                const bool p14s = std::strstr(dump_dir, "/p14s-") || std::strstr(dump_dir, "/p14s/");
                const char *format = p14s ? "BMP" : "PNG";
                std::snprintf(buf, sizeof(buf), "%s/frame_%lld.%s", dump_dir,
                              (long long)t.count(), p14s ? "bmp" : "png");
                sample.dump_img.save(QString::fromUtf8(buf), format, 3);
            }
        }
        sample = {};
    }
    real(frame,t,mode);
}
