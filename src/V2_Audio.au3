#Region ; V2_Audio : music and sound effects through the official Sound.au3 (MCI).
;
;   _V2_MusicPlay("level.wav", True)   ; one looping track
;   _V2_SfxPlay("hit.wav")             ; fire and forget, up to $V2_MAX_SFX at once
;   _V2_AudioUpdate()                 ; once per frame: loops the music, frees the sfx
;
; No asset file is required to try it: _V2_AudioWavCreate writes a small sine
; WAV, and the tests/examples generate their sounds at run time.
#EndRegion

#include-once
#include <Sound.au3>
#include <WinAPI.au3>
#include "V2_Core.au3"

Global Const $V2_MAX_SFX = 4
Global $__V2_Music = 0, $__V2_MusicLoop = False, $__V2_MusicPath = ""
Global $__V2_Sfx[$V2_MAX_SFX]

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_MusicPlay
; Description ...: Opens a file and plays it as the (single) music track, replacing the previous one.
; Syntax ........: _V2_MusicPlay($sFile[, $bLoop = True])
; Return values .: Success: 1. Failure: 0, @error = 2 when the file does not exist, 3 when MCI cannot open it.
; Remarks .......: The looping is done by _V2_AudioUpdate, not by MCI itself.
; ===============================================================================================================================
Func _V2_MusicPlay($sFile, $bLoop = True)
	If Not FileExists($sFile) Then Return SetError(2, 0, 0)
	_V2_MusicStop()
	Local $aSnd = _SoundOpen($sFile)
	If @error Or Not IsArray($aSnd) Then Return SetError(3, @error, 0)
	$__V2_Music = $aSnd
	$__V2_MusicLoop = $bLoop
	$__V2_MusicPath = $sFile
	_SoundPlay($__V2_Music)
	Return 1
EndFunc   ;==>_V2_MusicPlay

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_MusicStop / _V2_MusicPause / _V2_MusicResume
; Description ...: Controls the music track (no-op when nothing plays).
; ===============================================================================================================================
Func _V2_MusicStop()
	If IsArray($__V2_Music) Then _SoundClose($__V2_Music)
	$__V2_Music = 0
EndFunc   ;==>_V2_MusicStop

Func _V2_MusicPause()
	If IsArray($__V2_Music) Then _SoundPause($__V2_Music)
EndFunc   ;==>_V2_MusicPause

Func _V2_MusicResume()
	If IsArray($__V2_Music) Then _SoundResume($__V2_Music)
EndFunc   ;==>_V2_MusicResume

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_MusicPosition / _V2_MusicLength / _V2_MusicStatus
; Description ...: Seconds played, seconds total (-1 if unknown), "playing"/"paused"/"stopped".
; Remarks .......: Sound.au3 mode 2 is milliseconds; mode 1 would return a "hh:mm:ss" string.
; ===============================================================================================================================
Func _V2_MusicPosition()
	If Not IsArray($__V2_Music) Then Return 0
	Return _SoundPos($__V2_Music, 2) / 1000
EndFunc   ;==>_V2_MusicPosition

Func _V2_MusicLength()
	If Not IsArray($__V2_Music) Then Return -1
	Return _SoundLength($__V2_Music, 2) / 1000
EndFunc   ;==>_V2_MusicLength

Func _V2_MusicStatus()
	If Not IsArray($__V2_Music) Then Return "stopped"
	Return _SoundStatus($__V2_Music)
EndFunc   ;==>_V2_MusicStatus

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_SfxPlay
; Description ...: Plays a short sound on a free channel (the oldest is stolen when full).
; Return values .: Success: the channel index (0-based). Failure: -1.
; ===============================================================================================================================
Func _V2_SfxPlay($sFile)
	If Not FileExists($sFile) Then Return -1
	Local $iFree = -1
	For $k = 0 To $V2_MAX_SFX - 1
		If Not IsArray($__V2_Sfx[$k]) Then
			$iFree = $k
			ExitLoop
		EndIf
	Next
	If $iFree < 0 Then
		$iFree = 0
		_SoundClose($__V2_Sfx[0])
		$__V2_Sfx[0] = 0
	EndIf
	Local $aSnd = _SoundOpen($sFile)
	If @error Or Not IsArray($aSnd) Then Return -1
	$__V2_Sfx[$iFree] = $aSnd
	_SoundPlay($__V2_Sfx[$iFree])
	Return $iFree
EndFunc   ;==>_V2_SfxPlay

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_AudioUpdate
; Description ...: Once per frame: restarts the music when it ended (loop mode), closes the
;                  finished sound effects. Cheap (one MCI status per open sound).
; ===============================================================================================================================
Func _V2_AudioUpdate()
	If IsArray($__V2_Music) And $__V2_MusicLoop Then
		If _SoundStatus($__V2_Music) = "stopped" Then
			_SoundSeek($__V2_Music, 0, 0, 0)
			_SoundPlay($__V2_Music)
		EndIf
	EndIf
	For $k = 0 To $V2_MAX_SFX - 1
		If IsArray($__V2_Sfx[$k]) Then
			If _SoundStatus($__V2_Sfx[$k]) = "stopped" Then
				_SoundClose($__V2_Sfx[$k])
				$__V2_Sfx[$k] = 0
			EndIf
		EndIf
	Next
EndFunc   ;==>_V2_AudioUpdate

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_AudioShutdown
; Description ...: Closes every open sound (music and effects).
; ===============================================================================================================================
Func _V2_AudioShutdown()
	_V2_MusicStop()
	For $k = 0 To $V2_MAX_SFX - 1
		If IsArray($__V2_Sfx[$k]) Then _SoundClose($__V2_Sfx[$k])
		$__V2_Sfx[$k] = 0
	Next
EndFunc   ;==>_V2_AudioShutdown

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_AudioWavCreate
; Description ...: Writes a small 16-bit mono PCM WAV: a sine with a fade-out (no click).
; Syntax ........: _V2_AudioWavCreate($sPath[, $iFreq = 440[, $iMs = 300[, $iRate = 22050[, $iVolume = 9000]]]])
; Return values .: Success: 1. Failure: 0 with @error set (1 bad length, 2 the file cannot be written).
; Remarks .......: The whole WAV lives in one DllStruct and is written with one native
;                  _WinAPI_WriteFile - no slow per-sample file writes.
; ===============================================================================================================================
Func _V2_AudioWavCreate($sPath, $iFreq = 440, $iMs = 300, $iRate = 22050, $iVolume = 9000)
	Local $iSamples = Int($iRate * $iMs / 1000)
	If $iSamples < 1 Then Return SetError(1, 0, 0)
	Local $iData = $iSamples * 2
	Local $tWav = DllStructCreate("char riff[4]; dword size; char wave[4]; char fmt[4]; dword fmtSize; word pcm; word chans; dword rate; dword byteRate; word align; word bits; char data[4]; dword dataSize; short samples[" & $iSamples & "]")
	DllStructSetData($tWav, "riff", "RIFF")
	DllStructSetData($tWav, "size", 36 + $iData)
	DllStructSetData($tWav, "wave", "WAVE")
	DllStructSetData($tWav, "fmt", "fmt ")
	DllStructSetData($tWav, "fmtSize", 16)
	DllStructSetData($tWav, "pcm", 1)
	DllStructSetData($tWav, "chans", 1)
	DllStructSetData($tWav, "rate", $iRate)
	DllStructSetData($tWav, "byteRate", $iRate * 2)
	DllStructSetData($tWav, "align", 2)
	DllStructSetData($tWav, "bits", 16)
	DllStructSetData($tWav, "data", "data")
	DllStructSetData($tWav, "dataSize", $iData)
	For $n = 0 To $iSamples - 1
		Local $fFade = 1 - $n / $iSamples
		DllStructSetData($tWav, "samples", Int(Sin(2 * $V2_PI * $iFreq * $n / $iRate) * $iVolume * $fFade), $n + 1)
	Next
	Local $hFile = _WinAPI_CreateFile($sPath, 1, 4) ; CREATE_ALWAYS, GENERIC_WRITE
	If Not $hFile Then Return SetError(2, 0, 0)
	Local $iWritten
	_WinAPI_WriteFile($hFile, DllStructGetPtr($tWav), DllStructGetSize($tWav), $iWritten)
	_WinAPI_CloseHandle($hFile)
	Return 1
EndFunc   ;==>_V2_AudioWavCreate
