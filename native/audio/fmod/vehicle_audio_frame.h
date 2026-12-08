#pragma once
#include <array>
#include <cstdint>

namespace openglobe::audio {
struct VehicleAudioFrame {
    std::uint64_t vehicle_id;
    std::uint64_t physics_tick;
    std::array<float,3> position_m;
    std::array<float,3> velocity_mps;
    float rpm;
    float normalized_load;
    float normalized_tire_slip;
    float wetness;
    int gear;
};
}
