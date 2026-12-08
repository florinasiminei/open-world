#pragma once

#include "collision_layers.h"

#include <Jolt/Physics/Body/BodyFilter.h>
#include <Jolt/Physics/Body/BodyLock.h>
#include <Jolt/Physics/Collision/CastResult.h>
#include <Jolt/Physics/Collision/CollisionCollectorImpl.h>
#include <Jolt/Physics/Collision/RayCast.h>
#include <Jolt/Physics/Collision/ShapeCast.h>

#include <optional>
#include <stdexcept>

namespace openglobe::physics {

struct CollisionQuery {
    LayerMask layers = solid_layers;
    JPH::BodyID ignore;
};

struct CollisionHit {
    JPH::BodyID body;
    JPH::SubShapeID subshape;
    JPH::RVec3 point;
    JPH::Vec3 normal;
    JPH::Vec3 surface_velocity_mps;
    float fraction;
    float penetration_m;
    CollisionLayer object_layer;
    JPH::uint64 entity_id;
    JPH::uint64 subshape_data;

    [[nodiscard]] JPH::Vec3 relative_velocity(JPH::Vec3Arg point_velocity_mps) const {
        return point_velocity_mps-surface_velocity_mps;
    }

    // Signed normal speed: negative when the moving point approaches the surface.
    [[nodiscard]] float normal_speed(JPH::Vec3Arg point_velocity_mps) const {
        return relative_velocity(point_velocity_mps).Dot(normal);
    }

    [[nodiscard]] JPH::Vec3 tangential_velocity(JPH::Vec3Arg point_velocity_mps) const {
        const auto relative=relative_velocity(point_velocity_mps);
        return relative-normal*relative.Dot(normal);
    }
};

class QueryLayerFilter final : public JPH::ObjectLayerFilter {
public:
    explicit QueryLayerFilter(LayerMask layers) : layers_(layers) {}

    bool ShouldCollide(JPH::ObjectLayer value) const override {
        return value<layer(CollisionLayer::count) && (layers_ & (LayerMask{1} << value))!=0;
    }

private:
    LayerMask layers_;
};

// Use on the physics owner between steps, while collider transforms and shapes are stable.
class CollisionQueries {
public:
    explicit CollisionQueries(const JPH::PhysicsSystem& system) : system_(system) {}

    [[nodiscard]] std::optional<CollisionHit> ray(JPH::RVec3Arg origin,JPH::Vec3Arg displacement,
                                                   CollisionQuery options = {}) const {
        const JPH::RRayCast ray(origin,displacement);
        const QueryLayerFilter filter(options.layers);
        const JPH::IgnoreSingleBodyFilter ignore(options.ignore);
        JPH::RayCastResult hit;
        if (!system_.GetNarrowPhaseQuery().CastRay(ray,hit,{},filter,ignore)) return std::nullopt;
        return resolve(hit.mBodyID,hit.mSubShapeID2,ray.GetPointOnRay(hit.mFraction),
                       hit.mFraction,0.0f,JPH::Vec3::sZero());
    }

    // Origin is the shape's authored origin. Jolt resolves the center of mass offset.
    [[nodiscard]] std::optional<CollisionHit> sweep_convex(const JPH::Shape& shape,
            JPH::RMat44Arg pose,JPH::Vec3Arg displacement,CollisionQuery options = {}) const {
        if (shape.GetType()!=JPH::EShapeType::Convex)
            throw std::invalid_argument("Collision sweep requires a convex shape");
        const auto start=pose.GetTranslation();
        const auto cast=JPH::RShapeCast::sFromWorldTransform(&shape,JPH::Vec3::sReplicate(1.0f),pose,displacement);
        JPH::ShapeCastSettings settings;
        settings.mReturnDeepestPoint=true;
        JPH::ClosestHitCollisionCollector<JPH::CastShapeCollector> collector;
        const QueryLayerFilter filter(options.layers);
        const JPH::IgnoreSingleBodyFilter ignore(options.ignore);
        system_.GetNarrowPhaseQuery().CastShape(cast,settings,start,collector,{},filter,ignore);
        if (!collector.HadHit()) return std::nullopt;
        const auto& hit=collector.mHit;
        return resolve(hit.mBodyID2,hit.mSubShapeID2,start + hit.mContactPointOn2,
                       hit.mFraction,hit.mPenetrationDepth,-hit.mPenetrationAxis);
    }

private:
    [[nodiscard]] std::optional<CollisionHit> resolve(const JPH::BodyID& id,const JPH::SubShapeID& subshape,
            JPH::RVec3Arg point,float fraction,float penetration,JPH::Vec3Arg sweep_normal) const {
        const JPH::BodyLockRead lock(system_.GetBodyLockInterface(),id);
        if (!lock.SucceededAndIsInBroadPhase()) return std::nullopt;
        const auto& body=lock.GetBody();
        const auto normal=sweep_normal.IsNearZero() ? body.GetWorldSpaceSurfaceNormal(subshape,point) :
                                                     sweep_normal.Normalized();
        return CollisionHit{id,subshape,point,normal,body.GetPointVelocity(point),fraction,penetration,
                            static_cast<CollisionLayer>(body.GetObjectLayer()),body.GetUserData(),
                            body.GetShape()->GetSubShapeUserData(subshape)};
    }

    const JPH::PhysicsSystem& system_;
};

}
