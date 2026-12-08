// Vulkan ray queries for the native sector preview. Requires an enabled RT device.
#pragma once

#include <array>
#include <cstring>
#include <stdexcept>
#include <string>
#include <utility>
#include <vulkan/vulkan.hpp>

namespace openglobe::sector_rt {

inline constexpr std::array extensions{
    VK_KHR_DEFERRED_HOST_OPERATIONS_EXTENSION_NAME,
    VK_KHR_ACCELERATION_STRUCTURE_EXTENSION_NAME,
    VK_KHR_RAY_QUERY_EXTENSION_NAME,
};

struct Features {
    VkPhysicalDeviceRayQueryFeaturesKHR query{};
    VkPhysicalDeviceAccelerationStructureFeaturesKHR structure{};
    VkPhysicalDeviceBufferDeviceAddressFeatures address{};

    Features() {
        query.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_RAY_QUERY_FEATURES_KHR;
        structure.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_ACCELERATION_STRUCTURE_FEATURES_KHR;
        address.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_BUFFER_DEVICE_ADDRESS_FEATURES;
        address.pNext = &structure;
        structure.pNext = &query;
    }
    bool supported(VkPhysicalDevice device) {
        VkPhysicalDeviceFeatures2 features{};
        features.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_FEATURES_2;
        features.pNext = &address;
        vkGetPhysicalDeviceFeatures2(device, &features);
        return address.bufferDeviceAddress && structure.accelerationStructure && query.rayQuery;
    }
    void enable() {
        address.bufferDeviceAddress = VK_TRUE;
        structure.accelerationStructure = VK_TRUE;
        query.rayQuery = VK_TRUE;
    }
};

template<class Backend>
class Scene {
    using Buffer = decltype(std::declval<Backend&>().buffer(0, vk::BufferUsageFlags{}));

    struct Structure {
        VkDevice device{};
        PFN_vkDestroyAccelerationStructureKHR destroy{};
        VkAccelerationStructureKHR handle{};
        Buffer storage;

        ~Structure() {
            if (handle) destroy(device, handle, nullptr);
        }
    };

    Backend& backend;
    VkDevice device;
    PFN_vkCreateAccelerationStructureKHR create;
    PFN_vkDestroyAccelerationStructureKHR destroy;
    PFN_vkGetAccelerationStructureBuildSizesKHR get_sizes;
    PFN_vkGetAccelerationStructureDeviceAddressKHR get_structure_address;
    PFN_vkCmdBuildAccelerationStructuresKHR cmd_build;
    uint32_t scratch_alignment;
    Structure bottom;
    Structure top;

    template<class Function> Function entry(const char* name) {
        auto function = reinterpret_cast<Function>(vkGetDeviceProcAddr(device, name));
        if (!function) throw std::runtime_error(std::string("Missing Vulkan ray query function: ") + name);
        return function;
    }

    VkDeviceAddress buffer_address(VkBuffer buffer) const {
        VkBufferDeviceAddressInfo info{};
        info.sType = VK_STRUCTURE_TYPE_BUFFER_DEVICE_ADDRESS_INFO;
        info.buffer = buffer;
        return vkGetBufferDeviceAddress(device, &info);
    }

    Buffer build(VkCommandBuffer command, Structure& result, VkAccelerationStructureTypeKHR type,
                 const VkAccelerationStructureGeometryKHR* geometry,
                 const VkAccelerationStructureBuildRangeInfoKHR* ranges,
                 const uint32_t* counts, uint32_t geometry_count) {
        VkAccelerationStructureBuildGeometryInfoKHR info{};
        info.sType = VK_STRUCTURE_TYPE_ACCELERATION_STRUCTURE_BUILD_GEOMETRY_INFO_KHR;
        info.type = type;
        info.flags = VK_BUILD_ACCELERATION_STRUCTURE_PREFER_FAST_TRACE_BIT_KHR;
        info.mode = VK_BUILD_ACCELERATION_STRUCTURE_MODE_BUILD_KHR;
        info.geometryCount = geometry_count;
        info.pGeometries = geometry;
        VkAccelerationStructureBuildSizesInfoKHR sizes{};
        sizes.sType = VK_STRUCTURE_TYPE_ACCELERATION_STRUCTURE_BUILD_SIZES_INFO_KHR;
        get_sizes(device, VK_ACCELERATION_STRUCTURE_BUILD_TYPE_DEVICE_KHR, &info, counts, &sizes);

        result.device = device;
        result.destroy = destroy;
        result.storage = backend.buffer(sizes.accelerationStructureSize,
            vk::BufferUsageFlagBits::eAccelerationStructureStorageKHR | vk::BufferUsageFlagBits::eShaderDeviceAddress,
            nullptr, vk::MemoryPropertyFlagBits::eDeviceLocal);
        VkAccelerationStructureCreateInfoKHR description{};
        description.sType = VK_STRUCTURE_TYPE_ACCELERATION_STRUCTURE_CREATE_INFO_KHR;
        description.buffer = *result.storage.buffer;
        description.size = sizes.accelerationStructureSize;
        description.type = type;
        if (create(device, &description, nullptr, &result.handle) != VK_SUCCESS)
            throw std::runtime_error("Vulkan acceleration structure creation failed");
        auto scratch = backend.buffer(sizes.buildScratchSize + scratch_alignment,
            vk::BufferUsageFlagBits::eStorageBuffer | vk::BufferUsageFlagBits::eShaderDeviceAddress,
            nullptr, vk::MemoryPropertyFlagBits::eDeviceLocal);
        info.dstAccelerationStructure = result.handle;
        const auto unaligned = buffer_address(*scratch.buffer);
        info.scratchData.deviceAddress = (unaligned + scratch_alignment - 1) & ~(VkDeviceAddress(scratch_alignment) - 1);
        cmd_build(command, 1, &info, &ranges);
        return scratch;
    }

public:
    struct MeshInput {
        VkBuffer vertices;
        VkBuffer indices;
        uint32_t vertex_count;
        uint32_t index_count;
        uint32_t stride;
    };

    Scene(Backend& v, std::array<MeshInput, 2> meshes) : backend(v), device(*v.device),
        create(entry<PFN_vkCreateAccelerationStructureKHR>("vkCreateAccelerationStructureKHR")),
        destroy(entry<PFN_vkDestroyAccelerationStructureKHR>("vkDestroyAccelerationStructureKHR")),
        get_sizes(entry<PFN_vkGetAccelerationStructureBuildSizesKHR>("vkGetAccelerationStructureBuildSizesKHR")),
        get_structure_address(entry<PFN_vkGetAccelerationStructureDeviceAddressKHR>("vkGetAccelerationStructureDeviceAddressKHR")),
        cmd_build(entry<PFN_vkCmdBuildAccelerationStructuresKHR>("vkCmdBuildAccelerationStructuresKHR")) {
        VkPhysicalDeviceAccelerationStructurePropertiesKHR limits{};
        limits.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_ACCELERATION_STRUCTURE_PROPERTIES_KHR;
        VkPhysicalDeviceProperties2 properties{};
        properties.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_PROPERTIES_2;
        properties.pNext = &limits;
        vkGetPhysicalDeviceProperties2(v.gpu, &properties);
        scratch_alignment = limits.minAccelerationStructureScratchOffsetAlignment;

        std::array<VkAccelerationStructureGeometryKHR, 2> geometry{};
        std::array<VkAccelerationStructureBuildRangeInfoKHR, 2> ranges{};
        std::array<uint32_t, 2> counts{};
        for (size_t i = 0; i < meshes.size(); ++i) {
            const auto& mesh = meshes[i];
            auto& desc = geometry[i];
            desc.sType = VK_STRUCTURE_TYPE_ACCELERATION_STRUCTURE_GEOMETRY_KHR;
            desc.geometryType = VK_GEOMETRY_TYPE_TRIANGLES_KHR;
            desc.flags = VK_GEOMETRY_OPAQUE_BIT_KHR;
            auto& triangle = desc.geometry.triangles;
            triangle.sType = VK_STRUCTURE_TYPE_ACCELERATION_STRUCTURE_GEOMETRY_TRIANGLES_DATA_KHR;
            triangle.vertexFormat = VK_FORMAT_R32G32B32_SFLOAT;
            triangle.vertexData.deviceAddress = buffer_address(mesh.vertices);
            triangle.vertexStride = mesh.stride;
            triangle.maxVertex = mesh.vertex_count - 1;
            triangle.indexType = VK_INDEX_TYPE_UINT32;
            triangle.indexData.deviceAddress = buffer_address(mesh.indices);
            counts[i] = mesh.index_count / 3;
            ranges[i].primitiveCount = counts[i];
        }

        auto command = v.commands();
        command->begin({vk::CommandBufferUsageFlagBits::eOneTimeSubmit});
        auto bottom_scratch = build(*command, bottom, VK_ACCELERATION_STRUCTURE_TYPE_BOTTOM_LEVEL_KHR,
                                    geometry.data(), ranges.data(), counts.data(), uint32_t(geometry.size()));
        VkAccelerationStructureDeviceAddressInfoKHR address{};
        address.sType = VK_STRUCTURE_TYPE_ACCELERATION_STRUCTURE_DEVICE_ADDRESS_INFO_KHR;
        address.accelerationStructure = bottom.handle;
        VkAccelerationStructureInstanceKHR instance{};
        instance.transform.matrix[0][0] = instance.transform.matrix[1][1] = instance.transform.matrix[2][2] = 1.0f;
        instance.mask = 0xff;
        instance.flags = VK_GEOMETRY_INSTANCE_TRIANGLE_FACING_CULL_DISABLE_BIT_KHR;
        instance.accelerationStructureReference = get_structure_address(device, &address);
        auto instance_buffer = v.buffer(sizeof(instance),
            vk::BufferUsageFlagBits::eAccelerationStructureBuildInputReadOnlyKHR | vk::BufferUsageFlagBits::eShaderDeviceAddress, &instance);
        VkAccelerationStructureGeometryKHR instances{};
        instances.sType = VK_STRUCTURE_TYPE_ACCELERATION_STRUCTURE_GEOMETRY_KHR;
        instances.geometryType = VK_GEOMETRY_TYPE_INSTANCES_KHR;
        instances.geometry.instances.sType = VK_STRUCTURE_TYPE_ACCELERATION_STRUCTURE_GEOMETRY_INSTANCES_DATA_KHR;
        instances.geometry.instances.data.deviceAddress = buffer_address(*instance_buffer.buffer);
        const uint32_t count = 1;
        VkAccelerationStructureBuildRangeInfoKHR range{};
        range.primitiveCount = count;
        vk::MemoryBarrier barrier(vk::AccessFlagBits::eAccelerationStructureWriteKHR,
                                  vk::AccessFlagBits::eAccelerationStructureReadKHR);
        command->pipelineBarrier(vk::PipelineStageFlagBits::eAccelerationStructureBuildKHR,
                                 vk::PipelineStageFlagBits::eAccelerationStructureBuildKHR, {}, barrier, {}, {});
        auto top_scratch = build(*command, top, VK_ACCELERATION_STRUCTURE_TYPE_TOP_LEVEL_KHR,
                                 &instances, &range, &count, 1);
        command->pipelineBarrier(vk::PipelineStageFlagBits::eAccelerationStructureBuildKHR,
                                 vk::PipelineStageFlagBits::eFragmentShader, {}, barrier, {}, {});
        command->end();
        v.submit(*command);
    }

    VkAccelerationStructureKHR handle() const { return top.handle; }
};

} // namespace openglobe::sector_rt

