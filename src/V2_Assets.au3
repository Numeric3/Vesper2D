#Region ; V2_Assets : textures and tilemaps.
;
; Texture sources, both supported:
;   - a file (PNG/BMP/JPG through GDI+): kept with its per-pixel alpha, drawn
;     with AlphaBlend;
;   - a generated shape (_V2_TextureCreate...): drawn by GDI on a magenta
;     background, drawn with TransparentBlt - so the demos need no asset files.
;
; A tilemap is plain data (a grid of tile ids + a solid flag + a colour per tile);
; its cached bitmap and the drawing live in V2_Render, where the DCs are.
#EndRegion

#include-once
#include <GDIPlus.au3>
#include <WinAPI.au3>
#include "V2_Core.au3"
#include "V2_World.au3"

Global Const $V2_MAX_TEXTURES = 256
Global $__V2_TexH[$V2_MAX_TEXTURES], $__V2_TexW[$V2_MAX_TEXTURES], $__V2_TexHg[$V2_MAX_TEXTURES]
Global $__V2_TexAlpha[$V2_MAX_TEXTURES], $__V2_TexPath[$V2_MAX_TEXTURES], $__V2_TexCount = 0
Global $__V2_TexDc = 0

Global Const $V2_MAX_TILEMAPS = 16
Global $__V2_Tm[$V2_MAX_TILEMAPS], $__V2_TmCount = 0

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_ColorRef
; Description ...: 0xRRGGBB (AutoIt) to a GDI COLORREF 0x00BBGGRR.
; ===============================================================================================================================
Func _V2_ColorRef($iRgb)
	Local $iR = BitAND(BitShift($iRgb, 16), 0xFF), $iG = BitAND(BitShift($iRgb, 8), 0xFF), $iB = BitAND($iRgb, 0xFF)
	Return $iR + $iG * 256 + $iB * 65536
EndFunc   ;==>_V2_ColorRef

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_TextureLoad
; Description ...: Loads an image file once; the id is cached by path.
; Return values .: The texture id, or -1 with @error set on failure.
; ===============================================================================================================================
Func _V2_TextureLoad($sPath)
	Local $sFull = StringLower(FileGetLongName($sPath))
	For $k = 0 To $__V2_TexCount - 1
		If $__V2_TexPath[$k] = $sFull Then Return $k
	Next
	If $__V2_TexCount >= $V2_MAX_TEXTURES Then Return SetError(1, 0, -1)
	If Not FileExists($sPath) Then Return SetError(2, 0, -1)
	_GDIPlus_Startup()
	Local $hImage = _GDIPlus_ImageLoadFromFile($sPath)
	If @error Or Not $hImage Then
		_GDIPlus_Shutdown()
		Return SetError(3, 0, -1)
	EndIf
	Local $iW = _GDIPlus_ImageGetWidth($hImage), $iH = _GDIPlus_ImageGetHeight($hImage)
	Local $hBmp = _GDIPlus_BitmapCreateHBITMAPFromBitmap($hImage)
	_GDIPlus_ImageDispose($hImage)
	_GDIPlus_Shutdown()
	If Not $hBmp Then Return SetError(4, 0, -1)
	Local $id = $__V2_TexCount
	$__V2_TexH[$id] = $hBmp
	$__V2_TexW[$id] = $iW
	$__V2_TexHg[$id] = $iH
	$__V2_TexAlpha[$id] = 1
	$__V2_TexPath[$id] = $sFull
	$__V2_TexCount += 1
	Return $id
EndFunc   ;==>_V2_TextureLoad

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_TextureCreate
; Description ...: Generates a texture: a filled shape on a transparent (colour-key) background.
; Syntax ........: _V2_TextureCreate($iW, $iH, $iColor[, $iShape = 0])
; Parameters ....: $iW, $iH - Size in pixels.
;                  $iColor - 0xRRGGBB fill colour.
;                  $iShape - 0 rectangle, 1 ellipse, 2 diamond.
; Return values .: The texture id, or -1 with @error set.
; ===============================================================================================================================
Func _V2_TextureCreate($iW, $iH, $iColor, $iShape = 0)
	If $iW < 1 Or $iH < 1 Then Return SetError(1, 0, -1)
	If $__V2_TexCount >= $V2_MAX_TEXTURES Then Return SetError(2, 0, -1)
	If $__V2_TexDc = 0 Then $__V2_TexDc = _WinAPI_GetDC(0)
	Local $hMem = _WinAPI_CreateCompatibleDC($__V2_TexDc)
	Local $tBmi = DllStructCreate("dword biSize; long biWidth; long biHeight; word biPlanes; word biBitCount; dword biCompression; dword biSizeImage; long biXPelsPerMeter; long biYPelsPerMeter; dword biClrUsed; dword biClrImportant")
	DllStructSetData($tBmi, "biSize", 40)
	DllStructSetData($tBmi, "biWidth", $iW)
	DllStructSetData($tBmi, "biHeight", -$iH)
	DllStructSetData($tBmi, "biPlanes", 1)
	DllStructSetData($tBmi, "biBitCount", 32)
	Local $pBits = 0
	Local $hDib = _WinAPI_CreateDIBSection($hMem, $tBmi, 0, $pBits)
	If Not $hDib Then
		_WinAPI_DeleteDC($hMem)
		Return SetError(3, 0, -1)
	EndIf
	_WinAPI_SelectObject($hMem, $hDib)
	; the colour key: magenta
	Local $tAll = DllStructCreate($tagRECT)
	DllStructSetData($tAll, "Right", $iW)
	DllStructSetData($tAll, "Bottom", $iH)
	_WinAPI_FillRect($hMem, $tAll, _WinAPI_CreateSolidBrush(_V2_ColorRef(0xFF00FF)))
	Local $hBrush = _WinAPI_CreateSolidBrush(_V2_ColorRef($iColor))
	Local $hOld = _WinAPI_SelectObject($hMem, $hBrush)
	Switch $iShape
		Case 1
			Local $tRect = DllStructCreate($tagRECT)
			DllStructSetData($tRect, "Right", $iW)
			DllStructSetData($tRect, "Bottom", $iH)
			_WinAPI_Ellipse($hMem, $tRect)
		Case 2
			Local $aPts[4][2] = [[$iW / 2, 0], [$iW - 1, $iH / 2], [$iW / 2, $iH - 1], [0, $iH / 2]]
			_WinAPI_Polygon($hMem, $aPts, 0, 3)
		Case Else
			_WinAPI_FillRect($hMem, $tAll, $hBrush)
	EndSwitch
	_WinAPI_SelectObject($hMem, $hOld)
	_WinAPI_DeleteObject($hBrush)
	_WinAPI_DeleteDC($hMem)
	Local $id = $__V2_TexCount
	$__V2_TexH[$id] = $hDib
	$__V2_TexW[$id] = $iW
	$__V2_TexHg[$id] = $iH
	$__V2_TexAlpha[$id] = 0
	$__V2_TexPath[$id] = ""
	$__V2_TexCount += 1
	Return $id
EndFunc   ;==>_V2_TextureCreate

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_TextureCreateEx
; Description ...: Reserves an empty texture whose pixels the game paints itself
;                  (through _V2_TextureDc) - used to generate rich procedural art.
; Return values .: The texture id, or -1 with @error set.
; ===============================================================================================================================
Func _V2_TextureCreateEx($iW, $iH)
	If $iW < 1 Or $iH < 1 Then Return SetError(1, 0, -1)
	If $__V2_TexCount >= $V2_MAX_TEXTURES Then Return SetError(2, 0, -1)
	If $__V2_TexDc = 0 Then $__V2_TexDc = _WinAPI_GetDC(0)
	Local $hMem = _WinAPI_CreateCompatibleDC($__V2_TexDc)
	Local $tBmi = DllStructCreate("dword biSize; long biWidth; long biHeight; word biPlanes; word biBitCount; dword biCompression; dword biSizeImage; long biXPelsPerMeter; long biYPelsPerMeter; dword biClrUsed; dword biClrImportant")
	DllStructSetData($tBmi, "biSize", 40)
	DllStructSetData($tBmi, "biWidth", $iW)
	DllStructSetData($tBmi, "biHeight", -$iH)
	DllStructSetData($tBmi, "biPlanes", 1)
	DllStructSetData($tBmi, "biBitCount", 32)
	Local $pBits = 0
	Local $hDib = _WinAPI_CreateDIBSection($hMem, $tBmi, 0, $pBits)
	_WinAPI_DeleteDC($hMem)
	If Not $hDib Then Return SetError(3, 0, -1)
	Local $id = $__V2_TexCount
	$__V2_TexH[$id] = $hDib
	$__V2_TexW[$id] = $iW
	$__V2_TexHg[$id] = $iH
	$__V2_TexAlpha[$id] = 0
	$__V2_TexPath[$id] = ""
	$__V2_TexCount += 1
	Return $id
EndFunc   ;==>_V2_TextureCreateEx

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_TextureDc
; Description ...: A DC with the texture selected, for painting its pixels.
; Return values .: Array [dc, oldBitmap] to give back to _V2_TextureDcRelease, or 0.
; Remarks .......: The texture is drawn with TransparentBlt: paint it on magenta for
;                  transparency. Do not keep the DC across frames.
; ===============================================================================================================================
Func _V2_TextureDc($iTex)
	If $iTex < 0 Or $iTex >= $__V2_TexCount Then Return SetError(1, 0, 0)
	If $__V2_TexDc = 0 Then $__V2_TexDc = _WinAPI_GetDC(0)
	Local $hDc = _WinAPI_CreateCompatibleDC($__V2_TexDc)
	Local $hOld = _WinAPI_SelectObject($hDc, $__V2_TexH[$iTex])
	Local $a[2] = [$hDc, $hOld]
	Return $a
EndFunc   ;==>_V2_TextureDc

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_TextureDcRelease
; Description ...: Gives a painting DC back (see _V2_TextureDc).
; Parameters ....: $hDc - The DC. $hOld - The bitmap returned with it.
; ===============================================================================================================================
Func _V2_TextureDcRelease($hDc, $hOld)
	_WinAPI_SelectObject($hDc, $hOld)
	_WinAPI_DeleteDC($hDc)
EndFunc   ;==>_V2_TextureDcRelease

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_TextureCreateCircle
; Description ...: A filled circle texture of diameter $iD.
; ===============================================================================================================================
Func _V2_TextureCreateCircle($iD, $iColor)
	Return _V2_TextureCreate($iD, $iD, $iColor, 1)
EndFunc   ;==>_V2_TextureCreateCircle

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_TextureSize
; Description ...: Outputs the size of a texture.
; ===============================================================================================================================
Func _V2_TextureSize($id, ByRef $iW, ByRef $iH)
	If $id < 0 Or $id >= $__V2_TexCount Then
		$iW = 0
		$iH = 0
		Return 0
	EndIf
	$iW = $__V2_TexW[$id]
	$iH = $__V2_TexHg[$id]
	Return 1
EndFunc   ;==>_V2_TextureSize

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_TextureCount
; Description ...: Number of textures currently registered.
; ===============================================================================================================================
Func _V2_TextureCount()
	Return $__V2_TexCount
EndFunc   ;==>_V2_TextureCount

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_TextureFreeAll
; Description ...: Deletes every texture (window closing).
; ===============================================================================================================================
Func _V2_TextureFreeAll()
	For $k = 0 To $__V2_TexCount - 1
		If $__V2_TexH[$k] Then DllCall("gdi32.dll", "bool", "DeleteObject", "handle", $__V2_TexH[$k])
		$__V2_TexH[$k] = 0
	Next
	$__V2_TexCount = 0
EndFunc   ;==>_V2_TextureFreeAll

; ############################################################################################
; tilemaps
; ############################################################################################

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_TilemapCreate
; Description ...: Creates an empty tilemap; tile 0 is empty and every other tile defaults
;                  to solid with a generated colour (_V2_TilemapSet changes that).
; Return values .: The tilemap id, or -1.
; ===============================================================================================================================
Func _V2_TilemapCreate($iCols, $iRows, $iTileSize = 32)
	If $__V2_TmCount >= $V2_MAX_TILEMAPS Then Return -1
	If $iCols < 1 Or $iRows < 1 Or $iTileSize < 1 Then Return -1
	Local $m[]
	$m["cols"] = $iCols
	$m["rows"] = $iRows
	$m["size"] = $iTileSize
	Local $aTiles[$iCols * $iRows], $aSolid[$iCols * $iRows], $aColors[16]
	For $k = 1 To 15
		$aColors[$k] = BitAND(0x3050A0 + $k * 0x0B1530, 0xFFFFFF)
	Next
	$m["tiles"] = $aTiles
	$m["solid"] = $aSolid
	$m["colors"] = $aColors
	$m["cache"] = 0
	$__V2_Tm[$__V2_TmCount] = $m
	$__V2_TmCount += 1
	Return $__V2_TmCount - 1
EndFunc   ;==>_V2_TilemapCreate

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_TilemapSet
; Description ...: Sets one cell: tile id (0 = empty), solid flag, and the tile's colour.
; ===============================================================================================================================
Func _V2_TilemapSet($tm, $iC, $iR, $iTile, $bSolid = True, $iColor = -1)
	Local $m = $__V2_Tm[$tm]
	If $iC < 0 Or $iR < 0 Or $iC >= $m["cols"] Or $iR >= $m["rows"] Then Return 0
	Local $i = $iR * $m["cols"] + $iC
	Local $aTiles = $m["tiles"], $aSolid = $m["solid"]
	$aTiles[$i] = $iTile
	$aSolid[$i] = $bSolid ? 1 : 0
	If $iTile > 0 And $iColor >= 0 Then
		Local $aColors = $m["colors"]
		If $iTile < 16 Then $aColors[$iTile] = $iColor
		$m["colors"] = $aColors
	EndIf
	$m["tiles"] = $aTiles
	$m["solid"] = $aSolid
	$__V2_Tm[$tm] = $m
	Return 1
EndFunc   ;==>_V2_TilemapSet

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_TilemapFromStrings
; Description ...: Builds a tilemap from rows of characters: "." (or space) is empty,
;                  any other character is a solid tile; each character gets its own colour.
; Syntax ........: _V2_TilemapFromStrings($aRows, $iTileSize)
; Parameters ....: $aRows - Array of equal-length strings.
; ===============================================================================================================================
Func _V2_TilemapFromStrings($aRows, $iTileSize = 32)
	Local $iRows = UBound($aRows)
	If $iRows < 1 Then Return -1
	Local $iCols = StringLen($aRows[0])
	Local $tm = _V2_TilemapCreate($iCols, $iRows, $iTileSize)
	If $tm < 0 Then Return -1
	Local $aPalette[16] = [0, 0x2A4A8A, 0x3A6AAA, 0x6A8AC0, 0x2A6A4A, 0x4A8A6A, 0x8A4A2A, 0xAA6A3A, 0x8A2A4A, 0xAA4A6A, 0x6A2A8A, 0x8A4AAA, 0x2A8A8A, 0x4AAAAA, 0x8A8A2A, 0xAAAA4A]
	For $r = 0 To $iRows - 1
		Local $sRow = $aRows[$r]
		For $c = 0 To $iCols - 1
			Local $s = StringMid($sRow, $c + 1, 1)
			If $s = "." Or $s = " " Then ContinueLoop
			Local $iTile = AscW($s)
			$iTile = Mod($iTile, 15) + 1
			_V2_TilemapSet($tm, $c, $r, $iTile, True, $aPalette[$iTile])
		Next
	Next
	Return $tm
EndFunc   ;==>_V2_TilemapFromStrings

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_TilemapSolidAt
; Description ...: True when the tile containing the world point is solid (out of bounds
;                  counts as solid).
; ===============================================================================================================================
Func _V2_TilemapSolidAt($tm, $fWorldX, $fWorldY)
	Local $m = $__V2_Tm[$tm]
	Local $iSize = $m["size"], $iCols = $m["cols"], $iRows = $m["rows"]
	; Floor, not Int: Int(-0.25) is 0 in AutoIt (truncation toward zero), so a point
	; just left of the origin would fall into cell 0 instead of -1
	Local $iC = Floor($fWorldX / $iSize), $iR = Floor($fWorldY / $iSize)
	If $iC < 0 Or $iR < 0 Or $iC >= $iCols Or $iR >= $iRows Then Return True
	Local $aSolid = $m["solid"]
	Return $aSolid[$iR * $iCols + $iC] <> 0
EndFunc   ;==>_V2_TilemapSolidAt

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_TilemapRectSolid
; Description ...: True when any solid tile overlaps the world rectangle.
; ===============================================================================================================================
Func _V2_TilemapRectSolid($tm, $fX0, $fY0, $fX1, $fY1)
	Local $m = $__V2_Tm[$tm]
	Local $iSize = $m["size"]
	Local $iC0 = Floor($fX0 / $iSize), $iC1 = Floor(($fX1 - 0.001) / $iSize)
	Local $iR0 = Floor($fY0 / $iSize), $iR1 = Floor(($fY1 - 0.001) / $iSize)
	For $r = $iR0 To $iR1
		For $c = $iC0 To $iC1
			If _V2_TilemapSolidAt($tm, $c * $iSize + 0.5, $r * $iSize + 0.5) Then Return True
		Next
	Next
	Return False
EndFunc   ;==>_V2_TilemapRectSolid

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_TilemapMoveAabb
; Description ...: Moves an entity by its velocity, resolving against the solid tiles axis
;                  by axis (move X, push back if solid; then Y).
; Parameters ....: $tm - Tilemap id. $id - An entity with a transform, a velocity and an AABB collider.
;                  $fDt - Step duration.
; Return values .: Array [blockedX, blockedY] (1 = the axis was blocked), or an empty
;                  array for a bad entity.
; Remarks .......: The move is SPLIT into substeps no longer than half a tile (or half the
;                  box): without them a fast entity would tunnel through a wall, since only
;                  the destination rectangle is tested. The velocity of a blocked axis is
;                  zeroed - the classic wall slide.
; ===============================================================================================================================
Func _V2_TilemapMoveAabb($tm, $id, $fDt = $V2_FIXED_DT)
	If Not $__V2_Alive[$id] Then Return SetError(1, 0, 0)
	If BitAND($__V2_Mask[$id], $V2_HAS_COLLIDER + $V2_HAS_TRANSFORM + $V2_HAS_VELOCITY) <> $V2_HAS_COLLIDER + $V2_HAS_TRANSFORM + $V2_HAS_VELOCITY Then Return SetError(2, 0, 0)
	Local $t = $id * $V2_S_TRANSFORM, $v = $id * $V2_S_VELOCITY, $c = $id * $V2_S_COLLIDER
	Local $fHw = $__V2_Collider[$c + $V2_C_A], $fHh = $__V2_Collider[$c + $V2_C_B]
	Local $vx = $__V2_Velocity[$v], $vy = $__V2_Velocity[$v + 1]
	Local $m = $__V2_Tm[$tm]
	; the largest displacement a single substep allows
	Local $fMaxStep = $m["size"] / 2
	If $fHw < $fMaxStep Then $fMaxStep = $fHw
	If $fHh < $fMaxStep Then $fMaxStep = $fHh
	If $fMaxStep < 1 Then $fMaxStep = 1
	Local $fDist = Abs($vx * $fDt)
	If Abs($vy * $fDt) > $fDist Then $fDist = Abs($vy * $fDt)
	Local $iSteps = 1
	If $fDist > 0 Then $iSteps = Int($fDist / $fMaxStep) + 1
	Local $fSub = $fDt / $iSteps
	Local $iBlockedX = 0, $iBlockedY = 0
	For $s = 1 To $iSteps
		If $vx <> 0 Then
			Local $fNx = $__V2_Transform[$t] + $vx * $fSub
			If _V2_TilemapRectSolid($tm, $fNx - $fHw, $__V2_Transform[$t + 1] - $fHh, $fNx + $fHw, $__V2_Transform[$t + 1] + $fHh) Then
				$iBlockedX = 1
				$vx = 0
				$__V2_Velocity[$v] = 0
			Else
				$__V2_Transform[$t] = $fNx
			EndIf
		EndIf
		If $vy <> 0 Then
			Local $fNy = $__V2_Transform[$t + 1] + $vy * $fSub
			If _V2_TilemapRectSolid($tm, $__V2_Transform[$t] - $fHw, $fNy - $fHh, $__V2_Transform[$t] + $fHw, $fNy + $fHh) Then
				$iBlockedY = 1
				$vy = 0
				$__V2_Velocity[$v + 1] = 0
			Else
				$__V2_Transform[$t + 1] = $fNy
			EndIf
		EndIf
	Next
	Local $aOut[2] = [$iBlockedX, $iBlockedY]
	Return $aOut
EndFunc   ;==>_V2_TilemapMoveAabb

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_TilemapInfo
; Description ...: Returns [columns, rows, tile size] of a tilemap.
; ===============================================================================================================================
Func _V2_TilemapInfo($tm)
	Local $m = $__V2_Tm[$tm]
	Local $a[3] = [$m["cols"], $m["rows"], $m["size"]]
	Return $a
EndFunc   ;==>_V2_TilemapInfo
