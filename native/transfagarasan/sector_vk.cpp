#ifdef OPENGLOBE_PLAYABLE
#define VK_USE_PLATFORM_WIN32_KHR
#include "game_window.h"
#include "drive_runtime.h"
#include <map>
#include <thread>
#endif
#include <vulkan/vulkan.hpp>
#include <algorithm>
#include <array>
#include <bit>
#include <charconv>
#include <chrono>
#include <cmath>
#include <cstdlib>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <functional>
#include <iomanip>
#include <iostream>
#include <iterator>
#include <memory>
#include <optional>
#include <span>
#include <sstream>
#include <stdexcept>
#include <string_view>
#include <system_error>
#include <type_traits>
#include <utility>
#include <vector>
#include "route_network.h"
#include "sector_ray_query.h"
#include "../world_sim.h"
#ifdef OPENGLOBE_USE_MESHOPT
#include "../assets/meshoptimizer/optimize_mesh.h"
#endif

namespace {
using Path = std::filesystem::path;
constexpr uint32_t width = 1600, height = 1000;
constexpr vk::Extent2D extent(width, height);
using V3 = std::array<float, 3>;
using V4 = std::array<float, 4>;
using Camera = std::array<V4, 5>;
constexpr uint32_t frames = 42;

V3 operator+(V3 a, V3 b) { return {a[0]+b[0], a[1]+b[1], a[2]+b[2]}; }
V3 operator-(V3 a, V3 b) { return {a[0]-b[0], a[1]-b[1], a[2]-b[2]}; }
V3 operator*(V3 a, float b) { return {a[0]*b, a[1]*b, a[2]*b}; }
float dot(V3 a, V3 b) { return a[0]*b[0]+a[1]*b[1]+a[2]*b[2]; }
V3 norm(V3 a) { return a * (1.0f/std::sqrt(dot(a,a))); }
V3 cross(V3 a, V3 b) { return {a[1]*b[2]-a[2]*b[1],a[2]*b[0]-a[0]*b[2],a[0]*b[1]-a[1]*b[0]}; }
V4 row(V3 a, V3 eye) { return {a[0],a[1],a[2],-dot(a,eye)}; }
Camera camera_from(V3 eye, V3 target) {
    const V3 up{0,1,0};
    auto forward = norm(target-eye);
    auto right = norm(cross(forward,up));
    auto down = cross(forward,right);
    float focal = 1.0f/std::tan(0.61f), z = 6000.0f / 5999.85f;
    V4 clip_z = row(forward*z,eye);
    clip_z[3] -= z * 0.15f;
    return {row(right * (focal*height/width),eye), row(down*focal,eye), clip_z,
            row(forward,eye), V4{eye[0],eye[1],eye[2],1}};
}
Camera view_at(const std::vector<openglobe::road::Sample>& route, double station, double origin) {
    const auto span = openglobe::road::interval_at(route, station);
    const auto at = [&](size_t ahead) {
        const auto a = openglobe::road::sector_position(route[span.first + ahead], origin);
        const auto b = openglobe::road::sector_position(route[std::min(span.last + ahead, route.size() - 1)], origin);
        return a + (b - a) * float(span.fraction);
    };
    const V3 up{0,1,0};
    const auto position = at(0);
    const auto axis = norm(at(4) - position);
    return camera_from(position + up*1.65f + norm(cross(axis,up))*1.35f, at(10) + up);
}
struct Vertex { V3 position, normal; std::array<float, 2> uv; };
struct Mesh { std::vector<Vertex> vertices; std::vector<uint32_t> indices; };

double read_elevation_origin(const Path& sector, double fallback) {
    std::ifstream input(sector / "sector.json");
    if (!input) return fallback;
    const std::string content((std::istreambuf_iterator<char>(input)), std::istreambuf_iterator<char>{});
    const auto key = content.find("\"utm_origin_east_north_elevation\"");
    if (key == std::string::npos) return fallback;
    const auto open = content.find('[', key);
    if (open == std::string::npos) throw std::runtime_error("Missing sector datum");
    std::istringstream coords(content.substr(open + 1));
    double east, north, elevation;
    char first, second;
    if (!(coords >> east >> first >> north >> second >> elevation) || first != ',' || second != ',' ||
        !std::isfinite(elevation)) throw std::runtime_error("Invalid sector datum");
    return elevation;
}

#ifdef OPENGLOBE_PLAYABLE
double read_spawn(const Path& sector, double minimum, double maximum) {
    std::ifstream input(sector / "sector.json");
    const std::string content((std::istreambuf_iterator<char>(input)), std::istreambuf_iterator<char>{});
    const auto key = content.find("\"spawn_station_m\"");
    const auto colon = key == std::string::npos ? key : content.find(':', key);
    double station;
    if (colon == std::string::npos ||
        !(std::istringstream(content.substr(colon + 1)) >> station) || !std::isfinite(station))
        throw std::runtime_error("Missing or invalid spawn_station_m in sector.json");
    return std::clamp(station, minimum, maximum);
}
#endif

struct RayBounds {
    float min_x, max_x, min_z, max_z;
};

RayBounds ray_bounds(const std::array<Camera, frames>& cameras) {
    constexpr float reach_m = 655.0f; // 230 m from camera plus a 420 m ray.
    const auto& first = cameras.front().back();
    RayBounds bounds{first[0], first[0], first[2], first[2]};
    for (const Camera& camera : cameras) {
        const auto& eye = camera.back();
        bounds.min_x = std::min(bounds.min_x, eye[0]);
        bounds.max_x = std::max(bounds.max_x, eye[0]);
        bounds.min_z = std::min(bounds.min_z, eye[2]);
        bounds.max_z = std::max(bounds.max_z, eye[2]);
    }
    return {bounds.min_x - reach_m, bounds.max_x + reach_m,
            bounds.min_z - reach_m, bounds.max_z + reach_m};
}

std::vector<uint32_t> local_ray_indices(const Mesh& mesh, const RayBounds& bounds) {
    std::vector<uint32_t> indices;
    for (size_t i = 0; i + 2 < mesh.indices.size(); i += 3) {
        const auto& a = mesh.vertices[mesh.indices[i]].position;
        const auto& b = mesh.vertices[mesh.indices[i+1]].position;
        const auto& c = mesh.vertices[mesh.indices[i+2]].position;
        if (std::min({a[0], b[0], c[0]}) > bounds.max_x ||
            std::max({a[0], b[0], c[0]}) < bounds.min_x ||
            std::min({a[2], b[2], c[2]}) > bounds.max_z ||
            std::max({a[2], b[2], c[2]}) < bounds.min_z) continue;
        indices.insert(indices.end(), {mesh.indices[i], mesh.indices[i+1], mesh.indices[i+2]});
    }
    return indices;
}

void append_marker(Mesh& mesh, const openglobe::road::RoadPose& pose,
                   float length_m, float width_m, float height_m, float kind) {
    const V3 up{0, 1, 0};
    const V3 right = norm(cross(pose.forward, up));
    const V3 lower = pose.position + up * 0.10f;
    const V3 front = pose.forward * (length_m * 0.5f);
    const V3 side = right * (width_m * 0.5f);
    const std::array corners{lower-front-side, lower-front+side, lower+front+side, lower+front-side};
    const auto base = static_cast<uint32_t>(mesh.vertices.size());
    for (const V3& corner : corners) mesh.vertices.push_back({corner, up, {kind, 0}});
    for (const V3& corner : corners) mesh.vertices.push_back({corner+up*height_m, up, {kind, 1}});
    constexpr std::array<uint32_t, 36> triangles{
        0,1,2, 0,2,3, 4,6,5, 4,7,6, 0,4,5, 0,5,1,
        1,5,6, 1,6,2, 2,6,7, 2,7,3, 3,7,4, 3,4,0
    };
    for (const auto index : triangles) mesh.indices.push_back(base + index);
}

Mesh traffic_markers(const openglobe::road::SectorRoute& route, int seconds) {
    openglobe::WorldSim world(256, 128, route.make_network());
    for (int step = 0; step < seconds * openglobe::WorldSim::ticks_per_second; ++step) world.step();
    Mesh mesh;
    const auto count = world.traffic.size() + world.pedestrians.size();
    mesh.vertices.reserve(count * 8);
    mesh.indices.reserve(count * 36);
    for (const auto& car : world.traffic)
        append_marker(mesh, route.pose(car.link, car.progress_m, route.vehicle_offset_m), 4.5f, 1.8f, 1.4f, 0);
    for (const auto& pedestrian : world.pedestrians)
        append_marker(mesh, route.pose(pedestrian.link, pedestrian.progress_m, route.pedestrian_offset_m), 0.48f, 0.48f, 1.7f, 1);
    return mesh;
}

Mesh obj(const Path& path, const std::function<void()>& check_stop = {}) {
    std::ifstream in(path);
    if (!in) throw std::runtime_error("Cannot open mesh: " + path.string());
    std::string line;
    std::vector<V3> points, normals;
    std::vector<std::array<float, 2>> uv;
    Mesh result;
    size_t lines = 0;
    while (std::getline(in,line)) {
        if (check_stop && (++lines % 16384) == 0) check_stop();
        std::string_view row(line);
        const auto token = [&] {
            const auto start = row.find_first_not_of(" \t\r");
            row.remove_prefix(start == row.npos ? row.size() : start);
            const auto end = std::min(row.find_first_of(" \t\r"), row.size());
            const auto result = row.substr(0, end);
            row.remove_prefix(end);
            return result;
        };
        const auto parse = [&](std::string_view field, auto& number) {
            if (field.starts_with('+')) field.remove_prefix(1);
            if (field.empty()) throw std::runtime_error("Missing OBJ number: " + path.string());
            const auto end = field.data() + field.size();
            if constexpr (std::is_same_v<std::remove_reference_t<decltype(number)>, float>) {
                char* parsed;
                number = std::strtof(field.data(), &parsed);
                if (parsed == end && std::isfinite(number)) return;
            } else {
                const auto result = std::from_chars(field.data(), end, number);
                if (result.ec == std::errc{} && result.ptr == end) return;
            }
            throw std::runtime_error("Invalid OBJ number: " + path.string());
        };
        const auto head = token();
        if (head == "v" || head == "vn") {
            V3 item{};
            for (float& value : item) parse(token(), value);
            (head == "v" ? points : normals).push_back(item);
        } else if (head == "vt") {
            std::array<float,2> item{};
            for (float& value : item) parse(token(), value);
            uv.push_back(item);
        } else if (head == "f") {
            for (int i=0;i<3;++i) {
                const auto field = token();
                const auto first = field.find('/'), last = field.rfind('/');
                if (first == last) throw std::runtime_error("Missing OBJ normal index: " + path.string());
                uint32_t p, n, t;
                parse(field.substr(0, first), p);
                parse(field.substr(last+1), n);
                t = p;
                if (last-first>1) parse(field.substr(first+1,last-first-1), t);
                if (p != n || p != t || p<1 || p>points.size())
                    throw std::runtime_error("OBJ must use aligned vertex, normal and UV indices");
                result.indices.push_back(uint32_t(p-1));
            }
            const auto remainder = token();
            if (!remainder.empty() && !remainder.starts_with('#'))
                throw std::runtime_error("Non-triangle OBJ: " + path.string());
        }
    }
    if (in.bad() || points.empty() || points.size()!=normals.size() ||
        (!uv.empty() && uv.size()!=points.size()) || result.indices.empty())
        throw std::runtime_error("Incomplete OBJ: "+path.string());
    result.vertices.reserve(points.size());
    for (size_t i=0;i<points.size();++i)
        result.vertices.push_back({points[i],normals[i],uv.empty() ? std::array<float,2>{} : uv[i]});
    return result;
}
template<class T> std::vector<T> bytes(const Path& path) {
    std::ifstream in(path, std::ios::binary | std::ios::ate);
    auto size = in.tellg();
    if (size <= 0 || size % sizeof(T) != 0) throw std::runtime_error("Invalid input: "+path.string());
    std::vector<T> data(size_t(size)/sizeof(T));
    in.seekg(0);
    if (!in.read(reinterpret_cast<char*>(data.data()), size)) throw std::runtime_error("Input read failed");
    return data;
}
struct Buffer { vk::UniqueDeviceMemory memory; vk::UniqueBuffer buffer; };
struct Image { vk::UniqueDeviceMemory memory; vk::UniqueImage image; vk::UniqueImageView view; };
struct Vulkan {
    vk::UniqueInstance instance;
#ifdef OPENGLOBE_PLAYABLE
    vk::UniqueSurfaceKHR surface;
#endif
    vk::PhysicalDevice gpu;
    vk::UniqueDevice device;
    vk::Queue queue;
    uint32_t family = 0;
    VkPhysicalDeviceProperties props{};
    bool anisotropy = false;
    uint32_t timestamp_bits = 0;
    vk::UniqueCommandPool pool;

    explicit Vulkan(bool ray_queries
#ifdef OPENGLOBE_PLAYABLE
                    , HWND viewport = nullptr
#endif
    ) {
        vk::ApplicationInfo app("OpenGlobe Bâlea", 1, "OpenGlobe", 1, VK_API_VERSION_1_2);
        auto instance_info = vk::InstanceCreateInfo({}, &app);
#ifdef OPENGLOBE_PLAYABLE
        const std::array platform{VK_KHR_SURFACE_EXTENSION_NAME, VK_KHR_WIN32_SURFACE_EXTENSION_NAME};
        if (viewport) instance_info.setPEnabledExtensionNames(platform);
#endif
        instance = vk::createInstanceUnique(instance_info);
#ifdef OPENGLOBE_PLAYABLE
        if (viewport)
            surface = instance->createWin32SurfaceKHRUnique({{}, GetModuleHandleW(nullptr), viewport});
#endif
        int best = -1;
        for (auto candidate : instance->enumeratePhysicalDevices()) {
            auto settings = candidate.getProperties();
            if (settings.apiVersion < VK_API_VERSION_1_2) continue;
#ifdef OPENGLOBE_PLAYABLE
            if (surface) {
                const auto available = candidate.enumerateDeviceExtensionProperties();
                const bool present = std::any_of(available.begin(), available.end(), [](const auto& extension) {
                    return std::strcmp(extension.extensionName.data(), VK_KHR_SWAPCHAIN_EXTENSION_NAME) == 0;
                });
                if (!present) continue;
            }
#endif
            if (ray_queries) {
                const auto available = candidate.enumerateDeviceExtensionProperties();
                const bool extensions = std::all_of(openglobe::sector_rt::extensions.begin(),
                    openglobe::sector_rt::extensions.end(), [&](const char* name) {
                        return std::any_of(available.begin(), available.end(), [&](const auto& extension) {
                            return std::strcmp(extension.extensionName.data(), name) == 0;
                        });
                    });
                if (!extensions || !openglobe::sector_rt::Features{}.supported(candidate)) continue;
            }
            auto families = candidate.getQueueFamilyProperties();
            for (uint32_t i=0;i<families.size();++i) {
                if (!(families[i].queueFlags & vk::QueueFlagBits::eGraphics)) continue;
#ifdef OPENGLOBE_PLAYABLE
                if (surface && !candidate.getSurfaceSupportKHR(i, *surface)) continue;
#endif
                int score = (settings.deviceType == vk::PhysicalDeviceType::eDiscreteGpu ? 10 : 0) + int(families[i].timestampValidBits != 0);
                if (score > best) { best=score; gpu=candidate; family=i; timestamp_bits=families[i].timestampValidBits; }
            }
        }
        if (!gpu) throw std::runtime_error(ray_queries
            ? "No Vulkan 1.2 graphics device with acceleration structures and ray queries"
            : "No Vulkan 1.2 graphics queue");
        props=gpu.getProperties();
        vk::PhysicalDeviceFeatures enabled{};
        enabled.samplerAnisotropy = gpu.getFeatures().samplerAnisotropy;
        anisotropy = enabled.samplerAnisotropy;
        float priority = 1.0f;
        vk::DeviceQueueCreateInfo q({},family,1,&priority);
        auto create = vk::DeviceCreateInfo({},1,&q,0,nullptr,0,nullptr,&enabled);
#ifdef OPENGLOBE_PLAYABLE
        const std::array present_extensions{VK_KHR_SWAPCHAIN_EXTENSION_NAME};
        if (surface) create.setPEnabledExtensionNames(present_extensions);
#endif
        openglobe::sector_rt::Features rt;
        if (ray_queries) {
            rt.enable();
            create.setPNext(&rt.address).setEnabledExtensionCount(uint32_t(openglobe::sector_rt::extensions.size()))
                .setPpEnabledExtensionNames(openglobe::sector_rt::extensions.data());
        }
        device=gpu.createDeviceUnique(create);
        queue=device->getQueue(family,0);
        pool=device->createCommandPoolUnique(vk::CommandPoolCreateInfo(vk::CommandPoolCreateFlagBits::eResetCommandBuffer,family));
    }
    vk::UniqueDeviceMemory memory(vk::MemoryRequirements req, vk::MemoryPropertyFlags flags, bool address = false) {
        auto types = gpu.getMemoryProperties();
        for (uint32_t i=0;i<types.memoryTypeCount;++i) {
            if ((req.memoryTypeBits & (1u<<i)) && (types.memoryTypes[i].propertyFlags & flags) == flags) {
                vk::MemoryAllocateFlagsInfo extra(vk::MemoryAllocateFlagBits::eDeviceAddress);
                return device->allocateMemoryUnique(vk::MemoryAllocateInfo(req.size,i,address ? &extra : nullptr));
            }
        }
        throw std::runtime_error("No matching Vulkan memory type");
    }
    Buffer buffer(size_t size, vk::BufferUsageFlags usage, const void* initial = nullptr,
                  vk::MemoryPropertyFlags memory_flags = vk::MemoryPropertyFlagBits::eHostVisible
                      | vk::MemoryPropertyFlagBits::eHostCoherent) {
        Buffer b;
        b.buffer=device->createBufferUnique(vk::BufferCreateInfo({},size,usage));
        b.memory=memory(device->getBufferMemoryRequirements(*b.buffer), memory_flags,
                        bool(usage & vk::BufferUsageFlagBits::eShaderDeviceAddress));
        device->bindBufferMemory(*b.buffer,*b.memory,0);
        if (initial) {
            auto mapped=device->mapMemory(*b.memory,0,size);
            std::memcpy(mapped,initial,size);
            device->unmapMemory(*b.memory);
        }
        return b;
    }
    Image image(vk::Extent2D dim, vk::Format format, vk::ImageUsageFlags use, vk::ImageAspectFlagBits aspect, uint32_t levels=1) {
        Image i;
        i.image=device->createImageUnique(vk::ImageCreateInfo({},vk::ImageType::e2D,format,{dim.width,dim.height,1},
              levels,1,vk::SampleCountFlagBits::e1,vk::ImageTiling::eOptimal,use));
        i.memory=memory(device->getImageMemoryRequirements(*i.image),vk::MemoryPropertyFlagBits::eDeviceLocal);
        device->bindImageMemory(*i.image,*i.memory,0);
        i.view=device->createImageViewUnique(vk::ImageViewCreateInfo({},*i.image,vk::ImageViewType::e2D,format,{},
                   vk::ImageSubresourceRange(aspect,0,levels,0,1)));
        return i;
    }
    vk::UniqueCommandBuffer commands() {
        return std::move(device->allocateCommandBuffersUnique({*pool,vk::CommandBufferLevel::ePrimary,1}).front());
    }
    void submit(vk::CommandBuffer cmd) {
        auto fence=device->createFenceUnique({});
        queue.submit(vk::SubmitInfo(0,nullptr,nullptr,1,&cmd),*fence);
        if (device->waitForFences(*fence,true,UINT64_MAX)!=vk::Result::eSuccess) throw std::runtime_error("Vulkan fence wait failed");
    }
};

struct GeometryUpload {
    std::span<const std::byte> bytes;
    vk::BufferUsageFlags usage;
};

template<size_t Count>
std::array<Buffer, Count> upload_geometry(Vulkan& v, const std::array<GeometryUpload, Count>& sources,
                                         bool ray_queries) {
    size_t total_bytes = 0;
    for (const auto& source : sources) total_bytes += source.bytes.size();

    auto staging = v.buffer(total_bytes, vk::BufferUsageFlagBits::eTransferSrc);
    auto* mapped = static_cast<std::byte*>(v.device->mapMemory(*staging.memory, 0, total_bytes));
    size_t offset = 0;
    for (const auto& source : sources) {
        std::memcpy(mapped + offset, source.bytes.data(), source.bytes.size());
        offset += source.bytes.size();
    }
    v.device->unmapMemory(*staging.memory);

    std::array<Buffer, Count> geometry;
    auto cmd = v.commands();
    cmd->begin({vk::CommandBufferUsageFlagBits::eOneTimeSubmit});
    offset = 0;
    for (size_t i = 0; i < Count; ++i) {
        const auto& source = sources[i];
        geometry[i] = v.buffer(source.bytes.size(), source.usage | vk::BufferUsageFlagBits::eTransferDst,
                               nullptr, vk::MemoryPropertyFlagBits::eDeviceLocal);
        cmd->copyBuffer(*staging.buffer, *geometry[i].buffer, vk::BufferCopy(offset, 0, source.bytes.size()));
        offset += source.bytes.size();
    }
    vk::PipelineStageFlags stages = vk::PipelineStageFlagBits::eVertexInput;
    auto access = vk::AccessFlagBits::eVertexAttributeRead | vk::AccessFlagBits::eIndexRead;
    if (ray_queries) {
        stages |= vk::PipelineStageFlagBits::eAccelerationStructureBuildKHR;
        access |= vk::AccessFlagBits::eShaderRead;
    }
    cmd->pipelineBarrier(vk::PipelineStageFlagBits::eTransfer, stages, {},
                         vk::MemoryBarrier(vk::AccessFlagBits::eTransferWrite, access), {}, {});
    cmd->end();
    v.submit(*cmd);
    return geometry;
}

template<std::size_t MapCount>
std::array<Image, MapCount> upload_material(Vulkan& v, uint32_t size, std::span<const uint32_t> texels,
                                           const std::array<vk::Format, MapCount>& formats) {
    if (size>8192 || !std::has_single_bit(size)) throw std::runtime_error("Invalid material dimensions");
    const uint32_t levels=uint32_t(std::bit_width(size));
    size_t pixels=0;
    for (auto dim=size; dim>0; dim>>=1) pixels+=size_t(dim)*dim;
    if (texels.size()!=pixels*MapCount) throw std::runtime_error("Invalid material mip chain length");
    std::array<Image, MapCount> maps;
    auto staging=v.buffer(texels.size_bytes(),vk::BufferUsageFlagBits::eTransferSrc,texels.data());
    auto cmd=v.commands();
    cmd->begin({vk::CommandBufferUsageFlagBits::eOneTimeSubmit});
    size_t offset=0;
    for (size_t i=0;i<maps.size();++i) {
        maps[i]=v.image({size,size},formats[i],
                      vk::ImageUsageFlagBits::eSampled|vk::ImageUsageFlagBits::eTransferDst,vk::ImageAspectFlagBits::eColor,levels);
        vk::ImageSubresourceRange range(vk::ImageAspectFlagBits::eColor,0,levels,0,1);
        vk::ImageMemoryBarrier barrier({},vk::AccessFlagBits::eTransferWrite,vk::ImageLayout::eUndefined,
            vk::ImageLayout::eTransferDstOptimal,VK_QUEUE_FAMILY_IGNORED,VK_QUEUE_FAMILY_IGNORED,*maps[i].image,range);
        cmd->pipelineBarrier(vk::PipelineStageFlagBits::eTopOfPipe,vk::PipelineStageFlagBits::eTransfer,{}, {}, {}, barrier);
        std::vector<vk::BufferImageCopy> copies;
        for (uint32_t level=0;level<levels;++level) {
            uint32_t dim=size>>level;
            copies.emplace_back(offset,0,0,vk::ImageSubresourceLayers(vk::ImageAspectFlagBits::eColor,level,0,1),
                                vk::Offset3D(),vk::Extent3D(dim,dim,1));
            offset+=size_t(dim)*dim*4;
        }
        cmd->copyBufferToImage(*staging.buffer,*maps[i].image,vk::ImageLayout::eTransferDstOptimal,copies);
        barrier.setSrcAccessMask(vk::AccessFlagBits::eTransferWrite).setDstAccessMask(vk::AccessFlagBits::eShaderRead)
            .setOldLayout(vk::ImageLayout::eTransferDstOptimal).setNewLayout(vk::ImageLayout::eShaderReadOnlyOptimal);
        cmd->pipelineBarrier(vk::PipelineStageFlagBits::eTransfer,vk::PipelineStageFlagBits::eFragmentShader,{}, {}, {}, barrier);
    }
    cmd->end();
    v.submit(*cmd);
    return maps;
}

struct Asphalt {
    float scale=0.0f, relief=0.0f;
    std::array<Image,4> maps;
    Asphalt(Vulkan& v, const Path& p) {
        const auto raw=bytes<uint32_t>(p);
        if (raw.size()<4 || raw[0]!=0x3141474fu)
            throw std::runtime_error("Invalid asphalt material bundle");
        scale=std::bit_cast<float>(raw[2]); relief=std::bit_cast<float>(raw[3]);
        if (!std::isfinite(scale) || scale<=0 || !std::isfinite(relief))
            throw std::runtime_error("Invalid asphalt material parameters");
        constexpr auto linear=vk::Format::eR8G8B8A8Unorm;
        maps=upload_material(v,raw[1],std::span<const uint32_t>(raw).subspan(4),
                             std::array{vk::Format::eR8G8B8A8Srgb,linear,linear,linear});
    }
};

std::array<Image,2> terrain_material(Vulkan& v, const Path& path) {
    constexpr auto srgb=vk::Format::eR8G8B8A8Srgb;
    constexpr std::array formats{srgb,srgb};
    if (!std::filesystem::exists(path)) {
        // Keep previously imported sectors usable before the albedo pack is generated.
        constexpr std::array<uint32_t,2> fallback{0xff5a826fu,0xff867f76u};
        std::cout << "Terrain material bundle missing, using flat soil and rock albedo\n";
        return upload_material(v,1,fallback,formats);
    }
    const auto raw=bytes<uint32_t>(path);
    if (raw.size()<2 || raw[0]!=0x314d474fu) throw std::runtime_error("Invalid terrain material bundle");
    return upload_material(v,raw[1],std::span<const uint32_t>(raw).subspan(2),formats);
}

vk::UniqueShaderModule shader(Vulkan& v, const Path& path) {
    auto code=bytes<uint32_t>(path);
    if (code[0]!=0x07230203) throw std::runtime_error("Invalid SPIR-V");
    return v.device->createShaderModuleUnique({{},code.size()*4,code.data()});
}
vk::UniquePipeline pipeline(Vulkan& v, vk::ShaderModule vs, vk::ShaderModule ps, const char* entry,
                            vk::PipelineLayout layout, vk::RenderPass pass) {
    std::array stages{
        vk::PipelineShaderStageCreateInfo({},vk::ShaderStageFlagBits::eVertex,vs,"vs_main"),
        vk::PipelineShaderStageCreateInfo({},vk::ShaderStageFlagBits::eFragment,ps,entry)
    };
    vk::VertexInputBindingDescription binding(0,sizeof(Vertex),vk::VertexInputRate::eVertex);
    std::array attrs{
        vk::VertexInputAttributeDescription(0,0,vk::Format::eR32G32B32Sfloat,offsetof(Vertex,position)),
        vk::VertexInputAttributeDescription(1,0,vk::Format::eR32G32B32Sfloat,offsetof(Vertex,normal)),
        vk::VertexInputAttributeDescription(2,0,vk::Format::eR32G32Sfloat,offsetof(Vertex,uv))
    };
    vk::PipelineVertexInputStateCreateInfo inputs({},1,&binding,uint32_t(attrs.size()),attrs.data());
    vk::PipelineInputAssemblyStateCreateInfo assembly({},vk::PrimitiveTopology::eTriangleList,false);
    vk::Viewport viewport(0,0,float(width),float(height),0,1);
    vk::Rect2D scissor({0,0},extent);
    vk::PipelineViewportStateCreateInfo view({},1,&viewport,1,&scissor);
    vk::PipelineRasterizationStateCreateInfo raster({},false,false,vk::PolygonMode::eFill,
             vk::CullModeFlagBits::eNone,vk::FrontFace::eCounterClockwise,false,0,0,0,1);
    vk::PipelineMultisampleStateCreateInfo samples({},vk::SampleCountFlagBits::e1);
    vk::PipelineDepthStencilStateCreateInfo depth({},true,true,vk::CompareOp::eLess);
    vk::PipelineColorBlendAttachmentState color;
    color.colorWriteMask=vk::ColorComponentFlagBits::eR|vk::ColorComponentFlagBits::eG|vk::ColorComponentFlagBits::eB|vk::ColorComponentFlagBits::eA;
    vk::PipelineColorBlendStateCreateInfo blend({},false,vk::LogicOp::eCopy,1,&color);
    return v.device->createGraphicsPipelineUnique({},{{},uint32_t(stages.size()),stages.data(),&inputs,&assembly,nullptr,
             &view,&raster,&samples,&depth,&blend,nullptr,layout,pass,0}).value;
}

void save_ppm(const Path& output, const uint8_t* pixels) {
    std::ofstream out(output,std::ios::binary);
    out << "P6\n" << width << " " << height << "\n255\n";
    std::vector<uint8_t> rgb(size_t(width)*height*3);
    for (size_t i=0;i<size_t(width)*height;++i)
        std::memcpy(rgb.data()+i*3,pixels+i*4,3);
    out.write(reinterpret_cast<const char*>(rgb.data()),std::streamsize(rgb.size()));
    if (!out) throw std::runtime_error("Could not save Vulkan frame");
}
}

#ifdef OPENGLOBE_PLAYABLE
#include "sector_present.h"
#endif

namespace {

struct SectorOptions {
    Path root, output, road;
    std::optional<size_t> sample;
    std::optional<int> traffic_seconds;
    float wet = 0.86f;
    double travel_m = 0.0;
    bool ray_queries = false, ray_reflections = false, ray_gi = false;
};

int render_sector(const SectorOptions& options
#ifdef OPENGLOBE_PLAYABLE
                  , openglobe::game::Session* game = nullptr
#endif
) {
    const auto& [root, output, road_file, sample_index, traffic_seconds, wet, travel_m, ray_queries, ray_reflections, ray_gi] = options;
    std::function<void()> check_stop;
#ifdef OPENGLOBE_PLAYABLE
    using openglobe::game::LoadStage;
    const auto stage = [&](LoadStage next) { if (game) game->loading(next); };
    if (game) check_stop = [game] { game->check_stop(); };
    stage(LoadStage::route);
#endif
    std::ifstream routes(root/"dn7c.csv");
    if (!routes) throw std::runtime_error("Cannot open dn7c.csv");
    auto centerline = openglobe::road::load(routes);
    if (centerline.size() < 12) throw std::runtime_error("Invalid road centerline");
    const auto legacy_origin = centerline.front().elevation;
    const auto origin_elevation = read_elevation_origin(root, legacy_origin);
    const auto default_sample = centerline.back().station > 128800.0
        ? openglobe::road::interval_at(centerline, 128761.31).first : size_t{1434};
    const auto sample = sample_index.value_or(default_sample);
    std::array<Camera, frames> cameras;
    double first_station = 0.0, last_station = 0.0;
#ifdef OPENGLOBE_PLAYABLE
    if (!game)
#endif
    {
        if (sample >= centerline.size() - 10) throw std::runtime_error("Invalid camera sample");
        first_station = centerline[sample].station;
        last_station = std::min(first_station + travel_m, centerline[centerline.size() - 11].station);
        for (uint32_t frame = 0; frame < frames; ++frame) {
            const double fraction = frame < 2 ? 0.0 : double(frame - 2) / (frames - 3);
            cameras[frame] = view_at(centerline, std::lerp(first_station, last_station, fraction), origin_elevation);
        }
    }
    Mesh markers;
    if (traffic_seconds) {
        markers = traffic_markers(openglobe::road::SectorRoute(std::move(centerline)), *traffic_seconds);
        for (auto& vertex : markers.vertices) vertex.position[1] += float(legacy_origin - origin_elevation);
    }
#ifdef OPENGLOBE_PLAYABLE
    stage(LoadStage::nearby_terrain);
#endif
    auto terrain = obj(root/"terrain.obj", check_stop);
#ifdef OPENGLOBE_PLAYABLE
    Mesh markings;
    std::vector<DrawRange> terrain_draws, road_draws, marking_draws;
    if (game) {
        stage(LoadStage::distant_terrain);
        append_mesh(terrain, obj(root/"landscape.obj", check_stop));
        append_mesh(terrain, obj(root/"verges.obj", check_stop));
        append_mesh(terrain, obj(root/"tunnel.obj", check_stop));
    }
    stage(LoadStage::asphalt);
#endif
    auto road = obj(road_file.empty() ? root/"road.obj" : road_file, check_stop);
#ifdef OPENGLOBE_USE_MESHOPT
    openglobe::assets::optimize(terrain.vertices,terrain.indices,"terrain");
    openglobe::assets::optimize(road.vertices,road.indices,"road");
#endif
#ifdef OPENGLOBE_PLAYABLE
    if (game) {
        markings = obj(root/"markings.obj", check_stop);
        terrain_draws = bin_mesh(terrain, *game);
        road_draws = bin_mesh(road, *game);
        marking_draws = bin_mesh(markings, *game);
    }
    stage(LoadStage::vulkan);
    Vulkan v(ray_queries, game ? game->viewport : nullptr);
    if (game) game->trace(v.props.deviceName);
    stage(LoadStage::materials);
#else
    Vulkan v(ray_queries);
#endif
    std::cout << "Vulkan device: " << v.props.deviceName << '\n';
    Asphalt asphalt(v,root/"asphalt.oga");
    const auto terrain_maps=terrain_material(v,root/"terrain.ogm");
#ifdef OPENGLOBE_PLAYABLE
    stage(LoadStage::geometry);
#endif
    const auto acceleration_usage = ray_queries ? vk::BufferUsageFlagBits::eShaderDeviceAddress
        | vk::BufferUsageFlagBits::eAccelerationStructureBuildInputReadOnlyKHR : vk::BufferUsageFlags{};
    const std::array uploads{
        GeometryUpload{std::as_bytes(std::span(terrain.vertices)), vk::BufferUsageFlagBits::eVertexBuffer | acceleration_usage},
        GeometryUpload{std::as_bytes(std::span(terrain.indices)), vk::BufferUsageFlagBits::eIndexBuffer},
        GeometryUpload{std::as_bytes(std::span(road.vertices)), vk::BufferUsageFlagBits::eVertexBuffer | acceleration_usage},
        GeometryUpload{std::as_bytes(std::span(road.indices)), vk::BufferUsageFlagBits::eIndexBuffer}};
    const auto [terrain_v, terrain_i, road_v, road_i] = upload_geometry(v, uploads, ray_queries);
#ifdef OPENGLOBE_PLAYABLE
    std::array<Buffer, 2> marking_geometry;
    if (game) {
        const std::array marking_uploads{
            GeometryUpload{std::as_bytes(std::span(markings.vertices)), vk::BufferUsageFlagBits::eVertexBuffer},
            GeometryUpload{std::as_bytes(std::span(markings.indices)), vk::BufferUsageFlagBits::eIndexBuffer}};
        marking_geometry = upload_geometry(v, marking_uploads, false);
        stage(LoadStage::pipelines);
    }
#endif
    size_t uploaded_bytes = 0;
    for (const auto& upload : uploads) uploaded_bytes += upload.bytes.size();
    std::cout << "Device-local terrain and road: " << uploaded_bytes << " bytes in one upload batch\n";

    using RayScene = openglobe::sector_rt::Scene<Vulkan>;
    std::unique_ptr<RayScene> ray_scene;
    if (ray_queries) {
        const auto bounds = ray_bounds(cameras);
        const auto ground_indices = local_ray_indices(terrain, bounds);
        const auto asphalt_indices = local_ray_indices(road, bounds);
        if (ground_indices.empty() || asphalt_indices.empty()) throw std::runtime_error("Missing ray query geometry at camera");
        auto ray_ground = v.buffer(ground_indices.size() * sizeof(uint32_t), acceleration_usage, ground_indices.data());
        auto ray_asphalt = v.buffer(asphalt_indices.size() * sizeof(uint32_t), acceleration_usage, asphalt_indices.data());
        const std::array geometry{
            RayScene::MeshInput{*terrain_v.buffer, *ray_ground.buffer, uint32_t(terrain.vertices.size()), uint32_t(ground_indices.size()), sizeof(Vertex)},
            RayScene::MeshInput{*road_v.buffer, *ray_asphalt.buffer, uint32_t(road.vertices.size()), uint32_t(asphalt_indices.size()), sizeof(Vertex)}};
        const auto build_start = std::chrono::steady_clock::now();
        ray_scene = std::make_unique<RayScene>(v, geometry);
        const auto build_ms = std::chrono::duration<double, std::milli>(
            std::chrono::steady_clock::now() - build_start).count();
        std::cout << "Hardware shadow geometry: " << (ground_indices.size() + asphalt_indices.size()) / 3
                  << " triangles, one BLAS/TLAS build in " << build_ms << " ms (CPU wall time)\n";
        if (ray_reflections) std::cout << "Hardware reflections enabled for nearby wet asphalt\n";
        if (ray_gi) std::cout << "Hardware diffuse bounce enabled for nearby terrain and asphalt\n";
    }
    Buffer marker_v, marker_i;
    if (traffic_seconds) {
        marker_v=v.buffer(markers.vertices.size()*sizeof(Vertex),vk::BufferUsageFlagBits::eVertexBuffer,markers.vertices.data());
        marker_i=v.buffer(markers.indices.size()*sizeof(uint32_t),vk::BufferUsageFlagBits::eIndexBuffer,markers.indices.data());
    }
    const V3 fog_color{0.29f,0.37f,0.43f};
    const std::array<V4,7> params{{
        {-0.49f,0.57f,-0.66f,7.0f},
        {2.30f,2.24f,2.15f,wet},
        {0.50f,0.57f,0.63f,traffic_seconds ? float(*traffic_seconds) : 1.25f},
        {0.28f,0.38f,0.48f,wet*0.55f},
        {asphalt.scale,asphalt.relief,ray_reflections ? 1.0f : 0.0f,ray_gi ? 1.0f : 0.0f},
        {float(origin_elevation),1730.0f,1.0f/125.0f,std::lerp(0.00014f,0.00053f,wet)},
        {fog_color[0],fog_color[1],fog_color[2],std::lerp(0.00015f,0.00023f,wet)}
    }};
    auto constants=v.buffer(sizeof(params),vk::BufferUsageFlagBits::eUniformBuffer,params.data());
    constexpr auto fragment=vk::ShaderStageFlagBits::eFragment;
    std::vector<vk::DescriptorSetLayoutBinding> bindings(8);
    for (uint32_t i=0;i<8;++i)
        bindings[i]={i,i==3 ? vk::DescriptorType::eSampler : (i==4 ? vk::DescriptorType::eUniformBuffer : vk::DescriptorType::eSampledImage),1,fragment};
    if (ray_queries) bindings.emplace_back(8, vk::DescriptorType::eAccelerationStructureKHR, 1, fragment);
    auto set_layout=v.device->createDescriptorSetLayoutUnique({{},bindings});
    std::vector sizes{vk::DescriptorPoolSize(vk::DescriptorType::eSampledImage,6),
                     vk::DescriptorPoolSize(vk::DescriptorType::eSampler,1),vk::DescriptorPoolSize(vk::DescriptorType::eUniformBuffer,1)};
    if (ray_queries) sizes.emplace_back(vk::DescriptorType::eAccelerationStructureKHR, 1);
    auto descriptors=v.device->createDescriptorPoolUnique({{},1,sizes});
    auto set=v.device->allocateDescriptorSets({*descriptors,1,&*set_layout})[0];
    vk::SamplerCreateInfo sampler_info({},vk::Filter::eLinear,vk::Filter::eLinear,vk::SamplerMipmapMode::eLinear,
          vk::SamplerAddressMode::eRepeat,vk::SamplerAddressMode::eRepeat,vk::SamplerAddressMode::eRepeat);
    sampler_info.setMaxLod(16).setAnisotropyEnable(v.anisotropy).setMaxAnisotropy(v.anisotropy?8.0f:1.0f);
    auto sampler=v.device->createSamplerUnique(sampler_info);
    constexpr std::array<uint32_t,6> texture_bindings{0,1,2,5,6,7};
    const std::array texture_views{*asphalt.maps[0].view,*asphalt.maps[1].view,*asphalt.maps[2].view,
        *asphalt.maps[3].view,*terrain_maps[0].view,*terrain_maps[1].view};
    std::array<vk::DescriptorImageInfo,7> images;
    std::array<vk::WriteDescriptorSet,8> writes;
    for (size_t i=0;i<texture_views.size();++i) {
        images[i]={{},texture_views[i],vk::ImageLayout::eShaderReadOnlyOptimal};
        writes[i]={set,texture_bindings[i],0,1,vk::DescriptorType::eSampledImage,&images[i]};
    }
    images[6]=vk::DescriptorImageInfo(*sampler,{},{});
    writes[6]={set,3,0,1,vk::DescriptorType::eSampler,&images[6]};
    vk::DescriptorBufferInfo uniform(*constants.buffer,0,sizeof(params));
    writes[7]={set,4,0,1,vk::DescriptorType::eUniformBuffer,nullptr,&uniform};
    v.device->updateDescriptorSets(writes,{});
    if (ray_scene) {
        const vk::AccelerationStructureKHR handle(ray_scene->handle());
        const vk::WriteDescriptorSetAccelerationStructureKHR acceleration(1, &handle);
        vk::WriteDescriptorSet write(set, 8, 0, 1, vk::DescriptorType::eAccelerationStructureKHR);
        write.setPNext(&acceleration);
        v.device->updateDescriptorSets(write, {});
    }
    vk::PushConstantRange range(vk::ShaderStageFlagBits::eVertex|fragment,0,sizeof(Camera));
    auto layout=v.device->createPipelineLayoutUnique({{},1,&*set_layout,1,&range});

    constexpr auto color_format=vk::Format::eR8G8B8A8Srgb, depth_format=vk::Format::eD32Sfloat;
    auto color=v.image(extent,color_format,vk::ImageUsageFlagBits::eColorAttachment|vk::ImageUsageFlagBits::eTransferSrc,vk::ImageAspectFlagBits::eColor);
    auto depth=v.image(extent,depth_format,vk::ImageUsageFlagBits::eDepthStencilAttachment,vk::ImageAspectFlagBits::eDepth);
    std::array attachments{
      vk::AttachmentDescription({},color_format,vk::SampleCountFlagBits::e1,vk::AttachmentLoadOp::eClear,vk::AttachmentStoreOp::eStore,
          vk::AttachmentLoadOp::eDontCare,vk::AttachmentStoreOp::eDontCare,vk::ImageLayout::eUndefined,vk::ImageLayout::eTransferSrcOptimal),
      vk::AttachmentDescription({},depth_format,vk::SampleCountFlagBits::e1,vk::AttachmentLoadOp::eClear,vk::AttachmentStoreOp::eDontCare,
          vk::AttachmentLoadOp::eDontCare,vk::AttachmentStoreOp::eDontCare,vk::ImageLayout::eUndefined,vk::ImageLayout::eDepthStencilAttachmentOptimal)
    };
    vk::AttachmentReference render_color(0,vk::ImageLayout::eColorAttachmentOptimal), render_depth(1,vk::ImageLayout::eDepthStencilAttachmentOptimal);
    vk::SubpassDescription sub({},vk::PipelineBindPoint::eGraphics,0,nullptr,1,&render_color,nullptr,&render_depth);
    constexpr auto stages=vk::PipelineStageFlagBits::eColorAttachmentOutput|vk::PipelineStageFlagBits::eEarlyFragmentTests|vk::PipelineStageFlagBits::eLateFragmentTests;
    std::array deps{
      vk::SubpassDependency(VK_SUBPASS_EXTERNAL,0,stages,stages,{},vk::AccessFlagBits::eColorAttachmentWrite|vk::AccessFlagBits::eDepthStencilAttachmentWrite),
      vk::SubpassDependency(0,VK_SUBPASS_EXTERNAL,vk::PipelineStageFlagBits::eColorAttachmentOutput,vk::PipelineStageFlagBits::eTransfer,
                         vk::AccessFlagBits::eColorAttachmentWrite,vk::AccessFlagBits::eTransferRead)
    };
    auto pass=v.device->createRenderPassUnique({{},uint32_t(attachments.size()),attachments.data(),1,&sub,uint32_t(deps.size()),deps.data()});
    std::array views{*color.view,*depth.view};
    auto fb=v.device->createFramebufferUnique({{},*pass,views,width,height,1});
    auto vs=shader(v,root/"sector_vs.spv");
    auto ground=shader(v,root/(ray_queries ? "sector_terrain_rt.spv" : "sector_terrain.spv"));
    auto paving=shader(v,root/(ray_queries ? "dn7c_asphalt_rt.spv" : "dn7c_asphalt.spv"));
    auto terrain_pipeline=pipeline(v,*vs,*ground,"ps_terrain",*layout,*pass);
    auto road_pipeline=pipeline(v,*vs,*paving,"main",*layout,*pass);
    vk::UniquePipeline marker_pipeline;
    if (traffic_seconds) {
        auto fragment_shader = shader(v, root/"sector_traveler.spv");
        marker_pipeline = pipeline(v, *vs, *fragment_shader, "ps_traveler", *layout, *pass);
    }
#ifdef OPENGLOBE_PLAYABLE
    if (game) {
        const auto marking_shader = shader(v, root/"sector_markings.spv");
        const auto marking_pipeline = pipeline(v, *vs, *marking_shader, "ps_markings", *layout, *pass);
        const auto vehicle_shader = shader(v, root/"sector_traveler.spv");
        const auto vehicle_pipeline = pipeline(v, *vs, *vehicle_shader, "ps_traveler", *layout, *pass);
        const auto& [marking_v, marking_i] = marking_geometry;
        terrain = {};
        road = {};
        markings = {};

        Mesh car;
        const V3 up{0,1,0}, nose{0,0,-1};
        append_marker(car, {0, {0,0.12f,0}, nose}, 4.25f, 1.77f, 0.64f, 0);
        append_marker(car, {0, {0,0.76f,0.36f}, nose}, 2.20f, 1.49f, 0.57f, 0.15f);
        const auto car_i = v.buffer(car.indices.size() * sizeof(uint32_t), vk::BufferUsageFlagBits::eIndexBuffer, car.indices.data());
        const auto car_v = v.buffer(car.vertices.size() * sizeof(Vertex), vk::BufferUsageFlagBits::eVertexBuffer);
        const auto min = centerline.front().station + 5.0, max = centerline.back().station - 5.0;
        if (min >= max) throw std::runtime_error("DN7C is too short to start driving");
        const auto initial = read_spawn(root, min, max);
        openglobe::drive::Drive drive{game->continue_drive ? checkpoint_at(game->checkpoint, min, max, initial) : initial, min, max};
        game->station_m = int(drive.station);
        using Clock = std::chrono::steady_clock;
        auto last = Clock::now(), saved_at = last;
        double saved_station = drive.station;
        double carry = 0.0;
        bool ready = false;
        const std::array<vk::ClearValue,2> clear{
            vk::ClearColorValue(std::array<float,4>{fog_color[0],fog_color[1],fog_color[2],1.0f}),
            vk::ClearDepthStencilValue(1,0)};
        stage(LoadStage::first_frame);
        while (IsIconic(game->window)) {
            game->check_stop();
            std::this_thread::sleep_for(std::chrono::milliseconds(30));
        }
        Swapchain swapchain(v);
        try {
            for (;;) {
                game->check_stop();
                const auto now = Clock::now();
                if (ready && game->paused) {
                    if (drive.station != saved_station) {
                        save_checkpoint(game->checkpoint, drive.station);
                        saved_station = drive.station;
                    }
                    last = Clock::now();
                    carry = 0.0;
                    std::this_thread::sleep_for(std::chrono::milliseconds(12));
                    continue;
                }
                if (ready) {
                    carry += std::min(std::chrono::duration<double>(now - last).count(), 0.05);
                    const auto bits = game->input.load();
                    const openglobe::drive::Controls input{bool(bits & 1), bool(bits & 2), bool(bits & 4), bool(bits & 8)};
                    while (carry >= openglobe::drive::fixed_step) {
                        drive.step(input, centerline);
                        carry -= openglobe::drive::fixed_step;
                    }
                    game->speed_kmh = int(std::round(drive.speed * 3.6));
                    game->station_m = int(drive.station);
                    if (now - saved_at >= std::chrono::seconds(30)) {
                        if (drive.station != saved_station) save_checkpoint(game->checkpoint, drive.station);
                        saved_station = drive.station;
                        saved_at = now;
                    }
                }
                last = now;
                const auto point = [&](double offset) { return route_at(centerline, drive.station + offset, origin_elevation); };
                const auto axis_for = [&](double d) { return norm(point(d + 4.0) - point(d - 4.0)); };
                const auto forward = axis_for(0);
                const auto right = norm(cross(forward, up));
                const auto position = point(0) + right * float(drive.lateral);
                const auto eye = point(-5.4) + norm(cross(axis_for(-5.4), up)) * float(drive.lateral) + up * 2.15f;
                const auto camera = camera_from(eye, position + forward * 6.0f + up * 1.1f);
                const auto record = [&](vk::CommandBuffer command) {
                    const auto lift = cross(right, forward);
                    auto* vertices = static_cast<Vertex*>(v.device->mapMemory(*car_v.memory, 0, car.vertices.size() * sizeof(Vertex)));
                    for (size_t i = 0; i < car.vertices.size(); ++i) {
                        vertices[i] = car.vertices[i];
                        const auto [x,y,z] = car.vertices[i].position;
                        vertices[i].position = position + right*x + lift*y - forward*z;
                    }
                    v.device->unmapMemory(*car_v.memory);
                    command.beginRenderPass({*pass,*fb,{{0,0},extent},clear},vk::SubpassContents::eInline);
                    command.pushConstants<Camera>(*layout,range.stageFlags,0,camera);
                    command.bindDescriptorSets(vk::PipelineBindPoint::eGraphics,*layout,0,set,{});
                    const auto bind = [&](vk::Pipeline p, const Buffer& vert, const Buffer& idx) {
                        command.bindPipeline(vk::PipelineBindPoint::eGraphics,p);
                        command.bindVertexBuffers(0,*vert.buffer,vk::DeviceSize(0));
                        command.bindIndexBuffer(*idx.buffer,0,vk::IndexType::eUint32);
                    };
                    const auto draw = [&](vk::Pipeline p, const Buffer& vertices, const Buffer& indices,
                                          const std::vector<DrawRange>& parts) {
                        bind(p, vertices, indices);
                        for (const auto& part : parts)
                            if (in_view(part, camera)) command.drawIndexed(part.count, 1, part.first, 0, 0);
                    };
                    draw(*terrain_pipeline, terrain_v, terrain_i, terrain_draws);
                    draw(*road_pipeline, road_v, road_i, road_draws);
                    draw(*marking_pipeline, marking_v, marking_i, marking_draws);
                    bind(*vehicle_pipeline, car_v, car_i);
                    command.drawIndexed(uint32_t(car.indices.size()), 1, 0, 0, 0);
                    command.endRenderPass();
                };
                if (swapchain.present(*color.image, record, *game) && !ready) {
                    ready = true;
                    game->ready();
                }
            }
        } catch (const openglobe::game::Stopped&) {
            if (ready && drive.station != saved_station) save_checkpoint(game->checkpoint, drive.station);
        }
        return 0;
    }
#endif
    auto readback=v.buffer(size_t(width)*height*4,vk::BufferUsageFlagBits::eTransferDst);
    vk::UniqueQueryPool queries;
    if (v.timestamp_bits) queries=v.device->createQueryPoolUnique({{},vk::QueryType::eTimestamp,frames*2});
    auto cmd=v.commands();
    cmd->begin({vk::CommandBufferUsageFlagBits::eOneTimeSubmit});
    if (queries) cmd->resetQueryPool(*queries,0,frames*2);
    std::array<vk::ClearValue,2> clear{
      vk::ClearColorValue(std::array<float,4>{fog_color[0],fog_color[1],fog_color[2],1.0f}),vk::ClearDepthStencilValue(1,0)};
    auto draw=[&](vk::Pipeline p,const Buffer& vert,const Buffer& idx,size_t count) {
        cmd->bindPipeline(vk::PipelineBindPoint::eGraphics,p);
        cmd->bindVertexBuffers(0,*vert.buffer,vk::DeviceSize(0));
        cmd->bindIndexBuffer(*idx.buffer,0,vk::IndexType::eUint32);
        cmd->drawIndexed(uint32_t(count),1,0,0,0);
    };
    constexpr auto attachment_access=vk::AccessFlagBits::eColorAttachmentWrite|vk::AccessFlagBits::eDepthStencilAttachmentWrite;
    const vk::MemoryBarrier attachment_order(attachment_access,attachment_access);
    for (uint32_t frame=0;frame<frames;++frame) {
        if (frame) cmd->pipelineBarrier(stages,stages,{},attachment_order,{},{});
        if (queries) cmd->writeTimestamp(vk::PipelineStageFlagBits::eTopOfPipe,*queries,frame*2);
        cmd->beginRenderPass({*pass,*fb,{{0,0},extent},clear},vk::SubpassContents::eInline);
        cmd->pushConstants<Camera>(*layout,range.stageFlags,0,cameras[frame]);
        cmd->bindDescriptorSets(vk::PipelineBindPoint::eGraphics,*layout,0,set,{});
        draw(*terrain_pipeline,terrain_v,terrain_i,terrain.indices.size());
        draw(*road_pipeline,road_v,road_i,road.indices.size());
        if (marker_pipeline) draw(*marker_pipeline,marker_v,marker_i,markers.indices.size());
        cmd->endRenderPass();
        if (queries) cmd->writeTimestamp(vk::PipelineStageFlagBits::eBottomOfPipe,*queries,frame*2+1);
    }
    vk::BufferImageCopy copy(0,0,0,{vk::ImageAspectFlagBits::eColor,0,0,1},{0,0,0},{width,height,1});
    cmd->copyImageToBuffer(*color.image,vk::ImageLayout::eTransferSrcOptimal,*readback.buffer,copy);
    cmd->pipelineBarrier(vk::PipelineStageFlagBits::eTransfer,vk::PipelineStageFlagBits::eHost,{},
                         vk::MemoryBarrier(vk::AccessFlagBits::eTransferWrite,vk::AccessFlagBits::eHostRead),{},{});
    cmd->end();
    v.submit(*cmd);
    auto mapped=static_cast<uint8_t*>(v.device->mapMemory(*readback.memory,0,size_t(width)*height*4));
    save_ppm(output,mapped);
    v.device->unmapMemory(*readback.memory);
    std::cout << width << "x" << height << ", "
              << (terrain.indices.size()+road.indices.size()+markers.indices.size())/3 << " triangles, "
              << (marker_pipeline ? 3 : 2) << " draws/frame\n";
    if (traffic_seconds)
        std::cout << "Traffic snapshot at " << *traffic_seconds << " s, " << markers.vertices.size()/8 << " markers\n";
    if (travel_m > 0.0)
        std::cout << "Camera path: " << last_station - first_station << " m from route station " << first_station
                  << " m, final frame exported\n";
    if (queries) {
        auto values=v.device->getQueryPoolResults<uint64_t>(*queries,0,frames*2,frames*2*sizeof(uint64_t),sizeof(uint64_t),vk::QueryResultFlagBits::e64);
        if (values.result != vk::Result::eSuccess) throw std::runtime_error("Missing Vulkan timestamps");
        uint64_t mask=v.timestamp_bits>=64 ? UINT64_MAX : (1ull<<v.timestamp_bits)-1;
        std::vector<double> timings;
        for (uint32_t i=2;i<frames;++i) timings.push_back(double((values.value[i*2+1]-values.value[i*2])&mask)*v.props.limits.timestampPeriod/1.0e6);
        std::sort(timings.begin(),timings.end());
        std::cout << std::fixed << std::setprecision(3) << "GPU p50 " << timings[19] << " ms, p95 " << timings[37]
                  << " ms (40 measured frames; offscreen, no present or readback in timestamps)\n";
    }
    return 0;
}
} // namespace

#ifdef OPENGLOBE_PLAYABLE
int WINAPI wWinMain(HINSTANCE, HINSTANCE, PWSTR, int) try {
    std::wstring executable(32768, L'\0');
    const DWORD size = GetModuleFileNameW(nullptr, executable.data(), DWORD(executable.size()));
    if (!size || size >= executable.size()) throw std::runtime_error("Cannot locate OpenGlobe executable");
    executable.resize(size);
    const auto assets = Path(executable).parent_path();
    const auto play = [](const Path& root, openglobe::game::Session& game) {
        SectorOptions options;
        options.root = root;
        options.wet = 0.14f;
        wchar_t ray_mode[2]{};
        const bool hardware_lighting = GetEnvironmentVariableW(L"OPENGLOBE_HARDWARE_LIGHTING", ray_mode, 2) == 1
            && ray_mode[0] == L'1';
        options.ray_queries = hardware_lighting;
        options.ray_reflections = hardware_lighting;
        options.ray_gi = hardware_lighting;
        render_sector(options, &game);
    };
    return openglobe::game::open(assets, play);
} catch (const std::exception&) {
    MessageBoxW(nullptr, L"Nu s-a putut porni fereastra OpenGlobe.", L"OpenGlobe", MB_OK | MB_ICONERROR);
    return 1;
}
#else
int main(int argc, char** argv) try {
    constexpr auto usage = "Usage: sector_vk <sector-directory> <frame.ppm> [sample] [wetness] [road.obj]"
                           " [--traffic <seconds>] [--travel-m <metres>] [--rt-shadows] [--rt-reflections] [--rt-gi]";
    if (argc < 3) throw std::runtime_error(usage);
    int positional_end = 3;
    while (positional_end < argc && !std::string_view(argv[positional_end]).starts_with("--")) ++positional_end;
    if (positional_end > 6) throw std::runtime_error(usage);

    bool ray_queries = false;
    bool ray_reflections = false;
    bool ray_gi = false;
    double travel_m = 0.0;
    std::optional<int> traffic_seconds;
    for (int i = positional_end; i < argc; ++i) {
        std::string_view option(argv[i]);
        if (option == "--rt-shadows") {
            ray_queries = true;
        } else if (option == "--rt-reflections") {
            ray_queries = true;
            ray_reflections = true;
        } else if (option == "--rt-gi") {
            ray_queries = true;
            ray_gi = true;
        } else if (option == "--traffic" && i + 1 < argc) {
            std::string_view input(argv[++i]);
            int seconds = 0;
            const auto [end, error] = std::from_chars(input.data(), input.data() + input.size(), seconds);
            if (error != std::errc{} || end != input.data() + input.size() || seconds < 0 || seconds > 180)
                throw std::runtime_error("Traffic snapshot time must be an integer from 0 to 180 seconds");
            traffic_seconds = seconds;
        } else if (option == "--travel-m" && i + 1 < argc) {
            std::string_view input(argv[++i]);
            size_t end = 0;
            travel_m = std::stod(argv[i], &end);
            if (end != input.size() || !std::isfinite(travel_m) || travel_m < 0.0 || travel_m > 600.0)
                throw std::runtime_error("Camera travel must be between 0 and 600 metres");
        } else {
            throw std::runtime_error(usage);
        }
    }
    SectorOptions options;
    options.root = argv[1];
    options.output = argv[2];
    if (positional_end >= 4) options.sample = std::stoull(argv[3]);
    if (positional_end >= 5) options.wet = std::clamp(std::stof(argv[4]),0.0f,1.0f);
    if (positional_end >= 6) options.road = argv[5];
    options.ray_queries = ray_queries;
    options.ray_reflections = ray_reflections;
    options.ray_gi = ray_gi;
    options.traffic_seconds = traffic_seconds;
    options.travel_m = travel_m;
    return render_sector(options);
} catch (const std::exception& e) {
    std::cerr << "FAIL " << e.what() << '\n';
    return 1;
}
#endif
