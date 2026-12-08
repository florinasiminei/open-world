#pragma once

#include <Jolt/Jolt.h>
#include <Jolt/Core/Factory.h>
#include <Jolt/Core/Memory.h>
#include <Jolt/RegisterTypes.h>
#include <stdexcept>

namespace openglobe::physics {

// Process owner. Construct before using Jolt and keep alive until all worlds are destroyed.
class JoltRuntime {
public:
    JoltRuntime() {
        if (JPH::Factory::sInstance!=nullptr)
            throw std::logic_error("A Jolt runtime is already active");
        JPH::RegisterDefaultAllocator();
        JPH::Factory::sInstance=new JPH::Factory;
        JPH::RegisterTypes();
    }

    ~JoltRuntime() {
        JPH::UnregisterTypes();
        delete JPH::Factory::sInstance;
        JPH::Factory::sInstance=nullptr;
    }

    JoltRuntime(const JoltRuntime&)=delete;
    JoltRuntime& operator=(const JoltRuntime&)=delete;
};

}
