#pragma once

#include "terrain_tile.h"
#include <cstdint>
#include <filesystem>
#include <vector>

namespace openglobe::world::snapshot {

// Binary OGT v2 writer and backward-compatible v1/v2 reader.
[[nodiscard]] std::vector<std::uint8_t> encode(const TerrainTile& tile);
[[nodiscard]] TerrainTile decode(const std::vector<std::uint8_t>& bytes);
[[nodiscard]] std::vector<std::uint8_t> load(const std::filesystem::path& path);
// Single writer per destination.
void save(const std::filesystem::path& path,const std::vector<std::uint8_t>& bytes);

}
