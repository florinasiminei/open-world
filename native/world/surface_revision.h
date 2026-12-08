#pragma once

#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>

namespace openglobe::world {
// Test patch in local metres. Runtime tiles will carry the same revision and units.
struct SurfaceRevision {
    static constexpr int side = 64;
    static constexpr float spacing = 0.5f;
    static constexpr float origin = -16.0f;
    std::uint64_t id = 1;
    std::array<float, side*side> heights{};

    [[nodiscard]] float sample(float east, float south) const {
        const float u=std::clamp((east-origin)/spacing,0.0f,float(side-1));
        const float v=std::clamp((south-origin)/spacing,0.0f,float(side-1));
        const int x=std::min(int(u),side-2), z=std::min(int(v),side-2);
        const float a=std::lerp(heights[z*side+x],heights[z*side+x+1],u-float(x));
        const float b=std::lerp(heights[(z+1)*side+x],heights[(z+1)*side+x+1],u-float(x));
        return std::lerp(a,b,v-float(z));
    }

    [[nodiscard]] SurfaceRevision with_pothole() const {
        SurfaceRevision next = *this;
        ++next.id;
        for (int z=0;z<side;++z) {
            for (int x=0;x<side;++x) {
                const float east = origin+x*spacing, south = origin+z*spacing;
                const float distance = std::sqrt(east*east+south*south);
                if (distance<2.1f) {
                    const float t=distance/2.1f;
                    next.heights[z*side+x] -= 0.34f*(1.0f-t*t*(3.0f-2.0f*t));
                }
            }
        }
        return next;
    }
};
}
