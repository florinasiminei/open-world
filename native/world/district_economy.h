#pragma once

#include <algorithm>

namespace openglobe::world {

struct DistrictEconomy {
    int inventory = 100;
    int pending_trips = 0;
    int fulfilled = 0;

    void record_arrival() { ++pending_trips; }

    void settle() {
        inventory=std::min(300,inventory+18);
        const int served=std::min(inventory,pending_trips);
        inventory-=served;
        fulfilled+=served;
        pending_trips=0;
    }
};

}
