#Region ; Run_Examples : runs every Vesper2D example in -auto mode and checks its exit code.
;
; Usage:  AutoIt3.exe Run_Examples.au3
; Exit:   0 when every example exited 0, 1 otherwise.
; Each example is launched with the same AutoIt interpreter as this runner
; (x86 or x64), with -auto and -shot (the last frame is saved in shots\).
#EndRegion

Global Const $aExamples[7] = ["Demo_Arena.au3", "Ex_Minimal.au3", "Ex_Audio.au3", "Ex_Sandbox.au3", "Ex_Tank.au3", "Ex_Avion.au3", "Ex_VideoTexture.au3"]

Global $hLog = FileOpen(@ScriptDir & "\Run_Examples.log", 2)
Global $sShots = @ScriptDir & "\shots"
DirCreate($sShots)
LogLine("Vesper2D examples - " & (@AutoItX64 ? "x64" : "x86") & " - " & @AutoItVersion)

Global $iFail = 0
For $k = 0 To UBound($aExamples) - 1
	Local $sName = $aExamples[$k]
	Local $sPath = @ScriptDir & "\..\examples\" & $sName
	Local $sShot = $sShots & "\" & StringReplace($sName, ".au3", "") & ".png"
	If Not FileExists($sPath) Then
		LogLine("MISSING  " & $sName)
		$iFail += 1
		ContinueLoop
	EndIf
	Local $hBegin = TimerInit()
	Local $iPid = Run('"' & @AutoItExe & '" "' & $sPath & '" -auto -shot "' & $sShot & '"', "", @SW_SHOW)
	If $iPid = 0 Then
		LogLine("RUNFAIL  " & $sName)
		$iFail += 1
		ContinueLoop
	EndIf
	Local $iWaited = ProcessWaitClose($iPid, 120)
	Local $iCode = @extended
	If Not $iWaited Then
		ProcessClose($iPid)
		LogLine("TIMEOUT  " & $sName)
		$iFail += 1
		ContinueLoop
	EndIf
	Local $iShotSize = FileExists($sShot) ? FileGetSize($sShot) : 0
	If $iCode = 0 And $iShotSize > 0 Then
		LogLine("PASS     " & $sName & "  (" & Round(TimerDiff($hBegin) / 1000, 1) & " s, shot " & $iShotSize & " bytes)")
	Else
		LogLine("FAIL     " & $sName & "  exit=" & $iCode & " shot=" & $iShotSize & " bytes")
		$iFail += 1
	EndIf
Next

LogLine("")
If $iFail = 0 Then
	LogLine("all examples passed")
Else
	LogLine($iFail & " example(s) failed")
EndIf
FileClose($hLog)
Exit $iFail = 0 ? 0 : 1

Func LogLine($s)
	FileWriteLine($hLog, $s)
EndFunc
