#pragma once

#include "road_route.h"
#include "../world/road_network.h"
#include <cstdint>
#include <utility>

namespace openglobe::road {

struct RoadPose {
    double station_m;
    std::array<float, 3> position;
    std::array<float, 3> forward;
};

class SectorRoute {
public:
    static constexpr double vehicle_offset_m = 1.75;
    static constexpr double pedestrian_offset_m = 3.05;

    explicit SectorRoute(std::vector<Sample> samples) : samples_(std::move(samples)) {
        constexpr double target_section_m = 250.0;
        constexpr std::uint32_t max_sections = 4096;
        if (samples_.size() < 2) throw std::invalid_argument("Road network requires a centerline");
        const double length = samples_.back().station - samples_.front().station;
        if (!(length >= 1.0 && length <= target_section_m * max_sections))
            throw std::invalid_argument("Unsupported centerline length");
        sections_ = static_cast<std::uint32_t>(std::ceil(length / target_section_m));
        frames_.reserve(samples_.size());
        for (std::size_t i = 0; i < samples_.size(); ++i) {
            const auto& a = samples_[i == 0 ? 0 : i - 1];
            const auto& b = samples_[std::min(i + 1, samples_.size() - 1)];
            const double east = b.east - a.east;
            const double south = a.north - b.north;
            const double horizontal_m = std::hypot(east, south);
            if (horizontal_m == 0.0) throw std::runtime_error("Degenerate road heading");
            frames_.push_back({east / horizontal_m, south / horizontal_m, (b.elevation - a.elevation) / horizontal_m});
        }
    }

    [[nodiscard]] world::RoadNetwork make_network() const {
        std::vector<world::RoadNetwork::Link> links;
        links.reserve(2 * sections_);
        for (std::uint32_t section = 0; section < sections_; ++section) {
            const auto forward = 2 * section;
            const auto reverse = forward + 1;
            const double length = boundary(section + 1) - boundary(section);
            links.push_back({length, {section + 1 < sections_ ? forward + 2 : reverse}});
            links.push_back({length, {section > 0 ? reverse - 2 : forward}});
        }
        return world::RoadNetwork(std::move(links));
    }

    // The pair of opposite directed links share the interval but have opposite right sides.
    // Coordinates are east, up and south in metres, relative to the import origin.
    [[nodiscard]] RoadPose pose(std::uint32_t link, double progress_m, double offset_right_m) const {
        constexpr double road_half_width_m = 3.5;
        constexpr double crown_m = 0.075;
        if (link >= 2 * sections_ || !std::isfinite(progress_m) ||
            !(std::abs(offset_right_m) <= road_half_width_m))
            throw std::invalid_argument("Invalid directed road position");

        const auto section = link / 2;
        const bool reversed = (link % 2) != 0;
        const auto first = boundary(section), last = boundary(section + 1);
        const double fraction = std::clamp(progress_m / (last - first), 0.0, 1.0);
        const double station = reversed ? std::lerp(last, first, fraction) : std::lerp(first, last, fraction);
        const auto span = interval_at(samples_, station);
        const auto& a = samples_[span.first];
        const auto& b = samples_[span.last];
        const auto& frame_a = frames_[span.first];
        const auto& frame_b = frames_[span.last];
        const double east = std::lerp(frame_a.east, frame_b.east, span.fraction);
        const double south = std::lerp(frame_a.south, frame_b.south, span.fraction);
        const double grade = std::lerp(frame_a.grade, frame_b.grade, span.fraction);
        const double sign = reversed ? -1.0 : 1.0;
        const double lateral = sign * offset_right_m;
        const double crown = crown_m * (1.0 - std::abs(offset_right_m) / road_half_width_m);
        const double origin_elevation = samples_.front().elevation;
        const double horizontal_m = std::hypot(east, south);
        if (horizontal_m < 1e-6) throw std::runtime_error("Undefined road heading between samples");
        const double direction_scale = sign / std::hypot(horizontal_m, grade);
        return {
            station,
            {float(std::lerp(a.east, b.east, span.fraction) - south * lateral),
             float(std::lerp(a.elevation, b.elevation, span.fraction) - origin_elevation + crown),
             float(-std::lerp(a.north, b.north, span.fraction) + east * lateral)},
            {float(east * direction_scale), float(grade * direction_scale), float(south * direction_scale)}
        };
    }

private:
    struct SampleFrame {
        double east, south, grade;
    };

    [[nodiscard]] double boundary(std::uint32_t section) const {
        return std::lerp(samples_.front().station, samples_.back().station, double(section) / sections_);
    }

    std::vector<Sample> samples_;
    std::vector<SampleFrame> frames_;
    std::uint32_t sections_;
};

}
