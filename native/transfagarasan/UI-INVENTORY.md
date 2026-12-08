# OpenGlobe interface inventory

The Godot build starts in `drive.tscn`. The route, save, camera, environment, rendering profile and physical input live in `preview.gd`. Its canvas layer stays active when the world is paused. The Godot launcher uses Forward+ on Vulkan, with a Compatibility path on OpenGL. The C++ development runtime has a separate entry point.

| Existing surface | Existing options and behavior | Location in the redesign |
| --- | --- | --- |
| Loading | Sector progress/status and error logging | Loading overlay |
| Session | Resume, manual save when grounded, safe exit, autosave, restore position, vehicle, weather and time | Home and Pause main navigation, with manual save under Sesiune |
| Local map | Route, connections, landmarks, vehicle and heading, zoom at pointer, drag, click destination, teleport, back | Hartă traseu, M |
| World atlas | Globe, route catalog and selector, route and region details, terrain contours, coastlines and road connections, local route inset, position/altitude/heading/speed, center on vehicle, zoom, full globe, attribution | Atlas global |
| Driving HUD | Rotating map, north, distance scale, GPS, speed, gear, chainage, walking state | Driving HUD |
| Vehicle | Four CAD models, current vehicle, F1–F4, B/Back, load failure | Pause → Vehicul și personaj → Alege mașina |
| Character | Live orbit/zoom and look presets, face (18 morphs), body (5 morphs), clothing/hair colors, reset, save/cancel | Pause → Vehicul și personaj → Aspectul personajului |
| Display | Window mode, resolution, VSync and frame rate cap | Settings → Afișare |
| Rendering | Profile, internal scale, antialiasing, sun shadows and distance, SSR, planar lake reflection, SSAO, SDFGI, SSIL and bloom | Settings → Grafică |
| Atmosphere | Forest detail, cloud detail, fog, precipitation particles | Settings → Mediu |
| Simulation environment | Current calendar/solar event, season, next event, automatic/clear/precipitation, next day phase, +15 minutes | Pause → Mediu |
| Camera and recovery | Mouse orbit, Q/E/X held looks, V/Shift+V views, C/Shift+C and wheel distance, R recovery, P pothole inspection | Pause → Cameră and Comenzi, original shortcuts |
| Driving / walking | Steering, throttle, brakes, handbrake, enter/exit vehicle, walk, run, jump, swim and dive, view route in camera-only mode | Comenzi and original input |
| Development | Frame rate overlay, route/capture/pothole/inspection launch flags and opt-in render metrics | Settings → Interfață for FPS, existing development entry points for the rest |

There was no mission runner, music mixer, or action-rebinding system. The original bindings use physical keys directly. The new presentation can use the existing master audio bus, camera preferences and simulator actions without introducing a scenario or an audio source.
