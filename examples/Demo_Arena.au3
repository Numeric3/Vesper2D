#Region ; Demo_Arena : a small top-down arena game that exercises the whole engine.
;
; Usage:
;   AutoIt3.exe Demo_Arena.au3
;   AutoIt3.exe Demo_Arena.au3 -auto
;
; -auto: no input - the player chases the nearest enemy by itself for 5 s; exit 0
;        only if enemies were killed, collision pairs were found and frames drawn.
;
; Controls: WASD / arrows to move, R to restart after a game over, F1 toggles the
; engine debug overlay, Esc quits.
;
; What it exercises: the tilemap (walls + camera + cached drawing), the spatial
; hash and the pair list, circle/AABB colliders, particles, textures, the scene
; stack, the fixed timestep and the profiler.
#EndRegion

#include "../Vesper2D.au3"

Global Const $TAG_PLAYER = 1, $TAG_ENEMY = 2, $TAG_BULLET = 4

Global $tmArena = 0, $ePlayer = -1
Global $hp = 100, $score = 0, $kills = 0, $pairsSeen = 0, $gameOver = False
Global $texPlayer = -1, $texEnemy = -1, $texBullet = -1
Global $tSpawn = 0, $tFire = 0
Global $fAuto = False
Global $hArenaLog = 0
Global $sSavePath = @ScriptDir & "\arena_save.dat", $bSaveTested = False, $bLoadTried = False, $iSavedCount = -1

Main()
Exit 0

Func Main()
	$fAuto = _V2_AppParseArgs()
	If $fAuto Then $hArenaLog = FileOpen(@ScriptDir & "\Demo_Arena.log", 2)
	If Not _V2_AppInit("Vesper Arena " & $V2_VERSION, 960, 640) Then Exit 1
	_V2_PhysicsInit(64)
	_V2_InputWatch("r")
	_V2_InputWatch(0x74) ; F5 save
	_V2_InputWatch(0x78) ; F9 load
	Local $aLeft[2] = ["a", 0x25], $aRight[2] = ["d", 0x27], $aUp[2] = ["w", 0x26], $aDown[2] = ["s", 0x28]
	_V2_InputBind("left", $aLeft)
	_V2_InputBind("right", $aRight)
	_V2_InputBind("up", $aUp)
	_V2_InputBind("down", $aDown)
	_V2_SceneRegister("arena", "ArenaEnter", "ArenaUpdate", "ArenaDraw", "ArenaExit")
	_V2_ScenePush("arena")
	If $fAuto Then _V2_AppSetResult(False)
	_V2_AppRun()
	_V2_AppQuit()
	If $fAuto Then
		Local $aTS = _V2_TimeStats()
		ArenaLog("auto exit: frames=" & _V2_AppFrames() & " kills=" & $kills & " pairs=" & $pairsSeen & " score=" & $score & " | fps~" & $aTS[0] & " steps=" & $aTS[1] & " dropped=" & $aTS[2])
		If $hArenaLog Then FileClose($hArenaLog)
		Exit _V2_AppExitCode()
	EndIf
	Exit 0
EndFunc   ;==>Main

; The arena: a border, plus 2x2 pillars every 9 columns and 5 rows - built in code
; so the rows can never be unequal.
Func BuildArena()
	Local $aRows[25]
	For $r = 0 To 24
		Local $s = ""
		For $c = 0 To 39
			If $r = 0 Or $r = 24 Or $c = 0 Or $c = 39 Then
				$s &= "#"
			ElseIf Mod($r, 5) = 2 Or Mod($r, 5) = 3 Then
				If Mod($c, 9) = 4 Or Mod($c, 9) = 5 Then
					$s &= "="
				Else
					$s &= "."
				EndIf
			Else
				$s &= "."
			EndIf
		Next
		$aRows[$r] = $s
	Next
	Return _V2_TilemapFromStrings($aRows, 32)
EndFunc   ;==>BuildArena

Func ArenaEnter()
	_V2_WorldInit()
	_V2_ParticlesInit()
	_V2_RngSeed(4242)
	If $tmArena = 0 Then
		$tmArena = BuildArena()
		$texPlayer = _V2_TextureCreateCircle(20, 0x40E0FF)
		$texEnemy = _V2_TextureCreateCircle(16, 0xFF5050)
		$texBullet = _V2_TextureCreateCircle(6, 0xFFE060)
	EndIf
	$hp = 100
	$score = 0
	$kills = 0
	$pairsSeen = 0
	$gameOver = False
	$bSaveTested = False
	$bLoadTried = False
	$iSavedCount = -1
	$ePlayer = _V2_Spawn()
	_V2_SetTransform($ePlayer, 640, 400)
	_V2_SetCollider($ePlayer, $V2_SHAPE_AABB, 10, 10, 1)
	_V2_SetSprite($ePlayer, $texPlayer, 0, 0, 0, 0, 2)
	_V2_SetTag($ePlayer, $TAG_PLAYER)
	For $k = 1 To 3
		SpawnEnemy()
	Next
	$tSpawn = TimerInit()
	$tFire = TimerInit()
	Local $aInfo = _V2_TilemapInfo($tmArena)
	ArenaLog("enter: tilemap " & $aInfo[0] & "x" & $aInfo[1] & " tiles of " & $aInfo[2] & " px")
EndFunc   ;==>ArenaEnter

Func ArenaExit()
	ArenaLog("exit: score=" & $score & " kills=" & $kills & " pairs=" & $pairsSeen & " frames=" & _V2_AppFrames())
	If $fAuto Then FileDelete($sSavePath)
EndFunc   ;==>ArenaExit

; Reads "key=value" lines back from a world save.
Func RestoreExtra($sExtra)
	Local $aLines = StringSplit($sExtra, @CRLF, 2)
	For $l = 0 To UBound($aLines) - 1
		Local $aKV = StringSplit($aLines[$l], "=", 2)
		If UBound($aKV) < 2 Then ContinueLoop
		Switch $aKV[0]
			Case "score"
				$score = Int($aKV[1])
			Case "hp"
				$hp = Int($aKV[1])
		EndSwitch
	Next
EndFunc   ;==>RestoreExtra

; After a load the player may sit in another slot: find it by its tag.
Func ReacquirePlayer()
	Local $aQ = _V2_QueryTag($TAG_PLAYER)
	If UBound($aQ) > 0 Then
		$ePlayer = $aQ[0]
	Else
		$ePlayer = -1
	EndIf
EndFunc   ;==>ReacquirePlayer

Func ArenaUpdate()
	; restart
	If $gameOver And Not $fAuto And _V2_KeyPressed("r") Then
		ArenaExit()
		ArenaEnter()
		Return
	EndIf

	; --- the player ---
	Local $vx = 0, $vy = 0, $fNx = 0, $fNy = 0
	If Not $gameOver And _V2_Alive($ePlayer) Then
		If $fAuto Then
			; the bot walks toward the nearest enemy
			Local $iNear = NearestEnemy()
			If $iNear >= 0 Then
				Local $aT = _V2_GetTransform($iNear), $aP = _V2_GetTransform($ePlayer)
				_V2_Normalize($aT[0] - $aP[0], $aT[1] - $aP[1], $fNx, $fNy)
				$vx = $fNx * 150
				$vy = $fNy * 150
			EndIf
		Else
			If _V2_ActionDown("left") Then $vx -= 1
			If _V2_ActionDown("right") Then $vx += 1
			If _V2_ActionDown("up") Then $vy -= 1
			If _V2_ActionDown("down") Then $vy += 1
			If $vx <> 0 Or $vy <> 0 Then
				_V2_Normalize($vx, $vy, $fNx, $fNy)
				$vx = $fNx * 230
				$vy = $fNy * 230
			EndIf
		EndIf
		_V2_SetVelocity($ePlayer, $vx, $vy)
		_V2_TilemapMoveAabb($tmArena, $ePlayer)
	EndIf

	; --- the enemies chase the player ---
	Local $aPNow
	If _V2_Alive($ePlayer) Then $aPNow = _V2_GetTransform($ePlayer)
	For $id = 0 To _V2_MaxId() - 1
		If Not _V2_Alive($id) Then ContinueLoop
		If Not _V2_HasTag($id, $TAG_ENEMY) Then ContinueLoop
		If Not IsArray($aPNow) Then ExitLoop
		Local $aE = _V2_GetTransform($id)
		_V2_Normalize($aPNow[0] - $aE[0], $aPNow[1] - $aE[1], $fNx, $fNy)
		_V2_SetVelocity($id, $fNx * 90, $fNy * 90)
		_V2_TilemapMoveAabb($tmArena, $id)
	Next

	; --- the bullets fly, and die on a wall ---
	For $id = 0 To _V2_MaxId() - 1
		If Not _V2_Alive($id) Then ContinueLoop
		If Not _V2_HasTag($id, $TAG_BULLET) Then ContinueLoop
		Local $aB = _V2_TilemapMoveAabb($tmArena, $id)
		If $aB[0] Or $aB[1] Then
			Local $aT = _V2_GetTransform($id)
			_V2_ParticlesBurst($aT[0], $aT[1], 6, 90, 0.3, 0xFFE060, 1.5)
			_V2_Despawn($id)
		EndIf
	Next

	; --- ages the bullets ---
	_V2_SysLifetime($V2_FIXED_DT)

	; --- collisions: broad phase, then the game decides what a pair means ---
	_V2_HashRebuild()
	Local $iPairs = _V2_CollectPairs()
	$pairsSeen += $iPairs
	For $p = 0 To $iPairs - 1
		Local $ea = _V2_PairA($p), $eb = _V2_PairB($p)
		If Not _V2_Alive($ea) Or Not _V2_Alive($eb) Then ContinueLoop
		If Not _V2_Overlap($ea, $eb) Then ContinueLoop
		Local $ta = _V2_Tag($ea), $tb = _V2_Tag($eb)
		If ($ta = $TAG_BULLET And $tb = $TAG_ENEMY) Or ($tb = $TAG_BULLET And $ta = $TAG_ENEMY) Then
			; a bullet hit: both die, sparks, score
			Local $eBullet, $eEnemy
			If $ta = $TAG_BULLET Then
				$eBullet = $ea
				$eEnemy = $eb
			Else
				$eBullet = $eb
				$eEnemy = $ea
			EndIf
			Local $aPos = _V2_GetTransform($eEnemy)
			_V2_ParticlesBurst($aPos[0], $aPos[1], 14, 140, 0.5, 0xFF8040, 2)
			_V2_Despawn($eBullet)
			_V2_Despawn($eEnemy)
			$kills += 1
			$score += 10
		ElseIf ($ta = $TAG_PLAYER And $tb = $TAG_ENEMY) Or ($tb = $TAG_PLAYER And $ta = $TAG_ENEMY) Then
			; an enemy reaches the player: it dies, the player loses 10 hp
			Local $eEnemy
			If $ta = $TAG_ENEMY Then
				$eEnemy = $ea
			Else
				$eEnemy = $eb
			EndIf
			Local $aPos = _V2_GetTransform($eEnemy)
			_V2_ParticlesBurst($aPos[0], $aPos[1], 18, 160, 0.5, 0xFF5050, 2.5)
			_V2_Despawn($eEnemy)
			$hp -= 10
		ElseIf $ta = $TAG_ENEMY And $tb = $TAG_ENEMY Then
			_V2_PushApart($ea, $eb, 1)
		EndIf
	Next

	; --- the player is dead ---
	If $hp <= 0 And Not $gameOver Then
		$gameOver = True
		Local $aPos = _V2_GetTransform($ePlayer)
		_V2_ParticlesBurst($aPos[0], $aPos[1], 60, 220, 0.8, 0x40E0FF, 3)
		_V2_Despawn($ePlayer)
		$ePlayer = -1
		ArenaLog("game over: score=" & $score & " kills=" & $kills)
	EndIf

	; --- save / load: F5 saves, F9 loads (the world plus score and hp as extra text) ---
	If Not $fAuto Then
		If _V2_KeyPressed(0x74) Then
			If _V2_WorldSave($sSavePath, "score=" & $score & @CRLF & "hp=" & $hp) Then ArenaLog("saved to " & $sSavePath)
		EndIf
		If _V2_KeyPressed(0x78) Then
			Local $sLoaded = _V2_WorldLoad($sSavePath)
			If Not @error Then
				RestoreExtra($sLoaded)
				ReacquirePlayer()
				ArenaLog("loaded from " & $sSavePath)
			EndIf
		EndIf
	Else
		; the integration test: save after frame 40, load after frame 70, the counts
		; must match (state machine, not an exact frame number: a frame can run
		; several fixed steps, so an exact match could be missed)
		If $iSavedCount < 0 And _V2_AppFrames() >= 40 Then
			_V2_WorldSave($sSavePath, "score=" & $score & @CRLF & "hp=" & $hp)
			$iSavedCount = _V2_Count()
			ArenaLog("auto: saved " & $iSavedCount & " entities at frame " & _V2_AppFrames())
		ElseIf $iSavedCount > 0 And Not $bSaveTested And Not $bLoadTried And _V2_AppFrames() >= 70 Then
			$bLoadTried = True
			Local $sLoaded = _V2_WorldLoad($sSavePath)
			$bSaveTested = (@error = 0 And _V2_Count() = $iSavedCount And StringInStr($sLoaded, "score=") > 0)
			ArenaLog("auto: loaded, count=" & _V2_Count() & " expected=" & $iSavedCount & " tested=" & $bSaveTested)
		EndIf
	EndIf

	; --- spawns and firing ---
	If Not $gameOver And TimerDiff($tSpawn) > 1500 And CountEnemies() < 12 Then
		$tSpawn = TimerInit()
		SpawnEnemy()
	EndIf
	If Not $gameOver And TimerDiff($tFire) > 300 Then
		$tFire = TimerInit()
		FireBullet()
	EndIf
	_V2_ParticlesUpdate($V2_FIXED_DT, 60)

	; the -auto run is a real integration test: kills, pairs and frames must exist
	If $fAuto Then
		If Mod(_V2_AppFrames(), 60) = 0 Then ArenaLog("t=" & _V2_AppFrames() & " kills=" & $kills & " pairs=" & $pairsSeen & " hp=" & $hp & " entities=" & _V2_Count())
		_V2_AppSetResult($kills > 0 And $pairsSeen > 0 And $bSaveTested And _V2_AppFrames() > 30)
	EndIf
EndFunc   ;==>ArenaUpdate

Func ArenaDraw()
	; the camera follows the player, clamped to the map (1280 x 800 for 960 x 640)
	Local $fPx = 640, $fPy = 400
	If _V2_Alive($ePlayer) Then
		Local $aT = _V2_GetTransform($ePlayer)
		$fPx = $aT[0]
		$fPy = $aT[1]
	EndIf
	_V2_RenderSetCamera(_V2_Clamp($fPx - 480, 0, 1280 - 960), _V2_Clamp($fPy - 320, 0, 800 - 640))
	_V2_RenderTilemap($tmArena)
	_V2_RenderEntities(0) ; enemies
	_V2_RenderEntities(1) ; bullets
	_V2_RenderEntities(2) ; the player
	_V2_ParticlesDraw()
	Local $iHpShown = $hp > 0 ? $hp : 0
	_V2_RenderText("SCORE " & $score & "   HP " & $iHpShown & "   KILLS " & $kills, 10, 10, 0xFFFFFF)
	If $gameOver Then _V2_RenderText("GAME OVER - press R to restart", 380, 300, 0xFF6060)
EndFunc   ;==>ArenaDraw

Func NearestEnemy()
	If Not _V2_Alive($ePlayer) Then Return -1
	Local $aP = _V2_GetTransform($ePlayer), $fBest = 1e18, $iBest = -1
	For $id = 0 To _V2_MaxId() - 1
		If Not _V2_Alive($id) Then ContinueLoop
		If Not _V2_HasTag($id, $TAG_ENEMY) Then ContinueLoop
		Local $aT = _V2_GetTransform($id)
		Local $fD = _V2_Dist2($aP[0], $aP[1], $aT[0], $aT[1])
		If $fD < $fBest Then
			$fBest = $fD
			$iBest = $id
		EndIf
	Next
	Return $iBest
EndFunc   ;==>NearestEnemy

Func CountEnemies()
	Local $n = 0
	For $id = 0 To _V2_MaxId() - 1
		If _V2_Alive($id) And _V2_HasTag($id, $TAG_ENEMY) Then $n += 1
	Next
	Return $n
EndFunc   ;==>CountEnemies

Func SpawnEnemy()
	Local $aP
	If _V2_Alive($ePlayer) Then
		$aP = _V2_GetTransform($ePlayer)
	Else
		Local $aCenter[2] = [640, 400]
		$aP = $aCenter
	EndIf
	For $try = 1 To 12
		Local $fX = _V2_RngRange(60, 1220), $fY = _V2_RngRange(60, 740)
		If _V2_TilemapSolidAt($tmArena, $fX, $fY) Then ContinueLoop
		If _V2_Dist2($fX, $fY, $aP[0], $aP[1]) < 200 * 200 Then ContinueLoop
		Local $id = _V2_Spawn()
		_V2_SetTransform($id, $fX, $fY)
		_V2_SetCollider($id, $V2_SHAPE_AABB, 8, 8, 1)
		_V2_SetSprite($id, $texEnemy, 0, 0, 0, 0, 0)
		_V2_SetTag($id, $TAG_ENEMY)
		Return $id
	Next
	Return -1
EndFunc   ;==>SpawnEnemy

Func FireBullet()
	If Not _V2_Alive($ePlayer) Then Return
	Local $iNear = NearestEnemy()
	If $iNear < 0 Then Return
	Local $aP = _V2_GetTransform($ePlayer), $aT = _V2_GetTransform($iNear)
	Local $fNx, $fNy
	_V2_Normalize($aT[0] - $aP[0], $aT[1] - $aP[1], $fNx, $fNy)
	Local $id = _V2_Spawn()
	_V2_SetTransform($id, $aP[0], $aP[1])
	_V2_SetVelocity($id, $fNx * 420, $fNy * 420)
	_V2_SetCollider($id, $V2_SHAPE_CIRCLE, 3, 0, 1)
	_V2_SetSprite($id, $texBullet, 0, 0, 0, 0, 1)
	_V2_SetLifetime($id, 1.5)
	_V2_SetTag($id, $TAG_BULLET)
EndFunc   ;==>FireBullet

Func ArenaLog($s)
	If $hArenaLog Then FileWriteLine($hArenaLog, $s)
EndFunc   ;==>ArenaLog
