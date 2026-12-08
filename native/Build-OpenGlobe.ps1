$ErrorActionPreference = 'Stop'
$project = Split-Path -Parent $PSScriptRoot
$output = Join-Path $project 'build/DN7C'
$source = Join-Path $PSScriptRoot 'transfagarasan'
$toolchain = Join-Path $env:LOCALAPPDATA 'OpenGlobeToolchain'
$zig = Join-Path $toolchain 'zig-x86_64-windows-0.14.1/zig.exe'
$dxc = Join-Path $toolchain 'dxc-1.8.2505.1/bin/x64/dxc.exe'
$headers = Join-Path $toolchain 'Vulkan-Headers-1.3.296/include'
$loader = Join-Path $env:WINDIR 'System32/vulkan-1.dll'

foreach ($dependency in @($zig, $dxc, $headers, $loader)) {
    if (-not (Test-Path -LiteralPath $dependency)) { throw "Missing build dependency: $dependency" }
}
New-Item -ItemType Directory -Force -Path $output | Out-Null

$shaders = @(
    @{ File = 'sector.hlsl'; Profile = 'vs_6_0'; Entry = 'vs_main'; Output = 'sector_vs.spv' }
    @{ File = 'sector.hlsl'; Profile = 'ps_6_0'; Entry = 'ps_terrain'; Output = 'sector_terrain.spv' }
    @{ File = 'sector.hlsl'; Profile = 'ps_6_0'; Entry = 'ps_traveler'; Output = 'sector_traveler.spv' }
    @{ File = 'sector.hlsl'; Profile = 'ps_6_0'; Entry = 'ps_markings'; Output = 'sector_markings.spv' }
    @{ File = 'asphalt.hlsl'; Profile = 'ps_6_0'; Entry = 'main'; Output = 'dn7c_asphalt.spv' }
)
foreach ($shader in $shaders) {
    $args = @('-spirv', '-fspv-target-env=vulkan1.2', '-T', $shader.Profile, '-E', $shader.Entry,
        '-Fo', (Join-Path $output $shader.Output), (Join-Path $source $shader.File))
    & $dxc @args
    if ($LASTEXITCODE -ne 0) { throw "DXC failed for $($shader.Entry)" }
}
foreach ($shader in @(
    @{ File = 'sector.hlsl'; Entry = 'ps_terrain'; Output = 'sector_terrain_rt.spv' }
    @{ File = 'asphalt.hlsl'; Entry = 'main'; Output = 'dn7c_asphalt_rt.spv' }
)) {
    & $dxc '-spirv' '-fspv-target-env=vulkan1.2' '-fspv-extension=SPV_KHR_ray_query' '-D' 'OPENGLOBE_RAY_QUERY=1' '-T' 'ps_6_5' '-E' $shader.Entry '-Fo' (Join-Path $output $shader.Output) (Join-Path $source $shader.File)
    if ($LASTEXITCODE -ne 0) { throw "DXC failed for ray query variant $($shader.Entry)" }
}

$game = Join-Path $output 'OpenGlobe.exe'
$args = @('c++', '-std=c++20', '-O3', '-Wall', '-Wextra', '-DOPENGLOBE_PLAYABLE', '-I', $headers,
    '-Wl,--subsystem,windows', '-municode', (Join-Path $source 'sector_vk.cpp'),
    (Join-Path $source 'game_window.cpp'), $loader, '-luser32', '-lgdi32', '-o', $game)
& $zig @args
if ($LASTEXITCODE -ne 0) { throw 'OpenGlobe compilation failed' }
Write-Output $game
