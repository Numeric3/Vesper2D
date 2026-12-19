#Region ; Ex_Minimal : the smallest COMPLETE game with Vesper2D - the guided tour.
;
; A player (WASD / arrows), a coin to catch, enemies that chase you, particles,
; a score, a game over and a restart. ~90 lines: every engine service is used
; once, and nothing else.
;
; Usage:
;   AutoIt3.exe Ex_Minimal.au3
;   AutoIt3.exe Ex_Minimal.au3 -auto   ; the player chases the coin by itself
#EndRegion

#include "../Vesper2D.au3"

Global Const $TAG_COIN = 1, $TAG_ENEMY = 2
Global $fAuto = False
Global $ePlayer = -1, $eCoin = -1
Global $score = 0, $hp = 30, $gameOver = False
Global $texPlayer = -1, $texCoin = -1, $texEnemy = -1
Global $tSpawn = 0

Main()
Exit 0

Func Main()
	$fAuto = _V2_AppParseArgs(4000)
	If Not _V2_AppInit("Vesper2D - Minimal", 640, 480) Then Exit 1
	Local $aL[2] = ["a", 0x25], $aR[2] = ["d", 0x27], $aU[2] = ["w", 0x26], $aD[2] = ["s", 0x28]
	_V2_InputBind("left", $aL)
	_V2_InputBind("right", $aR)
	_V2_InputBind("up", $aU)
	_V2_InputBind("down", $aD)
	_V2_InputWatch("r")
	_V2_SceneRegister("game", "GameEnter", "GameUpdate", "GameDraw")
	_V2_ScenePush("game")
	_V2_AppRun()
	_V2_AppQuit()
	If $fAuto Then Exit _V2_AppExitCode()
	Exit 0
EndFunc   ;==>Main

Func GameEnter()
	_V2_WorldInit()
	_V2_ParticlesInit()
	_V2_RngSeed(123)
	$texPlayer = _V2_TextureCreateCircle(20, 0x40E0FF)
	$texCoin = _V2_TextureCreateCircle(14, 0xFFD040)
	$texEnemy = _V2_TextureCreateCircle(16, 0xFF5050)
	$ePlayer = _V2_Spawn()
	_V2_SetTransform($ePlayer, 320, 240)
	_V2_SetCollider($ePlayer, $V2_SHAPE_CIRCLE, 10, 0, 1)
	_V2_SetSprite($ePlayer, $texPlayer, 0, 0, 0, 0, 1)
	$eCoin = _V2_Spawn()
	_V2_SetTransform($eCoin, 100, 100)
	_V2_SetCollider($eCoin, $V2_SHAPE_CIRCLE, 7, 0, 1)
	_V2_SetSprite($eCoin, $texCoin, 0, 0, 0, 0, 0)
	_V2_SetTag($eCoin, $TAG_COIN)
	For $k = 1 To 2
		SpawnEnemy()
	Next
	$score = 0
	$hp = 30
	$gameOver = False
	$tSpawn = TimerInit()
EndFunc   ;==>GameEnter

Func GameUpdate()
	If $gameOver Then
		If Not $fAuto And _V2_KeyPressed("r") Then GameEnter()
		Return
	EndIf

	; --- the player: input, or a bot in -auto ---
	Local $fX = 0, $fY = 0
	If $fAuto Then
		Local $aC = _V2_GetTransform($eCoin), $aP = _V2_GetTransform($ePlayer)
		_V2_Normalize($aC[0] - $aP[0], $aC[1] - $aP[1], $fX, $fY)
	Else
		If _V2_ActionDown("left") Then $fX -= 1
		If _V2_ActionDown("right") Then $fX += 1
		If _V2_ActionDown("up") Then $fY -= 1
		If _V2_ActionDown("down") Then $fY += 1
		Local $fL = _V2_Len($fX, $fY)
		If $fL > 0 Then
			$fX = $fX / $fL
			$fY = $fY / $fL
		EndIf
	EndIf
	Local $aP2 = _V2_GetTransform($ePlayer)
	_V2_SetTransform($ePlayer, _V2_Clamp($aP2[0] + $fX * 4, 10, 630), _V2_Clamp($aP2[1] + $fY * 4, 10, 470))

	; --- enemies chase the player ---
	For $id = 0 To _V2_MaxId() - 1
		If Not _V2_Alive($id) Then ContinueLoop
		If Not _V2_HasTag($id, $TAG_ENEMY) Then ContinueLoop
		Local $aE = _V2_GetTransform($id), $aP3 = _V2_GetTransform($ePlayer)
		Local $fNx, $fNy
		_V2_Normalize($aP3[0] - $aE[0], $aP3[1] - $aE[1], $fNx, $fNy)
		_V2_SetTransform($id, $aE[0] + $fNx * 1.6, $aE[1] + $fNy * 1.6)
	Next

	; --- what the collisions mean ---
	For $id = 0 To _V2_MaxId() - 1
		If Not _V2_Alive($id) Then ContinueLoop
		If Not _V2_Overlap($ePlayer, $id) Then ContinueLoop
		If _V2_HasTag($id, $TAG_COIN) Then
			$score += 10
			Local $aOld = _V2_GetTransform($eCoin)
			_V2_ParticlesBurst($aOld[0], $aOld[1], 16, 120, 0.5, 0xFFD040, 2)
			_V2_SetTransform($eCoin, _V2_RngRange(20, 620), _V2_RngRange(20, 460))
		ElseIf _V2_HasTag($id, $TAG_ENEMY) Then
			$hp -= 5
			Local $aHit = _V2_GetTransform($id)
			_V2_ParticlesBurst($aHit[0], $aHit[1], 10, 100, 0.4, 0xFF5050, 2)
			_V2_Despawn($id)
			SpawnEnemy()
		EndIf
	Next

	; --- one enemy every 2 s, at most 8 ---
	If TimerDiff($tSpawn) > 2000 And CountTag($TAG_ENEMY) < 8 Then
		$tSpawn = TimerInit()
		SpawnEnemy()
	EndIf
	_V2_ParticlesUpdate($V2_FIXED_DT, 60)

	If $hp <= 0 Then $gameOver = True
	If $fAuto Then _V2_AppSetResult($score > 0 And _V2_AppFrames() > 30)
EndFunc   ;==>GameUpdate

Func GameDraw()
	_V2_RenderEntities(-1)
	_V2_ParticlesDraw()
	_V2_RenderText("SCORE " & $score & "   HP " & ($hp > 0 ? $hp : 0), 10, 10, 0xFFFFFF)
	If $gameOver Then _V2_RenderText("GAME OVER - press R", 250, 220, 0xFF6060)
EndFunc   ;==>GameDraw

Func SpawnEnemy()
	Local $id = _V2_Spawn()
	Local $fX = _V2_RngRange(20, 620), $fY = _V2_RngRange(20, 460)
	_V2_SetTransform($id, $fX, $fY)
	_V2_SetCollider($id, $V2_SHAPE_CIRCLE, 8, 0, 1)
	_V2_SetSprite($id, $texEnemy, 0, 0, 0, 0, 0)
	_V2_SetTag($id, $TAG_ENEMY)
EndFunc   ;==>SpawnEnemy

Func CountTag($iBits)
	Local $n = 0
	For $id = 0 To _V2_MaxId() - 1
		If _V2_Alive($id) And _V2_HasTag($id, $iBits) Then $n += 1
	Next
	Return $n
EndFunc   ;==>CountTag
