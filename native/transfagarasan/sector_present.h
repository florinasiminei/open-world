#pragma once

// Included by sector_vk.cpp after its shared Vulkan device and offscreen target helpers.
namespace {

class Swapchain {
    Vulkan& v_;
    vk::UniqueSwapchainKHR swapchain_;
    vk::Extent2D size_;
    std::vector<vk::Image> images_;
    std::vector<vk::UniqueSemaphore> rendered_;
    vk::UniqueSemaphore available_;
    vk::UniqueFence fence_;
    vk::UniqueCommandBuffer command_;

    void reset() {
        v_.device->waitIdle();
        const auto caps = v_.gpu.getSurfaceCapabilitiesKHR(*v_.surface);
        size_ = caps.currentExtent;
        if (!size_.width || !size_.height || size_.width == UINT32_MAX || size_.height == UINT32_MAX)
            throw std::runtime_error("Vulkan viewport has no usable size");
        if (!(caps.supportedUsageFlags & vk::ImageUsageFlagBits::eTransferDst))
            throw std::runtime_error("Vulkan surface cannot accept rendered frames");
        const auto available = v_.gpu.getSurfaceFormatsKHR(*v_.surface);
        const auto format = std::find_if(available.begin(), available.end(), [&](const auto& entry) {
            return (entry.format == vk::Format::eB8G8R8A8Srgb || entry.format == vk::Format::eR8G8B8A8Srgb)
                && entry.colorSpace == vk::ColorSpaceKHR::eSrgbNonlinear
                && bool(v_.gpu.getFormatProperties(entry.format).optimalTilingFeatures & vk::FormatFeatureFlagBits::eBlitDst);
        });
        if (format == available.end()) throw std::runtime_error("Vulkan surface does not offer a compatible sRGB format");
        uint32_t count = std::max(2u, caps.minImageCount);
        if (caps.maxImageCount) count = std::min(count, caps.maxImageCount);
        constexpr std::array alpha_modes{vk::CompositeAlphaFlagBitsKHR::eOpaque,
            vk::CompositeAlphaFlagBitsKHR::ePreMultiplied, vk::CompositeAlphaFlagBitsKHR::ePostMultiplied,
            vk::CompositeAlphaFlagBitsKHR::eInherit};
        const auto alpha = std::find_if(alpha_modes.begin(), alpha_modes.end(),
            [&](const auto mode) { return bool(caps.supportedCompositeAlpha & mode); });
        if (alpha == alpha_modes.end()) throw std::runtime_error("Vulkan surface has no composite alpha mode");
        swapchain_ = v_.device->createSwapchainKHRUnique({{}, *v_.surface, count, format->format, format->colorSpace,
            size_, 1, vk::ImageUsageFlagBits::eTransferDst, vk::SharingMode::eExclusive, 0, nullptr,
            caps.currentTransform, *alpha, vk::PresentModeKHR::eFifo, true, swapchain_.get()});
        images_ = v_.device->getSwapchainImagesKHR(*swapchain_);
        rendered_.clear();
        rendered_.reserve(images_.size());
        for (size_t i = 0; i < images_.size(); ++i) rendered_.push_back(v_.device->createSemaphoreUnique({}));
    }

public:
    explicit Swapchain(Vulkan& vulkan) : v_(vulkan) {
        reset();
        available_ = v_.device->createSemaphoreUnique({});
        fence_ = v_.device->createFenceUnique({vk::FenceCreateFlagBits::eSignaled});
        command_ = v_.commands();
    }

    ~Swapchain() {
        // Keep GPU and present resources alive even when render recording or presentation fails.
        vkDeviceWaitIdle(*v_.device);
    }

    template<class Record>
    bool present(vk::Image scene, Record record, const openglobe::game::Session& session) {
        while (v_.device->waitForFences(*fence_, true, 30'000'000) == vk::Result::eTimeout) session.check_stop();
        uint32_t image = 0;
        const VkResult acquired = vkAcquireNextImageKHR(*v_.device, *swapchain_, 30'000'000, *available_, {}, &image);
        if (acquired == VK_TIMEOUT || acquired == VK_NOT_READY) return false;
        if (acquired == VK_ERROR_OUT_OF_DATE_KHR) {
            reset();
            return false;
        }
        if (acquired != VK_SUCCESS && acquired != VK_SUBOPTIMAL_KHR)
            throw std::runtime_error("Vulkan acquire failed: " + vk::to_string(vk::Result(acquired)));

        auto& command = *command_;
        command.reset();
        command.begin({vk::CommandBufferUsageFlagBits::eOneTimeSubmit});
        record(command);
        const vk::ImageSubresourceRange range(vk::ImageAspectFlagBits::eColor, 0, 1, 0, 1);
        vk::ImageMemoryBarrier barrier({}, vk::AccessFlagBits::eTransferWrite, vk::ImageLayout::eUndefined,
            vk::ImageLayout::eTransferDstOptimal, VK_QUEUE_FAMILY_IGNORED, VK_QUEUE_FAMILY_IGNORED, images_[image], range);
        constexpr auto transfer = vk::PipelineStageFlagBits::eTransfer;
        command.pipelineBarrier(vk::PipelineStageFlagBits::eTopOfPipe, transfer, {}, {}, {}, barrier);
        const vk::ImageSubresourceLayers layer(vk::ImageAspectFlagBits::eColor, 0, 0, 1);
        const vk::ImageBlit blit(layer, std::array{vk::Offset3D(), vk::Offset3D(width, height, 1)},
            layer, std::array{vk::Offset3D(), vk::Offset3D(int32_t(size_.width), int32_t(size_.height), 1)});
        command.blitImage(scene, vk::ImageLayout::eTransferSrcOptimal, images_[image], vk::ImageLayout::eTransferDstOptimal,
            blit, vk::Filter::eLinear);
        barrier.setSrcAccessMask(vk::AccessFlagBits::eTransferWrite).setDstAccessMask({})
            .setOldLayout(vk::ImageLayout::eTransferDstOptimal).setNewLayout(vk::ImageLayout::ePresentSrcKHR);
        command.pipelineBarrier(transfer, vk::PipelineStageFlagBits::eBottomOfPipe, {}, {}, {}, barrier);
        command.end();
        const vk::PipelineStageFlags wait_at = transfer;
        v_.device->resetFences(*fence_);
        v_.queue.submit(vk::SubmitInfo(1, &*available_, &wait_at, 1, &command, 1, &*rendered_[image]), *fence_);
        const vk::PresentInfoKHR present(1, &*rendered_[image], 1, &*swapchain_, &image);
        const VkResult result = vkQueuePresentKHR(v_.queue, reinterpret_cast<const VkPresentInfoKHR*>(&present));
        if (result != VK_SUCCESS && result != VK_SUBOPTIMAL_KHR && result != VK_ERROR_OUT_OF_DATE_KHR)
            throw std::runtime_error("Vulkan present failed: " + vk::to_string(vk::Result(result)));
        if (result != VK_SUCCESS || acquired == VK_SUBOPTIMAL_KHR) reset();
        return result != VK_ERROR_OUT_OF_DATE_KHR;
    }
};

struct DrawRange {
    V3 min, max;
    uint32_t first, count;
};

std::vector<DrawRange> bin_mesh(Mesh& mesh, const openglobe::game::Session& session) {
    struct Bin {
        V3 min{INFINITY, INFINITY, INFINITY}, max{-INFINITY, -INFINITY, -INFINITY};
        std::vector<uint32_t> indices;
    };
    std::map<std::pair<int,int>, Bin> bins;
    for (size_t i = 0; i < mesh.indices.size(); i += 3) {
        if (i % 49152 == 0) session.check_stop();
        const auto& a = mesh.vertices[mesh.indices[i]].position;
        const auto& b = mesh.vertices[mesh.indices[i+1]].position;
        const auto& c = mesh.vertices[mesh.indices[i+2]].position;
        const auto center = (a + b + c) * (1.0f / (3.0f * 256.0f));
        auto& cell = bins[{int(std::floor(center[0])), int(std::floor(center[2]))}];
        for (int j = 0; j < 3; ++j) {
            cell.min[j] = std::min({cell.min[j], a[j], b[j], c[j]});
            cell.max[j] = std::max({cell.max[j], a[j], b[j], c[j]});
        }
        cell.indices.insert(cell.indices.end(), {mesh.indices[i], mesh.indices[i+1], mesh.indices[i+2]});
    }
    std::vector<DrawRange> ranges;
    ranges.reserve(bins.size());
    mesh.indices.clear();
    for (const auto& [key, cell] : bins) {
        ranges.push_back({cell.min, cell.max, uint32_t(mesh.indices.size()), uint32_t(cell.indices.size())});
        mesh.indices.insert(mesh.indices.end(), cell.indices.begin(), cell.indices.end());
    }
    return ranges;
}

bool in_view(const DrawRange& part, const Camera& camera) {
    const auto plane = [&](size_t axis, float sign) {
        V4 p{};
        for (int i = 0; i < 4; ++i) p[i] = camera[3][i] + camera[axis][i] * sign;
        return p[3] + p[0] * (p[0] >= 0 ? part.max[0] : part.min[0])
            + p[1] * (p[1] >= 0 ? part.max[1] : part.min[1])
            + p[2] * (p[2] >= 0 ? part.max[2] : part.min[2]) >= 0;
    };
    const auto& eye = camera.back();
    const auto dx = eye[0] - std::clamp(eye[0], part.min[0], part.max[0]);
    const auto dz = eye[2] - std::clamp(eye[2], part.min[2], part.max[2]);
    return dx*dx + dz*dz <= 5600.0f * 5600.0f && plane(0, -1) && plane(0, 1) && plane(1, -1) && plane(1, 1);
}

void append_mesh(Mesh& target, Mesh source) {
    const auto base = uint32_t(target.vertices.size());
    target.vertices.insert(target.vertices.end(), source.vertices.begin(), source.vertices.end());
    for (const auto index : source.indices) target.indices.push_back(base + index);
}

V3 route_at(const std::vector<openglobe::road::Sample>& route, double station, double origin) {
    const auto span = openglobe::road::interval_at(route, station);
    const auto a = openglobe::road::sector_position(route[span.first], origin);
    const auto b = openglobe::road::sector_position(route[span.last], origin);
    return a + (b - a) * float(span.fraction);
}

double checkpoint_at(const Path& file, double start, double end, double fallback) {
    std::ifstream saved(file);
    std::string version;
    double station;
    if (saved >> version >> station && version == "OG-DN7C-1" && station >= start && station <= end) return station;
    return fallback;
}

void save_checkpoint(const Path& file, double station) {
    if (file.empty()) return;
    std::error_code error;
    std::filesystem::create_directories(file.parent_path(), error);
    if (error) return;
    Path temporary = file;
    temporary += L"." + std::to_wstring(GetCurrentProcessId()) + L".tmp";
    std::ofstream out(temporary, std::ios::trunc);
    out << "OG-DN7C-1 " << std::setprecision(12) << station << '\n';
    out.close();
    if (!out || !MoveFileExW(temporary.c_str(), file.c_str(), MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH)) {
        std::filesystem::remove(temporary, error);
        std::cerr << "OpenGlobe: checkpoint could not be saved\n";
    }
}

} // namespace
