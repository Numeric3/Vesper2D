#Region ; Ex_Audio : the sound layer of Vesper2D - music, effects and generated WAVs.
;
; Nothing to download: the tones are generated at start with _V2_AudioWavCreate
; (a sine WAV), then played through the official Sound.au3 (MCI).
;
; Usage:
;   AutoIt3.exe Ex_Audio.au3        ; keys 1-3 play notes, M toggles the music
;   AutoIt3.exe Ex_Audio.au3 -auto  ; plays a short melody; exit 0 if it really played
#EndRegion

#include "../Vesper2D.au3"

Global $fAuto = False
Global $sTone[3], $sMusic = "", $iPlayed = 0, $tNote = 0, $iAutoNote = 0
Global $bMusicOn = False

Main()
Exit 0

Func Main()
	$fAuto = _V2_AppParseArgs(4000)
	If Not _V2_AppInit("Vesper2D - Audio", 520, 280) Then Exit 1
	_V2_InputWatch("1")
	_V2_InputWatch("2")
	_V2_InputWatch("3")
	_V2_InputWatch("m")
	_V2_SceneRegister("audio", "AudioEnter", "AudioUpdate", "AudioDraw", "AudioExit")
	_V2_ScenePush("audio")
	_V2_AppRun()
	_V2_AppQuit()
	If $fAuto Then Exit _V2_AppExitCode()
	Exit 0
EndFunc   ;==>Main

Func AudioEnter()
	; three notes and a low background tone, generated once (no asset files)
	$sTone[0] = @TempDir & "\v2_note_a.wav"
	$sTone[1] = @TempDir & "\v2_note_b.wav"
	$sTone[2] = @TempDir & "\v2_note_c.wav"
	$sMusic = @TempDir & "\v2_music.wav"
	_V2_AudioWavCreate($sTone[0], 523, 200)
	_V2_AudioWavCreate($sTone[1], 659, 200)
	_V2_AudioWavCreate($sTone[2], 784, 200)
	_V2_AudioWavCreate($sMusic, 131, 800, 22050, 5000)
	$bMusicOn = _V2_MusicPlay($sMusic, True) = 1
EndFunc   ;==>AudioEnter

Func AudioUpdate()
	If _V2_KeyPressed("1") Then PlayNote(0)
	If _V2_KeyPressed("2") Then PlayNote(1)
	If _V2_KeyPressed("3") Then PlayNote(2)
	If _V2_KeyPressed("m") Then
		If $bMusicOn Then
			_V2_MusicStop()
		Else
			$bMusicOn = _V2_MusicPlay($sMusic, True) = 1
		EndIf
	EndIf
	If $fAuto And TimerDiff($tNote) > 300 Then
		$tNote = TimerInit()
		PlayNote(Mod($iAutoNote, 3))
		$iAutoNote += 1
	EndIf
	_V2_AudioUpdate()
	If $fAuto Then _V2_AppSetResult($iPlayed >= 3 And _V2_AppFrames() > 30)
EndFunc   ;==>AudioUpdate

Func PlayNote($i)
	If _V2_SfxPlay($sTone[$i]) >= 0 Then $iPlayed += 1
EndFunc   ;==>PlayNote

Func AudioDraw()
	_V2_RenderText("Vesper2D audio - Sound.au3 (MCI)", 10, 10, 0xE0E0FF)
	_V2_RenderText("1 2 3 : notes    M : music on/off", 10, 34, 0xA0C0FF)
	_V2_RenderText("music: " & _V2_MusicStatus() & "   position " & Round(_V2_MusicPosition(), 2) & " s / " & Round(_V2_MusicLength(), 2) & " s", 10, 70, 0x80FFA0)
	_V2_RenderText("notes played: " & $iPlayed, 10, 94, 0x80FFA0)
EndFunc   ;==>AudioDraw

Func AudioExit()
	_V2_AudioShutdown()
	For $k = 0 To 2
		If $sTone[$k] <> "" Then FileDelete($sTone[$k])
	Next
	If $sMusic <> "" Then FileDelete($sMusic)
EndFunc   ;==>AudioExit
