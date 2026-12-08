#pragma once

#include <cmath>

namespace openglobe::vehicle {

struct HydraulicActuator {
    double piston_area_m2 = 0.00042;
    double time_constant_s = 0.12;

    // Closed-form response of dp/dt = (command - pressure) / time_constant.
    // elapsed_s is nonnegative, time_constant_s is strictly positive.
    [[nodiscard]] double pressure_after(double previous_pa,double command_pa,double elapsed_s) const {
        return previous_pa+(command_pa-previous_pa)*-std::expm1(-elapsed_s/time_constant_s);
    }

    [[nodiscard]] double force_n(double differential_pressure_pa) const {
        return piston_area_m2*differential_pressure_pa;
    }
};

}
