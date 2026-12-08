#ifdef _WIN32
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#endif

#include "terrain_snapshot.h"
#include <bit>
#include <cmath>
#include <fstream>
#include <stdexcept>

namespace openglobe::world::snapshot {
namespace {
constexpr int side=TerrainTile::side;
constexpr std::uint32_t magic = 0x3154474f;
constexpr std::uint32_t version = 2;
constexpr std::size_t snapshot_bytes = 28 + side * side * sizeof(TerrainCell);

void append(std::vector<std::uint8_t>& out, std::uint32_t value) {
    for (unsigned shift = 0; shift < 32; shift += 8)
        out.push_back(static_cast<std::uint8_t>(value >> shift));
}
std::uint32_t read(const std::vector<std::uint8_t>& data, std::size_t offset) {
    std::uint32_t result = 0;
    for (unsigned i = 0; i < 4; ++i) result |= std::uint32_t(data[offset + i]) << (8 * i);
    return result;
}
std::uint32_t hash(const std::vector<std::uint8_t>& data, std::size_t count) {
    std::uint32_t value = 2166136261u;
    for (std::size_t i = 0; i < count; ++i) value = (value ^ data[i]) * 16777619u;
    return value;
}
}

std::vector<std::uint8_t> encode(const TerrainTile& tile) {
    if (tile.cells.size() != side * side) throw std::runtime_error("Unexpected terrain cell count");
    std::vector<std::uint8_t> bytes;
    bytes.reserve(snapshot_bytes);
    append(bytes, magic); append(bytes, version); append(bytes, side); append(bytes, tile.revision);
    auto volume = std::bit_cast<std::uint64_t>(tile.removed_m3);
    append(bytes, std::uint32_t(volume)); append(bytes, std::uint32_t(volume >> 32));
    for (const TerrainCell& cell : tile.cells)
        for (float value : {cell.height_m, cell.soil_moisture, cell.compaction, cell.water_depth_m})
            append(bytes, std::bit_cast<std::uint32_t>(value));
    append(bytes, hash(bytes, bytes.size()));
    return bytes;
}
TerrainTile decode(const std::vector<std::uint8_t>& bytes) {
    constexpr auto expected = snapshot_bytes;
    if (bytes.size() != expected) throw std::runtime_error("Invalid snapshot length");
    const auto file_version = read(bytes, 4);
    if (read(bytes, 0) != magic || (file_version != 1 && file_version != version) || read(bytes, 8) != side)
        throw std::runtime_error("Invalid snapshot header");
    const auto checksum = hash(bytes, expected - 4);
    if (read(bytes, expected - 4) != checksum)
        throw std::runtime_error("Invalid snapshot checksum");
    TerrainTile tile;
    tile.revision = read(bytes, 12);
    tile.removed_m3 = std::bit_cast<double>(std::uint64_t(read(bytes, 16)) | (std::uint64_t(read(bytes, 20)) << 32));
    if (!std::isfinite(tile.removed_m3) || tile.removed_m3 < 0.0)
        throw std::runtime_error("Invalid excavation volume");
    std::size_t offset = 24;
    for (auto& cell : tile.cells) {
        for (float* value : {&cell.height_m, &cell.soil_moisture, &cell.compaction, &cell.water_depth_m}) {
            *value = std::bit_cast<float>(read(bytes, offset));
            if (!std::isfinite(*value)) throw std::runtime_error("Non-finite terrain sample");
            offset += 4;
        }
        if (cell.height_m > 0.0f || cell.height_m < -8.0f || cell.soil_moisture < 0.0f || cell.soil_moisture > 1.0f ||
            cell.compaction < 0.0f || cell.compaction > 1.0f || cell.water_depth_m < 0.0f ||
            (file_version == 1 && cell.water_depth_m != 0.0f))
            throw std::runtime_error("Terrain sample outside supported range");
    }
    tile.acknowledge(tile.revision);
    return tile;
}
void save(const std::filesystem::path& path, const std::vector<std::uint8_t>& bytes) {
    auto temp = path;
    temp += ".tmp";
    {
        std::ofstream output(temp, std::ios::binary | std::ios::trunc);
        output.write(reinterpret_cast<const char*>(bytes.data()), std::streamsize(bytes.size()));
        output.close();
        if (!output) throw std::runtime_error("Terrain write failed");
    }
#ifdef _WIN32
    if (!MoveFileExW(temp.c_str(), path.c_str(), MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH))
        throw std::runtime_error("Terrain snapshot replacement failed");
#else
    std::filesystem::rename(temp, path);
#endif
}
std::vector<std::uint8_t> load(const std::filesystem::path& path) {
    if (std::filesystem::file_size(path) != snapshot_bytes)
        throw std::runtime_error("Unexpected terrain file size");
    std::vector<std::uint8_t> bytes(snapshot_bytes);
    std::ifstream input(path, std::ios::binary);
    input.read(reinterpret_cast<char*>(bytes.data()), std::streamsize(bytes.size()));
    if (!input) throw std::runtime_error("Terrain read failed");
    return bytes;
}
}
