param($out)
Add-Type -AssemblyName System.Speech
$s = New-Object System.Speech.Synthesis.SpeechSynthesizer
$s.GetInstalledVoices() | % { $_.VoiceInfo.Name + ' ' + $_.VoiceInfo.Gender + ' ' + $_.VoiceInfo.Culture }
try { $s.SelectVoiceByHints('Female') } catch {}
$f = New-Object System.Speech.AudioFormat.SpeechAudioFormatInfo(22050, 'Sixteen', 'Mono')
$s.SetOutputToWaveFile($out, $f)
$s.SpeakSsml('<speak version="1.0" xmlns="http://www.w3.org/2001/10/synthesis" xml:lang="en-US"><prosody pitch="+45%" rate="-8%">Bye bye, <prosody pitch="+60%">my hero!</prosody></prosody></speak>')
$s.Dispose()
