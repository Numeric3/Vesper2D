#Region ; Ex_VideoTexture : a video decoded by MediaFoundation as a Vesper2D background.
;
; The optional V2_Video bridge turns a video file into a live texture: the
; engine draws it in world coordinates like any other sprite, under the game
; entities. Sound plays with the clip in interactive mode.
;
; Usage:
;   AutoIt3.exe Ex_VideoTexture.au3
;   AutoIt3.exe Ex_VideoTexture.au3 C:\Temp\clip.mp4 -auto
;
; -auto exits 0 when video frames were really decoded and frames were drawn.
#EndRegion

#include "../Vesper2D.au3"
#include "../src/V2_Video.au3"

Global $fAuto = False
Global $hVid = -1, $iVidW = 0, $iVidH = 0
Global $texBall[4], $aBallIds[12]
Global $sFile = @ScriptDir & "/../../MediaFoundation_v0.16.0/media/synth.mp4"

Main()
Exit 0

Func Main()
	$fAuto = _V2_AppParseArgs(5000)
	For $i = 1 To $CmdLine[0]
		If StringRight($CmdLine[$i], 4) = ".mp4" Or StringRight($CmdLine[$i], 4) = ".avi" Or StringRight($CmdLine[$i], 4) = ".mkv" Or StringRight($CmdLine[$i], 4) = ".wmv" Then $sFile = $CmdLine[$i]
	Next
	If Not FileExists($sFile) Then Exit 1
	If Not _V2_AppInit("Vesper2D - video texture", 960, 640) Then Exit 1
	$hVid = _V2_VideoOpen($sFile, Not $fAuto, True)
	If $hVid < 0 Then Exit 1
	_V2_VideoSize($hVid, $iVidW, $iVidH)
	_V2_SceneRegister("video", "VideoEnter", "VideoUpdate", "VideoDraw", "VideoExit")
	_V2_ScenePush("video")
	_V2_AppRun()
	_V2_AppQuit()
	If $fAuto Then Exit _V2_AppExitCode()
	Exit 0
EndFunc   ;==>Main

Func VideoEnter()
	_V2_WorldInit()
	_V2_RngSeed(31337)
	Local $aColors[4] = [0xFFD040, 0x40E0FF, 0xFF6060, 0x80FF80]
	For $c = 0 To 3
		$texBall[$c] = _V2_TextureCreateCircle(18 + $c * 4, $aColors[$c])
	Next
	For $k = 0 To 11
		Local $id = _V2_Spawn()
		$aBallIds[$k] = $id
		_V2_SetTransform($id, _V2_RngRange(40, 920), _V2_RngRange(40, 600))
		_V2_SetVelocity($id, _V2_RngRange(-180, 180), _V2_RngRange(-180, 180))
		_V2_SetCollider($id, $V2_SHAPE_CIRCLE, 11, 0, 1)
		_V2_SetSprite($id, $texBall[Mod($k, 4)], 0, 0, 0, 0, 1)
	Next
EndFunc   ;==>VideoEnter

Func VideoUpdate()
	_V2_VideoUpdate($hVid)
	_V2_SysMovement($V2_FIXED_DT)
	; bounce the balls on the window borders
	For $k = 0 To 11
		Local $id = $aBallIds[$k]
		If Not _V2_Alive($id) Then ContinueLoop
		Local $aT = _V2_GetTransform($id), $aV = _V2_GetVelocity($id)
		Local $fX = $aT[0], $fY = $aT[1], $fVx = $aV[0], $fVy = $aV[1]
		If $fX < 12 Or $fX > 948 Then
			$fVx = -$fVx
			$fX = _V2_Clamp($fX, 12, 948)
		EndIf
		If $fY < 12 Or $fY > 628 Then
			$fVy = -$fVy
			$fY = _V2_Clamp($fY, 12, 628)
		EndIf
		_V2_SetTransform($id, $fX, $fY)
		_V2_SetVelocity($id, $fVx, $fVy)
	Next
	If $fAuto Then _V2_AppSetResult(_V2_VideoDecoded($hVid) >= 10 And _V2_AppFrames() > 30)
EndFunc   ;==>VideoUpdate

Func VideoDraw()
	; the video, letterboxed and centred, in world coordinates
	Local $fScale = _V2_RenderHeight() / $iVidH
	Local $fW = $iVidW * $fScale, $fH = $iVidH * $fScale
	_V2_RenderVideo($hVid, (_V2_RenderWidth() - $fW) / 2, 0, $fW, $fH)
	_V2_RenderEntities(-1)
	_V2_RenderText("video " & $iVidW & "x" & $iVidH & "  frames decoded " & _V2_VideoDecoded($hVid), 10, 10, 0xFFFFFF)
EndFunc   ;==>VideoDraw

Func VideoExit()
	If $hVid >= 0 Then _V2_VideoClose($hVid)
	$hVid = -1
	_MF_Shutdown()
EndFunc   ;==>VideoExit
