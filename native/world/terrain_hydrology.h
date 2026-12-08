#pragma once

#include <algorithm>
#include <cmath>
#include <cstddef>
#include <span>
#include <stdexcept>
#include <vector>

namespace openglobe::world {

// Keep this layout in sync with the terrain HLSL structured buffer and OGT codec.
struct TerrainCell {
    float height_m = 0.0f;
    float soil_moisture = 0.1f;
    float compaction = 0.0f;
    float water_depth_m = 0.0f;
    bool operator==(const TerrainCell&) const = default;
};
static_assert(sizeof(TerrainCell) == 16);

struct WaterBudget {
    double starting_m3 = 0.0;
    double rain_m3 = 0.0;
    double infiltrated_m3 = 0.0;
    double evaporated_m3 = 0.0;
    double ending_m3 = 0.0;

    [[nodiscard]] double residual_m3() const {
        return starting_m3 + rain_m3 - infiltrated_m3 - evaporated_m3 - ending_m3;
    }
};

class TerrainHydrology {
public:
    template <class MarkDirty>
    WaterBudget step(std::span<TerrainCell> cells, std::size_t width, std::size_t height,
                     double spacing_m, double rain_mm_h, double evaporation_mm_h,
                     double seconds, MarkDirty mark_dirty) {
        if (width==0 || height==0 || cells.size()/width!=height || cells.size()%width!=0 ||
            !std::isfinite(spacing_m) || spacing_m<=0.0 ||
            !std::isfinite(seconds) || seconds<=0.0 || seconds>1.0 ||
            !std::isfinite(rain_mm_h) || rain_mm_h<0.0 ||
            !std::isfinite(evaporation_mm_h) || evaporation_mm_h<0.0)
            throw std::invalid_argument("Invalid hydrology step");

        water_.resize(cells.size());
        flux_.assign(cells.size(),0.0);
        WaterBudget result;
        const double area_m2 = spacing_m*spacing_m;
        const double rain_m = rain_mm_h*seconds/3600000.0;
        const double evaporation_m = evaporation_mm_h*seconds/3600000.0;
        constexpr double pore_capacity_m = 0.06;
        for (std::size_t i=0;i<cells.size();++i) {
            auto& cell = cells[i];
            result.starting_m3 += double(cell.water_depth_m)*area_m2;
            const double infiltration_rate = std::lerp(26.0,5.0,double(cell.compaction));
            const double pore_room_m = (1.0-double(cell.soil_moisture))*pore_capacity_m;
            const double water = double(cell.water_depth_m)+rain_m;
            const double infiltrated = std::min({water,pore_room_m,infiltration_rate*seconds/3600000.0});
            const double evaporated = std::min(water-infiltrated,evaporation_m);
            water_[i] = water-infiltrated-evaporated;
            const float previous = cell.soil_moisture;
            cell.soil_moisture = static_cast<float>(std::min(1.0,double(previous)+infiltrated/pore_capacity_m));
            if (previous!=cell.soil_moisture) mark_dirty(i%width,i/width);
            result.infiltrated_m3 += infiltrated*area_m2;
            result.evaporated_m3 += evaporated*area_m2;
        }
        result.rain_m3 = rain_m*area_m2*double(cells.size());

        // Pairwise conservative flow with closed tile boundaries. Four edges
        // can spend at most 4 * 0.20 of a cell's pre-flow water this step.
        const auto exchange = [&](std::size_t a,std::size_t b) {
            const double difference = (double(cells[a].height_m)+water_[a]) -
                                      (double(cells[b].height_m)+water_[b]);
            const std::size_t source = difference>=0.0?a:b;
            const std::size_t target = difference>=0.0?b:a;
            if (water_[source]<=0.0) return;
            // A dry elevated cell can never draw water from below.
            const double amount = std::min(water_[source]*0.20,
                std::abs(difference)*(0.07*seconds/spacing_m));
            flux_[source] -= amount;
            flux_[target] += amount;
        };
        for (std::size_t y=0;y<height;++y) {
            for (std::size_t x=0;x<width;++x) {
                const auto i = y*width+x;
                if (x+1<width) exchange(i,i+1);
                if (y+1<height) exchange(i,i+width);
            }
        }
        for (std::size_t i=0;i<cells.size();++i) {
            auto& cell = cells[i];
            const float next = static_cast<float>(water_[i]+flux_[i]);
            if (cell.water_depth_m!=next) mark_dirty(i%width,i/width);
            cell.water_depth_m = next;
            result.ending_m3 += double(next)*area_m2;
        }
        return result;
    }

private:
    std::vector<double> water_;
    std::vector<double> flux_;
};

}
