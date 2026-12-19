#Region ; V2_Core : constants, math, deterministic RNG, time, logging, profiling.
;
; The foundation of Vesper2D. Everything here is headless (no GUI), deterministic
; where it matters, and unit-tested by tests\Test_Vesper2D.au3.
;
; Conventions of the whole engine:
;   _V2_FnName   public functions
;   $V2_CONST     public constants
;   $__V2_...     internal state, never touch it from a game
;   flat arrays with an explicit stride for anything hot (AutoIt indexes
;   2D arrays through a slower path, and a flat row is cache friendly)
#EndRegion

#include-once

Global Const $V2_VERSION = "1.0.0"

; --- math constants -------------------------------------------------------------------------
Global Const $V2_PI = 3.14159265358979
Global Const $V2_TAU = 2 * $V2_PI
Global Const $V2_DEG2RAD = $V2_PI / 180
Global Const $V2_RAD2DEG = 180 / $V2_PI

; --- time -----------------------------------------------------------------------------------
Global Const $V2_FIXED_DT = 1 / 60 ; the simulation always advances by this step
Global Const $V2_MAX_STEPS = 5 ; beyond this a frame is dropped (spiral of death guard)

Global $__V2_TimeBase = 0, $__V2_TimeLast = 0, $__V2_TimeAcc = 0, $__V2_TimeFrame = 0
Global $__V2_TimeFpsAvg = 0, $__V2_TimeSteps = 0, $__V2_TimeDropped = 0

; --- RNG ------------------------------------------------------------------------------------
; xorshift32. AutoIt bit operations are signed 32-bit: the state is normalised back
; to 0..0xFFFFFFFF after every operation (see CONTINUATION_NOTES lesson 33).
Global $__V2_Rng = 2463534242

; --- logging --------------------------------------------------------------------------------
Global $__V2_LogFile = 0, $__V2_LogLines = 0, $__V2_LogTimer = 0

; --- profiler -------------------------------------------------------------------------------
Global $__V2_ProfNames[64], $__V2_ProfTotal[64], $__V2_ProfCount[64], $__V2_ProfStart[64], $__V2_ProfUsed = 0

; ############################################################################################
; math
; ############################################################################################

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_Clamp
; Description ...: Limits a value to an interval.
; ===============================================================================================================================
Func _V2_Clamp($fValue, $fMin, $fMax)
	If $fValue < $fMin Then Return $fMin
	If $fValue > $fMax Then Return $fMax
	Return $fValue
EndFunc   ;==>_V2_Clamp

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_Lerp
; Description ...: Linear interpolation, $fT = 0 gives $fA, 1 gives $fB.
; ===============================================================================================================================
Func _V2_Lerp($fA, $fB, $fT)
	Return $fA + ($fB - $fA) * $fT
EndFunc   ;==>_V2_Lerp

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_Len
; Description ...: Length of the 2D vector (x, y).
; ===============================================================================================================================
Func _V2_Len($fX, $fY)
	Return Sqrt($fX * $fX + $fY * $fY)
EndFunc   ;==>_V2_Len

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_Normalize
; Description ...: Normalises (x, y) into two output variables; a zero vector stays zero.
; Syntax ........: _V2_Normalize($fX, $fY, Byref $fNx, Byref $fNy)
; Return values .: The original length.
; ===============================================================================================================================
Func _V2_Normalize($fX, $fY, ByRef $fNx, ByRef $fNy)
	Local $fL = Sqrt($fX * $fX + $fY * $fY)
	If $fL > 0 Then
		$fNx = $fX / $fL
		$fNy = $fY / $fL
	Else
		$fNx = 0
		$fNy = 0
	EndIf
	Return $fL
EndFunc   ;==>_V2_Normalize

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_AngleNorm
; Description ...: Normalises an angle in degrees to 0..360.
; ===============================================================================================================================
Func _V2_AngleNorm($fDeg)
	$fDeg = Mod($fDeg, 360)
	If $fDeg < 0 Then $fDeg += 360
	Return $fDeg
EndFunc   ;==>_V2_AngleNorm

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_AngleTo
; Description ...: Angle in degrees from one point to another (0 = right, 90 = down, GDI axes).
; Syntax ........: _V2_AngleTo($fX0, $fY0, $fX1, $fY1)
; Return values .: An angle in 0..360.
; ===============================================================================================================================
Func _V2_AngleTo($fX0, $fY0, $fX1, $fY1)
	Local $fDx = $fX1 - $fX0, $fDy = $fY1 - $fY0
	If $fDx = 0 Then
		If $fDy >= 0 Then Return 90
		Return 270
	EndIf
	Local $fAng = ATan($fDy / $fDx) * $V2_RAD2DEG
	If $fDx < 0 Then $fAng += 180
	Return _V2_AngleNorm($fAng)
EndFunc   ;==>_V2_AngleTo

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_RotatePoint
; Description ...: Rotates a point around the origin, in degrees (GDI axes: Y grows down,
;                  a positive angle turns clockwise on screen).
; Syntax ........: _V2_RotatePoint($fX, $fY, $fAngleDeg, Byref $fRx, Byref $fRy)
; Return values .: Nothing; the result is in $fRx / $fRy.
; ===============================================================================================================================
Func _V2_RotatePoint($fX, $fY, $fAngleDeg, ByRef $fRx, ByRef $fRy)
	If $fAngleDeg = 0 Then
		$fRx = $fX
		$fRy = $fY
		Return
	EndIf
	Local $fRad = $fAngleDeg * $V2_DEG2RAD
	Local $fCos = Cos($fRad), $fSin = Sin($fRad)
	$fRx = $fX * $fCos - $fY * $fSin
	$fRy = $fX * $fSin + $fY * $fCos
EndFunc   ;==>_V2_RotatePoint

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_Dist2
; Description ...: Squared distance between two points (cheap for comparisons).
; ===============================================================================================================================
Func _V2_Dist2($fAx, $fAy, $fBx, $fBy)
	Return ($fBx - $fAx) * ($fBx - $fAx) + ($fBy - $fAy) * ($fBy - $fAy)
EndFunc   ;==>_V2_Dist2

; ############################################################################################
; collision primitives (also used by the tests as the reference implementation)
; ############################################################################################

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_AabbOverlap
; Description ...: True when two axis-aligned boxes overlap (edges touching count as overlap).
; Syntax ........: _V2_AabbOverlap($fAx0, $fAy0, $fAx1, $fAy1, $fBx0, $fBy0, $fBx1, $fBy1)
; ===============================================================================================================================
Func _V2_AabbOverlap($fAx0, $fAy0, $fAx1, $fAy1, $fBx0, $fBy0, $fBx1, $fBy1)
	If $fAx1 < $fBx0 Or $fBx1 < $fAx0 Then Return False
	If $fAy1 < $fBy0 Or $fBy1 < $fAy0 Then Return False
	Return True
EndFunc   ;==>_V2_AabbOverlap

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_CircleOverlap
; Description ...: True when two circles overlap.
; Syntax ........: _V2_CircleOverlap($fAx, $fAy, $fAr, $fBx, $fBy, $fBr)
; ===============================================================================================================================
Func _V2_CircleOverlap($fAx, $fAy, $fAr, $fBx, $fBy, $fBr)
	Local $fR = $fAr + $fBr
	Return _V2_Dist2($fAx, $fAy, $fBx, $fBy) <= $fR * $fR
EndFunc   ;==>_V2_CircleOverlap

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_CircleAabb
; Description ...: True when a circle overlaps an axis-aligned box.
; Syntax ........: _V2_CircleAabb($fCx, $fCy, $fCr, $fX0, $fY0, $fX1, $fY1)
; Remarks .......: The nearest point of the box to the centre decides: inside the box
;                  the distance is zero.
; ===============================================================================================================================
Func _V2_CircleAabb($fCx, $fCy, $fCr, $fX0, $fY0, $fX1, $fY1)
	Local $fNx = _V2_Clamp($fCx, $fX0, $fX1)
	Local $fNy = _V2_Clamp($fCy, $fY0, $fY1)
	Return _V2_Dist2($fCx, $fCy, $fNx, $fNy) <= $fCr * $fCr
EndFunc   ;==>_V2_CircleAabb

; ############################################################################################
; RNG
; ############################################################################################

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_RngSeed
; Description ...: Sets the global generator state (0 is replaced by a valid one).
; ===============================================================================================================================
Func _V2_RngSeed($iSeed)
	$__V2_Rng = BitAND($iSeed, 0x7FFFFFFF)
	If $__V2_Rng = 0 Then $__V2_Rng = 2463534242
EndFunc   ;==>_V2_RngSeed

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_RngNext
; Description ...: Advances the generator and returns a value in 0..0xFFFFFFFF.
; ===============================================================================================================================
Func _V2_RngNext()
	Local $i = $__V2_Rng
	$i = BitXOR($i, BitShift($i, -13))
	$i = BitAND($i, 0x7FFFFFFF) + BitAND(BitShift($i, 31), 1) * 2147483648
	$i = BitXOR($i, BitShift($i, 17))
	$i = BitAND($i, 0x7FFFFFFF) + BitAND(BitShift($i, 31), 1) * 2147483648
	$i = BitXOR($i, BitShift($i, -5))
	$i = BitAND($i, 0x7FFFFFFF) + BitAND(BitShift($i, 31), 1) * 2147483648
	$__V2_Rng = $i
	Return $i
EndFunc   ;==>_V2_RngNext

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_RngFloat
; Description ...: A float in [0, 1).
; ===============================================================================================================================
Func _V2_RngFloat()
	Return _V2_RngNext() / 4294967296
EndFunc   ;==>_V2_RngFloat

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_RngRange
; Description ...: A float in [$fMin, $fMax).
; ===============================================================================================================================
Func _V2_RngRange($fMin, $fMax)
	Return $fMin + ($fMax - $fMin) * _V2_RngFloat()
EndFunc   ;==>_V2_RngRange

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_RngInt
; Description ...: An integer in [$iMin, $iMax] (both bounds included).
; ===============================================================================================================================
Func _V2_RngInt($iMin, $iMax)
	If $iMax <= $iMin Then Return $iMin
	Return $iMin + Int(_V2_RngFloat() * ($iMax - $iMin + 1))
EndFunc   ;==>_V2_RngInt

; ############################################################################################
; time: fixed timestep with an accumulator (the classic "fix your timestep")
; ############################################################################################

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_TimeInit
; Description ...: Resets the frame clock.
; ===============================================================================================================================
Func _V2_TimeInit()
	$__V2_TimeBase = TimerInit()
	$__V2_TimeLast = 0
	$__V2_TimeAcc = 0
	$__V2_TimeFrame = 0
	$__V2_TimeFpsAvg = 0
	$__V2_TimeSteps = 0
	$__V2_TimeDropped = 0
EndFunc   ;==>_V2_TimeInit

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_TimeAdd
; Description ...: Adds a frame duration (seconds) to the accumulator, clamped to 0.25 s.
; Syntax ........: _V2_TimeAdd([$fDt = -1])
; Parameters ....: $fDt - Frame duration; -1 reads the real clock (the normal path),
;                  any other value is injected (deterministic tests).
; Return values .: The clamped frame duration actually added.
; ===============================================================================================================================
Func _V2_TimeAdd($fDt = -1)
	If $fDt < 0 Then
		Local $iNow = TimerDiff($__V2_TimeBase)
		$fDt = ($iNow - $__V2_TimeLast) / 1000
		$__V2_TimeLast = $iNow
	EndIf
	If $fDt < 0 Then $fDt = 0
	If $fDt > 0.25 Then $fDt = 0.25
	$__V2_TimeFrame = $fDt
	If $fDt > 0 Then
		If $__V2_TimeFpsAvg = 0 Then
			$__V2_TimeFpsAvg = 1 / $fDt
		Else
			$__V2_TimeFpsAvg = $__V2_TimeFpsAvg * 0.9 + (1 / $fDt) * 0.1
		EndIf
	EndIf
	$__V2_TimeAcc += $fDt
	Return $fDt
EndFunc   ;==>_V2_TimeAdd

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_TimeSteps
; Description ...: How many fixed updates this frame should run (capped, see _V2_TimeConsume).
; ===============================================================================================================================
Func _V2_TimeSteps()
	Local $iSteps = Int($__V2_TimeAcc / $V2_FIXED_DT)
	If $iSteps > $V2_MAX_STEPS Then
		; the game cannot keep up: drop the excess instead of spiralling
		$__V2_TimeDropped += $iSteps - $V2_MAX_STEPS
		$__V2_TimeAcc = $V2_MAX_STEPS * $V2_FIXED_DT
		$iSteps = $V2_MAX_STEPS
	EndIf
	Return $iSteps
EndFunc   ;==>_V2_TimeSteps

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_TimeConsume
; Description ...: Removes one fixed step from the accumulator; call after each update.
; ===============================================================================================================================
Func _V2_TimeConsume()
	$__V2_TimeAcc -= $V2_FIXED_DT
	$__V2_TimeSteps += 1
	If $__V2_TimeAcc < 0 Then $__V2_TimeAcc = 0
EndFunc   ;==>_V2_TimeConsume

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_TimeAlpha
; Description ...: The fraction of a step left in the accumulator, 0..1 - use it to
;                  interpolate the drawing between two simulation states.
; ===============================================================================================================================
Func _V2_TimeAlpha()
	Local $f = $__V2_TimeAcc / $V2_FIXED_DT
	If $f < 0 Then $f = 0
	If $f > 1 Then $f = 1
	Return $f
EndFunc   ;==>_V2_TimeAlpha

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_TimeStats
; Description ...: Returns [smoothed fps, fixed steps run, steps dropped].
; ===============================================================================================================================
Func _V2_TimeStats()
	Local $a[3] = [Round($__V2_TimeFpsAvg, 1), $__V2_TimeSteps, $__V2_TimeDropped]
	Return $a
EndFunc   ;==>_V2_TimeStats

; ############################################################################################
; logging
; ############################################################################################

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_LogInit
; Description ...: Opens a log file (overwrite) for _V2_Log.
; ===============================================================================================================================
Func _V2_LogInit($sPath)
	If $__V2_LogFile Then FileClose($__V2_LogFile)
	$__V2_LogFile = FileOpen($sPath, 2)
	$__V2_LogLines = 0
	$__V2_LogTimer = TimerInit()
	Return $__V2_LogFile <> 0
EndFunc   ;==>_V2_LogInit

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_Log
; Description ...: Writes a timestamped line to the log (silent without a log file).
;                  The engine never writes to the console: in a GUI app it goes nowhere.
; ===============================================================================================================================
Func _V2_Log($sMessage)
	$__V2_LogLines += 1
	If $__V2_LogFile Then FileWriteLine($__V2_LogFile, "[" & Round(TimerDiff($__V2_LogTimer) / 1000, 3) & " s] " & $sMessage)
EndFunc   ;==>_V2_Log

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_LogClose
; Description ...: Closes the log file.
; ===============================================================================================================================
Func _V2_LogClose()
	If $__V2_LogFile Then FileClose($__V2_LogFile)
	$__V2_LogFile = 0
EndFunc   ;==>_V2_LogClose

; ############################################################################################
; profiler: named sections, accumulated over the frame, rolling display
; ############################################################################################

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_ProfReset
; Description ...: Forgets every recorded section.
; ===============================================================================================================================
Func _V2_ProfReset()
	$__V2_ProfUsed = 0
EndFunc   ;==>_V2_ProfReset

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_ProfBegin
; Description ...: Starts (or restarts) a named section.
; ===============================================================================================================================
Func _V2_ProfBegin($sName)
	Local $iIdx = -1
	For $k = 0 To $__V2_ProfUsed - 1
		If $__V2_ProfNames[$k] = $sName Then
			$iIdx = $k
			ExitLoop
		EndIf
	Next
	If $iIdx = -1 Then
		If $__V2_ProfUsed >= 63 Then Return -1
		$iIdx = $__V2_ProfUsed
		$__V2_ProfNames[$iIdx] = $sName
		$__V2_ProfUsed += 1
	EndIf
	$__V2_ProfStart[$iIdx] = TimerInit()
	Return $iIdx
EndFunc   ;==>_V2_ProfBegin

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_ProfEnd
; Description ...: Stops a named section and accumulates its duration (ms).
; ===============================================================================================================================
Func _V2_ProfEnd($sName)
	For $k = 0 To $__V2_ProfUsed - 1
		If $__V2_ProfNames[$k] = $sName Then
			If $__V2_ProfStart[$k] Then
				$__V2_ProfTotal[$k] += TimerDiff($__V2_ProfStart[$k])
				$__V2_ProfCount[$k] += 1
				$__V2_ProfStart[$k] = 0
			EndIf
			Return
		EndIf
	Next
EndFunc   ;==>_V2_ProfEnd

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_ProfGet
; Description ...: Average milliseconds of a section since the last _V2_ProfReset, or -1.
; ===============================================================================================================================
Func _V2_ProfGet($sName)
	For $k = 0 To $__V2_ProfUsed - 1
		If $__V2_ProfNames[$k] = $sName Then
			If $__V2_ProfCount[$k] = 0 Then Return 0
			Return $__V2_ProfTotal[$k] / $__V2_ProfCount[$k]
		EndIf
	Next
	Return -1
EndFunc   ;==>_V2_ProfGet

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_ProfText
; Description ...: One-line summary of every section, e.g. "move 0.4 ms | collide 1.2 ms".
; ===============================================================================================================================
Func _V2_ProfText()
	Local $s = ""
	For $k = 0 To $__V2_ProfUsed - 1
		If $k > 0 Then $s &= "  |  "
		$s &= $__V2_ProfNames[$k] & " " & Round(_V2_ProfGet($__V2_ProfNames[$k]), 2) & " ms"
	Next
	Return $s
EndFunc   ;==>_V2_ProfText
