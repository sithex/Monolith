// Profiling ONLY: loaded by the benchmark into its own KWin 6.8.3 --virtual process.
// The screencast plugin renders a *separate* scene on its own VsyncSource. Instead,
// pair the primary output texture with the virtual vblank for the SAME OutputFrame.
// No nearest-time joins. No app hooks. No frames from the desktop compositor.
#include <QImage>
#include <algorithm>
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
    if (!f) { std::fprintf(stderr, "p13c: missing %s\n", name); std::abort(); }
    return f;
}
struct Sample { OutputFrame *frame; int w, h, content; long long cost; };
Sample sample{};
FILE *logfile() {
    static FILE *fp = [] {
        const char *rt = std::getenv("XDG_RUNTIME_DIR");
        if (!rt || !std::strstr(rt,"/p13c-") || !std::getenv("P13C_OUTPUT_LOG")) std::abort();
        FILE *f = std::fopen(std::getenv("P13C_OUTPUT_LOG"), "wx");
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
        auto island = [&](int x,int y) { auto p=row(y)+4*x; return p[0]>=4 || p[2]>=4; };
        int l=640,r=640,t=0,b=0;
        while (l>0 && island(l-1,20)) --l;
        while (r<1280 && island(r,20)) ++r;
        while (t<800 && !island(640,t)) ++t;
        b=t; while (b<800 && island(640,b)) ++b;
        // Only horizontal contrast INSIDE the actually drawn central body, with a full
        // corner-radius inset. No silhouette, clock, shadow, minus hover or side buttons.
        int content=0;
        for (int y=t+52; y<b-32; y+=2) {
            const auto *line=row(y);
            for (int x=l+32; x<r-32; ++x) {
                auto p=line+4*x;
                content+=std::max(0,std::abs(p[0]-p[4])+std::abs(p[1]-p[5])+std::abs(p[2]-p[6])-12);
            }
        }
        sample = {frame,r-l,b-t,content,now()-begin};
    }
    return real(layer,rendered,damage,frame);
}
extern "C" void output_show(OutputFrame *, Ns, PresentationMode) asm(SHOW);
extern "C" void output_show(OutputFrame *frame, Ns t, PresentationMode mode) {
    static auto real = next<decltype(&output_show)>(SHOW);
    static unsigned probes;
    if (probes++ < 12) std::fprintf(stderr,"probe present %p pending %p\n",(void*)frame,(void*)sample.frame);
    if (sample.frame == frame && frame) {
        std::fprintf(logfile(), "%lld %lld %d %d %d %lld\n", (long long)t.count(),now(),sample.w,sample.h,sample.content,sample.cost);
        sample = {};
    }
    real(frame,t,mode);
}
