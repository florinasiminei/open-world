param(
    [ValidateSet('Balea', 'Traseu')][string]$Zona = 'Balea',
    [ValidateRange(1, 96)][int]$Iteratii = 36,
    [ValidateRange(6, 25)][double]$PasMetri = 10,
    [ValidateRange(0, 2147483647)][int]$Seed = 51431,
    [string]$Regiune,
    [string]$Acoperire,
    [ValidatePattern('^teren-[0-9a-f]{12}$')][string]$ReiaDin,
    [switch]$DoarGenereaza,
    [switch]$DoarImpacheta
)

$ErrorActionPreference = 'Stop'
$project = Split-Path -Parent $PSScriptRoot
$tools = Join-Path $env:LOCALAPPDATA 'OpenGlobeToolchain'
$python = Join-Path $tools 'DN7C-Python/Scripts/python.exe'
$godot = Join-Path $tools 'Godot-4.5.1/Godot_v4.5.1-stable_win64_console.exe'
$dem = Join-Path $tools 'DN7C-DEM'
$importer = Join-Path $PSScriptRoot 'transfagarasan/import_corridor.py'
$coverArgs = if ($Acoperire) { @('--surface-cover', (Resolve-Path -LiteralPath $Acoperire).Path) } else { @() }
if ($Regiune) {
    $spacing = $PasMetri.ToString([Globalization.CultureInfo]::InvariantCulture)
    $env:PYTHONUTF8 = '1'
    & $python $importer --region $Regiune --data-dir $dem --cache-dir (Join-Path $tools 'Region-Cache') --relief region --spacing $spacing --erosion-steps $Iteratii --seed $Seed @coverArgs
    if ($LASTEXITCODE -ne 0) { throw 'Generarea regiunii a esuat.' }
    return
}
$demTiles = 44, 45 | ForEach-Object { Join-Path $dem "Copernicus_DSM_COG_10_N${_}_00_E024_00_DEM.tif" }
$osm = Join-Path $PSScriptRoot 'transfagarasan/source/DN7C-osm-3432007.json'
$build = Join-Path $project 'build'
$active = Join-Path $build 'DN7C'
$inputs = if ($ReiaDin) { @($python) } else { @($python, $osm) + $demTiles }
foreach ($required in $inputs) {
    if (-not (Test-Path -LiteralPath $required -PathType Leaf)) { throw "Fisier lipsa: $required" }
}
if (-not $DoarGenereaza -and -not (Test-Path -LiteralPath $godot -PathType Leaf)) {
    throw 'Lipseste editorul folosit pentru impachetarea scenei. Foloseste -DoarGenereaza pentru exportul OBJ.'
}

$stageName = if ($ReiaDin) { $ReiaDin } else { 'teren-' + [Guid]::NewGuid().ToString('N').Substring(0, 12) }
$stage = Join-Path $build $stageName
if ($ReiaDin) {
    if (-not (Test-Path -LiteralPath (Join-Path $stage 'sector.json') -PathType Leaf)) {
        throw "Export regional incomplet: $stage"
    }
} else {
    $null = New-Item -ItemType Directory -Path $stage
    $mode = if ($Zona -eq 'Balea') { 'balea' } else { 'dn7c' }
    $spacing = $PasMetri.ToString([Globalization.CultureInfo]::InvariantCulture)
    $genArgs = @($importer, $osm, $stage) + $demTiles + @('--relief', $mode,
        '--spacing', $spacing, '--erosion-steps', $Iteratii, '--seed', $Seed) + $coverArgs
    $installed = Get-Content -Raw -LiteralPath (Join-Path $active 'sector.json') | ConvertFrom-Json
    if ($installed.road_geometry -ne 'osm_spline') { $genArgs += '--legacy-road' }
    Write-Host "Se calculeaza terenul in $stage"
    $env:PYTHONUTF8 = '1'
    & $python @genArgs
    if ($LASTEXITCODE -ne 0) { throw "Generarea a esuat. Director de lucru: $stage" }
}
if ($DoarGenereaza) {
    Write-Output $stage
    return
}

# Verify the common route, asphalt and paint before publishing the replacement surface.
foreach ($name in 'dn7c.csv', 'road.obj', 'markings.obj') {
    $generated = Get-FileHash -LiteralPath (Join-Path $stage $name)
    $original = Get-FileHash -LiteralPath (Join-Path $active $name)
    if ($generated.Hash -ne $original.Hash) { throw "$name difera de buildul instalat. Exportul ramane in $stage" }
}
# The packed scene uses only these five layers. Keep the separately loaded
# tunnel OBJ outside the editor scan, including on a resumed export.
$packDir = Join-Path $stage 'pack'
$null = New-Item -ItemType Directory -Force -Path $packDir
[IO.File]::WriteAllText((Join-Path $packDir 'project.godot'), 'config_version=5')
foreach ($name in 'terrain', 'landscape', 'verges', 'road', 'markings') {
    Copy-Item -LiteralPath (Join-Path $stage "$name.obj") -Destination $packDir -Force
    $resource = "res://$name.obj"
    $tangents = if ($name -in 'verges', 'road') { 'true' } else { 'false' }
    $settings = @"
[remap]
importer="wavefront_obj"
type="Mesh"

[deps]
source_file="$resource"

[params]
generate_tangents=$tangents
generate_lods=false
generate_shadow_mesh=true
force_disable_mesh_compression=true
"@
    [IO.File]::WriteAllText((Join-Path $packDir "$name.obj.import"), $settings)
}

Write-Host 'Se importa geometria si se construieste scena de joc.'
$log = Join-Path $stage 'import.log'
$errors = Join-Path $stage 'import-errors.log'
$importArgs = @('--headless', '--path', ('"{0}"' -f $packDir), '--editor', '--import')
$import = Start-Process -FilePath $godot -ArgumentList $importArgs -Wait -PassThru -WindowStyle Hidden `
    -RedirectStandardOutput $log -RedirectStandardError $errors
if ($import.ExitCode -ne 0 -or (Select-String -LiteralPath $log, $errors -Pattern 'ERROR:' -Quiet)) {
    throw "Importul a esuat. Detalii in $log si $errors"
}
$bakeScript = Join-Path $PSScriptRoot 'transfagarasan/bake_corridor_render.gd'
& $godot --headless --path $packDir --script $bakeScript -- res://
if ($LASTEXITCODE -ne 0) { throw "Scena nu s-a putut construi. Director de lucru: $stage" }
Move-Item -LiteralPath (Join-Path $packDir 'corridor_render.scn') -Destination $stage -Force
if ($DoarImpacheta) {
    Write-Output $stage
    return
}

$publish = @'
import os
import json
import sys
from pathlib import Path

stage, active = map(Path, sys.argv[1:])
metadata = json.loads((stage / 'sector.json').read_text(encoding='utf-8-sig'))
names = ('terrain.obj', 'landscape.obj', 'verges.obj', 'sector.json', 'corridor_render.scn')
if 'vidraru_water_level_m' in metadata:
    names = ('vidraru-road-mask.png', 'vidraru-road-mask.json') + names
if metadata.get('mesh', {}).get('offline_relief', {}).get('provenance') == 'terrain-confidence.tif':
    names = ('terrain-confidence.tif',) + names
if (stage / 'mapped-features.json').is_file():
    names = ('mapped-features.json',) + names
for name in names:
    if not (stage / name).is_file() or (stage / name).stat().st_size == 0:
        raise SystemExit(f'Missing generated file: {name}')
for name in names:
    os.replace(stage / name, active / name)
'@
& $python -c $publish $stage $active
if ($LASTEXITCODE -ne 0) { throw "Publicarea a esuat. Director de lucru: $stage" }
& $godot --headless --path $project --script res://native/transfagarasan/bake_dn7c_prepared_terrain.gd
if ($LASTEXITCODE -ne 0) { Write-Warning 'Jocul va pregati relieful la pornire. Scena de baza a fost instalata.' }

$verifiedStage = (Resolve-Path -LiteralPath $stage).Path
$verifiedBuild = (Resolve-Path -LiteralPath $build).Path
if ((Split-Path -Parent $verifiedStage) -eq $verifiedBuild -and (Split-Path -Leaf $verifiedStage) -like 'teren-*') {
    Remove-Item -LiteralPath $verifiedStage -Recurse
}
Write-Output "Teren instalat in $active. Reporneste jocul prin Porneste-Balea.cmd."
