#include <Jolt/Jolt.h>
#include <Jolt/Core/JobSystemThreadPool.h>
#include <Jolt/Core/TempAllocator.h>
#include <Jolt/Physics/Body/BodyCreationSettings.h>
#include <Jolt/Physics/Collision/Shape/CapsuleShape.h>
#include <Jolt/Physics/Collision/Shape/MeshShape.h>
#include <Jolt/Physics/Collision/Shape/SphereShape.h>
#include <Jolt/Physics/Collision/CastResult.h>
#include <Jolt/Physics/Collision/RayCast.h>
#include <Jolt/Physics/PhysicsSystem.h>

#include "../../world/surface_revision.h"
#include "../gravity.h"
#include "collision_queries.h"
#include "jolt_runtime.h"
#include "terrain_contact.h"
#include <algorithm>
#include <chrono>
#include <cmath>
#include <fstream>
#include <iostream>
#include <sstream>
#include <stdexcept>
#include <string_view>
#include <utility>
#include <vector>

namespace {
using namespace JPH;
using namespace openglobe::physics;
using openglobe::world::SurfaceRevision;

RefConst<Shape> collider(const SurfaceRevision& terrain) {
    return terrain_shape(terrain.heights,terrain.side,terrain.spacing,{terrain.origin,0,terrain.origin});
}

float cast(const CollisionQueries& queries) {
    const auto hit=queries.ray(RVec3(0,2,0),Vec3(0,-5,0),{mask(CollisionLayer::terrain),{}});
    if (!hit)
        throw std::runtime_error("Terrain ray missed");
    return float(hit->point.GetY());
}

int run() {
    const CollisionFilters filters;
    TempAllocatorImpl arena(8u*1024u*1024u);
    JobSystemThreadPool jobs(cMaxPhysicsJobs,cMaxPhysicsBarriers,2);
    PhysicsSystem system;
    filters.initialize(system,128,512,512);
    system.SetGravity({0,-static_cast<float>(standard_gravity_mps2),0});
    auto& bodies=system.GetBodyInterface();
    const CollisionQueries queries(system);
    const SurfaceRevision original;
    auto first = collider(original);
    auto tile=bodies.CreateAndAddBody(BodyCreationSettings(first,RVec3::sZero(),Quat::sIdentity(),
                    EMotionType::Static,layer(CollisionLayer::terrain)),EActivation::DontActivate);
    const float ground_before=cast(queries);
    const auto edited=original.with_pothole();
    auto replacement=collider(edited);
    // Publication occurs on the physics owner between steps.
    bodies.SetShape(tile,replacement,false,EActivation::DontActivate);
    const float ground_after=cast(queries);
    auto ball=bodies.CreateAndAddBody(BodyCreationSettings(new SphereShape(.20f),RVec3(0,2,0),Quat::sIdentity(),
                    EMotionType::Dynamic,layer(CollisionLayer::dynamic_object)),EActivation::Activate);
    std::vector<double> timings;
    for (int i=0;i<360;++i) {
        auto start=std::chrono::steady_clock::now();
        if (system.Update(1.0f/120.0f,1,&arena,&jobs)!=EPhysicsUpdateError::None)
            throw std::runtime_error("Jolt step failed");
        if (i>=30 && i<120)
            timings.push_back(std::chrono::duration<double,std::micro>(std::chrono::steady_clock::now()-start).count());
    }
    const float resting=float(bodies.GetPosition(ball).GetY());
    bodies.RemoveBody(ball); bodies.DestroyBody(ball);
    bodies.RemoveBody(tile); bodies.DestroyBody(tile);
    std::sort(timings.begin(),timings.end());
    std::cout << "Jolt revision " << original.id << " -> " << edited.id << ", ray " << ground_before << " -> " << ground_after
              << " m, sphere settled at " << resting << " m; solver p95 " << timings[85] << " us\n";
    if (std::abs(ground_before)>.02f || std::abs(ground_after+.34f)>.02f || std::abs(resting-.20f-ground_after)>.055f)
        throw std::runtime_error("Edited shape or dynamic contact did not match the terrain");
    return 0;
}

int shared_collision() {
    const CollisionFilters filters;
    PhysicsSystem system;
    filters.initialize(system,32,128,128);
    const CollisionQueries queries(system);
    auto& bodies=system.GetBodyInterface();
    const RefConst<Shape> sphere=new SphereShape(0.25f);
    const RefConst<Shape> capsule=new CapsuleShape(0.40f,0.22f);
    const auto add=[&](const Shape* shape,RVec3Arg pos,CollisionLayer kind,uint64 entity) {
        auto motion=EMotionType::Kinematic;
        if (kind==CollisionLayer::terrain || kind==CollisionLayer::sensor) motion=EMotionType::Static;
        if (kind==CollisionLayer::dynamic_object) motion=EMotionType::Dynamic;
        BodyCreationSettings settings(shape,pos,Quat::sIdentity(),motion,layer(kind));
        settings.mUserData=entity;
        settings.mIsSensor=kind==CollisionLayer::sensor;
        const auto id=bodies.CreateAndAddBody(settings,EActivation::DontActivate);
        if (id.IsInvalid()) throw std::runtime_error("Could not register shared collision body");
        return id;
    };
    const auto ground=collider(SurfaceRevision{});
    const auto terrain=add(ground,RVec3::sZero(),CollisionLayer::terrain,10);
    const auto sensor=add(sphere,RVec3(0,2.7f,0),CollisionLayer::sensor,15);
    const auto proxy=add(sphere,RVec3(0,2.2f,0),CollisionLayer::external_proxy,20);
    const auto vehicle=add(sphere,RVec3(0,1.3f,0),CollisionLayer::vehicle,30);
    const auto pedestrian=add(capsule,RVec3(2,0.8f,0),CollisionLayer::character,40);
    const auto crate=add(sphere,RVec3(-2,0.35f,0),CollisionLayer::dynamic_object,50);
    bodies.SetLinearAndAngularVelocity(vehicle,Vec3(1,0,0),Vec3(0,0,2));
    const auto direction=Vec3(0,-4,0);
    const auto origin=RVec3(0,3,0);
    const auto block=queries.ray(origin,direction);
    const auto through=queries.ray(origin,direction,{solid_layers,vehicle});
    const auto external=queries.ray(origin,direction,{mask(CollisionLayer::external_proxy),{}});
    const auto trigger=queries.ray(origin,direction,{mask(CollisionLayer::sensor),{}});
    const auto person=queries.ray(RVec3(2,3,0),direction);
    const auto object=queries.ray(RVec3(-2,3,0),direction);
    const auto step=queries.sweep_convex(*capsule,RMat44::sTranslation(origin),direction,
                                        {mask(CollisionLayer::terrain),{}});
    for (auto id : {vehicle,proxy,terrain,sensor,pedestrian,crate}) {
        bodies.RemoveBody(id);
        bodies.DestroyBody(id);
    }
    if (!block || block->entity_id!=30 || std::abs(block->surface_velocity_mps.GetX()-0.5f)>0.01f ||
        !through || through->entity_id!=10 ||
        !external || external->entity_id!=20 || !trigger || trigger->entity_id!=15 ||
        !person || person->entity_id!=40 || !object || object->entity_id!=50 ||
        !step || step->entity_id!=10 ||
        step->normal.GetY()<0.95f || std::abs(step->fraction-0.595f)>0.02f ||
        std::abs(step->normal_speed(Vec3(1,-2,0))+2.0f)>0.01f ||
        (step->tangential_velocity(Vec3(1,-2,0))-Vec3(1,0,0)).LengthSq()>0.0001f)
        throw std::runtime_error("Shared collision layer or capsule sweep disagrees with the fixture");
    std::cout << "Shared collision: vehicle, character, prop, sensor, self-ignore and query-only proxy confirmed\n";
    return 0;
}

int road_contact(const char* mesh_path, const char* reference_path) {
    std::ifstream mesh(mesh_path), reference(reference_path);
    float x,y,z;
    if (!mesh || !(reference >> x >> y >> z))
        throw std::runtime_error("Missing mesh or reference point");
    VertexList vertices;
    IndexedTriangleList triangles;
    for (std::string line; std::getline(mesh,line);) {
        std::istringstream input(line);
        std::string kind;
        input >> kind;
        if (kind=="v") {
            Float3 point;
            if (!(input >> point.x >> point.y >> point.z))
                throw std::runtime_error("Invalid collision vertex");
            vertices.push_back(point);
        } else if (kind=="f") {
            uint32_t a,b,c;
            if (!(input >> a >> b >> c) || !a || !b || !c ||
                std::max({a,b,c})>vertices.size())
                throw std::runtime_error("Invalid collision triangle");
            triangles.emplace_back(a-1,b-1,c-1,0);
        }
    }
    if (triangles.empty()) throw std::runtime_error("Empty collision mesh");
    const auto count=triangles.size();
    MeshShapeSettings settings(std::move(vertices),std::move(triangles));
    auto shape=settings.Create();
    if (shape.HasError()) throw std::runtime_error(shape.GetError().c_str());
    RayCastResult hit;
    if (!shape.Get()->CastRay(RayCast(Vec3(x,y+1,z),Vec3(0,-2,0)),SubShapeIDCreator(),hit))
        throw std::runtime_error("Jolt road contact ray missed");
    const float error=std::abs(1.0f-2.0f*hit.mFraction);
    if (error>.001f) throw std::runtime_error("Jolt collision differs from wheel contact geometry");
    std::cout << "PASS Jolt road collision: " << count << " triangles, ray error "
              << error*1000.0f << " mm against the same exported vertex\n";
    return 0;
}
}

int main(int argc, char** argv) try {
    const openglobe::physics::JoltRuntime jolt;
    if (argc==1) return run();
    if (argc==2 && std::string_view(argv[1])=="--shared") return shared_collision();
    if (argc==3) return road_contact(argv[1],argv[2]);
    throw std::runtime_error("Usage: jolt_world_probe [--shared | carriageway-collision.obj contact-reference.txt]");
} catch (const std::exception& e) {
    std::cerr << "FAIL " << e.what() << '\n';
    return 1;
}
