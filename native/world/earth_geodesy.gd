extends RefCounted

const SEMI_MAJOR_M := 6378137.0
const FLATTENING := 1.0 / 298.257223563
const POLAR_RATIO := 1.0 - FLATTENING
const SEMI_MINOR_M := SEMI_MAJOR_M * POLAR_RATIO
const ECCENTRICITY_SQ := FLATTENING * (2.0 - FLATTENING)
const UTM_SCALE := 0.9996
const SECOND_ECCENTRICITY_SQ := ECCENTRICITY_SQ / (1.0 - ECCENTRICITY_SQ)
const THIRD_FLATTENING := FLATTENING / (2.0 - FLATTENING)
const MERIDIAN_FACTOR := 1.0 - ECCENTRICITY_SQ / 4.0 - 3.0 * ECCENTRICITY_SQ ** 2 / 64.0 \
    - 5.0 * ECCENTRICITY_SQ ** 3 / 256.0

# ECEF metres in the standard X (Greenwich), Y (90° E), Z (north pole) frame.
# Packed doubles keep metre-scale detail out of single-precision world transforms.
static func ecef_m(latitude_deg: float, longitude_deg: float, ellipsoid_height_m: float = 0.0) -> PackedFloat64Array:
    var lat := deg_to_rad(latitude_deg)
    var lon := deg_to_rad(longitude_deg)
    var sin_lat := sin(lat)
    var n := SEMI_MAJOR_M / sqrt(1.0 - ECCENTRICITY_SQ * sin_lat * sin_lat)
    var horizontal := (n + ellipsoid_height_m) * cos(lat)
    return PackedFloat64Array([horizontal * cos(lon), horizontal * sin(lon),
        (n * (1.0 - ECCENTRICITY_SQ) + ellipsoid_height_m) * sin_lat])

static func globe_point(latitude_deg: float, longitude_deg: float) -> Vector3:
    var ecef := ecef_m(latitude_deg, longitude_deg)
    return Vector3(ecef[0] / SEMI_MAJOR_M, ecef[2] / SEMI_MAJOR_M, ecef[1] / SEMI_MAJOR_M)

# Forward ellipsoidal Transverse Mercator, Snyder equations 8-9 and 8-10.
static func lat_lon_utm(latitude_deg: float, longitude_deg: float, zone: int, south: bool) -> PackedFloat64Array:
    var lat := deg_to_rad(latitude_deg)
    var lon_delta := deg_to_rad(wrapf(longitude_deg - (zone * 6.0 - 183.0), -180.0, 180.0))
    var sin_lat := sin(lat)
    var cos_lat := cos(lat)
    var tan_lat := tan(lat)
    var radius := SEMI_MAJOR_M / sqrt(1.0 - ECCENTRICITY_SQ * sin_lat * sin_lat)
    var t := tan_lat * tan_lat
    var c := SECOND_ECCENTRICITY_SQ * cos_lat * cos_lat
    var a := lon_delta * cos_lat
    var arc := SEMI_MAJOR_M * (MERIDIAN_FACTOR * lat \
        - (3.0 * ECCENTRICITY_SQ / 8.0 + 3.0 * ECCENTRICITY_SQ ** 2 / 32.0 \
            + 45.0 * ECCENTRICITY_SQ ** 3 / 1024.0) * sin(2.0 * lat) \
        + (15.0 * ECCENTRICITY_SQ ** 2 / 256.0 + 45.0 * ECCENTRICITY_SQ ** 3 / 1024.0) * sin(4.0 * lat) \
        - 35.0 * ECCENTRICITY_SQ ** 3 / 3072.0 * sin(6.0 * lat))
    var east := 500000.0 + UTM_SCALE * radius * (a + (1.0 - t + c) * a ** 3 / 6.0 \
        + (5.0 - 18.0 * t + t * t + 72.0 * c - 58.0 * SECOND_ECCENTRICITY_SQ) * a ** 5 / 120.0)
    var north := UTM_SCALE * (arc + radius * tan_lat * (a * a / 2.0 \
        + (5.0 - t + 9.0 * c + 4.0 * c * c) * a ** 4 / 24.0 \
        + (61.0 - 58.0 * t + t * t + 600.0 * c - 330.0 * SECOND_ECCENTRICITY_SQ) * a ** 6 / 720.0))
    north += 10000000.0 if south else 0.0
    return PackedFloat64Array([east, north])

# Inverse Transverse Mercator for the registered WGS 84 UTM zone.
static func utm_lat_lon(east_m: float, north_m: float, zone: int, south: bool) -> PackedFloat64Array:
    var north := north_m - (10000000.0 if south else 0.0)
    var mu := north / (UTM_SCALE * SEMI_MAJOR_M * MERIDIAN_FACTOR)
    var e := THIRD_FLATTENING
    var foot := mu + (1.5 * e - 27.0 * e ** 3 / 32.0) * sin(2.0 * mu) \
        + (21.0 * e * e / 16.0 - 55.0 * e ** 4 / 32.0) * sin(4.0 * mu) \
        + (151.0 * e ** 3 / 96.0) * sin(6.0 * mu) + (1097.0 * e ** 4 / 512.0) * sin(8.0 * mu)
    var sin_foot := sin(foot)
    var cos_foot := cos(foot)
    var radius_factor := 1.0 - ECCENTRICITY_SQ * sin_foot * sin_foot
    var n := SEMI_MAJOR_M / sqrt(radius_factor)
    var r := n * (1.0 - ECCENTRICITY_SQ) / radius_factor
    var tan_foot := tan(foot)
    var t := tan_foot * tan_foot
    var c := SECOND_ECCENTRICITY_SQ * cos_foot * cos_foot
    var d := (east_m - 500000.0) / (n * UTM_SCALE)
    var lat := foot - (n * tan_foot / r) * (d * d / 2.0 \
        - (5.0 + 3.0 * t + 10.0 * c - 4.0 * c * c - 9.0 * SECOND_ECCENTRICITY_SQ) * d ** 4 / 24.0 \
        + (61.0 + 90.0 * t + 298.0 * c + 45.0 * t * t - 252.0 * SECOND_ECCENTRICITY_SQ - 3.0 * c * c) * d ** 6 / 720.0)
    var lon_offset := (d - (1.0 + 2.0 * t + c) * d ** 3 / 6.0 \
        + (5.0 - 2.0 * c + 28.0 * t - 3.0 * c * c + 8.0 * SECOND_ECCENTRICITY_SQ + 24.0 * t * t) * d ** 5 / 120.0) / cos_foot
    return PackedFloat64Array([rad_to_deg(lat), wrapf(zone * 6.0 - 183.0 + rad_to_deg(lon_offset), -180.0, 180.0)])

static func format_lat_lon(coordinates: PackedFloat64Array) -> String:
    var lat := coordinates[0]
    var lon := coordinates[1]
    return "%.5f° %s   %.5f° %s" % [absf(lat), "N" if lat >= 0.0 else "S", absf(lon), "E" if lon >= 0.0 else "V"]
