// TerrainCell: height m, soil moisture, compaction, standing water depth m.
[[vk::binding(0, 0)]] StructuredBuffer<float4> cells;
[[vk::binding(1, 0)]] RWTexture2D<float4> surface;
[[vk::binding(2, 0)]] RWTexture2D<float> standing_water;
struct TerrainUpload {
    uint2 origin;
    uint2 extent;
};
[[vk::push_constant]] ConstantBuffer<TerrainUpload> upload;

[numthreads(8, 8, 1)]
void main(uint3 id : SV_DispatchThreadID)
{
    uint width, height;
    surface.GetDimensions(width, height);
    if (any(id.xy >= upload.extent))
        return;
    uint2 destination = upload.origin + id.xy;
    if (destination.x >= width || destination.y >= height)
        return;
    float4 cell = cells[id.y * upload.extent.x + id.x];
    float mud = smoothstep(0.35, 0.9, cell.y) * (1.0 - 0.35 * cell.z);
    float grip = saturate(0.88 - 0.58 * mud + 0.07 * cell.z);
    surface[destination] = float4(cell.x, cell.y, mud, grip);
    standing_water[destination] = cell.w;
}
