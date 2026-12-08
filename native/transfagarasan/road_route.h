#pragma once

#include <algorithm>
#include <array>
#include <cmath>
#include <cstddef>
#include <istream>
#include <sstream>
#include <stdexcept>
#include <string>
#include <vector>

namespace openglobe::road {

struct Sample {
    double station, lat, lon, east, north, elevation, dem, bridge;
};

inline std::vector<Sample> load(std::istream& source) {
    std::string line;
    std::getline(source,line);
    if (!line.empty() && line.back()=='\r') line.pop_back();
    const std::string base = "station_m,latitude,longitude,east_m,north_m,elevation_m,dem_m,bridge";
    if (line != base && line != base + ",tunnel" && line != base + ",tunnel,width_m")
        throw std::runtime_error("Unrecognized road file");

    std::vector<Sample> result;
    while (std::getline(source,line)) {
        std::replace(line.begin(),line.end(),',',' ');
        std::istringstream row(line);
        Sample value{};
        if (!(row >> value.station >> value.lat >> value.lon >> value.east >> value.north >>
              value.elevation >> value.dem >> value.bridge))
            throw std::runtime_error("Malformed road sample");
        if (!std::isfinite(value.station) || !std::isfinite(value.east) ||
            !std::isfinite(value.north) || !std::isfinite(value.elevation) || !std::isfinite(value.dem) ||
            !(value.lat>=-90.0 && value.lat<=90.0 && value.lon>=-180.0 && value.lon<=180.0) ||
            (value.bridge!=0.0 && value.bridge!=1.0) ||
            (!result.empty() && value.station<=result.back().station))
            throw std::runtime_error("Invalid geographic sample");
        result.push_back(value);
    }
    if (source.bad() || result.size()<2) throw std::runtime_error("Incomplete road geometry");
    return result;
}

struct SampleInterval {
    std::size_t first, last;
    double fraction;
};

inline SampleInterval interval_at(const std::vector<Sample>& route, double station) {
    const auto b=std::upper_bound(route.begin(),route.end(),station,
        [](double s,const Sample& entry) { return s<entry.station; });
    if (b == route.begin()) return {0, 1, 0.0};
    if (b == route.end()) return {route.size()-2, route.size()-1, 1.0};
    const auto index = static_cast<std::size_t>(b - route.begin());
    const auto& a = route[index-1];
    return {index-1, index, (station-a.station)/(b->station-a.station)};
}

inline double height_at(const std::vector<Sample>& route,double station) {
    const auto span = interval_at(route, station);
    return std::lerp(route[span.first].elevation, route[span.last].elevation, span.fraction);
}

inline std::array<float,3> sector_position(const Sample& point,double origin_elevation) {
    return {float(point.east),float(point.elevation-origin_elevation),float(-point.north)};
}

}
