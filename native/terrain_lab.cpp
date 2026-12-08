#include <algorithm>
#include <array>
#include <chrono>
#include <cmath>
#include <cstdint>
#include <filesystem>
#include <fstream>
#include <iomanip>
#include <iostream>
#include <optional>
#include <stdexcept>
#include <string_view>
#include <vector>
#include "world_sim.h"
#include "world/terrain_snapshot.h"
#include "transfagarasan/route_network.h"
#include "physics/gravity.h"
#include "vehicles/hydraulic_actuator.h"
#ifdef OPENGLOBE_LINKED_TERRAIN_JOLT
#include "physics/jolt/terrain_contact.h"
#include "physics/jolt/jolt_runtime.h"
#endif

namespace {
using Cell = openglobe::world::TerrainCell;
using Tile = openglobe::world::TerrainTile;
constexpr int side = Tile::side;
using namespace openglobe::world::snapshot;

void require(bool ok, const char* message) {
    if (!ok) throw std::runtime_error(message);
}
using Clock = std::chrono::steady_clock;
double micros(Clock::time_point start) {
    return std::chrono::duration<double, std::micro>(Clock::now() - start).count();
}
double percentile(std::vector<double> samples, double quantile) {
    std::sort(samples.begin(), samples.end());
    return samples[std::size_t(std::ceil(quantile * samples.size())) - 1];
}

struct Strut {
    float position = 0.0f, velocity = 0.0f;
    double target_pressure_pa = 0.0, pressure_pa = 0.0;
    float step(float contact_height, float seconds) {
        constexpr openglobe::vehicle::HydraulicActuator actuator;
        pressure_pa = actuator.pressure_after(pressure_pa,target_pressure_pa,seconds);
        const float damping = velocity > 0.0f ? 2100.0f : 1450.0f;
        const float force = 28000.0f * (contact_height - position) - damping * velocity +
            static_cast<float>(actuator.force_n(pressure_pa));
        velocity += force / 410.0f * seconds;
        position += velocity * seconds;
        if (position < -0.22f || position > 0.19f) {
            position = std::clamp(position, -0.22f, 0.19f);
            velocity = 0.0f;
        }
        return force;
    }
};

void measure_struts(const Tile& terrain) {
    std::array<Strut, 4> struts;
    std::vector<double> ticks;
    ticks.reserve(6000);
    float peak_travel = 0.0f, peak_force = 0.0f;
    for (int i = 0; i < 6000; ++i) {
        const int x = 119 + (i % 84) / 4;
        const auto start = Clock::now();
        for (std::size_t wheel = 0; wheel < struts.size(); ++wheel) {
            Strut& strut = struts[wheel];
            strut.target_pressure_pa = i >= 3000 ? 1800000.0f : 0.0f;
            const Cell& contact = terrain.at(x, wheel % 2 == 0 ? 128 : 135);
            const float force = strut.step(contact.height_m, 1.0f / 120.0f);
            peak_force = std::max(peak_force, std::abs(force));
            peak_travel = std::max(peak_travel, std::abs(strut.position));
        }
        ticks.push_back(micros(start));
    }
    require(std::isfinite(peak_force) && peak_force > 1500.0f && peak_travel > 0.02f &&
            peak_travel <= 0.22f && struts[0].pressure_pa > 1700000.0f, "Strut response test failed");
    std::cout << "6000 suspension ticks (4 struts/tick): p95 " << percentile(ticks, 0.95)
              << " us, peak travel " << peak_travel << " m, peak force " << peak_force << " N\n";
}

void measure_world() {
    openglobe::WorldSim world(4096, 2048);
    openglobe::WorldSim replay(4096, 2048);
    std::vector<double> active_ticks;
    for (int i = 1; i <= 14400; ++i) {
        const auto start = Clock::now();
        world.step();
        if (i % openglobe::WorldSim::traffic_interval == 0) active_ticks.push_back(micros(start));
        replay.step();
    }
    int fulfilled = 0;
    for (std::size_t i = 0; i < world.economy.size(); ++i) {
        fulfilled += world.economy[i].fulfilled;
        require(world.economy[i].fulfilled == replay.economy[i].fulfilled, "Economy replay diverged");
    }
    require(world.traffic.back().link == replay.traffic.back().link &&
            world.traffic.back().progress_m == replay.traffic.back().progress_m &&
            world.pedestrians.front().progress_m == replay.pedestrians.front().progress_m &&
            world.weather.state().road_wetness == replay.weather.state().road_wetness &&
            world.weather.state().rain_mm_h == replay.weather.state().rain_mm_h &&
            world.weather.state().wind_east_mps == replay.weather.state().wind_east_mps &&
            world.weather.state().wind_south_mps == replay.weather.state().wind_south_mps &&
            world.weather.state().air_c == replay.weather.state().air_c && fulfilled > 0, "World replay diverged");
    std::cout << "world scheduling (4096 cars, 2048 pedestrians, 32 districts): p95 active tick "
              << percentile(active_ticks, 0.95) << " us, fulfilled " << fulfilled << ", replay matched\n";
}

int measure_linked_prototype(const std::optional<std::filesystem::path>& route_file) {
    using openglobe::world::TerrainHydrology;
    Tile tile;
    Tile published;
    TerrainHydrology hydrology;
    std::optional<openglobe::road::SectorRoute> sector_route;
    double local_gravity = openglobe::physics::standard_gravity_mps2;
    if (route_file) {
        std::ifstream input(*route_file);
        if (!input) throw std::runtime_error("Cannot open road centerline");
        auto samples = openglobe::road::load(input);
        const auto& origin = samples.front();
        local_gravity = openglobe::physics::earth_normal_gravity_mps2(origin.lat, origin.elevation);
        sector_route.emplace(std::move(samples));
    }
    auto world = sector_route ? openglobe::WorldSim(256, 128, sector_route->make_network()) :
                                openglobe::WorldSim(256, 128);
    std::array<Strut,4> chassis{};
    const auto weight_scale = static_cast<float>(local_gravity / openglobe::physics::standard_gravity_mps2);
    const std::array<float,4> static_support_n{4620.0f*weight_scale,4620.0f*weight_scale,
                                               3370.0f*weight_scale,3370.0f*weight_scale};
    auto support_n = static_support_n;
    std::vector<double> water_times;
    std::vector<double> drive_times;
    double rain_m3=0.0, residual_m3=0.0;
    float deepest_contact_m = 0.0f, max_force_n = 0.0f, max_water_m = 0.0f;
    float max_compaction = 0.0f, min_wheel_grip = 1.0f, max_wheel_water_m = 0.0f;
    std::uint64_t patch_bytes=0;
    unsigned publications=0;
    std::uint32_t last_revision=0;
    tile.dig(32.0f,32.0f,2.1f,0.34f);
    constexpr int hz = openglobe::WorldSim::ticks_per_second;
    constexpr int soil_contact_interval = hz/10;
    constexpr int suspension_substeps = 4;
    constexpr float suspension_step_s = 1.0f/(hz*suspension_substeps);
    for (int stamp=1;stamp<=180*hz;++stamp) {
        world.step();
        if (stamp%hz==0) {
            const auto start=Clock::now();
            const auto& weather=world.weather.state();
            const double wind=std::hypot(weather.wind_east_mps,weather.wind_south_mps);
            const auto water=tile.advance_water(hydrology,weather.rain_mm_h,0.3+0.08*wind,1.0);
            water_times.push_back(micros(start));
            rain_m3+=water.rain_m3;
            residual_m3+=std::abs(water.residual_m3());
            max_water_m=std::max(max_water_m,tile.at(128,128).water_depth_m);
        }
        if (stamp>=95*hz && stamp<105*hz) {
            const auto start=Clock::now();
            const float east=14.0f+3.6f*float(stamp-95*hz)/float(hz);
            for (std::size_t i=0;i<chassis.size();++i) {
                const bool front=i<2;
                const float track=front?1.584f:1.576f;
                const float south=32.0f+((i%2==0)?-0.5f:0.5f)*track;
                const float wheel_east=east+(front?1.339f:-1.339f);
                if (stamp%soil_contact_interval==0)
                    tile.wheel(wheel_east,south,support_n[i]);
                const auto contact=tile.sample_surface(wheel_east,south);
                deepest_contact_m=std::min(deepest_contact_m,contact.height_m);
                min_wheel_grip=std::min(min_wheel_grip,grip(contact));
                max_wheel_water_m=std::max(max_wheel_water_m,contact.water_depth_m);
                auto& strut=chassis[i];
                strut.target_pressure_pa=stamp>=100*hz?1800000.0f:0.0f;
                float force_n=0.0f;
                for (int substep=0;substep<suspension_substeps;++substep)
                    force_n=strut.step(contact.height_m,suspension_step_s);
                const float static_load=static_support_n[i];
                support_n[i]=std::clamp(static_load+force_n,0.0f,static_load*2.0f);
                max_force_n=std::max(max_force_n,support_n[i]);
            }
            drive_times.push_back(micros(start));
        }
        if (const auto patch=tile.capture_dirty()) {
            require(patch->revision>last_revision && published.apply_patch(*patch),
                    "Invalid published terrain patch");
            last_revision=patch->revision;
            patch_bytes+=patch->cells.size()*sizeof(Cell);
            ++publications;
            tile.acknowledge(patch->revision);
        }
    }
    for (const auto& cell:tile.cells)
        max_compaction=std::max(max_compaction,cell.compaction);
    require(rain_m3>0.0 && residual_m3<0.001 && max_water_m>0.0f,"Hydrology budget or ponding failed");
    require(deepest_contact_m< -0.10f && max_compaction>0.0f && max_force_n>static_support_n.front(),
            "Wheel, rut or hydraulic response missing");
    const auto bytes=encode(tile);
    require(encode(decode(bytes))==bytes && last_revision==tile.revision && published.cells==tile.cells,
            "Linked surface roundtrip differs");
    int fulfilled=0;
    for (const auto& district:world.economy) fulfilled+=district.fulfilled;
    require(fulfilled>0,"No economic activity in the linked prototype");
#ifdef OPENGLOBE_LINKED_TERRAIN_JOLT
    const openglobe::physics::JoltRuntime jolt;
    const auto jolt_start=Clock::now();
    const float probe_height=openglobe::physics::read_terrain_height_jolt(published,32.0f,32.0f);
    const double jolt_us=micros(jolt_start);
    const float jolt_error=std::abs(probe_height-published.at(128,128).height_m);
    require(jolt_error<0.02f,"Jolt collider does not match the published revision");
    std::cout << "Jolt build + ray " << jolt_us << " us, surface error " << jolt_error << " m\n";
#endif
    std::cout << std::fixed << std::setprecision(6)
              << "Linked native scene: rain " << rain_m3 << " m3, cumulative water residual "
              << residual_m3 << " m3, center water " << max_water_m << " m\n"
              << "Local gravity " << local_gravity << " m/s2\n"
              << "Wheel contact " << deepest_contact_m << " m, peak normal load " << max_force_n
              << " N, maximum compaction " << max_compaction << '\n'
              << "Wheel contact minimum grip " << min_wheel_grip
              << ", maximum water depth " << max_wheel_water_m << " m\n"
              << "Hydrology p95 " << percentile(water_times,0.95) << " us, four-wheel step p95 "
              << percentile(drive_times,0.95) << " us, "
              << publications << " patches / " << patch_bytes << " B published to CPU mirror\n"
              << world.traffic.size() << " cars, " << world.pedestrians.size()
              << " pedestrians, " << world.economy.size() << " road links, "
              << fulfilled << " fulfilled trips (" << (route_file ? "imported centerline" : "synthetic network") << ")\n";
    if (sector_route) {
        const auto& car = world.traffic.front();
        const auto pose = sector_route->pose(car.link, car.progress_m, sector_route->vehicle_offset_m);
        const auto& [east, up, south] = pose.position;
        std::cout << "Lead car at station " << pose.station_m << " m, local metres ("
                  << east << ", " << up << ", " << south << ")\n";
    }
    return 0;
}
}

int main(int argc, char** argv) try {
    if ((argc==2 || argc==3) && std::string_view(argv[1])=="--linked") {
        if (argc==3) return measure_linked_prototype(std::filesystem::path(argv[2]));
        return measure_linked_prototype(std::nullopt);
    }
    if (argc == 3 && std::string_view(argv[1]) == "--inspect") {
        const auto tile = decode(load(argv[2]));
        std::cout << "Snapshot revision " << tile.revision << ", excavated " << tile.removed_m3 << " m3\n";
        return 0;
    }
    if (argc != 2) throw std::runtime_error("Usage: terrain_lab <snapshot.ogt> | --inspect <snapshot.ogt> | --linked [centerline.csv]");
    const std::filesystem::path snapshot(argv[1]);
    Tile dry, wet;
    wet.dig(32, 32, 2, 0.35f);
    require(wet.at(128, 128).height_m < -0.34f && wet.removed_m3 > 0.0, "Excavation failed");
    wet.rain(32, 32, 4, 0.86f);
    const float wet_grip = grip(wet.at(128, 128));
    require(wet_grip < grip(dry.at(128, 128)) * 0.6f, "Wet grip did not decrease");
    const float before = wet.at(128, 128).height_m;
    wet.wheel(32, 32, 4620);
    require(wet.at(128, 128).height_m < before && wet.at(128, 128).compaction > 0.0f, "Wheel rut missing");
    require(wet.dirty.area() < side * side, "Local edit dirtied the entire tile");

    std::vector<double> ticks;
    ticks.reserve(6000);
    std::uint64_t upload_bytes = 0;
    for (int i = 0; i < 6000; ++i) {
        const float x = 4.0f + float((i * 13) % 540) * 0.1f;
        const float y = 4.0f + float((i * 17) % 540) * 0.1f;
        wet.dirty = {};
        const auto start = Clock::now();
        wet.wheel(x, y, 4620);
        wet.wheel(x + 1.58f, y, 4620);
        wet.wheel(x, y + 2.678f, 3370);
        wet.wheel(x + 1.576f, y + 2.678f, 3370);
        if (i % 120 == 0) wet.rain(x, y, 3.0f, 0.12f);
        ticks.push_back(micros(start));
        upload_bytes += wet.dirty.area() * sizeof(Cell);
    }
    const auto write_start = Clock::now();
    const auto bytes = encode(wet);
    save(snapshot, bytes);
    const double save_ms = micros(write_start) / 1000.0;
    const auto read_start = Clock::now();
    auto loaded = load(snapshot);
    require(encode(decode(loaded)) == bytes, "Snapshot roundtrip differs");
    const double read_ms = micros(read_start) / 1000.0;
    loaded[17] ^= 0x80;
    bool rejected = false;
    try { decode(loaded); } catch (const std::runtime_error&) { rejected = true; }
    require(rejected, "Corrupted snapshot accepted");

    std::cout << std::fixed << std::setprecision(3)
              << "PASS dig, wet grip, wheel rut, snapshot roundtrip, checksum rejection\n"
              << "soil removed " << wet.removed_m3 << " m3, dry/wet grip " << grip(dry.at(128, 128)) << '/' << wet_grip << '\n'
              << "6000 ticks (4 wheel contacts/tick): p50 " << percentile(ticks, 0.50)
              << " us, p95 " << percentile(ticks, 0.95) << " us, p99 " << percentile(ticks, 0.99) << " us\n"
              << "mean dirty bounds " << upload_bytes / ticks.size() << " B/tick, snapshot " << bytes.size()
              << " B, serialize+write " << save_ms << " ms, read+roundtrip validation " << read_ms << " ms\n";
    measure_struts(wet);
    measure_world();
    return 0;
} catch (const std::exception& error) {
    std::cerr << "FAIL " << error.what() << '\n';
    return 1;
}
