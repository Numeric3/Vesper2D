#Region ; V2_Particles : a fixed-capacity particle pool for effects (sparks, bursts, trails).
;
; Flat SoA arrays, swap-remove compaction - no allocation while the game runs.
#EndRegion

#include-once
#include "V2_Core.au3"
#include "V2_Render.au3"

Global Const $V2_MAX_PARTICLES = 1024
Global $__V2_ParX[$V2_MAX_PARTICLES], $__V2_ParY[$V2_MAX_PARTICLES]
Global $__V2_ParVx[$V2_MAX_PARTICLES], $__V2_ParVy[$V2_MAX_PARTICLES]
Global $__V2_ParLife[$V2_MAX_PARTICLES], $__V2_ParLife0[$V2_MAX_PARTICLES]
Global $__V2_ParCol[$V2_MAX_PARTICLES], $__V2_ParSize[$V2_MAX_PARTICLES]
Global $__V2_ParCount = 0

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_ParticlesInit
; Description ...: Empties the particle pool.
; ===============================================================================================================================
Func _V2_ParticlesInit()
	$__V2_ParCount = 0
EndFunc   ;==>_V2_ParticlesInit

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_ParticlesBurst
; Description ...: Spawns a radial burst of particles.
; Syntax ........: _V2_ParticlesBurst($fX, $fY, $iCount[, $fSpeed = 120[, $fLife = 0.6[, $iColor = 0xFFCC44[, $fSize = 2]]]])
; Parameters ....: $fX, $fY - World position.
;                  $iCount - Number of particles (clipped to the remaining capacity).
;                  $fSpeed - Base speed, world units per second.
;                  $fLife  - Lifetime, seconds.
;                  $iColor - 0xRRGGBB.
;                  $fSize  - Radius in world units.
; ===============================================================================================================================
Func _V2_ParticlesBurst($fX, $fY, $iCount, $fSpeed = 120, $fLife = 0.6, $iColor = 0xFFCC44, $fSize = 2)
	For $k = 1 To $iCount
		If $__V2_ParCount >= $V2_MAX_PARTICLES Then Return
		Local $i = $__V2_ParCount
		Local $fAng = _V2_RngFloat() * $V2_TAU
		Local $fSp = $fSpeed * (0.4 + _V2_RngFloat() * 0.6)
		$__V2_ParX[$i] = $fX
		$__V2_ParY[$i] = $fY
		$__V2_ParVx[$i] = Cos($fAng) * $fSp
		$__V2_ParVy[$i] = Sin($fAng) * $fSp
		$__V2_ParLife[$i] = $fLife * (0.6 + _V2_RngFloat() * 0.4)
		$__V2_ParLife0[$i] = $__V2_ParLife[$i]
		$__V2_ParCol[$i] = $iColor
		$__V2_ParSize[$i] = $fSize
		$__V2_ParCount += 1
	Next
EndFunc   ;==>_V2_ParticlesBurst

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_ParticlesUpdate
; Description ...: One fixed step: integrate, age, compact the dead ones.
; Parameters ....: $fDt - Step duration; $fGravity - vertical acceleration, units per second^2.
; ===============================================================================================================================
Func _V2_ParticlesUpdate($fDt, $fGravity = 200)
	Local $n = 0
	For $i = 0 To $__V2_ParCount - 1
		Local $fLife = $__V2_ParLife[$i] - $fDt
		If $fLife > 0 Then
			Local $fVx = $__V2_ParVx[$i], $fVy = $__V2_ParVy[$i] + $fGravity * $fDt
			Local $fX = $__V2_ParX[$i] + $fVx * $fDt, $fY = $__V2_ParY[$i] + $fVy * $fDt
			$__V2_ParX[$n] = $fX
			$__V2_ParY[$n] = $fY
			$__V2_ParVx[$n] = $fVx
			$__V2_ParVy[$n] = $fVy
			$__V2_ParLife[$n] = $fLife
			$__V2_ParLife0[$n] = $__V2_ParLife0[$i]
			$__V2_ParCol[$n] = $__V2_ParCol[$i]
			$__V2_ParSize[$n] = $__V2_ParSize[$i]
			$n += 1
		EndIf
	Next
	$__V2_ParCount = $n
EndFunc   ;==>_V2_ParticlesUpdate

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_ParticlesDraw
; Description ...: Draws every particle in world space through the renderer (V2_Render.au3).
; ===============================================================================================================================
Func _V2_ParticlesDraw()
	For $i = 0 To $__V2_ParCount - 1
		Local $fRatio = $__V2_ParLife[$i] / $__V2_ParLife0[$i]
		_V2_RenderCircle($__V2_ParX[$i], $__V2_ParY[$i], $__V2_ParSize[$i] * (0.3 + $fRatio), $__V2_ParCol[$i], True)
	Next
EndFunc   ;==>_V2_ParticlesDraw

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_ParticlesCount
; Description ...: Living particles.
; ===============================================================================================================================
Func _V2_ParticlesCount()
	Return $__V2_ParCount
EndFunc   ;==>_V2_ParticlesCount
