#include "chrono/physics/ChBodyEasy.h"
#include "chrono/physics/ChLinkTSDA.h"
#include "chrono/physics/ChLinkMate.h"
#include "chrono/physics/ChSystemSMC.h"
#include "chrono/physics/ChContactMaterialSMC.h"
#include "chrono/collision/ChCollisionShapeTriangleMesh.h"
#include "chrono/collision/ChCollisionSystem.h"
#include "chrono/geometry/ChTriangleMeshConnected.h"
#include "../../world/surface_revision.h"
#include "../../physics/gravity.h"
#include "../hydraulic_actuator.h"

#include <algorithm>
#include <array>
#include <chrono>
#include <cmath>
#include <fstream>
#include <iostream>
#include <vector>

namespace {
using namespace chrono;
constexpr double mass_kg = 1655.0;
constexpr double half_wheelbase_m = 2.678 * 0.5;
constexpr double gravity = openglobe::physics::standard_gravity_mps2;
constexpr double dt = 1.0 / 480.0;

struct Strut : ChLinkTSDA::ForceFunctor {
    double evaluate(double time, double rest, double length, double speed, const ChLinkTSDA&) override {
        const double engagement = std::max(0.0, time - 2.0);
        constexpr openglobe::vehicle::HydraulicActuator actuator;
        const double pressure = actuator.pressure_after(0.0,1.8e6,engagement);
        const double damping = speed < 0.0 ? 2100.0 : 1450.0;
        const double bump_stop = 120000.0 * std::max(0.0, rest - length - 0.19);
        return (rest - length) * 31000.0 - damping * speed + actuator.force_n(pressure) + bump_stop;
    }
};

int run() {
    ChSystemSMC sys;
    sys.SetGravitationalAcceleration({0, 0, -gravity});
    sys.SetCollisionSystemType(ChCollisionSystem::Type::BULLET);
    sys.SetContactForceModel(ChSystemSMC::Hooke);
    sys.UseMaterialProperties(false);
    auto material = chrono_types::make_shared<ChContactMaterialSMC>();
    material->SetKn(180000.0f);
    material->SetGn(92.0f);
    auto ground = chrono_types::make_shared<ChBodyEasyBox>(20.,20.,.40,2400.,false,true,material);
    ground->SetFixed(true);
    ground->SetPos({0,0,-.20});
    sys.AddBody(ground);
    auto body = chrono_types::make_shared<ChBody>();
    body->SetMass(mass_kg);
    body->SetInertiaXX({680,2400,2650}); // Estimated prototype inertia in kg m².
    body->SetPos({0,0,.84});
    sys.AddBody(body);
    // The test fixture locates the chassis in the horizontal plane.
    auto guide=chrono_types::make_shared<ChLinkMateGeneric>(true,true,false,false,false,true);
    guide->Initialize(body,ground,ChFramed(body->GetPos(),QUNIT));
    sys.AddLink(guide);

    // The four kinematic contact pads impose a repeatable bump. The sprung mass is solved by Chrono.
    std::array<std::shared_ptr<ChBody>,4> pads;
    std::array<std::shared_ptr<ChLinkTSDA>,4> dampers;
    std::array<ChVector3d,4> locations{ChVector3d(half_wheelbase_m,.792,.34),
        ChVector3d(half_wheelbase_m,-.792,.34), ChVector3d(-half_wheelbase_m,.788,.34),
        ChVector3d(-half_wheelbase_m,-.788,.34)};
    for (size_t i=0;i<locations.size();++i) {
        const auto location=locations[i];
        pads[i]=chrono_types::make_shared<ChBody>();
        pads[i]->SetFixed(true);
        pads[i]->SetPos(location);
        sys.AddBody(pads[i]);
        dampers[i]=chrono_types::make_shared<ChLinkTSDA>();
        dampers[i]->Initialize(body,pads[i],false,ChVector3d(location.x(),location.y(),.84),location);
        dampers[i]->SetRestLength(.50+mass_kg*gravity/(4.0*31000.0));
        dampers[i]->RegisterForceFunctor(chrono_types::make_shared<Strut>());
        sys.AddLink(dampers[i]);
    }
    // Independent SMC contact check on the same solver.
    auto sphere=chrono_types::make_shared<ChBodyEasySphere>(.16,2000.0,false,true,material);
    sphere->SetPos({5,0,.70});
    sphere->SetMass(27.5);
    sys.AddBody(sphere);

    const auto patch=openglobe::world::SurfaceRevision{}.with_pothole();
    double peak_force=0, highest=.84, lowest=.84, front_response=0, min_sample=0;
    unsigned contacts=0;
    std::vector<double> samples;
    for (int step=0;step<2400;++step) {
        double t=step*dt;
        double bump=t>=.85 && t<=1.19 ? .096*std::pow(std::sin(CH_PI*(t-.85)/.34),2) : 0.0;
        if (t>=3.0 && t<=4.2) {
            bump=patch.sample(float(-2.4+4.0*(t-3.0)),0.0f);
            min_sample=std::min(min_sample,bump);
        }
        pads[0]->SetPos(locations[0]+ChVector3d(0,0,bump));
        const auto begin=std::chrono::steady_clock::now();
        sys.DoStepDynamics(dt);
        if (step>=120) samples.push_back(std::chrono::duration<double,std::micro>(std::chrono::steady_clock::now()-begin).count());
        const double force=dampers[0]->GetForce();
        peak_force=std::max(peak_force,std::abs(force));
        contacts=std::max(contacts,sys.GetNumContacts());
        highest=std::max(highest,body->GetPos().z());
        lowest=std::min(lowest,body->GetPos().z());
        if (bump>0.0) front_response=std::max(front_response,std::abs(force-dampers[1]->GetForce()));
        if (!std::isfinite(body->GetPos().z()) || body->GetPos().z()<.35 || body->GetPos().z()>1.35) {
            std::cerr << "Chrono chassis left the fixture range at " << t << " s, z=" << body->GetPos().z()
                      << " m, front strut force " << force << " N\n";
            return 1;
        }
    }
    std::sort(samples.begin(),samples.end());
    if (!contacts || sphere->GetPos().z()<.13 || sphere->GetPos().z()>.21 || front_response<300 ||
        highest-lowest<.020 || std::abs(min_sample+.34)>.002) {
        std::cerr << "Chrono contact or asymmetric strut response failed: contacts " << contacts << ", sphere " << sphere->GetPos().z()
                  << ", height span " << highest-lowest << ", front delta " << front_response << '\n';
        return 1;
    }
    std::cout << "PASS Project Chrono 10.0.0 SMC/Bullet, 4 TSDA struts and collision at 480 Hz\n"
              << "Solver CPU p95 " << samples[(samples.size()*95)/100] << " us, body travel " << (highest-lowest)*1000.0
              << " mm, peak strut load " << peak_force << " N, front load difference " << front_response << " N\n"
              << "Terrain revision " << patch.id << ", sampled pothole " << min_sample << " m\n";
    return 0;
}

int road_contact(const char* mesh_path,const char* reference_path) {
    std::ifstream reference(reference_path);
    double x,y,z;
    auto mesh=chrono_types::make_shared<ChTriangleMeshConnected>();
    if (!(reference >> x >> y >> z) || !mesh->LoadWavefrontMesh(mesh_path,false,false)) {
        std::cerr << "FAIL missing mesh or contact reference\n";
        return 1;
    }
    // Both the mesh and the probe use the published Y-up frame for this
    // static check. The suspension rig continues to use its own Z-up frame.
    ChSystemSMC system;
    system.SetCollisionSystemType(ChCollisionSystem::Type::BULLET);
    auto material=chrono_types::make_shared<ChContactMaterialSMC>();
    auto road=chrono_types::make_shared<ChBody>();
    road->SetFixed(true);
    road->AddCollisionShape(chrono_types::make_shared<ChCollisionShapeTriangleMesh>(
        material,mesh,true,false));
    road->EnableCollision(true);
    system.AddBody(road);
    system.DoStepDynamics(dt);
    ChCollisionSystem::ChRayhitResult hit{};
    if (!system.GetCollisionSystem()->RayHit({x,y+1,z},{x,y-1,z},hit) ||
        std::abs(hit.abs_hitPoint.y()-y)>.001) {
        std::cerr << "FAIL Chrono road ray missed or disagrees with exported geometry\n";
        return 1;
    }
    std::cout << "PASS Chrono SMC/Bullet road collision: ray error "
              << std::abs(hit.abs_hitPoint.y()-y)*1000.0 << " mm against the same exported vertex\n";
    return 0;
}
}

int main(int argc,char** argv) {
    if (argc==1) return run();
    if (argc==3) return road_contact(argv[1],argv[2]);
    std::cerr << "Usage: q3_chrono_rig [carriageway-collision.obj contact-reference.txt]\n";
    return 1;
}
