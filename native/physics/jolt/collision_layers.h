#pragma once

#include <Jolt/Jolt.h>
#include <Jolt/Physics/Collision/BroadPhase/BroadPhaseLayerInterfaceTable.h>
#include <Jolt/Physics/Collision/BroadPhase/ObjectVsBroadPhaseLayerFilterTable.h>
#include <Jolt/Physics/Collision/ObjectLayer.h>
#include <Jolt/Physics/PhysicsSystem.h>

#include <array>
#include <cstdint>

namespace openglobe::physics {

enum class CollisionLayer : JPH::ObjectLayer {
    terrain, static_object, dynamic_object, vehicle, character, sensor, external_proxy, count
};

using LayerMask = std::uint32_t;

constexpr auto layer(CollisionLayer value) {
    return static_cast<JPH::ObjectLayer>(value);
}

constexpr LayerMask mask(CollisionLayer value) {
    return LayerMask{1} << layer(value);
}

constexpr LayerMask terrain_and_props = mask(CollisionLayer::terrain) |
    mask(CollisionLayer::static_object) | mask(CollisionLayer::dynamic_object);
constexpr LayerMask solid_layers = terrain_and_props |
    mask(CollisionLayer::vehicle) | mask(CollisionLayer::character);

class CollisionPairs final : public JPH::ObjectLayerPairFilter {
public:
    bool ShouldCollide(JPH::ObjectLayer a,JPH::ObjectLayer b) const override {
        return a < rows.size() && b < rows.size() && (rows[a] & (LayerMask{1} << b)) != 0;
    }

private:
    static constexpr LayerMask movers = mask(CollisionLayer::dynamic_object) |
        mask(CollisionLayer::vehicle) | mask(CollisionLayer::character);
    static constexpr std::array<LayerMask,layer(CollisionLayer::count)> rows{
        movers,
        movers,
        solid_layers | mask(CollisionLayer::sensor),
        solid_layers | mask(CollisionLayer::sensor),
        solid_layers | mask(CollisionLayer::sensor),
        movers,
        0
    };
};

class CollisionFilters {
public:
    CollisionFilters() : broad_(2,layer(CollisionLayer::count)),
        object_vs_broad_(initialize_broad(),2,pairs_,layer(CollisionLayer::count)) {}

    // Keep this object alive longer than the system that references its filters.
    void initialize(JPH::PhysicsSystem& system,JPH::uint max_bodies,
                    JPH::uint max_body_pairs,JPH::uint max_contacts) const {
        system.Init(max_bodies,0,max_body_pairs,max_contacts,broad_,object_vs_broad_,pairs_);
    }

private:
    const JPH::BroadPhaseLayerInterfaceTable& initialize_broad() {
        for (auto i=JPH::ObjectLayer{0}; i<layer(CollisionLayer::count); ++i) {
            const bool stationary = i==layer(CollisionLayer::terrain) ||
                i==layer(CollisionLayer::static_object);
            broad_.MapObjectToBroadPhaseLayer(i,JPH::BroadPhaseLayer(stationary?0:1));
        }
        return broad_;
    }

    CollisionPairs pairs_;
    JPH::BroadPhaseLayerInterfaceTable broad_;
    JPH::ObjectVsBroadPhaseLayerFilterTable object_vs_broad_;
};

}
