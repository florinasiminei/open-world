#pragma once

#include <algorithm>
#include <cstddef>
#include <cstdint>
#include <stdexcept>
#include <utility>
#include <vector>
#include "world/district_economy.h"
#include "world/road_network.h"
#include "world/weather.h"

namespace openglobe {
struct WorldSim {
    static constexpr int ticks_per_second = 120;
    static constexpr int traffic_interval = ticks_per_second/10;
    static constexpr int pedestrian_interval = ticks_per_second/2;
    static constexpr int economy_interval = ticks_per_second*2;
    static constexpr int links = 32;
    struct Traveler {
        std::uint32_t id;
        std::uint32_t link;
        double progress_m;
        float speed_mps;
    };
    std::vector<Traveler> traffic;
    std::vector<Traveler> pedestrians;
    std::vector<world::DistrictEconomy> economy;
    std::uint64_t tick = 0;
    world::Weather weather;

    WorldSim(int cars,int people) : WorldSim(cars,people,make_network()) {}

    WorldSim(int cars,int people,world::RoadNetwork graph)
        : economy(graph.size()),network(std::move(graph)) {
        const auto seed = [&](std::vector<Traveler>& pool,int amount,float speed) {
            if (amount<0) throw std::invalid_argument("Negative traveler count");
            pool.reserve(amount);
            for (int i=0;i<amount;++i) {
                const auto link=static_cast<std::uint32_t>(std::size_t(i)%network.size());
                const double position=double((std::int64_t(i)*13)%258);
                pool.push_back({std::uint32_t(i),link,std::min(position,network.at(link).length_m*0.995),
                    speed+float(i%11)*speed*0.023f});
            }
        };
        seed(traffic, cars, 13.0f);
        seed(pedestrians, people, 1.15f);
    }

    void step() {
        ++tick;
        if (tick % ticks_per_second == 0) weather.advance_second();
        const double wetness = weather.state().road_wetness;
        if (tick % traffic_interval == 0)
            advance(traffic, (double(traffic_interval)/ticks_per_second) * (1.0 - 0.24 * wetness));
        if (tick % pedestrian_interval == 0)
            advance(pedestrians, (double(pedestrian_interval)/ticks_per_second) * (1.0 - 0.12 * wetness));
        if (tick % economy_interval == 0)
            for (auto& district:economy) district.settle();
    }

private:
    world::RoadNetwork network;

    static world::RoadNetwork make_network() {
        std::vector<world::RoadNetwork::Link> graph;
        graph.reserve(links);
        for (std::uint32_t i=0;i<links;++i) {
            graph.push_back({260.0+i*9.0,
                {(i+1)%links,(i+2)%links,(i+3)%links}});
        }
        return world::RoadNetwork(std::move(graph));
    }

    void advance(std::vector<Traveler>& pool, double elapsed) {
        for (auto& entity : pool) {
            network.advance(entity.link,entity.progress_m,elapsed*entity.speed_mps,
                [&](std::size_t choices) { return entity.id%choices; },
                [&](std::uint32_t destination) { economy[destination].record_arrival(); });
        }
    }
};
}
