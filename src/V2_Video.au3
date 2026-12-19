#Region ; V2_Video : video textures for Vesper2D, decoded by MediaFoundation.
;
; This is an optional BRIDGE, not part of the engine core: the engine itself
; stays dependency-free, this module needs MediaFoundation 0.16.0.
;
;   $hVid = _V2_VideoOpen("../media/clip.mp4", True)  ; True = play its audio too
;   ...
;   _V2_VideoUpdate($hVid)                            ; per fixed step
;   _V2_RenderVideo($hVid, 0, 0, 1280, 800)            ; world coordinates
;   ...
;   _V2_VideoClose($hVid)
;
; The decoded RGB32 frames are copied into an owned DIB (the reader's buffer is
; only locked until the next read), and the DIB is blitted by GDI like any other
; bitmap - no per-pixel work in AutoIt.
#EndRegion

#include-once
#include <WinAPI.au3>
#include "V2_Core.au3"
#include "V2_Render.au3"
#include "..\..\MediaFoundation_v0.16.0\MediaFoundation.au3"

Global Const $V2_MAX_VIDEOS = 4
Global $__V2_VidRead[$V2_MAX_VIDEOS], $__V2_VidPlay[$V2_MAX_VIDEOS]
Global $__V2_VidW[$V2_MAX_VIDEOS], $__V2_VidH[$V2_MAX_VIDEOS]
Global $__V2_VidDc[$V2_MAX_VIDEOS], $__V2_VidDib[$V2_MAX_VIDEOS], $__V2_VidOldBmp[$V2_MAX_VIDEOS]
Global $__V2_VidPix[$V2_MAX_VIDEOS]
Global $__V2_VidLoop[$V2_MAX_VIDEOS], $__V2_VidFps[$V2_MAX_VIDEOS]
Global $__V2_VidClock[$V2_MAX_VIDEOS], $__V2_VidNext[$V2_MAX_VIDEOS]
Global $__V2_VidDecoded[$V2_MAX_VIDEOS]

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_VideoOpen
; Description ...: Opens a video file, prepares its frame DIB, and optionally plays its audio.
; Syntax ........: _V2_VideoOpen($sFile[, $bAudio = False[, $bLoop = True]])
; Parameters ....: $sFile  - A media file with a video stream.
;                  $bAudio - Also open an audio-only play session (False by default, for a
;                            silent background or when the game has its own music).
;                  $bLoop  - Restart at the end (True by default).
; Return values .: A video handle (index), or -1 with @error: 2 file missing, 3 no free slot,
;                  4 open failed, 5 no video stream, 6 DIB failed.
; Author ........: Numeric1
; Related .......: _V2_VideoUpdate, _V2_RenderVideo, _V2_VideoClose
; ===============================================================================================================================
Func _V2_VideoOpen($sFile, $bAudio = False, $bLoop = True)
	If Not FileExists($sFile) Then Return SetError(2, 0, -1)
	Local $iSlot = -1
	For $k = 0 To $V2_MAX_VIDEOS - 1
		If $__V2_VidRead[$k] = 0 Then
			$iSlot = $k
			ExitLoop
		EndIf
	Next
	If $iSlot < 0 Then Return SetError(3, 0, -1)
	_MF_Startup()
	Local $hRead = _MF_Open($sFile, $MF_OPEN_ADVANCED_PROCESSING)
	If $hRead = 0 Then Return SetError(4, 0, -1)
	If Not _MF_SetFormat($hRead, "RGB32", $MF_STREAM_FIRST_VIDEO) Then
		_MF_Close($hRead)
		Return SetError(5, 0, -1)
	EndIf
	Local $iSlotMF = __MF_Lookup($hRead, $MF_KIND_READER)
	Local $iW = $aMF_Handle[$iSlotMF][$MF_H_WIDTH], $iH = $aMF_Handle[$iSlotMF][$MF_H_HEIGHT]
	If $iW <= 0 Or $iH <= 0 Then
		_MF_Close($hRead)
		Return SetError(5, 0, -1)
	EndIf
	; the stream frame rate, for pacing (fallback 25)
	Local $fFps = 25
	Local $aInfo = _MF_CurrentInfo($hRead)
	If IsArray($aInfo) And $aInfo[$MF_INFO_NUM] > 0 And $aInfo[$MF_INFO_DEN] > 0 Then $fFps = $aInfo[$MF_INFO_NUM] / $aInfo[$MF_INFO_DEN]

	; the owned frame buffer: a 32 bpp top-down DIB kept selected in its DC
	$__V2_VidDc[$iSlot] = _WinAPI_CreateCompatibleDC($__V2_RDc)
	Local $tBmi = DllStructCreate("dword biSize; long biWidth; long biHeight; word biPlanes; word biBitCount; dword biCompression; dword biSizeImage; long biXPelsPerMeter; long biYPelsPerMeter; dword biClrUsed; dword biClrImportant")
	DllStructSetData($tBmi, "biSize", 40)
	DllStructSetData($tBmi, "biWidth", $iW)
	DllStructSetData($tBmi, "biHeight", -$iH)
	DllStructSetData($tBmi, "biPlanes", 1)
	DllStructSetData($tBmi, "biBitCount", 32)
	Local $pBits = 0
	Local $hDib = _WinAPI_CreateDIBSection($__V2_VidDc[$iSlot], $tBmi, 0, $pBits)
	If Not $hDib Then
		_WinAPI_DeleteDC($__V2_VidDc[$iSlot])
		$__V2_VidDc[$iSlot] = 0
		_MF_Close($hRead)
		Return SetError(6, 0, -1)
	EndIf
	$__V2_VidDib[$iSlot] = $hDib
	$__V2_VidOldBmp[$iSlot] = _WinAPI_SelectObject($__V2_VidDc[$iSlot], $hDib)
	$__V2_VidPix[$iSlot] = DllStructCreate("byte[" & ($iW * $iH * 4) & "]", $pBits)

	$__V2_VidRead[$iSlot] = $hRead
	$__V2_VidW[$iSlot] = $iW
	$__V2_VidH[$iSlot] = $iH
	$__V2_VidFps[$iSlot] = $fFps
	$__V2_VidLoop[$iSlot] = $bLoop
	$__V2_VidClock[$iSlot] = TimerInit()
	$__V2_VidNext[$iSlot] = 0
	$__V2_VidDecoded[$iSlot] = 0
	If $bAudio Then
		$__V2_VidPlay[$iSlot] = _MF_PlayOpen($__V2_RHwnd, $sFile, $MF_PLAY_NONE, -1)
		If $__V2_VidPlay[$iSlot] Then _MF_PlayStart($__V2_VidPlay[$iSlot])
	EndIf
	Return $iSlot
EndFunc   ;==>_V2_VideoOpen

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_VideoUpdate
; Description ...: Called once per fixed step: decodes the frames that are due into the DIB.
; Parameters ....: $iSlot - Video handle.
; Return values .: 1 when a new frame was decoded, 0 otherwise.
; ===============================================================================================================================
Func _V2_VideoUpdate($iSlot)
	If $iSlot < 0 Or $iSlot >= $V2_MAX_VIDEOS Then Return 0
	If $__V2_VidRead[$iSlot] = 0 Then Return 0
	Local $fClock = TimerDiff($__V2_VidClock[$iSlot]) / 1000
	If $fClock < $__V2_VidNext[$iSlot] Then Return 0
	If Not _MF_ReadSample($__V2_VidRead[$iSlot]) Then
		; end of stream: rewind when looping, otherwise stay on the last frame
		If $__V2_VidLoop[$iSlot] Then
			_MF_Seek($__V2_VidRead[$iSlot], 0)
			If $__V2_VidPlay[$iSlot] Then
				_MF_PlaySeek($__V2_VidPlay[$iSlot], 0)
				_MF_PlayStart($__V2_VidPlay[$iSlot])
			EndIf
			$__V2_VidClock[$iSlot] = TimerInit()
			$__V2_VidNext[$iSlot] = 0
		Else
			$__V2_VidNext[$iSlot] = 1e9
		EndIf
		Return 0
	EndIf
	Local $aS = _MF_SampleInfo($__V2_VidRead[$iSlot])
	If Not IsArray($aS) Or $aS[$MF_SAMPLE_SIZE] <= 0 Then Return 0
	; own the pixels, then advance the pacing
	_WinAPI_MoveMemory($__V2_VidPix[$iSlot], $aS[$MF_SAMPLE_ADDR], $aS[$MF_SAMPLE_SIZE])
	$__V2_VidDecoded[$iSlot] += 1
	$__V2_VidNext[$iSlot] = $aS[$MF_SAMPLE_TIME] / 10000000 + 0.5 / $__V2_VidFps[$iSlot]
	Return 1
EndFunc   ;==>_V2_VideoUpdate

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_RenderVideo
; Description ...: Draws the current video frame in WORLD coordinates (camera applied).
; Syntax ........: _V2_RenderVideo($iSlot[, $fX = 0[, $fY = 0[, $fW = 0[, $fH = 0]]]])
; Parameters ....: $iSlot - Video handle. $fX, $fY - Top-left in the world.
;                  $fW, $fH - Destination size, 0 = the native frame size.
; Return values .: 1 when drawn, 0 when skipped (bad slot, off screen).
; ===============================================================================================================================
Func _V2_RenderVideo($iSlot, $fX = 0, $fY = 0, $fW = 0, $fH = 0)
	If $iSlot < 0 Or $iSlot >= $V2_MAX_VIDEOS Then Return 0
	If $__V2_VidRead[$iSlot] = 0 Then Return 0
	Local $iVw = $__V2_VidW[$iSlot], $iVh = $__V2_VidH[$iSlot]
	If $fW <= 0 Then $fW = $iVw
	If $fH <= 0 Then $fH = $iVh
	Local $fSx = ($fX - $__V2_RCamX) * $__V2_RCamZoom, $fSy = ($fY - $__V2_RCamY) * $__V2_RCamZoom
	Local $fSw = $fW * $__V2_RCamZoom, $fSh = $fH * $__V2_RCamZoom
	If $fSx > $__V2_RW Or $fSy > $__V2_RH Or $fSx + $fSw < 0 Or $fSy + $fSh < 0 Then Return 0
	If $fSw = $iVw And $fSh = $iVh Then
		_WinAPI_BitBlt($__V2_RMemDc, $fSx, $fSy, $fSw, $fSh, $__V2_VidDc[$iSlot], 0, 0, $SRCCOPY)
	Else
		_WinAPI_SetStretchBltMode($__V2_RMemDc, $COLORONCOLOR)
		_WinAPI_StretchBlt($__V2_RMemDc, $fSx, $fSy, $fSw, $fSh, $__V2_VidDc[$iSlot], 0, 0, $iVw, $iVh, $SRCCOPY)
	EndIf
	Return 1
EndFunc   ;==>_V2_RenderVideo

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_VideoSize
; Description ...: Outputs the native frame size of a video.
; ===============================================================================================================================
Func _V2_VideoSize($iSlot, ByRef $iW, ByRef $iH)
	$iW = $__V2_VidW[$iSlot]
	$iH = $__V2_VidH[$iSlot]
EndFunc   ;==>_V2_VideoSize

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_VideoDecoded
; Description ...: Number of frames decoded since the open - the -auto tests assert it.
; ===============================================================================================================================
Func _V2_VideoDecoded($iSlot)
	Return $__V2_VidDecoded[$iSlot]
EndFunc   ;==>_V2_VideoDecoded

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_VideoClose
; Description ...: Closes the reader (and the audio session), frees the DIB and its DC.
; ===============================================================================================================================
Func _V2_VideoClose($iSlot)
	If $iSlot < 0 Or $iSlot >= $V2_MAX_VIDEOS Then Return 0
	If $__V2_VidPlay[$iSlot] Then _MF_PlayClose($__V2_VidPlay[$iSlot])
	$__V2_VidPlay[$iSlot] = 0
	If $__V2_VidRead[$iSlot] Then _MF_Close($__V2_VidRead[$iSlot])
	$__V2_VidRead[$iSlot] = 0
	If $__V2_VidDc[$iSlot] Then
		_WinAPI_SelectObject($__V2_VidDc[$iSlot], $__V2_VidOldBmp[$iSlot])
		_WinAPI_DeleteObject($__V2_VidDib[$iSlot])
		_WinAPI_DeleteDC($__V2_VidDc[$iSlot])
		$__V2_VidDc[$iSlot] = 0
		$__V2_VidDib[$iSlot] = 0
	EndIf
	$__V2_VidPix[$iSlot] = 0
	Return 1
EndFunc   ;==>_V2_VideoClose
