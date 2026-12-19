#Region ; V2_Input : keyboard and mouse state with edge detection and action bindings.
;
; Only the keys you watch are polled (_IsPressed costs a DllCall each), so the
; per-frame cost is proportional to what the game uses, not to the keyboard.
;   _V2_InputWatch(0x20)            ; watch Space
;   _V2_InputBind("fire", $aKeys)    ; an action is a group of keys (watched automatically)
;   _V2_InputUpdate()               ; once per frame
;   _V2_ActionDown("fire")          ; held
;   _V2_ActionPressed("fire")       ; just pressed this frame
;
; Edge logic: Pressed = Now And Not Prev, Released = Prev And Not Now - the state
; can be injected (_V2_InputInject) so the logic is unit-testable without a keyboard.
#EndRegion

#include-once
#include <Misc.au3>
#include <WinAPI.au3>
#include "V2_Core.au3"

Global $__V2_KeyNow[256], $__V2_KeyPrev[256]
Global $__V2_TrackCodes[256], $__V2_TrackHex[256], $__V2_TrackCount = 0
Global $__V2_ActNames[64], $__V2_ActKeys[64], $__V2_ActCount = 0
Global $__V2_MouseX = 0, $__V2_MouseY = 0, $__V2_MouseNow[3], $__V2_MousePrev[3]
Global $__V2_InputHwnd = 0

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_InputInit
; Description ...: Resets the input state; the optional window is used for the mouse position.
; ===============================================================================================================================
Func _V2_InputInit($hWnd = 0)
	$__V2_InputHwnd = $hWnd
	$__V2_TrackCount = 0
	$__V2_ActCount = 0
	For $k = 0 To 255
		$__V2_KeyNow[$k] = 0
		$__V2_KeyPrev[$k] = 0
	Next
	For $k = 0 To 2
		$__V2_MouseNow[$k] = 0
		$__V2_MousePrev[$k] = 0
	Next
EndFunc   ;==>_V2_InputInit

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_Vk
; Description ...: Virtual-key code of a character ("a".."z", "0".."9", or an explicit code).
; ===============================================================================================================================
Func _V2_Vk($v)
	If IsNumber($v) Then Return $v
	Local $s = StringUpper($v)
	If StringLen($s) = 1 Then Return Asc($s)
	Return 0
EndFunc   ;==>_V2_Vk

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_InputWatch
; Description ...: Starts tracking a virtual-key code (idempotent).
; ===============================================================================================================================
Func _V2_InputWatch($iCode)
	$iCode = _V2_Vk($iCode)
	If $iCode < 0 Or $iCode > 255 Then Return 0
	For $k = 0 To $__V2_TrackCount - 1
		If $__V2_TrackCodes[$k] = $iCode Then Return 1
	Next
	$__V2_TrackCodes[$__V2_TrackCount] = $iCode
	$__V2_TrackHex[$__V2_TrackCount] = Hex($iCode, 2)
	$__V2_TrackCount += 1
	Return 1
EndFunc   ;==>_V2_InputWatch

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_InputBind
; Description ...: Binds an action name to a list of keys (an int, a char, or an array of them).
; ===============================================================================================================================
Func _V2_InputBind($sAction, $vKeys)
	Local $aKeys
	If IsArray($vKeys) Then
		$aKeys = $vKeys
	Else
		Local $aOne[1] = [$vKeys]
		$aKeys = $aOne
	EndIf
	Local $iIdx = -1
	For $k = 0 To $__V2_ActCount - 1
		If $__V2_ActNames[$k] = $sAction Then
			$iIdx = $k
			ExitLoop
		EndIf
	Next
	If $iIdx = -1 Then
		If $__V2_ActCount >= 63 Then Return 0
		$iIdx = $__V2_ActCount
		$__V2_ActNames[$iIdx] = $sAction
		$__V2_ActCount += 1
	EndIf
	For $k = 0 To UBound($aKeys) - 1
		$aKeys[$k] = _V2_Vk($aKeys[$k])
		_V2_InputWatch($aKeys[$k])
	Next
	$__V2_ActKeys[$iIdx] = $aKeys
	Return 1
EndFunc   ;==>_V2_InputBind

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_InputUpdate
; Description ...: Samples every watched key and the mouse, once per frame.
; Remarks .......: GUIGetMsg is deliberately NOT called here: it sleeps ~10 ms when the
;                  message queue is empty (measured), which would cap the whole loop.
#EndRegion

Func _V2_InputUpdate()
	For $k = 0 To $__V2_TrackCount - 1
		Local $iCode = $__V2_TrackCodes[$k]
		$__V2_KeyPrev[$iCode] = $__V2_KeyNow[$iCode]
		$__V2_KeyNow[$iCode] = _IsPressed($__V2_TrackHex[$k]) ? 1 : 0
	Next
	For $b = 0 To 2
		$__V2_MousePrev[$b] = $__V2_MouseNow[$b]
	Next
	; _WinAPI_GetMousePos returns a POINT struct (not an array)
	If $__V2_InputHwnd Then
		Local $tPos = _WinAPI_GetMousePos(True, $__V2_InputHwnd)
		If IsDllStruct($tPos) Then
			$__V2_MouseX = DllStructGetData($tPos, "X")
			$__V2_MouseY = DllStructGetData($tPos, "Y")
		EndIf
	Else
		Local $aPos = MouseGetPos()
		$__V2_MouseX = $aPos[0]
		$__V2_MouseY = $aPos[1]
	EndIf
	$__V2_MouseNow[0] = _IsPressed("01") ? 1 : 0
	$__V2_MouseNow[1] = _IsPressed("02") ? 1 : 0
	$__V2_MouseNow[2] = _IsPressed("04") ? 1 : 0
EndFunc   ;==>_V2_InputUpdate

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_InputInject
; Description ...: Feeds a key state instead of the keyboard (tests, replays).
; ===============================================================================================================================
Func _V2_InputInject($iCode, $bDown)
	$iCode = _V2_Vk($iCode)
	$__V2_KeyPrev[$iCode] = $__V2_KeyNow[$iCode]
	$__V2_KeyNow[$iCode] = $bDown ? 1 : 0
EndFunc   ;==>_V2_InputInject

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_KeyDown / _V2_KeyPressed / _V2_KeyReleased
; Description ...: Held / just pressed / just released, for a virtual-key code.
; ===============================================================================================================================
Func _V2_KeyDown($iCode)
	$iCode = _V2_Vk($iCode)
	Return $__V2_KeyNow[$iCode] <> 0
EndFunc   ;==>_V2_KeyDown

Func _V2_KeyPressed($iCode)
	$iCode = _V2_Vk($iCode)
	Return $__V2_KeyNow[$iCode] And Not $__V2_KeyPrev[$iCode]
EndFunc   ;==>_V2_KeyPressed

Func _V2_KeyReleased($iCode)
	$iCode = _V2_Vk($iCode)
	Return Not $__V2_KeyNow[$iCode] And $__V2_KeyPrev[$iCode]
EndFunc   ;==>_V2_KeyReleased

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_ActionDown / _V2_ActionPressed
; Description ...: Held / just pressed, for an action bound with _V2_InputBind.
; ===============================================================================================================================
Func _V2_ActionDown($sAction)
	For $k = 0 To $__V2_ActCount - 1
		If $__V2_ActNames[$k] = $sAction Then
			Local $aKeys = $__V2_ActKeys[$k]
			For $j = 0 To UBound($aKeys) - 1
				If $__V2_KeyNow[$aKeys[$j]] Then Return True
			Next
			Return False
		EndIf
	Next
	Return False
EndFunc   ;==>_V2_ActionDown

Func _V2_ActionPressed($sAction)
	For $k = 0 To $__V2_ActCount - 1
		If $__V2_ActNames[$k] = $sAction Then
			Local $aKeys = $__V2_ActKeys[$k]
			For $j = 0 To UBound($aKeys) - 1
				If $__V2_KeyNow[$aKeys[$j]] And Not $__V2_KeyPrev[$aKeys[$j]] Then Return True
			Next
			Return False
		EndIf
	Next
	Return False
EndFunc   ;==>_V2_ActionPressed

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_MouseX / _V2_MouseY / _V2_MouseDown
; Description ...: Mouse position (window-relative when a window was given) and buttons.
; Parameters ....: $iButton - 0 left, 1 right, 2 middle.
; ===============================================================================================================================
Func _V2_MouseX()
	Return $__V2_MouseX
EndFunc   ;==>_V2_MouseX

Func _V2_MouseY()
	Return $__V2_MouseY
EndFunc   ;==>_V2_MouseY

Func _V2_MouseDown($iButton = 0)
	Return $__V2_MouseNow[$iButton] <> 0
EndFunc   ;==>_V2_MouseDown

Func _V2_MousePressed($iButton = 0)
	Return $__V2_MouseNow[$iButton] And Not $__V2_MousePrev[$iButton]
EndFunc   ;==>_V2_MousePressed
