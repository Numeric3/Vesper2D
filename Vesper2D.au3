#Region ; Vesper2D 1.0.0 : a data-oriented 2D game engine for AutoIt.
;
; One include brings the whole engine:
;   #include "Vesper2D.au3"
;
; The modules, in dependency order:
;   src\V2_Core.au3       math, RNG, fixed timestep, logging, profiler
;   src\V2_World.au3      entities, components (flat pools), systems
;   src\V2_Physics.au3    spatial hash broad phase, pairs, narrow phase
;   src\V2_Input.au3      keys, actions, mouse - no GUIGetMsg in the loop
;   src\V2_Assets.au3     textures, tilemaps
;   src\V2_Render.au3     GDI double-buffered renderer, camera, HUD text
;   src\V2_Particles.au3  fixed-capacity particle effects
;   src\V2_Scene.au3      scene stack and the application runner
;
; Design rules of the project:
;   - the simulation is deterministic and headless (tests\Test_Vesper2D.au3);
;   - the hot loops are flat-array loops, never per-entity function calls;
;   - every optimisation in the code is there because a measurement asked for it
;     (the numbers live in README.md).
#EndRegion

#include-once

#include "src\V2_Core.au3"
#include "src\V2_World.au3"
#include "src\V2_Physics.au3"
#include "src\V2_Input.au3"
#include "src\V2_Assets.au3"
#include "src\V2_Render.au3"
#include "src\V2_Audio.au3"
#include "src\V2_Particles.au3"
#include "src\V2_Scene.au3"
