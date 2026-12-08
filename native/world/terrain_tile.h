#pragma once

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <optional>
#include <span>
#include <vector>
#include "terrain_hydrology.h"

namespace openglobe::world {

struct Bounds {
    int x0 = 0, y0 = 0, x1 = -1, y1 = -1;
    void add(int x, int y) {
        if (x1 < x0) { x0 = x1 = x; y0 = y1 = y; return; }
        x0 = std::min(x0, x); y0 = std::min(y0, y);
        x1 = std::max(x1, x); y1 = std::max(y1, y);
    }
    int area() const { return x1 < x0 ? 0 : (x1 - x0 + 1) * (y1 - y0 + 1); }
};
struct TerrainPatch {
    Bounds bounds;
    std::uint32_t base_revision = 0;
    std::uint32_t revision = 0;
    // Row-major rectangle in tile coordinates, inclusive bounds.
    std::vector<TerrainCell> cells;
};

struct TerrainTile {
    static constexpr int side = 256;
    static constexpr float spacing = 0.25f;
    std::vector<TerrainCell> cells = std::vector<TerrainCell>(side * side);
    Bounds dirty;
    double removed_m3 = 0.0;
    std::uint32_t revision = 0;
    std::uint32_t acknowledged_revision = 0;

    const TerrainCell& at(int x, int y) const { return cells[y * side + x]; }

    [[nodiscard]] TerrainCell sample_surface(float east_m,float south_m) const {
        const float u=std::clamp(east_m/spacing,0.0f,float(side-1));
        const float v=std::clamp(south_m/spacing,0.0f,float(side-1));
        const int x=std::min(int(u),side-2), z=std::min(int(v),side-2);
        const auto channel = [&](float TerrainCell::*field) {
            const float a=std::lerp(at(x,z).*field,at(x+1,z).*field,u-float(x));
            const float b=std::lerp(at(x,z+1).*field,at(x+1,z+1).*field,u-float(x));
            return std::lerp(a,b,v-float(z));
        };
        return {channel(&TerrainCell::height_m),channel(&TerrainCell::soil_moisture),
                channel(&TerrainCell::compaction),channel(&TerrainCell::water_depth_m)};
    }

    [[nodiscard]] std::optional<TerrainPatch> capture_dirty() const {
        if (dirty.area()==0) return std::nullopt;
        TerrainPatch patch{dirty,acknowledged_revision,revision,{}};
        patch.cells.reserve(std::size_t(dirty.area()));
        for (int y=dirty.y0;y<=dirty.y1;++y) {
            const auto first=cells.begin()+y*side+dirty.x0;
            patch.cells.insert(patch.cells.end(),first,first+(dirty.x1-dirty.x0+1));
        }
        return patch;
    }

    void acknowledge(std::uint32_t published_revision) {
        if (published_revision==revision) {
            acknowledged_revision = published_revision;
            dirty = {};
        }
    }

    [[nodiscard]] bool apply_patch(const TerrainPatch& patch) {
        const auto bounds=patch.bounds;
        if (patch.base_revision!=revision || patch.revision<=revision || dirty.area()!=0 ||
            bounds.x0<0 || bounds.y0<0 || bounds.x1>=side || bounds.y1>=side ||
            bounds.x1<bounds.x0 || bounds.y1<bounds.y0 ||
            patch.cells.size()!=std::size_t(bounds.area())) return false;
        const auto width=bounds.x1-bounds.x0+1;
        for (int y=bounds.y0;y<=bounds.y1;++y) {
            const auto first=patch.cells.begin()+(y-bounds.y0)*width;
            std::copy_n(first,width,cells.begin()+y*side+bounds.x0);
        }
        revision=patch.revision;
        acknowledge(revision);
        return true;
    }

    WaterBudget advance_water(TerrainHydrology& hydrology,double rain_mm_h,
                              double evaporation_mm_h,double seconds) {
        bool changed = false;
        const auto balance = hydrology.step(std::span<TerrainCell>(cells),side,side,spacing,
            rain_mm_h,evaporation_mm_h,seconds,[&](std::size_t x,std::size_t y) {
                dirty.add(int(x),int(y));
                changed = true;
            });
        if (changed) ++revision;
        return balance;
    }

    template <class Apply> void edit(float x, float y, float radius, Apply apply) {
        const int lo_x = std::max(0, int(std::floor((x - radius) / spacing)));
        const int lo_y = std::max(0, int(std::floor((y - radius) / spacing)));
        const int hi_x = std::min(side - 1, int(std::ceil((x + radius) / spacing)));
        const int hi_y = std::min(side - 1, int(std::ceil((y + radius) / spacing)));
        bool changed = false;
        for (int iy = lo_y; iy <= hi_y; ++iy) {
            for (int ix = lo_x; ix <= hi_x; ++ix) {
                const float dx = ix * spacing - x, dy = iy * spacing - y;
                const float distance2 = dx * dx + dy * dy;
                if (distance2 >= radius * radius) continue;
                const float a = 1.0f - distance2 / (radius * radius);
                auto& cell = cells[iy * side + ix];
                if (apply(cell, a * a)) {
                    dirty.add(ix, iy);
                    changed = true;
                }
            }
        }
        if (changed) ++revision;
    }

    void dig(float x, float y, float radius, float depth) {
        edit(x, y, radius, [&](TerrainCell& cell, float weight) {
            const float bottom = std::max(-8.0f, cell.height_m - depth * weight);
            if (bottom == cell.height_m) return false;
            removed_m3 += double(cell.height_m - bottom) * spacing * spacing;
            cell.height_m = bottom;
            return true;
        });
    }

    void rain(float x, float y, float radius, float amount) {
        edit(x, y, radius, [&](TerrainCell& cell, float weight) {
            const float wet = std::min(1.0f, cell.soil_moisture + amount * weight * (1.0f - 0.45f * cell.compaction));
            if (wet == cell.soil_moisture) return false;
            cell.soil_moisture = wet;
            return true;
        });
    }

    void wheel(float x, float y, float load_n) {
        edit(x, y, 0.75f, [&](TerrainCell& cell, float weight) {
            const float load_ratio = std::clamp(load_n / 5500.0f, 0.0f, 2.0f);
            const float delta = weight * load_ratio * (1.0f - cell.compaction);
            cell.height_m = std::max(-8.0f, cell.height_m - delta * (0.005f + cell.soil_moisture * 0.022f));
            cell.compaction = std::min(1.0f, cell.compaction + delta * 0.042f);
            return delta > 0.0f;
        });
    }
};

inline float grip(const TerrainCell& cell) {
    const float t = std::clamp((cell.soil_moisture - 0.35f) / 0.55f, 0.0f, 1.0f);
    const float mud = t * t * (3.0f - 2.0f * t) * (1.0f - 0.35f * cell.compaction);
    return std::clamp(0.88f - 0.58f * mud + 0.07f * cell.compaction, 0.0f, 1.0f);
}

}
