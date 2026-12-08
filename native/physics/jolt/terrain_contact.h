#pragma once

#include <Jolt/Jolt.h>
#include <Jolt/Physics/Collision/CastResult.h>
#include <Jolt/Physics/Collision/RayCast.h>
#include <Jolt/Physics/Collision/Shape/HeightFieldShape.h>

#include "../../world/terrain_tile.h"
#include <stdexcept>
#include <span>
#include <vector>

namespace openglobe::physics {

inline JPH::RefConst<JPH::Shape> terrain_shape(std::span<const float> heights,JPH::uint side,
                                               float spacing,JPH::Vec3Arg origin) {
    if (heights.size()!=std::size_t(side)*side)
        throw std::invalid_argument("Heightfield sample count does not match the grid");
    JPH::HeightFieldShapeSettings settings(heights.data(),origin,{spacing,1,spacing},side);
    auto shape=settings.Create();
    if (shape.HasError()) throw std::runtime_error(shape.GetError().c_str());
    return shape.Get();
}

// Jolt uses the tile's local X-east / Y-up / Z-south frame.
inline float read_terrain_height_jolt(const world::TerrainTile& tile,float east,float south) {
    std::vector<float> heights;
    heights.reserve(tile.cells.size());
    for (const auto& cell:tile.cells) heights.push_back(cell.height_m);
    const auto shape=terrain_shape(heights,world::TerrainTile::side,
                                  world::TerrainTile::spacing,JPH::Vec3::sZero());
    JPH::RayCastResult hit;
    if (!shape->CastRay(JPH::RayCast(JPH::Vec3(east,2.0f,south),JPH::Vec3(0,-12.0f,0)),
                        JPH::SubShapeIDCreator(),hit))
        throw std::runtime_error("Linked terrain ray missed");
    return 2.0f-12.0f*hit.mFraction;
}

}
