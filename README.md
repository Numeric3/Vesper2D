# Vesper2D

**A data-oriented 2D game engine for AutoIt** - deterministic fixed-timestep simulation,
spatial-hash collisions, a cached tilemap renderer, and a test suite that runs headless.

`AutoIt 3.3.16+` · `x86 / x64` · `93 unit checks` · `7 examples`

![the arena demo](screenshot.png)

---

## Table of contents

- [Why Vesper2D](#why-vesper2d)
- [Quick start](#quick-start)
- [A complete game in ~90 lines](#a-complete-game-in-~90-lines)
- [Command line](#command-line)
- [Architecture](#architecture)
- [API cookbook](#api-cookbook)
- [Examples](#examples)
- [Tests](#tests)
- [Performance](#performance)
- [Design decisions](#design-decisions)
- [Roadmap](#roadmap)

---

## Why Vesper2D

AutoIt game code usually drifts into one of two shapes: a pile of globals, or an
object wrapper that is elegant but slow (a function call per sprite per frame).
Vesper2D is the middle path - **flat arrays and bit masks for the hot loops, a
clean API for everything else** - and it treats the parts that make a game
*reproducible* (time, randomness, collision) as first-class, tested services.

| Concern | How Vesper2D handles it |
|---|---|
| entities | slots in a fixed table, reused through a free list; components in flat pools |
| time | the simulation always advances 1/60 s; drawing interpolates |
| collisions | spatial-hash broad phase, pair list, exact narrow phase, layers |
| rendering | GDI double buffer: camera, culling, sprites (centred, layered, animated, rotated through PlgBlt), primitives, cached tilemap |
| persistence | the whole world to a versioned text file - components, tags and the RNG state |
| input | only watched keys are polled; edge detection; named actions |
| testing | deterministic core, injectable time and input, headless suite |

## Quick start

```autoit
#include "Vesper2D.au3"

_V2_AppInit("My game", 960, 640)
_V2_SceneRegister("play", "PlayEnter", "PlayUpdate", "PlayDraw")
_V2_ScenePush("play")
_V2_AppRun()
_V2_AppQuit()

Func PlayEnter()
	_V2_WorldInit()
EndFunc

Func PlayUpdate()
EndFunc

Func PlayDraw()
	_V2_RenderText("hello", 10, 10, 0xFFFFFF)
EndFunc
```

Drop the `Vesper2D` folder next to your script (or add it to a include path) and
run it - that's the whole setup, no external dependency.

## A complete game in ~90 lines

`examples\Ex_Minimal.au3` is a full playable game - player, coin, chasing enemies,
particles, score, game over, restart - and it is what the README recommends as a
first read. The core of it:

```autoit
Func GameUpdate()
	; 1 - the player: input, or a bot in -auto
	Local $fX = 0, $fY = 0
	If _V2_ActionDown("left")  Then $fX -= 1
	If _V2_ActionDown("right") Then $fX += 1
	If _V2_ActionDown("up")    Then $fY -= 1
	If _V2_ActionDown("down")  Then $fY += 1
	Local $aP = _V2_GetTransform($ePlayer)
	_V2_SetTransform($ePlayer, $aP[0] + $fX * 4, $aP[1] + $fY * 4)

	; 2 - what the collisions mean
	For $id = 0 To _V2_MaxId() - 1
		If Not _V2_Alive($id) Then ContinueLoop
		If Not _V2_Overlap($ePlayer, $id) Then ContinueLoop
		If _V2_HasTag($id, $TAG_COIN) Then
			$score += 10
			_V2_ParticlesBurst($aP[0], $aP[1], 16, 120, 0.5, 0xFFD040, 2)
		ElseIf _V2_HasTag($id, $TAG_ENEMY) Then
			$hp -= 5
		EndIf
	Next
EndFunc
```

## Command line

Every example and the app runner understand the same flags:

```
AutoIt3.exe Demo_Arena.au3                    ; run it
AutoIt3.exe Demo_Arena.au3 -auto              ; 5 s unattended, exit 0 = success
AutoIt3.exe Demo_Arena.au3 -auto -shot a.png  ; ...and save the last frame
AutoIt3.exe Demo_Arena.au3 -debug             ; force the debug overlay (F1 toggles)
```

`-auto` is the engine's integration-test mode: no input, a fixed duration, and an
exit code decided by the scene (`_V2_AppSetResult`). Every example supports it -
which is exactly how they are tested.

## Architecture

```
Vesper2D.au3              the umbrella include (one line brings the engine)
src\
  V2_Core.au3             math, deterministic RNG, fixed timestep, logging, profiler
  V2_World.au3            entities, components (flat pools), systems
  V2_Physics.au3          spatial hash broad phase, pair list, narrow phase, separation
  V2_Input.au3            watched keys, edges, action bindings, mouse
  V2_Assets.au3           textures (file or generated), tilemaps
  V2_Render.au3           GDI double-buffered renderer, camera, HUD text, tilemap cache
  V2_Audio.au3            music and sound effects through the official Sound.au3 (MCI)
  V2_Particles.au3        fixed-capacity particle effects
  V2_Scene.au3            scene stack, application runner (-auto, -shot, -debug)
  V2_Video.au3            OPTIONAL bridge: video textures through MediaFoundation
examples\                 Demo_Arena, Ex_Minimal, Ex_Audio, Ex_Sandbox, Ex_Tank, Ex_Avion, Ex_VideoTexture
tests\                    Test_Vesper2D.au3 (unit suite), Run_Examples.au3
```

Conventions: `_V2_FnName` public functions, `$V2_CONST` public constants,
`$__V2_...` internal state, and every hot structure is a flat array with an
explicit stride.

## API cookbook

```autoit
; --- world: entities are slots, components are pools -----------------------------
$id = _V2_Spawn()                        ; -1 when the world is full
_V2_SetTransform($id, $x, $y, $angle)     ; the transform is the CENTRE of the entity
_V2_SetVelocity($id, $vx, $vy)
_V2_SetSprite($id, $tex, $sx, $sy, $sw, $sh, $layer)
_V2_SetCollider($id, $V2_SHAPE_AABB, $halfW, $halfH, $layer)
_V2_SetCollider($id, $V2_SHAPE_CIRCLE, $radius)
_V2_SetLifetime($id, 1.5)                 ; despawns itself after 1.5 s
_V2_SetTag($id, $TAG_ENEMY)
_V2_WorldUpdate($V2_FIXED_DT)             ; movement + animation + lifetime
_V2_Despawn($id)

; --- physics: broad phase then pairs ---------------------------------------------
_V2_PhysicsInit(64)                      ; cell size >= your largest collider
_V2_HashRebuild()
_V2_CollectPairs()
For $p = 0 To _V2_PairCount() - 1
	$a = _V2_PairA($p)                    ; always A < B
	$b = _V2_PairB($p)
	If _V2_Overlap($a, $b) Then ...       ; exact narrow phase
Next

; --- input -----------------------------------------------------------------------
_V2_InputBind("fire", "space")           ; or an array of keys
If _V2_ActionDown("fire") Then ...       ; held
If _V2_ActionPressed("fire") Then ...    ; edge

; --- tilemap ---------------------------------------------------------------------
$tm = _V2_TilemapFromStrings($aRows, 32) ; "." is empty, anything else is a wall
If _V2_TilemapSolidAt($tm, $x, $y) Then ...
$aBlocked = _V2_TilemapMoveAabb($tm, $id, $dt)   ; sub-stepped: no tunnelling

; --- rendering -------------------------------------------------------------------
_V2_RenderSetCamera($x, $y, 1)           ; world position at the top-left, zoom
_V2_RenderTilemap($tm)                  ; rasterised once, then one blit per frame
_V2_RenderEntities($layer)              ; sprites, centred on the transform;
                                        ; a non-zero transform angle rotates them
_V2_RenderCircle($x, $y, $r, $color)
_V2_RenderLine($x0, $y0, $x1, $y1, $color)
_V2_RenderText("HUD", 10, 10, 0xFFFFFF) ; window coordinates

; --- persistence -----------------------------------------------------------------
_V2_WorldSave("save.dat", "score=42" & @CRLF & "hp=7")  ; world + your own text
$sExtra = _V2_WorldLoad("save.dat")     ; restores it; your text comes back

; --- app --------------------------------------------------------------------------
$bAuto = _V2_AppParseArgs()              ; -auto, -debug, -shot <file>
_V2_AppRun()
_V2_AppQuit()

; --- audio: music + effects through the official Sound.au3 (MCI) ----------------
_V2_MusicPlay("theme.wav", True)          ; one looping track
_V2_MusicPause() / _V2_MusicResume() / _V2_MusicStop()
_V2_MusicPosition()                      ; seconds
_V2_SfxPlay("hit.wav")                    ; fire and forget, 4 channels
_V2_AudioUpdate()                        ; once per frame: loops the music, frees the sfx
_V2_AudioWavCreate("tone.wav", 440, 300)  ; generate a test tone - no asset needed
```

### Optional: video textures

`src\V2_Video.au3` is a bridge to MediaFoundation (kept out of the umbrella: the
engine core stays dependency-free). It decodes a video file into a live texture:

```autoit
#include "src\V2_Video.au3"

$hVid = _V2_VideoOpen("clip.mp4", True)   ; True = play its audio too
_V2_VideoUpdate($hVid)                   ; per fixed step
_V2_RenderVideo($hVid, 0, 0, 1280, 800)   ; world coordinates, like a sprite
_V2_VideoClose($hVid)
```

See `examples\Ex_VideoTexture.au3` - a video background with entities on top.

## Examples

| Example | What it shows |
|---|---|
| `Demo_Arena.au3` | the full stack: tilemap walls, camera, chasing enemies, bullets, pairs, particles, score, game over, restart |
| `Ex_Minimal.au3` | the smallest complete game - the recommended first read |
| `Ex_Audio.au3` | music, sound effects and generated WAVs through the official Sound.au3 |
| `Ex_Sandbox.au3` | the GEngin Sand Box port: two circles, mouse following, exact collision |
| `Ex_Tank.au3` | the GEngin Tank port: inertia, turret aiming (`_V2_AngleTo`), shells with a lifetime |
| `Ex_Avion.au3` | the GEngin Avion port: plane with inertia and bounce, engine trail, bullets, starfield |
| `Ex_VideoTexture.au3` | a MediaFoundation video as a live background texture under the entities |

## Tests

```
AutoIt3.exe tests\Test_Vesper2D.au3     ; 93 unit checks
AutoIt3.exe tests\Run_Examples.au3      ; runs the 7 examples with -auto -shot
```

`Test_Vesper2D.au3` covers math and collision primitives, the RNG (determinism,
ranges, full 32-bit range), the fixed timestep (accumulator, spiral-of-death cap,
alpha), the world (spawn/despawn/reuse, masks, movement, lifetime, tags), the
spatial hash (**pair list identical to brute force**), separation, tilemaps,
input edges, particles, the rotation helper (identity, quarter turn, length),
world save/load (counts, transforms, masks, tags, extra text, RNG state,
slot reuse, foreign files refused), audio (music state, position, pause, sfx
recycling - skipped when the machine has no audio device), and a
whole-simulation determinism hash.

Latest run: **93 passed, 0 failed** (x86 and x64) and **7/7 examples passed**
(x86 and x64), each screenshot checked to be non-empty.

## Performance

Reference machine (2 cores), `Demo_Arena.au3 -auto`, 960x640:

| | value |
|---|---|
| frames | 242 in 5 s (~49 fps) |
| simulation | 303 fixed steps, 0 dropped |
| unit suite | ~2 s |

## Design decisions

Each one came from a measurement on the reference machine, not from a habit:

- **Flat component pools, not objects.** A system loop over a flat array with a bit-mask
  test costs ~10 us per entity; a per-sprite function call costs 50-80 us.
- **Fixed timestep.** The simulation always advances 1/60 s and the drawing interpolates:
  identical gameplay on a fast and a slow machine, and reproducible runs (the suite hashes two).
- **GDI for drawing.** Measured: 250 D2D `FillEllipse` on a software D2D target ~16 ms, the
  same 250 GDI ellipses ~10 ms, a full 960x640 present ~2 ms; a Direct2D HWND target waits
  for the DWM at every present (~16.6 ms minimum). GDI is the right primitive for hundreds
  of small blits - the Direct2D stack stays available for effects.
- **No `GUIGetMsg` in the loop.** It sleeps ~10-20 ms when the queue is empty (measured);
  it is polled rarely, or not at all in `-auto`.
- **Spatial hash with intrusive buckets.** No allocation per frame; the cell of each entity
  is double-checked after the bucket match.
- **Tilemap rasterised once.** One blit per frame instead of one `FillRect` per tile.
- **The official standard library first.** Every GDI call goes through the
  `_WinAPI_*` wrapper when one exists (AutoIt ships them), and the audio layer is
  the official `Sound.au3` - less code to own, and the wrappers are the documented
  behaviour of the platform.

## Roadmap

- Rotation for alpha textures (PlgBlt works on colour-key ones; a premultiplied
  path would need a different composition).
- Joystick / gamepad input (`joyGetPosEx`).
- CI: a GitHub Actions workflow that installs AutoIt and runs the unit suite.
- More examples: a platformer with the tilemap collision, a shoot'em up with the
  video texture as background.
