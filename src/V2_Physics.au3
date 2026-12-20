#Region ; V2_Physics : broad phase (spatial hash) and narrow phase helpers.
;
; The broad phase is an intrusive bucket hash, rebuilt every step:
;   - $__V2_HashHead[h] is the first entity of bucket h (or -1);
;   - $__V2_HashNext[id] links the entities of the same bucket;
;   - the cell of every entity is kept, and checked again after the hash match,
;     so two entities of different cells that share a bucket never collide.
; No allocation happens per frame (no ReDim, no Map churn): the arrays are
; reserved once and rewritten in place.
;
; The narrow phase produces PAIRS (entity id A, entity id B) whose bounds
; overlap and whose collision layers intersect; the game decides what a pair
; means (a bullet touching an enemy, a player touching a coin...).
#EndRegion

#include-once
#include "V2_Core.au3"
#include "V2_World.au3"

Global Const $V2_HASH_SIZE = 1024 ; power of two buckets
Global Const $V2_MAX_PAIRS = 8192

Global $__V2_HashHead[$V2_HASH_SIZE]
Global $__V2_HashNext[$V2_MAX_ENTITIES]
Global $__V2_HashCellX[$V2_MAX_ENTITIES]
Global $__V2_HashCellY[$V2_MAX_ENTITIES]
Global $__V2_HashCellSize = 64
Global $__V2_Pairs[$V2_MAX_PAIRS * 2], $__V2_PairCount = 0

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_PhysicsInit
; Description ...: Sets the broad-phase cell size. It should be at least the size of the
;                  largest collider, or distant entities of neighbouring cells could be missed.
; ===============================================================================================================================
Func _V2_PhysicsInit($fCellSize = 64)
	If $fCellSize < 1 Then $fCellSize = 1
	$__V2_HashCellSize = $fCellSize
EndFunc   ;==>_V2_PhysicsInit

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_HashRebuild
; Description ...: Rebuilds the spatial hash from every living entity with a collider
;                  and a transform. Call once per simulation step, before _V2_CollectPairs
;                  or _V2_HashQuery.
; Syntax ........: _V2_HashRebuild([$iLayerMask = -1])
; Parameters ....: $iLayerMask - Optional: only insert entities whose collider layer
;                  intersects this mask (a bit and). -1 (default) inserts everything,
;                  which is the historical behaviour.
; Remarks .......: Filtering the hash is what lets a game insert only the many entities
;                  (the enemies) and query them from the few (the projectiles), instead of
;                  iterating every entity as a source - see _V2_HashQuery.
Func _V2_HashRebuild($iLayerMask = -1)
	For $b = 0 To $V2_HASH_SIZE - 1
		$__V2_HashHead[$b] = -1
	Next
	For $id = 0 To $__V2_Next - 1
		If Not $__V2_Alive[$id] Then ContinueLoop
		If BitAND($__V2_Mask[$id], $V2_HAS_COLLIDER + $V2_HAS_TRANSFORM) <> $V2_HAS_COLLIDER + $V2_HAS_TRANSFORM Then ContinueLoop
		If $iLayerMask >= 0 Then
			Local $cLayer = $id * $V2_S_COLLIDER
			If Not BitAND($__V2_Collider[$cLayer + $V2_C_LAYER], $iLayerMask) Then ContinueLoop
		EndIf
		Local $t = $id * $V2_S_TRANSFORM
		; Floor, not Int: Int truncates toward zero, so an entity at x = -5 would
		; land in cell 0 while the queries (which use Floor) look in cell -1.
		Local $iCx = Floor($__V2_Transform[$t] / $__V2_HashCellSize)
		Local $iCy = Floor($__V2_Transform[$t + 1] / $__V2_HashCellSize)
		$__V2_HashCellX[$id] = $iCx
		$__V2_HashCellY[$id] = $iCy
		Local $h = __V2_Hash($iCx, $iCy)
		$__V2_HashNext[$id] = $__V2_HashHead[$h]
		$__V2_HashHead[$h] = $id
	Next
EndFunc   ;==>_V2_HashRebuild

; 32-bit-friendly hash of a cell (-1 is a valid coordinate).
Func __V2_Hash($iCx, $iCy)
	Local $i = Mod(Abs($iCx * 73856093 + $iCy * 19349663), $V2_HASH_SIZE)
	Return $i
EndFunc   ;==>__V2_Hash

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_HashQuery
; Description ...: Collects the entities whose hash cell overlaps a world rectangle.
; Syntax ........: _V2_HashQuery($fX0, $fY0, $fX1, $fY1, Byref $aOut)
; Parameters ....: $fX0..$fY1 - World rectangle.
;                  $aOut     - Caller array receiving the entity ids (no allocation here).
; Return values .: The number of ids written (bounded by UBound($aOut)).
; Remarks .......: Requires _V2_HashRebuild first. The result is a superset of the real
;                  overlaps - the caller runs the exact test on each candidate.
; ===============================================================================================================================
Func _V2_HashQuery($fX0, $fY0, $fX1, $fY1, ByRef $aOut)
	Local $iCap = UBound($aOut), $n = 0
	Local $iC0 = Floor($fX0 / $__V2_HashCellSize), $iC1 = Floor($fX1 / $__V2_HashCellSize)
	Local $iR0 = Floor($fY0 / $__V2_HashCellSize), $iR1 = Floor($fY1 / $__V2_HashCellSize)
	For $r = $iR0 To $iR1
		For $c = $iC0 To $iC1
			Local $id = $__V2_HashHead[__V2_Hash($c, $r)]
			While $id <> -1
				If $__V2_HashCellX[$id] = $c And $__V2_HashCellY[$id] = $r Then
					If $n >= $iCap Then Return $n
					$aOut[$n] = $id
					$n += 1
				EndIf
				$id = $__V2_HashNext[$id]
			WEnd
		Next
	Next
	Return $n
EndFunc   ;==>_V2_HashQuery

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_CollectPairs
; Description ...: Fills the pair list with every overlapping pair of entities (A < B)
;                  whose layers intersect. Requires _V2_HashRebuild first.
; Return values .: The number of pairs; read them with _V2_PairA / _V2_PairB.
; ===============================================================================================================================
Func _V2_CollectPairs()
	$__V2_PairCount = 0
	For $id = 0 To $__V2_Next - 1
		If Not $__V2_Alive[$id] Then ContinueLoop
		If BitAND($__V2_Mask[$id], $V2_HAS_COLLIDER + $V2_HAS_TRANSFORM) <> $V2_HAS_COLLIDER + $V2_HAS_TRANSFORM Then ContinueLoop
		Local $iCx = $__V2_HashCellX[$id], $iCy = $__V2_HashCellY[$id]
		Local $t = $id * $V2_S_TRANSFORM, $c = $id * $V2_S_COLLIDER
		Local $fAx = $__V2_Transform[$t], $fAy = $__V2_Transform[$t + 1]
		Local $fAa = $__V2_Collider[$c + $V2_C_A], $fAb = $__V2_Collider[$c + $V2_C_B]
		If $__V2_Collider[$c + $V2_C_SHAPE] = $V2_SHAPE_CIRCLE Then $fAb = $fAa
		Local $iLa = $__V2_Collider[$c + $V2_C_LAYER]
		For $dy = -1 To 1
			For $dx = -1 To 1
				Local $other = $__V2_HashHead[__V2_Hash($iCx + $dx, $iCy + $dy)]
				While $other <> -1
					If $other > $id And $__V2_HashCellX[$other] = $iCx + $dx And $__V2_HashCellY[$other] = $iCy + $dy Then
						Local $cO = $other * $V2_S_COLLIDER
						If BitAND($iLa, $__V2_Collider[$cO + $V2_C_LAYER]) Then
							Local $tO = $other * $V2_S_TRANSFORM
							Local $fBx = $__V2_Transform[$tO], $fBy = $__V2_Transform[$tO + 1]
							Local $fBa = $__V2_Collider[$cO + $V2_C_A], $fBb = $__V2_Collider[$cO + $V2_C_B]
							If $__V2_Collider[$cO + $V2_C_SHAPE] = $V2_SHAPE_CIRCLE Then $fBb = $fBa
							If _V2_AabbOverlap($fAx - $fAa, $fAy - $fAb, $fAx + $fAa, $fAy + $fAb, $fBx - $fBa, $fBy - $fBb, $fBx + $fBa, $fBy + $fBb) Then
								If $__V2_PairCount >= $V2_MAX_PAIRS Then ExitLoop 3
								$__V2_Pairs[$__V2_PairCount * 2] = $id
								$__V2_Pairs[$__V2_PairCount * 2 + 1] = $other
								$__V2_PairCount += 1
							EndIf
						EndIf
					EndIf
					$other = $__V2_HashNext[$other]
				WEnd
			Next
		Next
	Next
	Return $__V2_PairCount
EndFunc   ;==>_V2_CollectPairs

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_PairCount
; Description ...: Number of pairs found by the last _V2_CollectPairs.
; ===============================================================================================================================
Func _V2_PairCount()
	Return $__V2_PairCount
EndFunc   ;==>_V2_PairCount

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_PairA / _V2_PairB
; Description ...: The two entity ids of pair $i (A < B).
; ===============================================================================================================================
Func _V2_PairA($i)
	Return $__V2_Pairs[$i * 2]
EndFunc   ;==>_V2_PairA

Func _V2_PairB($i)
	Return $__V2_Pairs[$i * 2 + 1]
EndFunc   ;==>_V2_PairB

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_Overlap
; Description ...: Exact narrow-phase test between two entities (bounds, refined for
;                  circles): a pair from the broad phase is not always a hit.
; Return values .: 1 when the colliders really overlap, 0 otherwise.
; ===============================================================================================================================
Func _V2_Overlap($idA, $idB)
	If Not $__V2_Alive[$idA] Or Not $__V2_Alive[$idB] Then Return 0
	If BitAND($__V2_Mask[$idA], $V2_HAS_COLLIDER + $V2_HAS_TRANSFORM) <> $V2_HAS_COLLIDER + $V2_HAS_TRANSFORM Then Return 0
	If BitAND($__V2_Mask[$idB], $V2_HAS_COLLIDER + $V2_HAS_TRANSFORM) <> $V2_HAS_COLLIDER + $V2_HAS_TRANSFORM Then Return 0
	Local $tA = $idA * $V2_S_TRANSFORM, $cA = $idA * $V2_S_COLLIDER
	Local $tB = $idB * $V2_S_TRANSFORM, $cB = $idB * $V2_S_COLLIDER
	Local $fAx = $__V2_Transform[$tA], $fAy = $__V2_Transform[$tA + 1]
	Local $fBx = $__V2_Transform[$tB], $fBy = $__V2_Transform[$tB + 1]
	Local $fAa = $__V2_Collider[$cA + $V2_C_A], $fAb = $__V2_Collider[$cA + $V2_C_B]
	Local $fBa = $__V2_Collider[$cB + $V2_C_A], $fBb = $__V2_Collider[$cB + $V2_C_B]
	Local $iSA = $__V2_Collider[$cA + $V2_C_SHAPE], $iSB = $__V2_Collider[$cB + $V2_C_SHAPE]
	If $iSA = $V2_SHAPE_CIRCLE And $iSB = $V2_SHAPE_CIRCLE Then Return _V2_CircleOverlap($fAx, $fAy, $fAa, $fBx, $fBy, $fBa)
	If $iSA = $V2_SHAPE_CIRCLE Then Return _V2_CircleAabb($fAx, $fAy, $fAa, $fBx - $fBa, $fBy - $fBb, $fBx + $fBa, $fBy + $fBb)
	If $iSB = $V2_SHAPE_CIRCLE Then Return _V2_CircleAabb($fBx, $fBy, $fBa, $fAx - $fAa, $fAy - $fAb, $fAx + $fAa, $fAy + $fAb)
	Return _V2_AabbOverlap($fAx - $fAa, $fAy - $fAb, $fAx + $fAa, $fAy + $fAb, $fBx - $fBa, $fBy - $fBb, $fBx + $fBa, $fBy + $fBb)
EndFunc   ;==>_V2_Overlap

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_PushApart
; Description ...: Separates two overlapping AABB entities half each, along the axis of
;                  least penetration. No velocity is changed (the game decides the rest).
; ===============================================================================================================================
Func _V2_PushApart($idA, $idB, $fFactor = 1.0)
	If Not $__V2_Alive[$idA] Or Not $__V2_Alive[$idB] Then Return 0
	Local $tA = $idA * $V2_S_TRANSFORM, $cA = $idA * $V2_S_COLLIDER
	Local $tB = $idB * $V2_S_TRANSFORM, $cB = $idB * $V2_S_COLLIDER
	Local $fDx = $__V2_Transform[$tB] - $__V2_Transform[$tA]
	Local $fDy = $__V2_Transform[$tB + 1] - $__V2_Transform[$tA + 1]
	Local $fPx = $__V2_Collider[$cA + $V2_C_A] + $__V2_Collider[$cB + $V2_C_A] - Abs($fDx)
	Local $fPy = $__V2_Collider[$cA + $V2_C_B] + $__V2_Collider[$cB + $V2_C_B] - Abs($fDy)
	If $fPx <= 0 Or $fPy <= 0 Then Return 0
	If $fPx < $fPy Then
		Local $fPush = $fPx / 2 * $fFactor
		If $fDx < 0 Then $fPush = -$fPush
		$__V2_Transform[$tA] -= $fPush
		$__V2_Transform[$tB] += $fPush
	Else
		Local $fPush = $fPy / 2 * $fFactor
		If $fDy < 0 Then $fPush = -$fPush
		$__V2_Transform[$tA + 1] -= $fPush
		$__V2_Transform[$tB + 1] += $fPush
	EndIf
	Return 1
EndFunc   ;==>_V2_PushApart
