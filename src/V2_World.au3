#Region ; V2_World : entities, components and the simulation systems.
;
; Data-oriented, deliberately:
;   - entities are integer slots (0..$V2_MAX_ENTITIES-1), reused through a free
;     list; a slot is never moved, so a reference stays valid until despawn;
;   - every component is a FLAT array with a stride (SoA): a system walks one
;     array in index order, which is the fastest AutoIt can do;
;   - a bit mask per entity says which components it has, so a system skips the
;     others with a single BitAND.
;
; The game composes entities with the setters below and lets the engine run its
; systems (_V2_WorldUpdate); it can also read the global arrays directly in its
; own update - that is the documented fast path.
#EndRegion

#include-once
#include "V2_Core.au3"

Global Const $V2_MAX_ENTITIES = 4096

; component bits ($__V2_Mask)
Global Const $V2_HAS_TRANSFORM = 1
Global Const $V2_HAS_VELOCITY = 2
Global Const $V2_HAS_SPRITE = 4
Global Const $V2_HAS_COLLIDER = 8
Global Const $V2_HAS_ANIMATOR = 16
Global Const $V2_HAS_LIFETIME = 32

; strides and field indexes
Global Const $V2_S_TRANSFORM = 3
Global Const $V2_T_X = 0, $V2_T_Y = 1, $V2_T_ANGLE = 2
Global Const $V2_S_VELOCITY = 3
Global Const $V2_V_VX = 0, $V2_V_VY = 1, $V2_V_AV = 2
Global Const $V2_S_SPRITE = 7
Global Const $V2_SP_TEX = 0, $V2_SP_X = 1, $V2_SP_Y = 2, $V2_SP_W = 3, $V2_SP_H = 4, $V2_SP_LAYER = 5, $V2_SP_FLAGS = 6
Global Const $V2_S_COLLIDER = 4
Global Const $V2_C_SHAPE = 0, $V2_C_A = 1, $V2_C_B = 2, $V2_C_LAYER = 3
Global Const $V2_SHAPE_AABB = 0, $V2_SHAPE_CIRCLE = 1
Global Const $V2_S_ANIMATOR = 4
Global Const $V2_A_FRAMES = 0, $V2_A_FPS = 1, $V2_A_TIMER = 2, $V2_A_CURRENT = 3
Global Const $V2_S_LIFETIME = 1

; --- internal state -------------------------------------------------------------------------
Global $__V2_Alive[$V2_MAX_ENTITIES]
Global $__V2_Mask[$V2_MAX_ENTITIES]
Global $__V2_Tag[$V2_MAX_ENTITIES]
Global $__V2_Free[$V2_MAX_ENTITIES], $__V2_FreeTop = 0
Global $__V2_Next = 0, $__V2_Used = 0
Global $__V2_Transform[$V2_MAX_ENTITIES * $V2_S_TRANSFORM]
Global $__V2_Velocity[$V2_MAX_ENTITIES * $V2_S_VELOCITY]
Global $__V2_Sprite[$V2_MAX_ENTITIES * $V2_S_SPRITE]
Global $__V2_Collider[$V2_MAX_ENTITIES * $V2_S_COLLIDER]
Global $__V2_Animator[$V2_MAX_ENTITIES * $V2_S_ANIMATOR]
Global $__V2_Lifetime[$V2_MAX_ENTITIES]

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_WorldInit
; Description ...: Empties the world (entities, components, tags).
; ===============================================================================================================================
Func _V2_WorldInit()
	$__V2_Next = 0
	$__V2_Used = 0
	$__V2_FreeTop = 0
EndFunc   ;==>_V2_WorldInit

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_Spawn
; Description ...: Creates an entity.
; Return values .: The entity id, or -1 when the world is full.
; ===============================================================================================================================
Func _V2_Spawn()
	Local $id
	If $__V2_FreeTop > 0 Then
		$__V2_FreeTop -= 1
		$id = $__V2_Free[$__V2_FreeTop]
	Else
		If $__V2_Next >= $V2_MAX_ENTITIES Then Return -1
		$id = $__V2_Next
		$__V2_Next += 1
	EndIf
	$__V2_Alive[$id] = 1
	$__V2_Mask[$id] = 0
	$__V2_Tag[$id] = 0
	$__V2_Used += 1
	Return $id
EndFunc   ;==>_V2_Spawn

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_Despawn
; Description ...: Destroys an entity and frees its slot for reuse.
; Return values .: 1, or 0 for an unknown entity.
; ===============================================================================================================================
Func _V2_Despawn($id)
	If $id < 0 Or $id >= $__V2_Next Or Not $__V2_Alive[$id] Then Return 0
	$__V2_Alive[$id] = 0
	$__V2_Mask[$id] = 0
	$__V2_Tag[$id] = 0
	$__V2_Free[$__V2_FreeTop] = $id
	$__V2_FreeTop += 1
	$__V2_Used -= 1
	Return 1
EndFunc   ;==>_V2_Despawn

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_Alive
; Description ...: True when the entity exists.
; ===============================================================================================================================
Func _V2_Alive($id)
	If $id < 0 Or $id >= $__V2_Next Then Return False
	Return $__V2_Alive[$id] <> 0
EndFunc   ;==>_V2_Alive

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_Count
; Description ...: Number of living entities.
; ===============================================================================================================================
Func _V2_Count()
	Return $__V2_Used
EndFunc   ;==>_V2_Count

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_MaxId
; Description ...: One past the highest slot ever used - the bound of an iteration
;                  over entities (skip dead ones with _V2_Alive).
; ===============================================================================================================================
Func _V2_MaxId()
	Return $__V2_Next
EndFunc   ;==>_V2_MaxId

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_Has
; Description ...: True when the entity has all the components of a mask.
; ===============================================================================================================================
Func _V2_Has($id, $iMask)
	If $id < 0 Or $id >= $__V2_Next Then Return False
	If Not $__V2_Alive[$id] Then Return False
	Return BitAND($__V2_Mask[$id], $iMask) = $iMask
EndFunc   ;==>_V2_Has

; --- tags: game-defined bit flags -------------------------------------------------------------
Func _V2_SetTag($id, $iBits)
	$__V2_Tag[$id] = $iBits
EndFunc   ;==>_V2_SetTag

Func _V2_AddTag($id, $iBits)
	$__V2_Tag[$id] = BitOR($__V2_Tag[$id], $iBits)
EndFunc   ;==>_V2_AddTag

Func _V2_Tag($id)
	If $id < 0 Or $id >= $__V2_Next Then Return 0
	Return $__V2_Tag[$id]
EndFunc   ;==>_V2_Tag

Func _V2_HasTag($id, $iBits)
	If $id < 0 Or $id >= $__V2_Next Then Return False
	Return BitAND($__V2_Tag[$id], $iBits) = $iBits
EndFunc   ;==>_V2_HasTag

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_QueryTag
; Description ...: Collects every living entity whose tag contains all the bits.
; Return values .: An array of ids (may be empty: UBound = 0).
; ===============================================================================================================================
Func _V2_QueryTag($iBits)
	Local $aOut[$__V2_Used], $n = 0
	For $id = 0 To $__V2_Next - 1
		If $__V2_Alive[$id] And BitAND($__V2_Tag[$id], $iBits) = $iBits Then
			$aOut[$n] = $id
			$n += 1
		EndIf
	Next
	ReDim $aOut[$n]
	Return $aOut
EndFunc   ;==>_V2_QueryTag

; --- component setters ------------------------------------------------------------------------
Func _V2_SetTransform($id, $fX, $fY, $fAngle = 0)
	Local $i = $id * $V2_S_TRANSFORM
	$__V2_Transform[$i] = $fX
	$__V2_Transform[$i + 1] = $fY
	$__V2_Transform[$i + 2] = $fAngle
	$__V2_Mask[$id] = BitOR($__V2_Mask[$id], $V2_HAS_TRANSFORM)
EndFunc   ;==>_V2_SetTransform

Func _V2_SetVelocity($id, $fVx, $fVy, $fAv = 0)
	Local $i = $id * $V2_S_VELOCITY
	$__V2_Velocity[$i] = $fVx
	$__V2_Velocity[$i + 1] = $fVy
	$__V2_Velocity[$i + 2] = $fAv
	$__V2_Mask[$id] = BitOR($__V2_Mask[$id], $V2_HAS_VELOCITY)
EndFunc   ;==>_V2_SetVelocity

; srcW / srcH = 0 means "the whole texture" (resolved at draw time).
Func _V2_SetSprite($id, $iTexture, $iSrcX = 0, $iSrcY = 0, $iSrcW = 0, $iSrcH = 0, $iLayer = 0)
	Local $i = $id * $V2_S_SPRITE
	$__V2_Sprite[$i + $V2_SP_TEX] = $iTexture
	$__V2_Sprite[$i + $V2_SP_X] = $iSrcX
	$__V2_Sprite[$i + $V2_SP_Y] = $iSrcY
	$__V2_Sprite[$i + $V2_SP_W] = $iSrcW
	$__V2_Sprite[$i + $V2_SP_H] = $iSrcH
	$__V2_Sprite[$i + $V2_SP_LAYER] = $iLayer
	$__V2_Mask[$id] = BitOR($__V2_Mask[$id], $V2_HAS_SPRITE)
EndFunc   ;==>_V2_SetSprite

; A box ($V2_SHAPE_AABB, half extents) or a circle ($V2_SHAPE_CIRCLE, radius in $fA).
Func _V2_SetCollider($id, $iShape, $fA, $fB = 0, $iLayer = 1)
	Local $i = $id * $V2_S_COLLIDER
	$__V2_Collider[$i + $V2_C_SHAPE] = $iShape
	$__V2_Collider[$i + $V2_C_A] = $fA
	$__V2_Collider[$i + $V2_C_B] = $fB
	$__V2_Collider[$i + $V2_C_LAYER] = $iLayer
	$__V2_Mask[$id] = BitOR($__V2_Mask[$id], $V2_HAS_COLLIDER)
EndFunc   ;==>_V2_SetCollider

Func _V2_SetAnimator($id, $iFrames, $fFps)
	Local $i = $id * $V2_S_ANIMATOR
	$__V2_Animator[$i + $V2_A_FRAMES] = $iFrames
	$__V2_Animator[$i + $V2_A_FPS] = $fFps
	$__V2_Animator[$i + $V2_A_TIMER] = 0
	$__V2_Animator[$i + $V2_A_CURRENT] = 0
	$__V2_Mask[$id] = BitOR($__V2_Mask[$id], $V2_HAS_ANIMATOR)
EndFunc   ;==>_V2_SetAnimator

; The entity despawns when the lifetime reaches zero (handled by _V2_SysLifetime).
Func _V2_SetLifetime($id, $fSeconds)
	$__V2_Lifetime[$id] = $fSeconds
	$__V2_Mask[$id] = BitOR($__V2_Mask[$id], $V2_HAS_LIFETIME)
EndFunc   ;==>_V2_SetLifetime

; --- component getters (arrays, for game code outside the hot loops) ---------------------------
Func _V2_GetTransform($id)
	Local $a[3] = [$__V2_Transform[$id * $V2_S_TRANSFORM], $__V2_Transform[$id * $V2_S_TRANSFORM + 1], $__V2_Transform[$id * $V2_S_TRANSFORM + 2]]
	Return $a
EndFunc   ;==>_V2_GetTransform

Func _V2_GetVelocity($id)
	Local $a[3] = [$__V2_Velocity[$id * $V2_S_VELOCITY], $__V2_Velocity[$id * $V2_S_VELOCITY + 1], $__V2_Velocity[$id * $V2_S_VELOCITY + 2]]
	Return $a
EndFunc   ;==>_V2_GetVelocity

Func _V2_GetCollider($id)
	Local $a[4] = [$__V2_Collider[$id * $V2_S_COLLIDER], $__V2_Collider[$id * $V2_S_COLLIDER + 1], $__V2_Collider[$id * $V2_S_COLLIDER + 2], $__V2_Collider[$id * $V2_S_COLLIDER + 3]]
	Return $a
EndFunc   ;==>_V2_GetCollider

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_Bounds
; Description ...: The axis-aligned bounds of an entity's collider, in world units.
; Return values .: Array [x0, y0, x1, y1] (for a circle, its square), or an empty array.
; ===============================================================================================================================
Func _V2_Bounds($id)
	If Not $__V2_Alive[$id] Then Return SetError(1, 0, 0)
	If Not BitAND($__V2_Mask[$id], $V2_HAS_COLLIDER) Or Not BitAND($__V2_Mask[$id], $V2_HAS_TRANSFORM) Then Return SetError(2, 0, 0)
	Local $t = $id * $V2_S_TRANSFORM, $c = $id * $V2_S_COLLIDER
	Local $fX = $__V2_Transform[$t], $fY = $__V2_Transform[$t + 1]
	Local $fA = $__V2_Collider[$c + $V2_C_A], $fB = $__V2_Collider[$c + $V2_C_B]
	If $__V2_Collider[$c + $V2_C_SHAPE] = $V2_SHAPE_CIRCLE Then $fB = $fA
	Local $a[4] = [$fX - $fA, $fY - $fB, $fX + $fA, $fY + $fB]
	Return $a
EndFunc   ;==>_V2_Bounds

; ############################################################################################
; save / load: the whole world as a small versioned text file
; ############################################################################################

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_WorldSave
; Description ...: Writes every living entity with its components to a text file.
; Syntax ........: _V2_WorldSave($sPath[, $sExtra = ""])
; Parameters ....: $sPath  - Destination file.
;                  $sExtra - Free text for the game (score, hp...), given back by _V2_WorldLoad;
;                            it may contain line breaks (everything after the X| line is yours).
; Return values .: Success: 1. Failure: 0 with @error = 1 when the file cannot be written.
; Remarks .......: The RNG state is saved too, so a loaded world continues exactly like the
;                  original. The particle pool is effect-only and is not saved.
; ===============================================================================================================================
Func _V2_WorldSave($sPath, $sExtra = "")
	Local $hFile = FileOpen($sPath, 2)
	If $hFile = -1 Then Return SetError(1, 0, 0)
	FileWriteLine($hFile, "VESPER2D WORLD 1")
	FileWriteLine($hFile, "next|" & $__V2_Next)
	FileWriteLine($hFile, "rng|" & $__V2_Rng)
	For $id = 0 To $__V2_Next - 1
		If Not $__V2_Alive[$id] Then ContinueLoop
		Local $t = $id * $V2_S_TRANSFORM, $v = $id * $V2_S_VELOCITY, $sp = $id * $V2_S_SPRITE
		Local $c = $id * $V2_S_COLLIDER, $a = $id * $V2_S_ANIMATOR
		Local $s = "E|" & $id & "|" & $__V2_Mask[$id] & "|" & $__V2_Tag[$id]
		$s &= "|" & $__V2_Transform[$t] & "|" & $__V2_Transform[$t + 1] & "|" & $__V2_Transform[$t + 2]
		$s &= "|" & $__V2_Velocity[$v] & "|" & $__V2_Velocity[$v + 1] & "|" & $__V2_Velocity[$v + 2]
		$s &= "|" & $__V2_Sprite[$sp] & "|" & $__V2_Sprite[$sp + 1] & "|" & $__V2_Sprite[$sp + 2] & "|" & $__V2_Sprite[$sp + 3] & "|" & $__V2_Sprite[$sp + 4] & "|" & $__V2_Sprite[$sp + 5] & "|" & $__V2_Sprite[$sp + 6]
		$s &= "|" & $__V2_Collider[$c] & "|" & $__V2_Collider[$c + 1] & "|" & $__V2_Collider[$c + 2] & "|" & $__V2_Collider[$c + 3]
		$s &= "|" & $__V2_Animator[$a] & "|" & $__V2_Animator[$a + 1] & "|" & $__V2_Animator[$a + 2] & "|" & $__V2_Animator[$a + 3]
		$s &= "|" & $__V2_Lifetime[$id]
		FileWriteLine($hFile, $s)
	Next
	; the game's own text comes last: everything after this line is its
	FileWriteLine($hFile, "X|" & $sExtra)
	FileClose($hFile)
	Return 1
EndFunc   ;==>_V2_WorldSave

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_WorldLoad
; Description ...: Replaces the world with the content of a file written by _V2_WorldSave.
; Syntax ........: _V2_WorldLoad($sPath)
; Return values .: Success: the game's extra text ("" when none), @error = 0.
;                  Failure: "", with @error = 1 (missing/unreadable file) or 2 (not a Vesper2D
;                  world file - the world is then left untouched).
; Remarks .......: The RNG state is restored; the free list is rebuilt from the dead slots.
; ===============================================================================================================================
Func _V2_WorldLoad($sPath)
	If Not FileExists($sPath) Then Return SetError(1, 0, "")
	Local $hFile = FileOpen($sPath, 0)
	If $hFile = -1 Then Return SetError(1, 0, "")
	Local $sHeader = FileReadLine($hFile)
	If $sHeader <> "VESPER2D WORLD 1" Then
		FileClose($hFile)
		Return SetError(2, 0, "")
	EndIf
	_V2_WorldInit()
	; stale slots from the previous world must not come back alive
	For $id = 0 To $V2_MAX_ENTITIES - 1
		$__V2_Alive[$id] = 0
	Next
	Local $iNext = 0, $iUsed = 0, $sExtra = "", $bExtra = False
	While True
		Local $sLine = FileReadLine($hFile)
		If @error Then ExitLoop
		If StringLeft($sLine, 2) = "X|" Then
			$sExtra = StringMid($sLine, 3)
			$bExtra = True
			While True
				Local $sMore = FileReadLine($hFile)
				If @error Then ExitLoop
				$sExtra &= @CRLF & $sMore
			WEnd
			ExitLoop
		EndIf
		Local $aF = StringSplit($sLine, "|", 2) ; $STR_NOCOUNT
		If Not IsArray($aF) Then ContinueLoop
		Switch $aF[0]
			Case "next"
				$iNext = Int($aF[1])
			Case "rng"
				$__V2_Rng = Int($aF[1])
			Case "E"
				If UBound($aF) < 26 Then ContinueLoop
				Local $id = Int($aF[1])
				If $id < 0 Or $id >= $V2_MAX_ENTITIES Then ContinueLoop
				$__V2_Alive[$id] = 1
				$__V2_Mask[$id] = Int($aF[2])
				$__V2_Tag[$id] = Int($aF[3])
				Local $t = $id * $V2_S_TRANSFORM, $v = $id * $V2_S_VELOCITY, $sp = $id * $V2_S_SPRITE
				Local $c = $id * $V2_S_COLLIDER, $a = $id * $V2_S_ANIMATOR
				For $j = 0 To $V2_S_TRANSFORM - 1
					$__V2_Transform[$t + $j] = Number($aF[4 + $j])
				Next
				For $j = 0 To $V2_S_VELOCITY - 1
					$__V2_Velocity[$v + $j] = Number($aF[7 + $j])
				Next
				For $j = 0 To $V2_S_SPRITE - 1
					$__V2_Sprite[$sp + $j] = Number($aF[10 + $j])
				Next
				For $j = 0 To $V2_S_COLLIDER - 1
					$__V2_Collider[$c + $j] = Number($aF[17 + $j])
				Next
				For $j = 0 To $V2_S_ANIMATOR - 1
					$__V2_Animator[$a + $j] = Number($aF[21 + $j])
				Next
				$__V2_Lifetime[$id] = Number($aF[25])
				$iUsed += 1
		EndSwitch
	WEnd
	FileClose($hFile)
	$__V2_Next = $iNext
	$__V2_Used = $iUsed
	$__V2_FreeTop = 0
	For $id = 0 To $__V2_Next - 1
		If Not $__V2_Alive[$id] Then
			$__V2_Free[$__V2_FreeTop] = $id
			$__V2_FreeTop += 1
		EndIf
	Next
	If $bExtra Then Return $sExtra
	Return ""
EndFunc   ;==>_V2_WorldLoad

; ############################################################################################
; systems - tight loops over the component arrays, no per-entity function call
; ############################################################################################

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_SysMovement
; Description ...: Integrates velocity into the transform for one fixed step.
; ===============================================================================================================================
Func _V2_SysMovement($fDt)
	For $id = 0 To $__V2_Next - 1
		If Not $__V2_Alive[$id] Then ContinueLoop
		If BitAND($__V2_Mask[$id], $V2_HAS_TRANSFORM + $V2_HAS_VELOCITY) <> $V2_HAS_TRANSFORM + $V2_HAS_VELOCITY Then ContinueLoop
		Local $v = $id * $V2_S_VELOCITY, $t = $id * $V2_S_TRANSFORM
		$__V2_Transform[$t] += $__V2_Velocity[$v] * $fDt
		$__V2_Transform[$t + 1] += $__V2_Velocity[$v + 1] * $fDt
		$__V2_Transform[$t + 2] += $__V2_Velocity[$v + 2] * $fDt
	Next
EndFunc   ;==>_V2_SysMovement

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_SysLifetime
; Description ...: Ages the entities with a lifetime and despawns the expired ones.
; ===============================================================================================================================
Func _V2_SysLifetime($fDt)
	For $id = 0 To $__V2_Next - 1
		If Not $__V2_Alive[$id] Then ContinueLoop
		If Not BitAND($__V2_Mask[$id], $V2_HAS_LIFETIME) Then ContinueLoop
		$__V2_Lifetime[$id] -= $fDt
		If $__V2_Lifetime[$id] <= 0 Then _V2_Despawn($id)
	Next
EndFunc   ;==>_V2_SysLifetime

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_SysAnimation
; Description ...: Advances the frame animators; the current frame is exposed for the renderer.
; ===============================================================================================================================
Func _V2_SysAnimation($fDt)
	For $id = 0 To $__V2_Next - 1
		If Not $__V2_Alive[$id] Then ContinueLoop
		If Not BitAND($__V2_Mask[$id], $V2_HAS_ANIMATOR) Then ContinueLoop
		Local $a = $id * $V2_S_ANIMATOR
		Local $iFrames = $__V2_Animator[$a + $V2_A_FRAMES]
		If $iFrames <= 1 Then ContinueLoop
		$__V2_Animator[$a + $V2_A_TIMER] += $fDt
		Local $iCur = Int($__V2_Animator[$a + $V2_A_TIMER] * $__V2_Animator[$a + $V2_A_FPS])
		If $iCur >= $iFrames Then
			$iCur = Mod($iCur, $iFrames)
			; keep the timer bounded so it cannot drift forever
			$__V2_Animator[$a + $V2_A_TIMER] = $iCur / $__V2_Animator[$a + $V2_A_FPS]
		EndIf
		$__V2_Animator[$a + $V2_A_CURRENT] = $iCur
	Next
EndFunc   ;==>_V2_SysAnimation

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_WorldUpdate
; Description ...: Runs the engine systems for one fixed step: movement, animation, lifetime.
; Parameters ....: $fDt - Step duration (use $V2_FIXED_DT).
; Remarks .......: The game's own update runs before or after this call - its choice;
;                  the collision phase is separate (_V2_Physics* in V2_Physics.au3).
; ===============================================================================================================================
Func _V2_WorldUpdate($fDt)
	_V2_SysMovement($fDt)
	_V2_SysAnimation($fDt)
	_V2_SysLifetime($fDt)
EndFunc   ;==>_V2_WorldUpdate
