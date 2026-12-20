#Region ; Test_Vesper2D : headless unit tests of the Vesper2D engine.
;
; Usage:  AutoIt3.exe Test_Vesper2D.au3
; Exit:   0 = all checks passed, 1 = at least one failure.
; Details go to Test_Vesper2D.log next to this script.
#EndRegion

#include "../Vesper2D.au3"

Global $iPass = 0, $iFail = 0
Global $hLog = FileOpen(@ScriptDir & "\Test_Vesper2D.log", 2)

LogLine("Vesper2D " & $V2_VERSION & " - " & (@AutoItX64 ? "x64" : "x86") & " - AutoIt " & @AutoItVersion)

; ############################################################################################
; math
; ############################################################################################
Check(_V2_Clamp(5, 0, 3) = 3, "Clamp: above")
Check(_V2_Clamp(-5, 0, 3) = 0, "Clamp: below")
Check(_V2_Clamp(2, 0, 3) = 2, "Clamp: inside")
Check(_V2_Lerp(10, 20, 0.25) = 12.5, "Lerp: quarter")
Check(Abs(_V2_Len(3, 4) - 5) < 1e-9, "Len: 3-4-5")
Local $fNx, $fNy
Check(Abs(_V2_Normalize(3, 4, $fNx, $fNy) - 5) < 1e-9 And Abs($fNx - 0.6) < 1e-9 And Abs($fNy - 0.8) < 1e-9, "Normalize: 3-4")
_V2_Normalize(0, 0, $fNx, $fNy)
Check($fNx = 0 And $fNy = 0, "Normalize: zero stays zero")
Check(_V2_AngleNorm(-90) = 270, "AngleNorm: -90 -> 270")
Check(_V2_AngleNorm(450) = 90, "AngleNorm: 450 -> 90")
Check(_V2_Dist2(0, 0, 3, 4) = 25, "Dist2: 3-4")

; ############################################################################################
; collision primitives
; ############################################################################################
Check(_V2_AabbOverlap(0, 0, 10, 10, 5, 5, 15, 15), "AABB: overlapping")
Check(Not _V2_AabbOverlap(0, 0, 10, 10, 11, 0, 20, 10), "AABB: disjoint")
Check(_V2_AabbOverlap(0, 0, 10, 10, 10, 10, 20, 20), "AABB: touching edges count")
Check(_V2_AabbOverlap(0, 0, 10, 10, 2, 2, 4, 4), "AABB: contained")
Check(_V2_CircleOverlap(0, 0, 5, 8, 0, 5), "Circle: overlapping")
Check(Not _V2_CircleOverlap(0, 0, 5, 11, 0, 5), "Circle: disjoint")
Check(_V2_CircleOverlap(0, 0, 5, 10, 0, 5), "Circle: touching")
Check(_V2_CircleAabb(5, 5, 3, 0, 0, 10, 10), "CircleAABB: centre inside")
Check(_V2_CircleAabb(11, 5, 3, 0, 0, 10, 10), "CircleAABB: near the edge")
Check(Not _V2_CircleAabb(15, 5, 3, 0, 0, 10, 10), "CircleAABB: far")
Check(_V2_CircleAabb(11, 11, 3, 0, 0, 10, 10), "CircleAABB: corner (diagonal distance)")

; ############################################################################################
; RNG
; ############################################################################################
_V2_RngSeed(42)
Local $aSeq1[8]
For $k = 0 To 7
	$aSeq1[$k] = _V2_RngNext()
Next
_V2_RngSeed(42)
Local $bSame = True
For $k = 0 To 7
	If _V2_RngNext() <> $aSeq1[$k] Then $bSame = False
Next
Check($bSame, "RNG: same seed, same sequence")
_V2_RngSeed(43)
Check(_V2_RngNext() <> $aSeq1[0], "RNG: different seed, different sequence")
_V2_RngSeed(7)
Local $bRange = True, $iMaxSeen = 0
For $k = 1 To 2000
	Local $iV = _V2_RngNext()
	If $iV < 0 Or $iV > 4294967295 Then $bRange = False
	If $iV > $iMaxSeen Then $iMaxSeen = $iV
Next
Check($bRange, "RNG: 2000 values in 0..0xFFFFFFFF")
Check($iMaxSeen > 2147483648, "RNG: values above 2^31 exist (no signed truncation)")
_V2_RngSeed(7)
Local $bFloat = True
For $k = 1 To 2000
	Local $f = _V2_RngFloat()
	If $f < 0 Or $f >= 1 Then $bFloat = False
Next
Check($bFloat, "RNG: 2000 floats in [0, 1)")
_V2_RngSeed(1)
Local $bInt = True
For $k = 1 To 2000
	Local $iW = _V2_RngInt(10, 20)
	If $iW < 10 Or $iW > 20 Then $bInt = False
Next
Check($bInt, "RNG: _V2_RngInt stays in [10, 20]")

; ############################################################################################
; time: fixed timestep, spiral guard, alpha
; ############################################################################################
_V2_TimeInit()
For $k = 1 To 3
	_V2_TimeAdd(0.02)
Next
Check(_V2_TimeSteps() = 3, "Time: 3 x 0.02 s -> 3 steps (accumulator)")
For $k = 1 To 3
	_V2_TimeConsume()
Next
Check(_V2_TimeSteps() = 0, "Time: consumed steps leave nothing")
_V2_TimeInit()
_V2_TimeAdd($V2_FIXED_DT / 2)
Check(_V2_TimeSteps() = 0, "Time: half a step does not run")
Check(Abs(_V2_TimeAlpha() - 0.5) < 0.01, "Time: alpha is 0.5 after half a step")
_V2_TimeInit()
_V2_TimeAdd(1.0)
Check(_V2_TimeSteps() = $V2_MAX_STEPS, "Time: a long frame is capped")
Local $aTimeStats = _V2_TimeStats()
Check($aTimeStats[2] > 0, "Time: dropped steps are reported")

; ############################################################################################
; world: entities, components, systems
; ############################################################################################
_V2_WorldInit()
Local $e1 = _V2_Spawn(), $e2 = _V2_Spawn(), $e3 = _V2_Spawn()
Check($e1 = 0 And $e2 = 1 And $e3 = 2, "World: sequential ids")
Check(_V2_Count() = 3, "World: three alive")
_V2_Despawn($e2)
Check(_V2_Count() = 2 And Not _V2_Alive($e2), "World: despawn")
Local $e4 = _V2_Spawn()
Check($e4 = $e2, "World: a freed slot is reused")
_V2_SetTransform($e1, 10, 20, 90)
Check(_V2_Has($e1, $V2_HAS_TRANSFORM), "World: mask after SetTransform")
Check(Not _V2_Has($e1, $V2_HAS_VELOCITY), "World: mask without velocity")
_V2_SetVelocity($e1, 60, -30)
_V2_SysMovement(0.5)
Local $aT = _V2_GetTransform($e1)
Check($aT[0] = 40 And $aT[1] = 5 And $aT[2] = 90, "World: movement integrates velocity")
_V2_SetLifetime($e3, 0.1)
For $k = 1 To 7
	_V2_SysLifetime(1 / 60)
Next
Check(Not _V2_Alive($e3), "World: lifetime expires")
_V2_SetAnimator($e1, 4, 10)
_V2_SysAnimation(0.15)
Local $aT2 = _V2_GetTransform($e1)
Check($aT2[0] = 40, "World: animation does not move anything")
_V2_SetTag($e1, 1)
_V2_AddTag($e4, 2)
Check(_V2_HasTag($e1, 1) And _V2_HasTag($e4, 2), "World: tags")
Local $aQ = _V2_QueryTag(1)
Check(UBound($aQ) = 1 And $aQ[0] = $e1, "World: tag query")

; ############################################################################################
; spatial hash: the pair list must equal the brute-force result
; ############################################################################################
_V2_WorldInit()
_V2_PhysicsInit(64)
For $k = 1 To 120
	Local $id = _V2_Spawn()
	_V2_SetTransform($id, _V2_RngRange(0, 400), _V2_RngRange(0, 400))
	_V2_SetCollider($id, $V2_SHAPE_AABB, _V2_RngRange(4, 12), _V2_RngRange(4, 12), 1)
Next
_V2_HashRebuild()
Local $n = _V2_CollectPairs()
Local $aHashPairs[$n]
For $k = 0 To $n - 1
	Local $a = _V2_PairA($k), $b = _V2_PairB($k)
	$aHashPairs[$k] = ($a < $b ? $a & ":" & $b : $b & ":" & $a)
Next
Local $bPairsEqual = True, $iBruteCount = 0
For $i = 0 To _V2_MaxId() - 1
	If Not _V2_Alive($i) Then ContinueLoop
	For $j = $i + 1 To _V2_MaxId() - 1
		If Not _V2_Alive($j) Then ContinueLoop
		Local $bOverlap = _V2_Overlap($i, $j)
		If $bOverlap Then $iBruteCount += 1
	Next
Next
; the pair list is bounds-based while _V2_Overlap is exact: with AABB colliders
; both are the same test, so the counts must match
Check($n = $iBruteCount, "Hash: pair count equals brute force (" & $n & " vs " & $iBruteCount & ")")
Local $bAllReal = True
For $k = 0 To $n - 1
	If Not _V2_Overlap(_V2_PairA($k), _V2_PairB($k)) Then $bAllReal = False
Next
Check($bAllReal, "Hash: every listed pair really overlaps")
Local $sSeen = "|"
Local $bUnique = True
For $k = 0 To $n - 1
	Local $s = _V2_PairA($k) & ":" & _V2_PairB($k)
	If StringInStr($sSeen, "|" & $s & "|") Then $bUnique = False
	$sSeen &= $s & "|"
Next
Check($bUnique, "Hash: no duplicate pair")

; filtered rebuild + query (the extension used by the Survivors game)
_V2_WorldInit()
_V2_PhysicsInit(64)
Local $hEntA = _V2_Spawn(), $hEntB = _V2_Spawn(), $hEntC = _V2_Spawn()
_V2_SetTransform($hEntA, 100, 100)
_V2_SetCollider($hEntA, $V2_SHAPE_AABB, 8, 8, 1)
_V2_SetTransform($hEntB, 110, 100)
_V2_SetCollider($hEntB, $V2_SHAPE_AABB, 8, 8, 2)
_V2_SetTransform($hEntC, 900, 900)
_V2_SetCollider($hEntC, $V2_SHAPE_AABB, 8, 8, 1)
_V2_HashRebuild(2) ; only the layer 2 entities
Local $aHqOut[16]
Local $iHqN = _V2_HashQuery(90, 90, 130, 110, $aHqOut)
Local $bHqFoundB = False, $bHqFoundA = False
For $kHq = 0 To $iHqN - 1
	If $aHqOut[$kHq] = $hEntB Then $bHqFoundB = True
	If $aHqOut[$kHq] = $hEntA Then $bHqFoundA = True
Next
Check($iHqN = 1 And $bHqFoundB And Not $bHqFoundA, "Hash: a filtered rebuild only inserts the requested layer")
$iHqN = _V2_HashQuery(880, 880, 920, 920, $aHqOut)
Check($iHqN = 0, "Hash: the query is limited to the rebuilt entities")
_V2_HashRebuild() ; everything again
$iHqN = _V2_HashQuery(90, 90, 130, 110, $aHqOut)
Check($iHqN = 2, "Hash: the default rebuild inserts every layer")

; PushApart: two boxes half 8, centres 12 apart -> 4 of penetration
_V2_WorldInit()
Local $ba = _V2_Spawn(), $bb = _V2_Spawn()
_V2_SetTransform($ba, 0, 0)
_V2_SetTransform($bb, 12, 0)
_V2_SetCollider($ba, $V2_SHAPE_AABB, 8, 8)
_V2_SetCollider($bb, $V2_SHAPE_AABB, 8, 8)
Check(_V2_PushApart($ba, $bb) = 1, "Physics: PushApart reports a push")
Local $aTa = _V2_GetTransform($ba), $aTb = _V2_GetTransform($bb)
Check(Abs($aTb[0] - $aTa[0]) >= 16, "Physics: boxes are separated")
_V2_SetTransform($bb, 100, 0)
Check(_V2_PushApart($ba, $bb) = 0, "Physics: no push when apart")

; two entities 200 apart: no pair at all
_V2_WorldInit()
_V2_PhysicsInit(64)
Local $fa = _V2_Spawn(), $fb = _V2_Spawn()
_V2_SetTransform($fa, 0, 0)
_V2_SetTransform($fb, 200, 0)
_V2_SetCollider($fa, $V2_SHAPE_AABB, 8, 8)
_V2_SetCollider($fb, $V2_SHAPE_AABB, 8, 8)
_V2_HashRebuild()
Check(_V2_CollectPairs() = 0, "Hash: distant entities are not paired")

; ############################################################################################
; tilemap
; ############################################################################################
_V2_WorldInit()
Local $aRows[3] = [".....", "..#..", "....."]
Local $tm = _V2_TilemapFromStrings($aRows, 20)
Check($tm >= 0, "Tilemap: created")
Check(_V2_TilemapSolidAt($tm, 50, 30), "Tilemap: wall cell is solid")
Check(Not _V2_TilemapSolidAt($tm, 10, 10), "Tilemap: empty cell is not solid")
Check(_V2_TilemapSolidAt($tm, -5, 10), "Tilemap: out of bounds is solid")
Check(_V2_TilemapRectSolid($tm, 30, 15, 55, 35), "Tilemap: rect over a wall")
Check(Not _V2_TilemapRectSolid($tm, 0, 0, 15, 15), "Tilemap: rect in the open")
Local $ep = _V2_Spawn()
_V2_SetTransform($ep, 30, 30)
_V2_SetCollider($ep, $V2_SHAPE_AABB, 5, 5)
_V2_SetVelocity($ep, 600, 0)
Local $aBlock = _V2_TilemapMoveAabb($tm, $ep, 0.1) ; would go to 90
Check($aBlock[0] = 1, "Tilemap: X move blocked by a wall")
Local $aEpT = _V2_GetTransform($ep)
Check($aEpT[0] < 40, "Tilemap: entity stays before the wall")
Local $aEpV = _V2_GetVelocity($ep)
Check($aEpV[0] = 0, "Tilemap: blocked axis velocity zeroed")
_V2_SetVelocity($ep, 0, 600)
$aBlock = _V2_TilemapMoveAabb($tm, $ep, 0.01)
Check($aBlock[1] = 0, "Tilemap: Y move slides freely")

; ############################################################################################
; input: injected states, edges, actions
; ############################################################################################
_V2_InputInit()
_V2_InputBind("fire", "a")
_V2_InputInject("a", True)
Check(_V2_KeyDown("a"), "Input: key down")
Check(_V2_KeyPressed("a"), "Input: pressed on the first frame")
_V2_InputInject("a", True)
Check(Not _V2_KeyPressed("a"), "Input: not pressed again while held")
Check(_V2_ActionDown("fire"), "Input: action follows its key")
_V2_InputInject("a", False)
Check(_V2_KeyReleased("a"), "Input: released")
Check(Not _V2_ActionDown("fire"), "Input: action released")

; ############################################################################################
; particles
; ############################################################################################
_V2_ParticlesInit()
_V2_RngSeed(5)
_V2_ParticlesBurst(100, 100, 50, 100, 0.5, 0xFF0000, 2)
Check(_V2_ParticlesCount() = 50, "Particles: burst spawns")
_V2_ParticlesUpdate(1.0)
Check(_V2_ParticlesCount() = 0, "Particles: all expire after their life")

; ############################################################################################
; simulation determinism: same seed, same steps, same state
; ############################################################################################
Func SimHash()
	Local $h = 0
	For $id = 0 To _V2_MaxId() - 1
		If Not _V2_Alive($id) Then ContinueLoop
		Local $a = _V2_GetTransform($id)
		$h = Mod($h * 31 + Int($a[0] * 1000) + Int($a[1] * 7919), 1000000007)
	Next
	Return $h
EndFunc

Func SimRun()
	_V2_WorldInit()
	_V2_RngSeed(999)
	For $k = 1 To 40
		Local $id = _V2_Spawn()
		_V2_SetTransform($id, _V2_RngRange(0, 100), _V2_RngRange(0, 100))
		_V2_SetVelocity($id, _V2_RngRange(-50, 50), _V2_RngRange(-50, 50))
	Next
	For $s = 1 To 60
		_V2_WorldUpdate($V2_FIXED_DT)
	Next
	Return SimHash()
EndFunc

Local $h1 = SimRun(), $h2 = SimRun()
Check($h1 = $h2, "Determinism: two identical runs give the same state hash (" & $h1 & ")")

; ############################################################################################
; rotation helper
; ############################################################################################
Local $fRx, $fRy
_V2_RotatePoint(1, 0, 0, $fRx, $fRy)
Check($fRx = 1 And $fRy = 0, "Rotate: 0 degrees is identity")
_V2_RotatePoint(1, 0, 90, $fRx, $fRy)
Check(Abs($fRx) < 1e-9 And Abs($fRy - 1) < 1e-9, "Rotate: 90 degrees turns (1,0) into (0,1)")
_V2_RotatePoint(2, 0, 180, $fRx, $fRy)
Check(Abs($fRx + 2) < 1e-9 And Abs($fRy) < 1e-9, "Rotate: 180 degrees flips")
_V2_RotatePoint(3, 4, 37, $fRx, $fRy)
Check(Abs(Sqrt($fRx * $fRx + $fRy * $fRy) - 5) < 1e-9, "Rotate: the length is preserved")

; ############################################################################################
; world save / load
; ############################################################################################
_V2_WorldInit()
Local $sA = _V2_Spawn(), $sB = _V2_Spawn(), $sC = _V2_Spawn()
_V2_SetTransform($sA, 12.5, -3.25, 45)
_V2_SetVelocity($sA, 1.5, -2.5, 0.5)
_V2_SetCollider($sA, $V2_SHAPE_CIRCLE, 7, 0, 3)
_V2_SetAnimator($sA, 4, 12)
_V2_SetLifetime($sA, 2.5)
_V2_SetTag($sA, 5)
_V2_SetTransform($sC, 100, 200)
_V2_Despawn($sB)
_V2_RngSeed(4242)
Local $sSaveFile = @TempDir & "\v2_test_world.dat"
_V2_WorldSave($sSaveFile, "score=42" & @CRLF & "hp=7")
Local $iRngExpected = _V2_RngNext()
_V2_WorldInit()
_V2_Spawn() ; junk that the load must erase
Local $sExtra = _V2_WorldLoad($sSaveFile)
Check(@error = 0, "Save: load succeeds")
Check(_V2_Count() = 2, "Save: entity count restored")
Check($sExtra = "score=42" & @CRLF & "hp=7", "Save: extra game text round-trips")
Local $aSvT = _V2_GetTransform($sA)
Check($aSvT[0] = 12.5 And $aSvT[1] = -3.25 And $aSvT[2] = 45, "Save: transform restored")
Local $aSvV = _V2_GetVelocity($sA)
Check($aSvV[0] = 1.5 And $aSvV[2] = 0.5, "Save: velocity restored")
Check(_V2_Has($sA, $V2_HAS_ANIMATOR + $V2_HAS_LIFETIME), "Save: component mask restored")
Check(_V2_Tag($sA) = 5, "Save: tag restored")
Check(_V2_RngNext() = $iRngExpected, "Save: RNG state restored")
Local $sNew = _V2_Spawn()
Check($sNew = $sB, "Save: a dead slot is reused after load")
Local $sForeign = @TempDir & "\v2_test_foreign.txt"
Local $hForeign = FileOpen($sForeign, 2)
FileWriteLine($hForeign, "not a world file")
FileClose($hForeign)
Local $sBad = _V2_WorldLoad($sForeign)
Check(@error = 2, "Save: a foreign file is refused")
FileDelete($sSaveFile)
FileDelete($sForeign)

; ############################################################################################
; audio (the checks are skipped when the machine has no audio device)
; ############################################################################################
Local $sWav = @TempDir & "\v2_test_tone.wav"
Check(_V2_AudioWavCreate($sWav, 440, 2000) = 1, "Audio: WAV generated")
Check(FileGetSize($sWav) > 44, "Audio: WAV has a header and samples")
Local $bAudioOk = _V2_MusicPlay($sWav, False)
If $bAudioOk Then
	Check(_V2_MusicStatus() = "playing", "Audio: music plays")
	Sleep(250)
	Check(_V2_MusicPosition() > 0, "Audio: position advances")
	_V2_MusicPause()
	Check(_V2_MusicStatus() = "paused", "Audio: pause")
	_V2_MusicResume()
	Check(_V2_MusicStatus() = "playing", "Audio: resume")
	_V2_MusicStop()
	Check(_V2_MusicStatus() = "stopped", "Audio: stop")
Else
	LogLine("SKIP  Audio: no audio device available")
EndIf
Local $sSfx = @TempDir & "\v2_test_sfx.wav"
_V2_AudioWavCreate($sSfx, 880, 150)
Local $iSfx = _V2_SfxPlay($sSfx)
Check($iSfx >= 0, "Audio: sfx channel")
If $iSfx >= 0 Then
	Sleep(400)
	_V2_AudioUpdate() ; recycles the finished channel
	Local $iSfx2 = _V2_SfxPlay($sSfx)
	Check($iSfx2 = 0, "Audio: the finished channel is reused")
EndIf
_V2_AudioShutdown()
FileDelete($sWav)
FileDelete($sSfx)

; ############################################################################################
; summary
; ############################################################################################
LogLine("")
LogLine($iPass & " passed, " & $iFail & " failed")
FileClose($hLog)
ConsoleWrite($iPass & " passed, " & $iFail & " failed" & @CRLF)
Exit $iFail > 0 ? 1 : 0

Func Check($bCond, $sName)
	If $bCond Then
		$iPass += 1
		LogLine("PASS  " & $sName)
	Else
		$iFail += 1
		LogLine("FAIL  " & $sName)
	EndIf
EndFunc   ;==>Check

Func LogLine($s)
	FileWriteLine($hLog, $s)
EndFunc   ;==>LogLine
