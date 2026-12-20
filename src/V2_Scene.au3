#Region ; V2_Scene : the scene stack and the application runner (the main loop).
;
; A scene is a set of callbacks (enter, update, draw, exit) registered by name:
;   _V2_SceneRegister("menu", "MenuEnter", "MenuUpdate", "MenuDraw", "MenuExit")
;   _V2_ScenePush("menu")
;
; The runner owns the professional part of the loop:
;   - a FIXED timestep with an accumulator (_V2_TimeAdd/_V2_TimeSteps): the
;     simulation is identical whatever the frame rate, and the drawing gets an
;     interpolation alpha;
;   - a frame limiter (60 fps) with the Windows timer resolution raised to 1 ms
;     (timeBeginPeriod) so Sleep is precise;
;   - an -auto mode: no input, a fixed duration, an exit code given by the scene -
;     the demo uses it as an integration test.
#EndRegion

#include-once
#include <GUIConstantsEx.au3>
#include "V2_Core.au3"
#include "V2_World.au3"
#include "V2_Input.au3"
#include "V2_Render.au3"
#include "V2_Physics.au3"
#include "V2_Particles.au3"

Global $__V2_SceneNames[32], $__V2_SceneEnter[32], $__V2_SceneUpdate[32], $__V2_SceneDraw[32], $__V2_SceneExit[32], $__V2_SceneCount = 0
Global $__V2_Stack[16], $__V2_StackTop = 0
Global $__V2_AppHwnd = 0, $__V2_AppRunning = False
Global $__V2_AutoMode = False, $__V2_AutoMs = 5000, $__V2_AppResult = True
Global $__V2_AppDebug = False, $__V2_ShotPath = ""
Global $__V2_AppFrames = 0
Global $__V2_TimerRaised = False

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_SceneRegister
; Description ...: Declares a scene. Empty callback names are allowed.
; ===============================================================================================================================
Func _V2_SceneRegister($sName, $sEnter = "", $sUpdate = "", $sDraw = "", $sExit = "")
	If $__V2_SceneCount >= 31 Then Return 0
	Local $i = $__V2_SceneCount
	$__V2_SceneNames[$i] = $sName
	$__V2_SceneEnter[$i] = $sEnter
	$__V2_SceneUpdate[$i] = $sUpdate
	$__V2_SceneDraw[$i] = $sDraw
	$__V2_SceneExit[$i] = $sExit
	$__V2_SceneCount += 1
	Return 1
EndFunc   ;==>_V2_SceneRegister

Func __V2_SceneIndex($sName)
	For $k = 0 To $__V2_SceneCount - 1
		If $__V2_SceneNames[$k] = $sName Then Return $k
	Next
	Return -1
EndFunc   ;==>__V2_SceneIndex

Func __V2_SceneCall($sFn)
	If $sFn <> "" Then Call($sFn)
EndFunc   ;==>__V2_SceneCall

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_ScenePush
; Description ...: Pushes a scene on the stack and runs its enter callback.
; ===============================================================================================================================
Func _V2_ScenePush($sName)
	Local $i = __V2_SceneIndex($sName)
	If $i < 0 Or $__V2_StackTop >= 15 Then Return 0
	$__V2_Stack[$__V2_StackTop] = $i
	$__V2_StackTop += 1
	__V2_SceneCall($__V2_SceneEnter[$i])
	Return 1
EndFunc   ;==>_V2_ScenePush

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_ScenePop
; Description ...: Runs the exit callback of the top scene and pops it.
; ===============================================================================================================================
Func _V2_ScenePop()
	If $__V2_StackTop <= 0 Then Return 0
	$__V2_StackTop -= 1
	__V2_SceneCall($__V2_SceneExit[$__V2_Stack[$__V2_StackTop]])
	Return 1
EndFunc   ;==>_V2_ScenePop

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_SceneReplace
; Description ...: Pops the top scene and pushes another one.
; ===============================================================================================================================
Func _V2_SceneReplace($sName)
	_V2_ScenePop()
	Return _V2_ScenePush($sName)
EndFunc   ;==>_V2_SceneReplace

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_SceneCurrent
; Description ...: Name of the top scene ("" when the stack is empty).
; ===============================================================================================================================
Func _V2_SceneCurrent()
	If $__V2_StackTop <= 0 Then Return ""
	Return $__V2_SceneNames[$__V2_Stack[$__V2_StackTop - 1]]
EndFunc   ;==>_V2_SceneCurrent

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_AppInit
; Description ...: Creates the window and every subsystem, ready for _V2_AppRun.
; Parameters ....: $sTitle - Window title. $iW, $iH - Client size.
; Return values .: 1, or 0 with @error set (see _V2_RenderInit).
; ===============================================================================================================================
Func _V2_AppInit($sTitle, $iW, $iH)
	Opt("GUIOnEventMode", 1)
	$__V2_AppHwnd = GUICreate($sTitle, $iW, $iH, -1, -1, BitOR(0x00C00000, 0x00080000)) ; caption + close box
	If Not $__V2_AppHwnd Then Return SetError(1, 0, 0)
	GUISetBkColor(0x000000, $__V2_AppHwnd)
	GUISetOnEvent(-3, "__V2_OnClose") ; $GUI_EVENT_CLOSE
	GUISetState(@SW_SHOW, $__V2_AppHwnd)
	If Not _V2_RenderInit($__V2_AppHwnd) Then Return SetError(2, @error, 0)
	_V2_InputInit($__V2_AppHwnd)
	_V2_InputWatch(0x1B) ; Esc
	_V2_InputWatch(0x70) ; F1
	_V2_TimeInit()
	If Not $__V2_TimerRaised Then
		DllCall("winmm.dll", "uint", "timeBeginPeriod", "uint", 1)
		$__V2_TimerRaised = True
	EndIf
	$__V2_AppRunning = True
	Return 1
EndFunc   ;==>_V2_AppInit

Func __V2_OnClose()
	$__V2_AppRunning = False
EndFunc   ;==>__V2_OnClose

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_AppSetAuto
; Description ...: Unattended mode for tests/demos: no input handling, the loop stops
;                  after $iMs milliseconds, and _V2_AppExitCode returns 0 only if the
;                  scene declared success with _V2_AppSetResult.
; ===============================================================================================================================
Func _V2_AppSetAuto($iMs = 5000)
	$__V2_AutoMode = True
	$__V2_AutoMs = $iMs
EndFunc   ;==>_V2_AppSetAuto

Func _V2_AppSetResult($bOk)
	$__V2_AppResult = $bOk
EndFunc   ;==>_V2_AppSetResult

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_AppStop
; Description ...: Asks the main loop to stop at the end of the current frame
;                  (a menu "Quit" calls it; the scene stack is unwound normally).
; ===============================================================================================================================
Func _V2_AppStop()
	$__V2_AppRunning = False
EndFunc   ;==>_V2_AppStop

Func _V2_AppSetDebug($bShow)
	$__V2_AppDebug = $bShow
EndFunc   ;==>_V2_AppSetDebug

Func _V2_AppSetShot($sPath)
	$__V2_ShotPath = $sPath
EndFunc   ;==>_V2_AppSetShot

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_AppParseArgs
; Description ...: Reads -auto, -debug and -shot <file> from the command line.
; Return values .: True when -auto was given (the examples use it to skip input).
; Remarks .......: Without -auto the debug overlay is shown by default.
; ===============================================================================================================================
Func _V2_AppParseArgs($iAutoMs = 5000)
	Local $bAuto = False
	Local $i = 1
	While $i <= $CmdLine[0]
		Switch $CmdLine[$i]
			Case "-auto"
				_V2_AppSetAuto($iAutoMs)
				$bAuto = True
			Case "-debug"
				_V2_AppSetDebug(True)
			Case "-shot"
				If $i < $CmdLine[0] Then
					_V2_AppSetShot($CmdLine[$i + 1])
					$i += 1
				EndIf
		EndSwitch
		$i += 1
	WEnd
	If Not $bAuto Then _V2_AppSetDebug(True)
	Return $bAuto
EndFunc   ;==>_V2_AppParseArgs

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_AppSaveShot
; Description: Saves the current back buffer (the displayed frame) as an image.
; Parameters ....: $sPath - .png, .bmp, .jpg... (GDI+ picks the encoder from the extension).
; Return values .: 1 on success, 0 with @error set otherwise.
; Remarks .......: Call it before _V2_AppQuit; _V2_AppRun does it itself when -shot was given.
; ===============================================================================================================================
Func _V2_AppSaveShot($sPath = "")
	If $sPath = "" Then $sPath = $__V2_ShotPath
	If $sPath = "" Or Not $__V2_RDib Then Return SetError(1, 0, 0)
	_GDIPlus_Startup()
	Local $hBmp = _GDIPlus_BitmapCreateFromHBITMAP($__V2_RDib)
	Local $bOk = False
	If $hBmp Then
		$bOk = _GDIPlus_ImageSaveToFile($hBmp, $sPath)
		_GDIPlus_BitmapDispose($hBmp)
	EndIf
	_GDIPlus_Shutdown()
	If $bOk Then Return 1
	Return SetError(2, 0, 0)
EndFunc   ;==>_V2_AppSaveShot

Func _V2_AppExitCode()
	If $__V2_AppResult Then Return 0
	Return 1
EndFunc   ;==>_V2_AppExitCode

Func _V2_AppFrames()
	Return $__V2_AppFrames
EndFunc   ;==>_V2_AppFrames

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_AppRun
; Description ...: The main loop: input, fixed updates, one draw, pacing, until the
;                  window closes (interactive) or the auto duration elapses.
Func _V2_AppRun()
	Local $hStart = TimerInit()
	Local Const $iTarget = 1000 / 60
	While $__V2_AppRunning
		Local $hFrame = TimerInit()
		_V2_TimeAdd()
		_V2_InputUpdate()
		If Not $__V2_AutoMode Then
			If _V2_KeyPressed(0x1B) Then $__V2_AppRunning = False
			If _V2_KeyPressed(0x70) Then $__V2_AppDebug = Not $__V2_AppDebug
		EndIf
		Local $iSteps = _V2_TimeSteps()
		For $s = 1 To $iSteps
			_V2_ProfBegin("update")
			__V2_SceneCall($__V2_SceneUpdate[$__V2_Stack[$__V2_StackTop - 1]])
			_V2_ProfEnd("update")
			_V2_TimeConsume()
		Next
		_V2_ProfBegin("draw")
		_V2_RenderBegin(0x05060A)
		__V2_SceneCall($__V2_SceneDraw[$__V2_Stack[$__V2_StackTop - 1]])
		If $__V2_AppDebug Then __V2_DrawDebug()
		_V2_RenderEnd()
		_V2_ProfEnd("draw")
		$__V2_AppFrames += 1
		If $__V2_AutoMode Then
			If TimerDiff($hStart) >= $__V2_AutoMs Then $__V2_AppRunning = False
		ElseIf Not WinExists($__V2_AppHwnd) Then
			$__V2_AppRunning = False
		EndIf
		; frame limiter: the loop must not spin at 300 fps and starve the machine
		Local $iElapsed = TimerDiff($hFrame)
		If $iElapsed < $iTarget - 2 Then Sleep(Int($iTarget - $iElapsed) - 1)
	WEnd
	If $__V2_ShotPath <> "" Then _V2_AppSaveShot($__V2_ShotPath)
	; unwind the scene stack so every exit callback runs exactly once
	While $__V2_StackTop > 0
		_V2_ScenePop()
	WEnd
EndFunc   ;==>_V2_AppRun

; #FUNCTION# ====================================================================================================================
; Name ..........: _V2_AppQuit
; Description ...: Releases everything: renderer, textures, window, timer resolution.
; ===============================================================================================================================
Func _V2_AppQuit()
	_V2_RenderShutdown()
	If $__V2_AppHwnd Then GUIDelete($__V2_AppHwnd)
	$__V2_AppHwnd = 0
	If $__V2_TimerRaised Then
		DllCall("winmm.dll", "uint", "timeEndPeriod", "uint", 1)
		$__V2_TimerRaised = False
	EndIf
EndFunc   ;==>_V2_AppQuit

; The built-in debug overlay: FPS, steps, entities, particles, draw calls, per-system cost.
Func __V2_DrawDebug()
	Local $aTime = _V2_TimeStats()
	_V2_RenderScreenRect(4, 4, 460, 78, 0x101018)
	_V2_RenderText("Vesper2D " & $V2_VERSION & "  fps " & $aTime[0] & "  steps " & $aTime[1] & "  dropped " & $aTime[2], 10, 8, 0xE0E0FF)
	_V2_RenderText("entities " & $__V2_Used & "   particles " & $__V2_ParCount & "   draws " & $__V2_RDrawn, 10, 26, 0xE0E0FF)
	_V2_RenderText(_V2_ProfText(), 10, 44, 0x80FFA0)
	_V2_RenderText("scene: " & _V2_SceneCurrent(), 10, 62, 0xE0E0FF)
EndFunc   ;==>__V2_DrawDebug
