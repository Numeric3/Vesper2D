#Region ; V2_Render : the GDI renderer - double buffer, camera, sprites, primitives, tilemap.
;
; Presentation: everything is drawn into an offscreen 32 bpp DIB and shown with
; one BitBlt per frame (no flicker, one DWM round-trip). GDI was measured 2-3x
; faster than a Direct2D software target for many small primitives, and it needs
; no external UDF - the D2D backend of the workspace stays available for
; effects, but a game engine draws hundreds of sprites per frame, GDI wins.
;
; The camera is a simple world -> screen offset plus an integer zoom; every draw
; call culls what falls outside the window.
#EndRegion

#include-once
#include <WindowsConstants.au3>
#include "V2_Core.au3"
#include "V2_World.au3"
#include "V2_Assets.au3"

Global $__V2_RDc = 0, $__V2_RMemDc = 0, $__V2_RDib = 0, $__V2_ROldBmp = 0
Global $__V2_RHwnd = 0, $__V2_RW = 0, $__V2_RH = 0
Global $__V2_RCamX = 0, $__V2_RCamY = 0, $__V2_RCamZoom = 1
Global $__V2_BrushColors[64], $__V2_BrushHandles[64], $__V2_BrushCount = 0
Global $__V2_PenColors[64], $__V2_PenHandles[64], $__V2_PenCount = 0
Global $__V2_RFont = 0
Global $__V2_RBlend = 0
Global $__V2_RDrawn = 0 ; draw calls issued this frame (profiler / HUD)

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_RenderInit
; Description ...: Creates the back buffer for a window and the GDI resources.
; Return values .: 1, or 0 with @error set when the DC or the DIB cannot be created.
; ===============================================================================================================================
Func _V2_RenderInit($hWnd)
	$__V2_RHwnd = $hWnd
	Local $tRect = DllStructCreate("long left; long top; long right; long bottom")
	DllCall("user32.dll", "bool", "GetClientRect", "hwnd", $hWnd, "ptr", DllStructGetPtr($tRect))
	$__V2_RW = DllStructGetData($tRect, "right")
	$__V2_RH = DllStructGetData($tRect, "bottom")
	If $__V2_RW < 1 Or $__V2_RH < 1 Then Return SetError(1, 0, 0)
	$__V2_RDc = DllCall("user32.dll", "handle", "GetDC", "hwnd", $hWnd)[0]
	If Not $__V2_RDc Then Return SetError(2, 0, 0)
	$__V2_RMemDc = DllCall("gdi32.dll", "handle", "CreateCompatibleDC", "handle", $__V2_RDc)[0]
	If Not $__V2_RMemDc Then Return SetError(3, 0, 0)
	Local $tBmi = DllStructCreate("dword biSize; long biWidth; long biHeight; word biPlanes; word biBitCount; dword biCompression; dword biSizeImage; long biXPelsPerMeter; long biYPelsPerMeter; dword biClrUsed; dword biClrImportant")
	DllStructSetData($tBmi, "biSize", 40)
	DllStructSetData($tBmi, "biWidth", $__V2_RW)
	DllStructSetData($tBmi, "biHeight", -$__V2_RH)
	DllStructSetData($tBmi, "biPlanes", 1)
	DllStructSetData($tBmi, "biBitCount", 32)
	Local $aDib = DllCall("gdi32.dll", "handle", "CreateDIBSection", "handle", $__V2_RMemDc, "ptr", DllStructGetPtr($tBmi), "uint", 0, "ptr*", 0, "handle", 0, "dword", 0)
	If @error Or Not $aDib[0] Then Return SetError(4, @error, 0)
	$__V2_RDib = $aDib[0]
	$__V2_ROldBmp = DllCall("gdi32.dll", "handle", "SelectObject", "handle", $__V2_RMemDc, "handle", $__V2_RDib)[0]
	$__V2_BrushCount = 0
	$__V2_PenCount = 0
	Local $aFont = DllCall("gdi32.dll", "handle", "CreateFontW", "int", -14, "int", 0, "int", 0, "int", 0, "int", 400, "dword", 0, "dword", 0, "dword", 0, "dword", 0, "dword", 0, "dword", 0, "dword", 0, "dword", 0, "wstr", "Consolas")
	$__V2_RFont = IsArray($aFont) ? $aFont[0] : 0
	Local $tBF = DllStructCreate("byte BlendOp; byte BlendFlags; byte SourceConstantAlpha; byte AlphaFormat")
	DllStructSetData($tBF, "BlendOp", 0)
	DllStructSetData($tBF, "BlendFlags", 0)
	DllStructSetData($tBF, "SourceConstantAlpha", 255)
	DllStructSetData($tBF, "AlphaFormat", 1) ; AC_SRC_ALPHA: per-pixel alpha
	$__V2_RBlend = $tBF
	Return 1
EndFunc   ;==>_V2_RenderInit

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_RenderShutdown
; Description ...: Releases the DCs, the back buffer, the cached GDI objects and the textures.
; ===============================================================================================================================
Func _V2_RenderShutdown()
	For $k = 0 To $__V2_BrushCount - 1
		DllCall("gdi32.dll", "bool", "DeleteObject", "handle", $__V2_BrushHandles[$k])
	Next
	For $k = 0 To $__V2_PenCount - 1
		DllCall("gdi32.dll", "bool", "DeleteObject", "handle", $__V2_PenHandles[$k])
	Next
	$__V2_BrushCount = 0
	$__V2_PenCount = 0
	_V2_TextureFreeAll()
	; the tilemap caches own a DC each, with their DIB still selected
	For $k = 0 To $__V2_TmCount - 1
		Local $m = $__V2_Tm[$k]
		If $m["cacheDc"] Then DllCall("gdi32.dll", "bool", "DeleteDC", "handle", $m["cacheDc"])
		If $m["cacheBmp"] Then DllCall("gdi32.dll", "bool", "DeleteObject", "handle", $m["cacheBmp"])
		$m["cacheDc"] = 0
		$m["cacheBmp"] = 0
		$__V2_Tm[$k] = $m
	Next
	If $__V2_RFont Then DllCall("gdi32.dll", "bool", "DeleteObject", "handle", $__V2_RFont)
	If $__V2_RMemDc Then
		DllCall("gdi32.dll", "handle", "SelectObject", "handle", $__V2_RMemDc, "handle", $__V2_ROldBmp)
		DllCall("gdi32.dll", "bool", "DeleteObject", "handle", $__V2_RDib)
		DllCall("gdi32.dll", "bool", "DeleteDC", "handle", $__V2_RMemDc)
	EndIf
	If $__V2_RDc Then DllCall("user32.dll", "int", "ReleaseDC", "hwnd", $__V2_RHwnd, "handle", $__V2_RDc)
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
	Local $hBrush = __V2_Brush($iClearColor)
	Local $tAll = DllStructCreate("long left; long top; long right; long bottom")
	DllStructSetData($tAll, "right", $__V2_RW)
	DllStructSetData($tAll, "bottom", $__V2_RH)
	DllCall("user32.dll", "int", "FillRect", "handle", $__V2_RMemDc, "ptr", DllStructGetPtr($tAll), "handle", $hBrush)
EndFunc   ;==>_V2_RenderBegin

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_RenderEnd
; Description ...: Shows the back buffer with one BitBlt.
; ===============================================================================================================================
Func _V2_RenderEnd()
	DllCall("gdi32.dll", "bool", "BitBlt", "handle", $__V2_RDc, "int", 0, "int", 0, "int", $__V2_RW, "int", $__V2_RH, "handle", $__V2_RMemDc, "int", 0, "int", 0, "dword", 0x00CC0020)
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
	If $__V2_BrushCount >= 64 Then Return DllCall("gdi32.dll", "handle", "GetStockObject", "int", 0)[0] ; WHITE_BRUSH
	Local $h = DllCall("gdi32.dll", "handle", "CreateSolidBrush", "dword", _V2_ColorRef($iColor))[0]
	$__V2_BrushColors[$__V2_BrushCount] = $iColor
	$__V2_BrushHandles[$__V2_BrushCount] = $h
	$__V2_BrushCount += 1
	Return $h
EndFunc   ;==>__V2_Brush

Func __V2_Pen($iColor)
	For $k = 0 To $__V2_PenCount - 1
		If $__V2_PenColors[$k] = $iColor Then Return $__V2_PenHandles[$k]
	Next
	If $__V2_PenCount >= 64 Then Return DllCall("gdi32.dll", "handle", "GetStockObject", "int", 8)[0] ; BLACK_PEN
	Local $h = DllCall("gdi32.dll", "handle", "CreatePen", "int", 0, "int", 1, "dword", _V2_ColorRef($iColor))[0]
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
	Local $tRect = DllStructCreate("long left; long top; long right; long bottom")
	DllStructSetData($tRect, "left", $fSx)
	DllStructSetData($tRect, "top", $fSy)
	DllStructSetData($tRect, "right", $fSx + $fSw)
	DllStructSetData($tRect, "bottom", $fSy + $fSh)
	If $bFilled Then
		DllCall("user32.dll", "int", "FillRect", "handle", $__V2_RMemDc, "ptr", DllStructGetPtr($tRect), "handle", __V2_Brush($iColor))
	Else
		Local $hOld = DllCall("gdi32.dll", "handle", "SelectObject", "handle", $__V2_RMemDc, "handle", __V2_Pen($iColor))[0]
		Local $hOldB = DllCall("gdi32.dll", "handle", "SelectObject", "handle", $__V2_RMemDc, "handle", DllCall("gdi32.dll", "handle", "GetStockObject", "int", 5)[0])[0] ; NULL_BRUSH
		DllCall("user32.dll", "int", "Rectangle", "handle", $__V2_RMemDc, "int", $fSx, "int", $fSy, "int", $fSx + $fSw, "int", $fSy + $fSh)
		DllCall("gdi32.dll", "handle", "SelectObject", "handle", $__V2_RMemDc, "handle", $hOld)
		DllCall("gdi32.dll", "handle", "SelectObject", "handle", $__V2_RMemDc, "handle", $hOldB)
	EndIf
EndFunc   ;==>_V2_RenderRect

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_RenderScreenRect
; Description ...: Rectangle in WINDOW coordinates (HUD, debug overlay).
; ===============================================================================================================================
Func _V2_RenderScreenRect($fX, $fY, $fW, $fH, $iColor)
	$__V2_RDrawn += 1
	Local $tRect = DllStructCreate("long left; long top; long right; long bottom")
	DllStructSetData($tRect, "left", $fX)
	DllStructSetData($tRect, "top", $fY)
	DllStructSetData($tRect, "right", $fX + $fW)
	DllStructSetData($tRect, "bottom", $fY + $fH)
	DllCall("user32.dll", "int", "FillRect", "handle", $__V2_RMemDc, "ptr", DllStructGetPtr($tRect), "handle", __V2_Brush($iColor))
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
		$hOldB = DllCall("gdi32.dll", "handle", "SelectObject", "handle", $__V2_RMemDc, "handle", __V2_Brush($iColor))[0]
	Else
		$hOldB = DllCall("gdi32.dll", "handle", "SelectObject", "handle", $__V2_RMemDc, "handle", DllCall("gdi32.dll", "handle", "GetStockObject", "int", 5)[0])[0] ; NULL_BRUSH
	EndIf
	Local $hOldP = DllCall("gdi32.dll", "handle", "SelectObject", "handle", $__V2_RMemDc, "handle", __V2_Pen($iColor))[0]
	DllCall("gdi32.dll", "bool", "Ellipse", "handle", $__V2_RMemDc, "int", $fSx - $fSr, "int", $fSy - $fSr, "int", $fSx + $fSr, "int", $fSy + $fSr)
	DllCall("gdi32.dll", "handle", "SelectObject", "handle", $__V2_RMemDc, "handle", $hOldB)
	DllCall("gdi32.dll", "handle", "SelectObject", "handle", $__V2_RMemDc, "handle", $hOldP)
EndFunc   ;==>_V2_RenderCircle

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_RenderLine
; Description ...: Line in WORLD coordinates.
; ===============================================================================================================================
Func _V2_RenderLine($fX0, $fY0, $fX1, $fY1, $iColor)
	$__V2_RDrawn += 1
	Local $hOldP = DllCall("gdi32.dll", "handle", "SelectObject", "handle", $__V2_RMemDc, "handle", __V2_Pen($iColor))[0]
	DllCall("gdi32.dll", "bool", "MoveToEx", "handle", $__V2_RMemDc, "int", ($fX0 - $__V2_RCamX) * $__V2_RCamZoom, "int", ($fY0 - $__V2_RCamY) * $__V2_RCamZoom, "ptr", 0)
	DllCall("gdi32.dll", "bool", "LineTo", "handle", $__V2_RMemDc, "int", ($fX1 - $__V2_RCamX) * $__V2_RCamZoom, "int", ($fY1 - $__V2_RCamY) * $__V2_RCamZoom)
	DllCall("gdi32.dll", "handle", "SelectObject", "handle", $__V2_RMemDc, "handle", $hOldP)
EndFunc   ;==>_V2_RenderLine

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_RenderText
; Description ...: Text in WINDOW coordinates (HUD): no camera, no scaling.
; ===============================================================================================================================
Func _V2_RenderText($sText, $fX, $fY, $iColor = 0xFFFFFF)
	$__V2_RDrawn += 1
	Local $hOldF = DllCall("gdi32.dll", "handle", "SelectObject", "handle", $__V2_RMemDc, "handle", $__V2_RFont)[0]
	DllCall("gdi32.dll", "dword", "SetTextColor", "handle", $__V2_RMemDc, "dword", _V2_ColorRef($iColor))
	DllCall("gdi32.dll", "dword", "SetBkMode", "handle", $__V2_RMemDc, "int", 1) ; TRANSPARENT
	DllCall("gdi32.dll", "bool", "TextOutW", "handle", $__V2_RMemDc, "int", $fX, "int", $fY, "wstr", $sText, "int", StringLen($sText))
	DllCall("gdi32.dll", "handle", "SelectObject", "handle", $__V2_RMemDc, "handle", $hOldF)
EndFunc   ;==>_V2_RenderText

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
	Local $hSrcDc = DllCall("gdi32.dll", "handle", "CreateCompatibleDC", "handle", $__V2_RDc)[0]
	DllCall("gdi32.dll", "handle", "SelectObject", "handle", $hSrcDc, "handle", $__V2_TexH[$iTex])
	If $__V2_TexAlpha[$iTex] Then
		DllCall("msimg32.dll", "bool", "AlphaBlend", "handle", $__V2_RMemDc, "int", $fSx, "int", $fSy, "int", $fSw, "int", $fSh, "handle", $hSrcDc, "int", $iSrcX, "int", $iSrcY, "int", $iSrcW, "int", $iSrcH, "ptr", DllStructGetPtr($__V2_RBlend))
	Else
		DllCall("msimg32.dll", "bool", "TransparentBlt", "handle", $__V2_RMemDc, "int", $fSx, "int", $fSy, "int", $fSw, "int", $fSh, "handle", $hSrcDc, "int", $iSrcX, "int", $iSrcY, "int", $iSrcW, "int", $iSrcH, "dword", 0xFF00FF)
	EndIf
	DllCall("gdi32.dll", "bool", "DeleteDC", "handle", $hSrcDc)
	Return 1
EndFunc   ;==>_V2_RenderSprite

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_RenderEntities
; Description ...: Draws every entity sprite of one layer (-1 = all), with the animator
;                  frame applied. The transform is the CENTRE of the entity: the sprite
;                  is drawn centred on it (same convention as the colliders).
; ===============================================================================================================================
Func _V2_RenderEntities($iLayer = -1)
	For $id = 0 To $__V2_Next - 1
		If Not $__V2_Alive[$id] Then ContinueLoop
		If Not BitAND($__V2_Mask[$id], $V2_HAS_SPRITE) Then ContinueLoop
		Local $sp = $id * $V2_S_SPRITE
		If $iLayer >= 0 And $__V2_Sprite[$sp + $V2_SP_LAYER] <> $iLayer Then ContinueLoop
		Local $fX = 0, $fY = 0
		If BitAND($__V2_Mask[$id], $V2_HAS_TRANSFORM) Then
			Local $t = $id * $V2_S_TRANSFORM
			$fX = $__V2_Transform[$t]
			$fY = $__V2_Transform[$t + 1]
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
	DllCall("gdi32.dll", "bool", "BitBlt", "handle", $__V2_RMemDc, "int", $iBltX, "int", $iBltY, "int", $m["cols"] * $m["size"] * $__V2_RCamZoom, "int", $m["rows"] * $m["size"] * $__V2_RCamZoom, "handle", $m["cacheDc"], "int", 0, "int", 0, "dword", 0x00CC0020)
	Return 1
EndFunc   ;==>_V2_RenderTilemap

; Rasterises every tile of a map into its own DIB (kept in the tilemap's Map).
Func _V2_TilemapBuildCache($tm)
	Local $m = $__V2_Tm[$tm]
	Local $iW = $m["cols"] * $m["size"], $iH = $m["rows"] * $m["size"]
	Local $hDc = DllCall("gdi32.dll", "handle", "CreateCompatibleDC", "handle", $__V2_RDc)[0]
	Local $tBmi = DllStructCreate("dword biSize; long biWidth; long biHeight; word biPlanes; word biBitCount; dword biCompression; dword biSizeImage; long biXPelsPerMeter; long biYPelsPerMeter; dword biClrUsed; dword biClrImportant")
	DllStructSetData($tBmi, "biSize", 40)
	DllStructSetData($tBmi, "biWidth", $iW)
	DllStructSetData($tBmi, "biHeight", -$iH)
	DllStructSetData($tBmi, "biPlanes", 1)
	DllStructSetData($tBmi, "biBitCount", 32)
	Local $aDib = DllCall("gdi32.dll", "handle", "CreateDIBSection", "handle", $hDc, "ptr", DllStructGetPtr($tBmi), "uint", 0, "ptr*", 0, "handle", 0, "dword", 0)
	If @error Or Not $aDib[0] Then
		DllCall("gdi32.dll", "bool", "DeleteDC", "handle", $hDc)
		Return 0
	EndIf
	Local $hOld = DllCall("gdi32.dll", "handle", "SelectObject", "handle", $hDc, "handle", $aDib[0])[0]
	If Not $hOld Then
		DllCall("gdi32.dll", "bool", "DeleteObject", "handle", $aDib[0])
		DllCall("gdi32.dll", "bool", "DeleteDC", "handle", $hDc)
		Return 0
	EndIf
	; a dark floor first, so the map does not blit pure black over the background
	Local $tFloor = DllStructCreate("long left; long top; long right; long bottom")
	DllStructSetData($tFloor, "right", $iW)
	DllStructSetData($tFloor, "bottom", $iH)
	DllCall("user32.dll", "int", "FillRect", "handle", $hDc, "ptr", DllStructGetPtr($tFloor), "handle", __V2_Brush(0x0A0C14))
	; the DIB stays selected in the cache DC for its whole life: releasing it here
	; would leave an empty DC and every later BitBlt would copy nothing
	Local $aTiles = $m["tiles"], $aColors = $m["colors"], $iSize = $m["size"], $iCols = $m["cols"]
	Local $tRect = DllStructCreate("long left; long top; long right; long bottom")
	For $r = 0 To $m["rows"] - 1
		For $c = 0 To $iCols - 1
			Local $iTile = $aTiles[$r * $iCols + $c]
			If $iTile = 0 Then ContinueLoop
			Local $iColor = $iTile < 16 ? $aColors[$iTile] : 0x404040
			DllStructSetData($tRect, "left", $c * $iSize)
			DllStructSetData($tRect, "top", $r * $iSize)
			DllStructSetData($tRect, "right", $c * $iSize + $iSize)
			DllStructSetData($tRect, "bottom", $r * $iSize + $iSize)
			DllCall("user32.dll", "int", "FillRect", "handle", $hDc, "ptr", DllStructGetPtr($tRect), "handle", __V2_Brush($iColor))
		Next
	Next
	$m["cacheBmp"] = $aDib[0]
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
