#include <algorithm>
#include <chrono>
#include <cmath>
#include <cstdint>
#include <fstream>
#include <iostream>
#include <stdexcept>

#include "road_route.h"

int main(int argc, char** argv) try {
    if (argc != 2) throw std::runtime_error("Usage: road_check dn7c.csv");
    using Clock = std::chrono::steady_clock;
    auto start = Clock::now();
    std::ifstream input(argv[1]);
    if (!input) throw std::runtime_error("Cannot open road centerline");
    const auto route = openglobe::road::load(input);
    const auto load_ms = std::chrono::duration<double, std::milli>(Clock::now()-start).count();
    for (const auto& point : route)
        if (!(point.lat>45.59 && point.lat<45.64 && point.lon>24.59 && point.lon<24.64))
            throw std::runtime_error("Route leaves the expected Balea bounds");
    using openglobe::road::height_at;
    double max_grade = 0.0;
    int bridge = 0;
    for (std::size_t i = 1; i < route.size(); ++i) {
        const auto& a = route[i-1];
        const auto& b = route[i];
        const auto step = b.station-a.station;
        if (step <= 0.0 || step > 2.001)
            throw std::runtime_error("Invalid station interval");
        if (std::hypot(b.east-a.east, b.north-a.north) > step + 0.02)
            throw std::runtime_error("Discontinuous road geometry");
        max_grade = std::max(max_grade, std::abs(b.elevation-a.elevation) / step);
        bridge += b.bridge != 0.0;
    }
    if (max_grade > 0.118 || route.back().station < 6000.0 || bridge == 0)
        throw std::runtime_error("Route coverage or grade regression");
    if (height_at(route, 0.0) != route.front().elevation ||
        height_at(route, route.back().station) != route.back().elevation)
        throw std::runtime_error("Route endpoints changed");
    start = Clock::now();
    constexpr int queries = 100000;
    double sum = 0;
    for (int i = 0; i < queries; ++i)
        sum += height_at(route, ((std::int64_t(i)*104729) % 65521) / 65521.0 * route.back().station);
    const auto lookup_ns = std::chrono::duration<double, std::nano>(Clock::now()-start).count() / queries;
    std::cout << "PASS " << route.size() << " samples, " << route.back().station << " m, "
              << route.front().elevation << " -> " << route.back().elevation << " m, "
              << max_grade*100 << "% max grade, " << bridge << " bridge samples\n"
              << "decode " << load_ms << " ms, height lookup mean " << lookup_ns
              << " ns, checksum " << sum << '\n';
    return 0;
} catch (const std::exception& e) {
    std::cerr << "FAIL " << e.what() << '\n';
    return 1;
}
