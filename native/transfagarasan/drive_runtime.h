#pragma once

#include "road_route.h"

namespace openglobe::drive {

constexpr double fixed_step = 1.0 / 120.0;

struct Controls {
    bool accelerate, brake, left, right;
};

struct Drive {
    double station, minimum, maximum;
    double speed = 0.0, lateral = 1.25, throttle = 0.0, steering = 0.0;

    void step(Controls input, const std::vector<road::Sample>& route) {
        const double requested = double(input.accelerate) - double(input.brake);
        const double steer = double(input.right) - double(input.left);
        throttle += (requested - throttle) * (fixed_step / 0.13);
        steering += (steer - steering) * (fixed_step / 0.16);

        const double before = std::max(minimum, station - 3.0);
        const double after = std::min(maximum, station + 3.0);
        const double grade = (road::height_at(route, after) - road::height_at(route, before)) / (after - before);
        const double drag = speed * (0.055 + 0.0014 * std::abs(speed));
        if (input.brake && speed > 0.0) {
            speed = std::max(0.0, speed - fixed_step * (8.0 + 9.81 * grade));
        } else if (input.accelerate && speed < 0.0) {
            speed = std::min(0.0, speed + fixed_step * (8.0 - 9.81 * grade));
        } else if (requested != 0.0 || std::abs(speed) > 0.06) {
            speed = std::clamp(speed + fixed_step * (throttle * 4.1 - drag - 9.81 * grade), -6.0, 38.0);
        } else {
            speed = 0.0;
        }

        const double next = station + speed * fixed_step;
        station = std::clamp(next, minimum, maximum);
        if (next != station) speed = 0.0;
        lateral = std::clamp(lateral + steering * std::clamp(speed * 0.24, -2.0, 2.0) * fixed_step, -1.65, 1.65);
    }
};

}
