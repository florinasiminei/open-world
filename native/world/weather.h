#pragma once

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <numbers>

namespace openglobe::world {

struct WeatherState {
    std::uint64_t second = 0;
    double road_wetness = 0.1;
    double rain_mm_h = 0.0;
    double air_c = 12.0;
    double wind_east_mps = 0.0;
    double wind_south_mps = 0.0;
};

class Weather {
public:
    [[nodiscard]] const WeatherState& state() const { return state_; }

    // Called once per simulated second by the world scheduler.
    void advance_second() {
        ++state_.second;
        const auto seconds = static_cast<double>(state_.second);
        const bool rain_phase = (state_.second / 30) % 2 == 0;
        const double target = rain_phase ? 0.82 : 0.10;
        state_.road_wetness += std::clamp(target - state_.road_wetness, -0.024, 0.044);
        const double gust = 0.5 + 0.5 * std::sin(seconds * 0.31);
        const double direction = std::numbers::pi_v<double> * 0.32 + 0.24 * std::sin(seconds * 0.027);
        const double wind = 2.8 + (rain_phase ? 3.1 : 0.9) * gust;
        state_.rain_mm_h = rain_phase ? 18.0 + 14.0 * gust : 0.0;
        state_.wind_east_mps = std::cos(direction) * wind;
        state_.wind_south_mps = std::sin(direction) * wind;
        state_.air_c = 12.0 + 2.0 * std::sin(seconds / 900.0);
    }

private:
    WeatherState state_;
};

}
