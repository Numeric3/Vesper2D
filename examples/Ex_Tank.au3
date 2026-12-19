#Region ; Ex_Tank : the GEngin "Exemple_Tank" example, rebuilt with Vesper2D.
;
; The original (GamesData\GEngin\Work\Exemple_Tank.au3) drove a tank with a
; separate turret sprite aimed at the mouse, with inertia, and stacked fired
; shells in a growing array.
;
; This port shows the Vesper2D way:
;   - the tank is ONE entity: its position is a component, its inertia is game
;     code writing the velocity every step;
;   - the turret is drawn as a line from _V2_AngleTo (GDI cannot rotate a blit);
;   - shells are entities with a lifetime, so they clean themselves up through
;     _V2_SysLifetime - no array bookkeeping;
;   - the muzzle flash is the particle pool.
;
; Usage:
;   AutoIt3.exe Ex_Tank.au3        ; Z/S drive, Q/D turn, mouse aims, click fires
;   AutoIt3.exe Ex_Tank.au3 -auto  ; the tank drives in a circle and fires at a
;                                 ; moving target; exit 0 when it really fired
#EndRegion

#include "../Vesper2D.au3"

Global $fAuto = False
Global $eTank = -1, $texBody = -1, $texBullet = -1
Global $fHeading = 0, $fVx = 0, $fVy = 0, $fGunAngle = 0
Global $fAimPhase = 0, $iShots = 0, $tShot = 0

Main()
Exit 0

Func Main()
	$fAuto = _V2_AppParseArgs()
	If Not _V2_AppInit("Vesper2D - Tank", 800, 600) Then Exit 1
	_V2_InputBind("forward", "z")
	_V2_InputBind("back", "s")
	_V2_InputBind("turnLeft", "q")
	_V2_InputBind("turnRight", "d")
	_V2_SceneRegister("tank", "TankEnter", "TankUpdate", "TankDraw")
	_V2_ScenePush("tank")
	_V2_AppRun()
	_V2_AppQuit()
	If $fAuto Then Exit _V2_AppExitCode()
	Exit 0
EndFunc   ;==>Main

Func TankEnter()
	_V2_WorldInit()
	_V2_ParticlesInit()
	_V2_RngSeed(777)
	$texBody = _V2_TextureCreateCircle(36, 0x3AA0FF)
	$texBullet = _V2_TextureCreateCircle(8, 0xFFE060)
	$eTank = _V2_Spawn()
	_V2_SetTransform($eTank, 400, 300, 0)
	_V2_SetCollider($eTank, $V2_SHAPE_CIRCLE, 18, 0, 1)
	_V2_SetSprite($eTank, $texBody, 0, 0, 0, 0, 0)
	$fHeading = 0
	$fVx = 0
	$fVy = 0
	$tShot = TimerInit()
EndFunc   ;==>TankEnter

Func TankUpdate()
	; --- aim: the mouse, or a target moving on a Lissajous curve in -auto ---
	Local $fAimX, $fAimY
	If $fAuto Then
		$fAimPhase += 2.5
		$fAimX = 400 + Cos($fAimPhase * $V2_DEG2RAD) * 260
		$fAimY = 300 + Sin($fAimPhase * 1.7 * $V2_DEG2RAD) * 190
	Else
		$fAimX = _V2_MouseX()
		$fAimY = _V2_MouseY()
	EndIf
	Local $aT = _V2_GetTransform($eTank)
	Local $fGun = _V2_AngleTo($aT[0], $aT[1], $fAimX, $fAimY)

	; --- drive: rotate the heading, accelerate along it, keep some inertia ---
	Local $bLeft = False, $bRight = False, $bFwd = False, $bBack = False
	If $fAuto Then
		$bLeft = True
		$bFwd = True
	Else
		$bLeft = _V2_ActionDown("turnLeft")
		$bRight = _V2_ActionDown("turnRight")
		$bFwd = _V2_ActionDown("forward")
		$bBack = _V2_ActionDown("back")
	EndIf
	If $bLeft Then $fHeading -= 2.2
	If $bRight Then $fHeading += 2.2
	$fHeading = _V2_AngleNorm($fHeading)
	Local $fAccel = 0
	If $bFwd Then $fAccel = 260
	If $bBack Then $fAccel = -160
	Local $fAx = Cos($fHeading * $V2_DEG2RAD) * $fAccel
	Local $fAy = Sin($fHeading * $V2_DEG2RAD) * $fAccel
	$fVx = ($fVx + $fAx) * 0.94
	$fVy = ($fVy + $fAy) * 0.94
	Local $aT2 = _V2_GetTransform($eTank)
	Local $fX = _V2_Clamp($aT2[0] + $fVx * $V2_FIXED_DT, 20, 780)
	Local $fY = _V2_Clamp($aT2[1] + $fVy * $V2_FIXED_DT, 20, 580)
	If $fX <= 20 Or $fX >= 780 Then $fVx = 0
	If $fY <= 20 Or $fY >= 580 Then $fVy = 0
	_V2_SetTransform($eTank, $fX, $fY, $fHeading)
	$fGunAngle = $fGun

	; --- fire: click, or every 250 ms in -auto ---
	Local $bFire = False
	If $fAuto Then
		$bFire = TimerDiff($tShot) > 250
	Else
		$bFire = _V2_MouseDown(0) And TimerDiff($tShot) > 250
	EndIf
	If $bFire Then
		$tShot = TimerInit()
		FireShell($fX, $fY, $fGun)
	EndIf

	; --- the shells fly and age ---
	_V2_SysMovement($V2_FIXED_DT)
	_V2_SysLifetime($V2_FIXED_DT)
	_V2_ParticlesUpdate($V2_FIXED_DT, 120)
	If $fAuto Then _V2_AppSetResult($iShots >= 4 And _V2_AppFrames() > 30)
EndFunc   ;==>TankUpdate

Func FireShell($fX, $fY, $fAngle)
	Local $id = _V2_Spawn()
	_V2_SetTransform($id, $fX, $fY, $fAngle)
	_V2_SetVelocity($id, Cos($fAngle * $V2_DEG2RAD) * 520, Sin($fAngle * $V2_DEG2RAD) * 520)
	_V2_SetCollider($id, $V2_SHAPE_CIRCLE, 4, 0, 1)
	_V2_SetSprite($id, $texBullet, 0, 0, 0, 0, 1)
	_V2_SetLifetime($id, 1.6)
	_V2_ParticlesBurst($fX + Cos($fAngle * $V2_DEG2RAD) * 22, $fY + Sin($fAngle * $V2_DEG2RAD) * 22, 8, 90, 0.25, 0xFFE060, 2)
	$iShots += 1
EndFunc   ;==>FireShell

Func TankDraw()
	_V2_RenderEntities(-1)
	; the turret: a line from the tank toward the aim, drawn over it
	Local $aT = _V2_GetTransform($eTank)
	_V2_RenderLine($aT[0], $aT[1], $aT[0] + Cos($fGunAngle * $V2_DEG2RAD) * 42, $aT[1] + Sin($fGunAngle * $V2_DEG2RAD) * 42, 0xFFFFFF)
	_V2_ParticlesDraw()
	_V2_RenderText("Z/S drive  Q/D turn  click = fire   shells: " & $iShots, 10, 10, 0xE0E0FF)
EndFunc   ;==>TankDraw
