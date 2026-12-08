@echo off
setlocal
set "PROJECT=%~dp0."
set "GODOT=%LOCALAPPDATA%\OpenGlobeToolchain\Godot-4.5.1\Godot_v4.5.1-stable_win64.exe"
if defined OPENGLOBE_GODOT set "GODOT=%OPENGLOBE_GODOT%"
if not exist "%GODOT%" (
    echo Godot 4.5.1 could not be found. Set OPENGLOBE_GODOT to the installed Godot executable.
    pause
    exit /b 1
)
for %%F in (dn7c.csv sector.json corridor_render.scn road.obj terrain.obj landscape.obj verges.obj tunnel.obj markings.obj vidraru-road-mask.json vidraru-road-mask.png) do if not exist "%PROJECT%\build\DN7C\%%F" (
    echo Missing DN7C asset: build\DN7C\%%F. See native\transfagarasan\README.md.
    pause
    exit /b 1
)
for %%F in (fiat-500.glb bmw-x6-inventory-review.glb mini-cooper-inventory-review.glb iveco-daily-inventory-review.glb fiat-500-geometry.json bmw-x6-inventory-geometry.json mini-cooper-inventory-geometry.json iveco-daily-inventory-geometry.json) do if not exist "%PROJECT%\build\Vehicle4em\%%F" (
    echo Missing Vehicle4em export: build\Vehicle4em\%%F
    pause
    exit /b 1
)
if not defined OPENGLOBE_RENDER_METRICS set "OPENGLOBE_RENDER_METRICS=1"
set "GPU_PROFILE="
if "%OPENGLOBE_GPU_PROFILE%"=="1" set "GPU_PROFILE=--gpu-profile"
start "" "%GODOT%" --path "%PROJECT%" --resolution 2560x1440 --rendering-method forward_plus --rendering-driver vulkan %GPU_PROFILE% --log-file "%PROJECT%\build\OpenGlobe.log"
