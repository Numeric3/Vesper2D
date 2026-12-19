#Region ; Ex_Sandbox : the GEngin "Sand Box" example, rebuilt with Vesper2D.
;
; The original (GamesData\GEngin\Work\Sand Box.au3) had two sprites on a GDI+
; buffer, one following the mouse, and checked their collision every frame.
;
; This port keeps the idea and shows the Vesper2D way: entities are spawned
; once and moved by writing their components, the collision is the engine's
; _V2_Overlap (circle against circle, exact), and the drawing is one call.
;
; Usage:
;   AutoIt3.exe Ex_Sandbox.au3          ; move the mouse
;   AutoIt3.exe Ex_Sandbox.au3 -auto     ; the follower orbits the target by itself
; -auto exits 0 when at least one collision happened and frames were drawn.
#EndRegion

#include "../Vesper2D.au3"

Global $fAuto = False
Global $eBig = -1, $eFollower = -1, $texBig = -1, $texFollower = -1
Global $iCollisions = 0, $bColliding = False, $fAngle = 0

Main()
Exit 0

Func Main()
	$fAuto = _V2_AppParseArgs()
	If Not _V2_AppInit("Vesper2D - Sandbox", 600, 400) Then Exit 1
	_V2_PhysicsInit(32)
	_V2_SceneRegister("sandbox", "SandEnter", "SandUpdate", "SandDraw")
	_V2_ScenePush("sandbox")
	_V2_AppRun()
	_V2_AppQuit()
	If $fAuto Then Exit _V2_AppExitCode()
	Exit 0
EndFunc   ;==>Main

Func SandEnter()
	_V2_WorldInit()
	_V2_RngSeed(11)
	$texBig = _V2_TextureCreateCircle(90, 0xFF6050)
	$texFollower = _V2_TextureCreateCircle(44, 0x50C0FF)
	$eBig = _V2_Spawn()
	_V2_SetTransform($eBig, 300, 200)
	_V2_SetCollider($eBig, $V2_SHAPE_CIRCLE, 45, 0, 1)
	_V2_SetSprite($eBig, $texBig, 0, 0, 0, 0, 0)
	$eFollower = _V2_Spawn()
	_V2_SetTransform($eFollower, 100, 100)
	_V2_SetCollider($eFollower, $V2_SHAPE_CIRCLE, 22, 0, 1)
	_V2_SetSprite($eFollower, $texFollower, 0, 0, 0, 0, 1)
EndFunc   ;==>SandEnter

Func SandUpdate()
	If $fAuto Then
		; the follower orbits at a radius that crosses the big circle
		; (collision when the centres are closer than 45 + 22)
		$fAngle += 4
		Local $fRad = 60
		_V2_SetTransform($eFollower, 300 + Cos($fAngle * $V2_DEG2RAD) * $fRad, 200 + Sin($fAngle * $V2_DEG2RAD) * $fRad)
	Else
		_V2_SetTransform($eFollower, _V2_MouseX(), _V2_MouseY())
	EndIf
	$bColliding = _V2_Overlap($eBig, $eFollower) <> 0
	If $bColliding Then $iCollisions += 1
	If $fAuto Then _V2_AppSetResult($iCollisions > 0 And _V2_AppFrames() > 30)
EndFunc   ;==>SandUpdate

Func SandDraw()
	_V2_RenderEntities(-1)
	If $bColliding Then
		_V2_RenderText("COLLISION  (" & $iCollisions & ")", 10, 10, 0xFF6060)
	Else
		_V2_RenderText("no collision", 10, 10, 0x80FFA0)
	EndIf
EndFunc   ;==>SandDraw
