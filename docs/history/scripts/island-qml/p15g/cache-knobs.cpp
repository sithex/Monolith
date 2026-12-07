// Private A/B fixture only: replace the two startup constants without
// modifying src/main.rs or rebuilding between allocator/cache variants.
#include <QPixmapCache>
#include <cstdio>
#include <cstdlib>
#include <dlfcn.h>
#include <malloc.h>

namespace {
int setting(const char *name, int fallback, int alt1, int alt2) {
    const char *value = std::getenv(name);
    if (!value) return fallback;
    char *end = nullptr;
    long n = std::strtol(value, &end, 10);
    if (end == value || *end || (n != fallback && n != alt1 && n != alt2)) std::abort();
    return static_cast<int>(n);
}
template <typename Func> Func next(const char *name) {
    const auto real = reinterpret_cast<Func>(dlsym(RTLD_NEXT, name));
    if (!real) std::abort();
    return real;
}
}

extern "C" int mallopt(int param, int value) noexcept {
    auto real = next<int (*)(int, int)>("mallopt");
    if (param != M_ARENA_MAX || value != 1) return real(param, value);
    int limit = setting("P15G_ARENAS", 1, 2, 4);
    if (!real(param, limit)) std::abort();
    std::fprintf(stderr, "P15G_ARENAS=%d\n", limit);
    return 1;
}

void QPixmapCache::setCacheLimit(int kb) {
    auto real = next<void (*)(int)>("_ZN12QPixmapCache13setCacheLimitEi");
    if (kb != 1024) { real(kb); return; }
    int limit = setting("P15G_PIXMAP_KIB", 1024, 8192, 16384);
    real(limit);
    if (QPixmapCache::cacheLimit() != limit) std::abort();
    std::fprintf(stderr, "P15G_PIXMAP_KIB=%d\n", limit);
}
