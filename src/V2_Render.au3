#Region ; V2_Render : the GDI renderer - double buffer, camera, sprites, primitives, tilemap.
;
; Presentation: everything is drawn into an offscreen 32 bpp DIB and shown with
; one BitBlt per frame (no flicker, one DWM round-trip). GDI was measured 2-3x
; faster than a Direct2D software target for many small primitives, and it needs
; no external UDF - the Direct2D stack of the workspace stays available for
; effects, but a game engine draws hundreds of sprites per frame: GDI wins.
;
; Every GDI call goes through the official _WinAPI_* wrappers where one exists
; (AutoIt's standard library); Ellipse and SetTextColor have none and stay raw.
#EndRegion

#include-once
#include <WindowsConstants.au3>
#include <WinAPI.au3>
#include "V2_Core.au3"
#include "V2_World.au3"
#include "V2_Assets.au3"

Global $__V2_RDc = 0, $__V2_RMemDc = 0, $__V2_RDib = 0, $__V2_ROldBmp = 0
Global $__V2_RHwnd = 0, $__V2_RW = 0, $__V2_RH = 0
Global $__V2_RCamX = 0, $__V2_RCamY = 0, $__V2_RCamZoom = 1
Global $__V2_BrushColors[64], $__V2_BrushHandles[64], $__V2_BrushCount = 0
Global $__V2_PenColors[64], $__V2_PenHandles[64], $__V2_PenCount = 0
Global $__V2_RFont = 0
Global $__V2_FontSizes[16], $__V2_FontH[16], $__V2_FontCount = 0
Global $__V2_RScratchDc = 0, $__V2_RScratchDib = 0, $__V2_RScratchOld = 0, $__V2_RScratchSize = 0
Global $__V2_RDrawn = 0 ; draw calls issued this frame (profiler / HUD)

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_RenderInit
; Description ...: Creates the back buffer for a window and the GDI resources.
; Return values .: 1, or 0 with @error set when the DC or the DIB cannot be created.
; ===============================================================================================================================
Func _V2_RenderInit($hWnd)
	$__V2_RHwnd = $hWnd
	Local $tRect = DllStructCreate($tagRECT)
	DllCall("user32.dll", "bool", "GetClientRect", "hwnd", $hWnd, "ptr", DllStructGetPtr($tRect))
	$__V2_RW = DllStructGetData($tRect, "Right")
	$__V2_RH = DllStructGetData($tRect, "Bottom")
	If $__V2_RW < 1 Or $__V2_RH < 1 Then Return SetError(1, 0, 0)
	$__V2_RDc = _WinAPI_GetDC($hWnd)
	If Not $__V2_RDc Then Return SetError(2, 0, 0)
	$__V2_RMemDc = _WinAPI_CreateCompatibleDC($__V2_RDc)
	If Not $__V2_RMemDc Then Return SetError(3, 0, 0)
	Local $tBmi = DllStructCreate("dword biSize; long biWidth; long biHeight; word biPlanes; word biBitCount; dword biCompression; dword biSizeImage; long biXPelsPerMeter; long biYPelsPerMeter; dword biClrUsed; dword biClrImportant")
	DllStructSetData($tBmi, "biSize", 40)
	DllStructSetData($tBmi, "biWidth", $__V2_RW)
	DllStructSetData($tBmi, "biHeight", -$__V2_RH)
	DllStructSetData($tBmi, "biPlanes", 1)
	DllStructSetData($tBmi, "biBitCount", 32)
	Local $pBits = 0
	$__V2_RDib = _WinAPI_CreateDIBSection($__V2_RMemDc, $tBmi, 0, $pBits)
	If Not $__V2_RDib Then Return SetError(4, 0, 0)
	$__V2_ROldBmp = _WinAPI_SelectObject($__V2_RMemDc, $__V2_RDib)
	$__V2_BrushCount = 0
	$__V2_PenCount = 0
	$__V2_RFont = _WinAPI_CreateFontEx(-14, 0, 0, 0, 400, False, False, False, 0, 0, 0, 0, 0, "Consolas")
	; the scratch buffer used to rotate sprites: PlgBlt draws into it, then a
	; colour-key TransparentBlt brings the result to the back buffer
	$__V2_RScratchSize = 512
	$__V2_RScratchDc = _WinAPI_CreateCompatibleDC($__V2_RDc)
	Local $tBmiS = DllStructCreate("dword biSize; long biWidth; long biHeight; word biPlanes; word biBitCount; dword biCompression; dword biSizeImage; long biXPelsPerMeter; long biYPelsPerMeter; dword biClrUsed; dword biClrImportant")
	DllStructSetData($tBmiS, "biSize", 40)
	DllStructSetData($tBmiS, "biWidth", $__V2_RScratchSize)
	DllStructSetData($tBmiS, "biHeight", -$__V2_RScratchSize)
	DllStructSetData($tBmiS, "biPlanes", 1)
	DllStructSetData($tBmiS, "biBitCount", 32)
	Local $pBitsS = 0
	$__V2_RScratchDib = _WinAPI_CreateDIBSection($__V2_RScratchDc, $tBmiS, 0, $pBitsS)
	If $__V2_RScratchDib Then $__V2_RScratchOld = _WinAPI_SelectObject($__V2_RScratchDc, $__V2_RScratchDib)
	Return 1
EndFunc   ;==>_V2_RenderInit

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_RenderShutdown
; Description ...: Releases the DCs, the back buffer, the cached GDI objects and the textures.
; ===============================================================================================================================
Func _V2_RenderShutdown()
	For $k = 0 To $__V2_BrushCount - 1
		_WinAPI_DeleteObject($__V2_BrushHandles[$k])
	Next
	For $k = 0 To $__V2_PenCount - 1
		_WinAPI_DeleteObject($__V2_PenHandles[$k])
	Next
	$__V2_BrushCount = 0
	$__V2_PenCount = 0
	_V2_TextureFreeAll()
	; the tilemap caches own a DC each, with their DIB still selected
	For $k = 0 To $__V2_TmCount - 1
		Local $m = $__V2_Tm[$k]
		If $m["cacheDc"] Then _WinAPI_DeleteDC($m["cacheDc"])
		If $m["cacheBmp"] Then _WinAPI_DeleteObject($m["cacheBmp"])
		$m["cacheDc"] = 0
		$m["cacheBmp"] = 0
		$__V2_Tm[$k] = $m
	Next
	If $__V2_RFont Then _WinAPI_DeleteObject($__V2_RFont)
	For $k = 0 To $__V2_FontCount - 1
		_WinAPI_DeleteObject($__V2_FontH[$k])
	Next
	$__V2_FontCount = 0
	If $__V2_RScratchDc Then
		_WinAPI_SelectObject($__V2_RScratchDc, $__V2_RScratchOld)
		_WinAPI_DeleteObject($__V2_RScratchDib)
		_WinAPI_DeleteDC($__V2_RScratchDc)
		$__V2_RScratchDc = 0
	EndIf
	If $__V2_RMemDc Then
		_WinAPI_SelectObject($__V2_RMemDc, $__V2_ROldBmp)
		_WinAPI_DeleteObject($__V2_RDib)
		_WinAPI_DeleteDC($__V2_RMemDc)
	EndIf
	If $__V2_RDc Then _WinAPI_ReleaseDC($__V2_RHwnd, $__V2_RDc)
	$__V2_RMemDc = 0
	$__V2_RDc = 0
	$__V2_RDib = 0
	$__V2_RFont = 0
EndFunc   ;==>_V2_RenderShutdown

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_RenderWidth / _V2_RenderHeight
; Description ...: Size of the back buffer (the client area at init).
; ===============================================================================================================================
Func _V2_RenderWidth()
	Return $__V2_RW
EndFunc   ;==>_V2_RenderWidth

Func _V2_RenderHeight()
	Return $__V2_RH
EndFunc   ;==>_V2_RenderHeight

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_RenderBegin
; Description ...: Starts a frame: clears the back buffer.
; ===============================================================================================================================
Func _V2_RenderBegin($iClearColor = 0x000000)
	$__V2_RDrawn = 0
	Local $tAll = DllStructCreate($tagRECT)
	DllStructSetData($tAll, "Right", $__V2_RW)
	DllStructSetData($tAll, "Bottom", $__V2_RH)
	_WinAPI_FillRect($__V2_RMemDc, $tAll, __V2_Brush($iClearColor))
EndFunc   ;==>_V2_RenderBegin

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_RenderEnd
; Description ...: Shows the back buffer with one BitBlt.
; ===============================================================================================================================
Func _V2_RenderEnd()
	_WinAPI_BitBlt($__V2_RDc, 0, 0, $__V2_RW, $__V2_RH, $__V2_RMemDc, 0, 0, $SRCCOPY)
EndFunc   ;==>_V2_RenderEnd

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_RenderSetCamera
; Description ...: Sets the camera: world position at the top-left of the window, and zoom.
; ===============================================================================================================================
Func _V2_RenderSetCamera($fX, $fY, $fZoom = 1)
	$__V2_RCamX = $fX
	$__V2_RCamY = $fY
	If $fZoom < 0.25 Then $fZoom = 0.25
	If $fZoom > 4 Then $fZoom = 4
	$__V2_RCamZoom = $fZoom
EndFunc   ;==>_V2_RenderSetCamera

Func _V2_CameraX()
	Return $__V2_RCamX
EndFunc   ;==>_V2_CameraX

Func _V2_CameraY()
	Return $__V2_RCamY
EndFunc   ;==>_V2_CameraY

Func _V2_CameraZoom()
	Return $__V2_RCamZoom
EndFunc   ;==>_V2_CameraZoom

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_WorldToScreen
; Description ...: Converts a world point into window coordinates.
; ===============================================================================================================================
Func _V2_WorldToScreen($fX, $fY, ByRef $fSx, ByRef $fSy)
	$fSx = ($fX - $__V2_RCamX) * $__V2_RCamZoom
	$fSy = ($fY - $__V2_RCamY) * $__V2_RCamZoom
EndFunc   ;==>_V2_WorldToScreen

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_ScreenToWorld
; Description ...: Converts a window point into world coordinates (picking, mouse aim).
; ===============================================================================================================================
Func _V2_ScreenToWorld($fSx, $fSy, ByRef $fWx, ByRef $fWy)
	$fWx = $fSx / $__V2_RCamZoom + $__V2_RCamX
	$fWy = $fSy / $__V2_RCamZoom + $__V2_RCamY
EndFunc   ;==>_V2_ScreenToWorld

; --- cached GDI objects ------------------------------------------------------------------------
Func __V2_Brush($iColor)
	For $k = 0 To $__V2_BrushCount - 1
		If $__V2_BrushColors[$k] = $iColor Then Return $__V2_BrushHandles[$k]
	Next
	If $__V2_BrushCount >= 64 Then Return _WinAPI_GetStockObject($WHITE_BRUSH)
	Local $h = _WinAPI_CreateSolidBrush(_V2_ColorRef($iColor))
	$__V2_BrushColors[$__V2_BrushCount] = $iColor
	$__V2_BrushHandles[$__V2_BrushCount] = $h
	$__V2_BrushCount += 1
	Return $h
EndFunc   ;==>__V2_Brush

Func __V2_Pen($iColor)
	For $k = 0 To $__V2_PenCount - 1
		If $__V2_PenColors[$k] = $iColor Then Return $__V2_PenHandles[$k]
	Next
	If $__V2_PenCount >= 64 Then Return _WinAPI_GetStockObject($BLACK_PEN)
	Local $h = _WinAPI_CreatePen($PS_SOLID, 1, _V2_ColorRef($iColor))
	$__V2_PenColors[$__V2_PenCount] = $iColor
	$__V2_PenHandles[$__V2_PenCount] = $h
	$__V2_PenCount += 1
	Return $h
EndFunc   ;==>__V2_Pen

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_RenderRect
; Description ...: Rectangle in WORLD coordinates (camera applied).
; ===============================================================================================================================
Func _V2_RenderRect($fX, $fY, $fW, $fH, $iColor, $bFilled = True)
	Local $fSx = ($fX - $__V2_RCamX) * $__V2_RCamZoom, $fSy = ($fY - $__V2_RCamY) * $__V2_RCamZoom
	Local $fSw = $fW * $__V2_RCamZoom, $fSh = $fH * $__V2_RCamZoom
	If $fSx > $__V2_RW Or $fSy > $__V2_RH Or $fSx + $fSw < 0 Or $fSy + $fSh < 0 Then Return
	$__V2_RDrawn += 1
	Local $tRect = DllStructCreate($tagRECT)
	DllStructSetData($tRect, "Left", $fSx)
	DllStructSetData($tRect, "Top", $fSy)
	DllStructSetData($tRect, "Right", $fSx + $fSw)
	DllStructSetData($tRect, "Bottom", $fSy + $fSh)
	If $bFilled Then
		_WinAPI_FillRect($__V2_RMemDc, $tRect, __V2_Brush($iColor))
	Else
		Local $hOld = _WinAPI_SelectObject($__V2_RMemDc, __V2_Pen($iColor))
		Local $hOldB = _WinAPI_SelectObject($__V2_RMemDc, _WinAPI_GetStockObject($NULL_BRUSH))
		_WinAPI_Rectangle($__V2_RMemDc, $tRect)
		_WinAPI_SelectObject($__V2_RMemDc, $hOld)
		_WinAPI_SelectObject($__V2_RMemDc, $hOldB)
	EndIf
EndFunc   ;==>_V2_RenderRect

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_RenderScreenRect
; Description ...: Rectangle in WINDOW coordinates (HUD, debug overlay).
; ===============================================================================================================================
Func _V2_RenderScreenRect($fX, $fY, $fW, $fH, $iColor)
	$__V2_RDrawn += 1
	Local $tRect = DllStructCreate($tagRECT)
	DllStructSetData($tRect, "Left", $fX)
	DllStructSetData($tRect, "Top", $fY)
	DllStructSetData($tRect, "Right", $fX + $fW)
	DllStructSetData($tRect, "Bottom", $fY + $fH)
	_WinAPI_FillRect($__V2_RMemDc, $tRect, __V2_Brush($iColor))
EndFunc   ;==>_V2_RenderScreenRect

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_RenderCircle
; Description ...: Filled or outlined circle in WORLD coordinates.
; ===============================================================================================================================
Func _V2_RenderCircle($fX, $fY, $fR, $iColor, $bFilled = True)
	Local $fSx = ($fX - $__V2_RCamX) * $__V2_RCamZoom, $fSy = ($fY - $__V2_RCamY) * $__V2_RCamZoom
	Local $fSr = $fR * $__V2_RCamZoom
	If $fSx + $fSr < 0 Or $fSy + $fSr < 0 Or $fSx - $fSr > $__V2_RW Or $fSy - $fSr > $__V2_RH Then Return
	$__V2_RDrawn += 1
	Local $hOldB
	If $bFilled Then
		$hOldB = _WinAPI_SelectObject($__V2_RMemDc, __V2_Brush($iColor))
	Else
		$hOldB = _WinAPI_SelectObject($__V2_RMemDc, _WinAPI_GetStockObject($NULL_BRUSH))
	EndIf
	Local $hOldP = _WinAPI_SelectObject($__V2_RMemDc, __V2_Pen($iColor))
	Local $tRect = DllStructCreate($tagRECT)
	DllStructSetData($tRect, "Left", $fSx - $fSr)
	DllStructSetData($tRect, "Top", $fSy - $fSr)
	DllStructSetData($tRect, "Right", $fSx + $fSr)
	DllStructSetData($tRect, "Bottom", $fSy + $fSr)
	_WinAPI_Ellipse($__V2_RMemDc, $tRect)
	_WinAPI_SelectObject($__V2_RMemDc, $hOldB)
	_WinAPI_SelectObject($__V2_RMemDc, $hOldP)
EndFunc   ;==>_V2_RenderCircle

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_RenderLine
; Description ...: Line in WORLD coordinates.
; ===============================================================================================================================
Func _V2_RenderLine($fX0, $fY0, $fX1, $fY1, $iColor)
	$__V2_RDrawn += 1
	Local $hOldP = _WinAPI_SelectObject($__V2_RMemDc, __V2_Pen($iColor))
	_WinAPI_MoveToEx($__V2_RMemDc, ($fX0 - $__V2_RCamX) * $__V2_RCamZoom, ($fY0 - $__V2_RCamY) * $__V2_RCamZoom)
	_WinAPI_LineTo($__V2_RMemDc, ($fX1 - $__V2_RCamX) * $__V2_RCamZoom, ($fY1 - $__V2_RCamY) * $__V2_RCamZoom)
	_WinAPI_SelectObject($__V2_RMemDc, $hOldP)
EndFunc   ;==>_V2_RenderLine

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_RenderText
; Description ...: Text in WINDOW coordinates (HUD): no camera, no scaling.
; ===============================================================================================================================
Func _V2_RenderText($sText, $fX, $fY, $iColor = 0xFFFFFF)
	Return _V2_RenderTextEx($sText, $fX, $fY, $iColor, 14)
EndFunc   ;==>_V2_RenderText

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_RenderTextEx
; Description ...: Text in WINDOW coordinates with a chosen font height (cached fonts).
; Syntax ........: _V2_RenderTextEx($sText, $fX, $fY[, $iColor = 0xFFFFFF[, $iSize = 14]])
; ===============================================================================================================================
Func _V2_RenderTextEx($sText, $fX, $fY, $iColor = 0xFFFFFF, $iSize = 14)
	$__V2_RDrawn += 1
	Local $hFont = __V2_Font($iSize)
	Local $hOldF = _WinAPI_SelectObject($__V2_RMemDc, $hFont)
	DllCall("gdi32.dll", "dword", "SetTextColor", "handle", $__V2_RMemDc, "dword", _V2_ColorRef($iColor))
	_WinAPI_SetBkMode($__V2_RMemDc, $TRANSPARENT)
	_WinAPI_TextOut($__V2_RMemDc, $fX, $fY, $sText)
	_WinAPI_SelectObject($__V2_RMemDc, $hOldF)
EndFunc   ;==>_V2_RenderTextEx

; A font per size, created once and cached.
Func __V2_Font($iSize)
	For $k = 0 To $__V2_FontCount - 1
		If $__V2_FontSizes[$k] = $iSize Then Return $__V2_FontH[$k]
	Next
	If $__V2_FontCount >= 16 Then Return $__V2_RFont
	Local $h = _WinAPI_CreateFontEx(-$iSize, 0, 0, 0, 400, False, False, False, 0, 0, 0, 0, 0, "Consolas")
	$__V2_FontSizes[$__V2_FontCount] = $iSize
	$__V2_FontH[$__V2_FontCount] = $h
	$__V2_FontCount += 1
	Return $h
EndFunc   ;==>__V2_Font

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_RenderSprite
; Description ...: Draws a texture in WORLD coordinates, with per-pixel alpha (file
;                  textures) or colour-key transparency (generated textures).
; Parameters ....: $iTex - Texture id. $fX, $fY - World position (top-left of the sprite).
;                  $iSrcX..$iSrcH - Source rectangle, 0 size = the whole texture.
;                  $fScale - Scale, default 1.
; ===============================================================================================================================
Func _V2_RenderSprite($iTex, $fX, $fY, $iSrcX = 0, $iSrcY = 0, $iSrcW = 0, $iSrcH = 0, $fScale = 1)
	If $iTex < 0 Or $iTex >= $__V2_TexCount Then Return 0
	If $iSrcW <= 0 Then $iSrcW = $__V2_TexW[$iTex]
	If $iSrcH <= 0 Then $iSrcH = $__V2_TexHg[$iTex]
	Local $fSx = ($fX - $__V2_RCamX) * $__V2_RCamZoom, $fSy = ($fY - $__V2_RCamY) * $__V2_RCamZoom
	Local $fSw = $iSrcW * $fScale * $__V2_RCamZoom, $fSh = $iSrcH * $fScale * $__V2_RCamZoom
	If $fSx > $__V2_RW Or $fSy > $__V2_RH Or $fSx + $fSw < 0 Or $fSy + $fSh < 0 Then Return 0
	$__V2_RDrawn += 1
	Local $hSrcDc = _WinAPI_CreateCompatibleDC($__V2_RDc)
	_WinAPI_SelectObject($hSrcDc, $__V2_TexH[$iTex])
	If $__V2_TexAlpha[$iTex] Then
		_WinAPI_AlphaBlend($__V2_RMemDc, $fSx, $fSy, $fSw, $fSh, $hSrcDc, $iSrcX, $iSrcY, $iSrcW, $iSrcH, 255, True)
	Else
		_WinAPI_TransparentBlt($__V2_RMemDc, $fSx, $fSy, $fSw, $fSh, $hSrcDc, $iSrcX, $iSrcY, $iSrcW, $iSrcH, 0xFF00FF)
	EndIf
	_WinAPI_DeleteDC($hSrcDc)
	Return 1
EndFunc   ;==>_V2_RenderSprite

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_RenderSpriteRot
; Description ...: Draws a texture rotated around its centre, in WORLD coordinates.
; Syntax ........: _V2_RenderSpriteRot($iTex, $fX, $fY, $fAngle[, $iSrcX = 0[, $iSrcY = 0[, $iSrcW = 0[, $iSrcH = 0]]]])
; Parameters ....: $iTex  - Texture id (a GENERATED, colour-key texture).
;                  $fX, $fY - World position of the CENTRE.
;                  $fAngle - Degrees, clockwise on screen.
; Return values .: 1 when rotated and drawn, 0 when it fell back (alpha texture,
;                  too large for the scratch buffer, off screen).
; Author ........: Numeric1
; Remarks .......: GDI has no alpha-aware rotation: PlgBlt rotates the sprite into
;                  the scratch buffer over magenta, then TransparentBlt brings it
;                  in. File-loaded textures (per-pixel alpha) are not rotated.
; ===============================================================================================================================
Func _V2_RenderSpriteRot($iTex, $fX, $fY, $fAngle, $iSrcX = 0, $iSrcY = 0, $iSrcW = 0, $iSrcH = 0)
	If $iTex < 0 Or $iTex >= $__V2_TexCount Then Return 0
	If $__V2_TexAlpha[$iTex] Then Return 0
	If Not $__V2_RScratchDc Then Return 0
	If $iSrcW <= 0 Then $iSrcW = $__V2_TexW[$iTex]
	If $iSrcH <= 0 Then $iSrcH = $__V2_TexHg[$iTex]
	Local $fZoom = $__V2_RCamZoom
	Local $iSize = Ceiling(Sqrt(($iSrcW * $fZoom) ^ 2 + ($iSrcH * $fZoom) ^ 2)) + 2
	If $iSize > $__V2_RScratchSize Then Return 0
	Local $fSx = ($fX - $__V2_RCamX) * $fZoom, $fSy = ($fY - $__V2_RCamY) * $fZoom
	If $fSx + $iSize < 0 Or $fSy + $iSize < 0 Or $fSx - $iSize > $__V2_RW Or $fSy - $iSize > $__V2_RH Then Return 0
	; 1. the scratch square, magenta (the colour key)
	Local $tRect = DllStructCreate($tagRECT)
	DllStructSetData($tRect, "Right", $iSize)
	DllStructSetData($tRect, "Bottom", $iSize)
	_WinAPI_FillRect($__V2_RScratchDc, $tRect, __V2_Brush(0xFF00FF))
	; 2. the rotated parallelogram: the source corners around the centre
	Local $aPts[3][2]
	_V2_RotatePoint(-$iSrcW * $fZoom / 2, -$iSrcH * $fZoom / 2, $fAngle, $aPts[0][0], $aPts[0][1])
	_V2_RotatePoint($iSrcW * $fZoom / 2, -$iSrcH * $fZoom / 2, $fAngle, $aPts[1][0], $aPts[1][1])
	_V2_RotatePoint(-$iSrcW * $fZoom / 2, $iSrcH * $fZoom / 2, $fAngle, $aPts[2][0], $aPts[2][1])
	For $p = 0 To 2
		$aPts[$p][0] += $iSize / 2
		$aPts[$p][1] += $iSize / 2
	Next
	Local $hSrcDc = _WinAPI_CreateCompatibleDC($__V2_RDc)
	_WinAPI_SelectObject($hSrcDc, $__V2_TexH[$iTex])
	Local $bPlg = _WinAPI_PlgBlt($__V2_RScratchDc, $aPts, $hSrcDc, $iSrcX, $iSrcY, $iSrcW, $iSrcH)
	_WinAPI_DeleteDC($hSrcDc)
	; 3. colour-key blit to the back buffer
	_WinAPI_TransparentBlt($__V2_RMemDc, $fSx - $iSize / 2, $fSy - $iSize / 2, $iSize, $iSize, $__V2_RScratchDc, 0, 0, $iSize, $iSize, 0xFF00FF)
	$__V2_RDrawn += 1
	Return $bPlg ? 1 : 0
EndFunc   ;==>_V2_RenderSpriteRot

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_RenderEntities
; Description ...: Draws every entity sprite of one layer (-1 = all), with the animator
;                  frame applied. The transform is the CENTRE of the entity: the sprite
;                  is drawn centred on it (same convention as the colliders). A non-zero
;                  transform angle rotates the sprite (colour-key textures only).
; ===============================================================================================================================
Func _V2_RenderEntities($iLayer = -1)
	For $id = 0 To $__V2_Next - 1
		If Not $__V2_Alive[$id] Then ContinueLoop
		If Not BitAND($__V2_Mask[$id], $V2_HAS_SPRITE) Then ContinueLoop
		Local $sp = $id * $V2_S_SPRITE
		If $iLayer >= 0 And $__V2_Sprite[$sp + $V2_SP_LAYER] <> $iLayer Then ContinueLoop
		Local $fX = 0, $fY = 0, $fAngle = 0
		If BitAND($__V2_Mask[$id], $V2_HAS_TRANSFORM) Then
			Local $t = $id * $V2_S_TRANSFORM
			$fX = $__V2_Transform[$t]
			$fY = $__V2_Transform[$t + 1]
			$fAngle = $__V2_Transform[$t + 2]
		EndIf
		Local $iSx = $__V2_Sprite[$sp + $V2_SP_X], $iSy = $__V2_Sprite[$sp + $V2_SP_Y]
		Local $iSw = $__V2_Sprite[$sp + $V2_SP_W], $iSh = $__V2_Sprite[$sp + $V2_SP_H]
		If BitAND($__V2_Mask[$id], $V2_HAS_ANIMATOR) Then
			Local $a = $id * $V2_S_ANIMATOR
			Local $iFrameW = $iSw
			If $iFrameW <= 0 Then $iFrameW = $__V2_TexW[$__V2_Sprite[$sp + $V2_SP_TEX]]
			$iSx = $__V2_Animator[$a + $V2_A_CURRENT] * $iFrameW
		EndIf
		Local $iDrawW = $iSw, $iDrawH = $iSh
		If $iDrawW <= 0 Then $iDrawW = $__V2_TexW[$__V2_Sprite[$sp + $V2_SP_TEX]]
		If $iDrawH <= 0 Then $iDrawH = $__V2_TexHg[$__V2_Sprite[$sp + $V2_SP_TEX]]
		If $fAngle <> 0 Then
			If _V2_RenderSpriteRot($__V2_Sprite[$sp + $V2_SP_TEX], $fX, $fY, $fAngle, $iSx, $iSy, $iSw, $iSh) Then ContinueLoop
		EndIf
		_V2_RenderSprite($__V2_Sprite[$sp + $V2_SP_TEX], $fX - $iDrawW / 2, $fY - $iDrawH / 2, $iSx, $iSy, $iSw, $iSh)
	Next
EndFunc   ;==>_V2_RenderEntities

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_RenderTilemap
; Description ...: Draws a tilemap through the camera. The whole map is rasterised
;                  once into a cached bitmap (the first call), then one blit per frame
;                  shows the visible part - not one FillRect per tile.
; ===============================================================================================================================
Func _V2_RenderTilemap($tm)
	Local $m = $__V2_Tm[$tm]
	If Not $m["cacheBmp"] Then _V2_TilemapBuildCache($tm)
	$m = $__V2_Tm[$tm]
	If Not $m["cacheBmp"] Then Return 0
	Local $iBltX = -$__V2_RCamX * $__V2_RCamZoom, $iBltY = -$__V2_RCamY * $__V2_RCamZoom
	$__V2_RDrawn += 1
	_WinAPI_BitBlt($__V2_RMemDc, $iBltX, $iBltY, $m["cols"] * $m["size"] * $__V2_RCamZoom, $m["rows"] * $m["size"] * $__V2_RCamZoom, $m["cacheDc"], 0, 0, $SRCCOPY)
	Return 1
EndFunc   ;==>_V2_RenderTilemap

; Rasterises every tile of a map into its own DIB (kept in the tilemap's Map).
Func _V2_TilemapBuildCache($tm)
	Local $m = $__V2_Tm[$tm]
	Local $iW = $m["cols"] * $m["size"], $iH = $m["rows"] * $m["size"]
	Local $hDc = _WinAPI_CreateCompatibleDC($__V2_RDc)
	Local $tBmi = DllStructCreate("dword biSize; long biWidth; long biHeight; word biPlanes; word biBitCount; dword biCompression; dword biSizeImage; long biXPelsPerMeter; long biYPelsPerMeter; dword biClrUsed; dword biClrImportant")
	DllStructSetData($tBmi, "biSize", 40)
	DllStructSetData($tBmi, "biWidth", $iW)
	DllStructSetData($tBmi, "biHeight", -$iH)
	DllStructSetData($tBmi, "biPlanes", 1)
	DllStructSetData($tBmi, "biBitCount", 32)
	Local $pBits = 0
	Local $hDib = _WinAPI_CreateDIBSection($hDc, $tBmi, 0, $pBits)
	If Not $hDib Then
		_WinAPI_DeleteDC($hDc)
		Return 0
	EndIf
	Local $hOld = _WinAPI_SelectObject($hDc, $hDib)
	If Not $hOld Then
		_WinAPI_DeleteObject($hDib)
		_WinAPI_DeleteDC($hDc)
		Return 0
	EndIf
	; a dark floor first, so the map does not blit pure black over the background
	Local $tFloor = DllStructCreate($tagRECT)
	DllStructSetData($tFloor, "Right", $iW)
	DllStructSetData($tFloor, "Bottom", $iH)
	_WinAPI_FillRect($hDc, $tFloor, __V2_Brush(0x0A0C14))
	; the DIB stays selected in the cache DC for its whole life: releasing it here
	; would leave an empty DC and every later BitBlt would copy nothing
	Local $aTiles = $m["tiles"], $aColors = $m["colors"], $iSize = $m["size"], $iCols = $m["cols"]
	Local $tRect = DllStructCreate($tagRECT)
	For $r = 0 To $m["rows"] - 1
		For $c = 0 To $iCols - 1
			Local $iTile = $aTiles[$r * $iCols + $c]
			If $iTile = 0 Then ContinueLoop
			Local $iColor = $iTile < 16 ? $aColors[$iTile] : 0x404040
			DllStructSetData($tRect, "Left", $c * $iSize)
			DllStructSetData($tRect, "Top", $r * $iSize)
			DllStructSetData($tRect, "Right", $c * $iSize + $iSize)
			DllStructSetData($tRect, "Bottom", $r * $iSize + $iSize)
			_WinAPI_FillRect($hDc, $tRect, __V2_Brush($iColor))
		Next
	Next
	$m["cacheBmp"] = $hDib
	$m["cacheDc"] = $hDc
	$__V2_Tm[$tm] = $m
	Return 1
EndFunc   ;==>_V2_TilemapBuildCache

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_RenderDrawn
; Description ...: Number of draw calls issued this frame (HUD, profiling).
; ===============================================================================================================================
Func _V2_RenderDrawn()
	Return $__V2_RDrawn
EndFunc   ;==>_V2_RenderDrawn
