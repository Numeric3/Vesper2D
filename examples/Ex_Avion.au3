#Region ; Ex_Avion : the GEngin "Exemple_Avion" example, rebuilt with Vesper2D.
;
; The original (GamesData\GEngin\Work\Exemple_Avion.au3) was a plane with
; inertia, a rotating heading, bullets, missiles, smoke and explosion
; animations, all kept in growing AutoIt arrays of sprite handles.
;
; This port shows the Vesper2D way: one entity for the plane (inertia written
; by the game code), bullets as short-lived entities, the smoke and the
; explosions as particles - and a starfield drawn with primitives.
#EndRegion

#include "../Vesper2D.au3"

Global $fAuto = False
Global $ePlane = -1, $texPlane = -1, $texShot = -1
Global $fHeading = 0, $fVx = 0, $fVy = 0
Global $iShots = 0, $tShot = 0, $iFrame = 0
Global $aStars[80][3]

Main()
Exit 0

Func Main()
	$fAuto = _V2_AppParseArgs()
	If Not _V2_AppInit("Vesper2D - Avion", 800, 600) Then Exit 1
	_V2_InputBind("thrust", "z")
	_V2_InputBind("brake", "s")
	_V2_InputBind("turnLeft", "q")
	_V2_InputBind("turnRight", "d")
	_V2_SceneRegister("avion", "AvionEnter", "AvionUpdate", "AvionDraw")
	_V2_ScenePush("avion")
	_V2_AppRun()
	_V2_AppQuit()
	If $fAuto Then Exit _V2_AppExitCode()
	Exit 0
EndFunc   ;==>Main

Func AvionEnter()
	_V2_WorldInit()
	_V2_ParticlesInit()
	_V2_RngSeed(2024)
	$texPlane = _V2_TextureCreate(48, 48, 0x60D0FF, 2) ; a diamond, the plane seen from above
	$texShot = _V2_TextureCreateCircle(6, 0xFFE060)
	$ePlane = _V2_Spawn()
	_V2_SetTransform($ePlane, 400, 300, 0)
	_V2_SetCollider($ePlane, $V2_SHAPE_CIRCLE, 16, 0, 1)
	_V2_SetSprite($ePlane, $texPlane, 0, 0, 0, 0, 1)
	For $k = 0 To 79
		$aStars[$k][0] = _V2_RngRange(0, 800)
		$aStars[$k][1] = _V2_RngRange(0, 600)
		$aStars[$k][2] = _V2_RngInt(1, 3)
	Next
	$fHeading = 0
	$fVx = 0
	$fVy = 0
	$tShot = TimerInit()
EndFunc   ;==>AvionEnter

Func AvionUpdate()
	; --- rotation and thrust ---
	Local $bLeft = False, $bRight = False, $bThrust = False
	If $fAuto Then
		$bRight = True
		$bThrust = True
	Else
		$bLeft = _V2_ActionDown("turnLeft")
		$bRight = _V2_ActionDown("turnRight")
		$bThrust = _V2_ActionDown("thrust")
	EndIf
	If $bLeft Then $fHeading -= 3.2
	If $bRight Then $fHeading += 3.2
	$fHeading = _V2_AngleNorm($fHeading)

	; --- inertia: an acceleration along the heading, a strong damping ---
	Local $fAccel = $bThrust ? 300 : 0
	$fVx = ($fVx + Cos($fHeading * $V2_DEG2RAD) * $fAccel * $V2_FIXED_DT) * 0.985
	$fVy = ($fVy + Sin($fHeading * $V2_DEG2RAD) * $fAccel * $V2_FIXED_DT) * 0.985
	Local $fSpeed = _V2_Len($fVx, $fVy)
	If $fSpeed > 320 Then
		$fVx = $fVx / $fSpeed * 320
		$fVy = $fVy / $fSpeed * 320
	EndIf
	_V2_SetVelocity($ePlane, $fVx, $fVy)
	_V2_SysMovement($V2_FIXED_DT)

	; --- the window is the world: bounce on its borders, with an explosion ---
	Local $aT = _V2_GetTransform($ePlane)
	Local $fX = _V2_Clamp($aT[0], 10, 790), $fY = _V2_Clamp($aT[1], 10, 590)
	If $aT[0] <= 10 Or $aT[0] >= 790 Then
		$fVx = -$fVx * 0.8
		_V2_ParticlesBurst($fX, $fY, 10, 120, 0.4, 0xFF8040, 2)
	EndIf
	If $aT[1] <= 10 Or $aT[1] >= 590 Then
		$fVy = -$fVy * 0.8
		_V2_ParticlesBurst($fX, $fY, 10, 120, 0.4, 0xFF8040, 2)
	EndIf
	_V2_SetTransform($ePlane, $fX, $fY, $fHeading)

	; --- the engine trail ---
	$iFrame += 1
	If $bThrust And Mod($iFrame, 2) = 0 Then
		Local $fTailX = $fX - Cos($fHeading * $V2_DEG2RAD) * 20
		Local $fTailY = $fY - Sin($fHeading * $V2_DEG2RAD) * 20
		_V2_ParticlesBurst($fTailX, $fTailY, 2, 30, 0.35, 0x80A0FF, 1.5)
	EndIf

	; --- fire ---
	Local $bFire = False
	If $fAuto Then
		$bFire = TimerDiff($tShot) > 120
	Else
		$bFire = _V2_MouseDown(0) And TimerDiff($tShot) > 120
	EndIf
	If $bFire Then
		$tShot = TimerInit()
		FireShot($fX, $fY, $fHeading)
	EndIf

	; --- bullets and particles ---
	_V2_SysLifetime($V2_FIXED_DT)
	_V2_ParticlesUpdate($V2_FIXED_DT, 40)
	If $fAuto Then _V2_AppSetResult($iShots > 3 And _V2_AppFrames() > 30)
EndFunc   ;==>AvionUpdate

Func FireShot($fX, $fY, $fAngle)
	Local $id = _V2_Spawn()
	_V2_SetTransform($id, $fX, $fY, $fAngle)
	_V2_SetVelocity($id, Cos($fAngle * $V2_DEG2RAD) * 700, Sin($fAngle * $V2_DEG2RAD) * 700)
	_V2_SetCollider($id, $V2_SHAPE_CIRCLE, 3, 0, 1)
	_V2_SetSprite($id, $texShot, 0, 0, 0, 0, 0)
	_V2_SetLifetime($id, 1.0)
	$iShots += 1
EndFunc   ;==>FireShot

Func AvionDraw()
	; the starfield, in screen space through the primitives
	For $k = 0 To 79
		_V2_RenderRect($aStars[$k][0], $aStars[$k][1], $aStars[$k][2], $aStars[$k][2], $aStars[$k][2] > 1 ? 0xC0C0E0 : 0x607090)
	Next
	_V2_RenderEntities(-1)
	_V2_ParticlesDraw()
	_V2_RenderText("Z thrust  Q/D turn  click = fire   shots: " & $iShots, 10, 10, 0xE0E0FF)
EndFunc   ;==>AvionDraw
