#pragma once

#include <cmath>
#include <numbers>

namespace openglobe::physics {

inline constexpr double standard_gravity_mps2 = 9.80665;

// WGS 84 reference ellipsoid, with the height correction along the local vertical.
// The reference normal field is intended for terrestrial elevations near the surface.
inline double earth_normal_gravity_mps2(double latitude_deg, double elevation_m) {
    constexpr double equator = 9.7803253359;
    constexpr double pole = 9.8321849378;
    constexpr double semi_major_m = 6378137.0;
    constexpr double semi_minor_m = 6356752.3142;
    constexpr double eccentricity_squared = 0.00669437999014;
    constexpr double earth_rotation_rad_s = 7.292115e-5;
    constexpr double gravitational_parameter = 3.986004418e14;
    constexpr double flattening = (semi_major_m - semi_minor_m) / semi_major_m;
    constexpr double k = (semi_minor_m * pole) / (semi_major_m * equator) - 1.0;
    constexpr double m = earth_rotation_rad_s * earth_rotation_rad_s *
        semi_major_m * semi_major_m * semi_minor_m / gravitational_parameter;
    const double sine = std::sin(latitude_deg * std::numbers::pi_v<double> / 180.0);
    const double sin2 = sine * sine;
    const double on_ellipsoid = equator * (1.0 + k * sin2) /
        std::sqrt(1.0 - eccentricity_squared * sin2);
    const double scaled_height = elevation_m / semi_major_m;
    const double correction = equator * scaled_height *
        (2.0 * (1.0 + flattening + m - 2.0 * flattening * sin2) - 3.0 * scaled_height);
    return on_ellipsoid - correction;
}

}
