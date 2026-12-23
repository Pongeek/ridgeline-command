param($story, $out)
Add-Type -AssemblyName System.Speech
$j = Get-Content $story -Raw -Encoding UTF8 | ConvertFrom-Json
$how = @{ quill=@('Microsoft Zira Desktop','+4%','-6%'); tomas=@('Microsoft David Desktop','-8%','-4%'); ilse=@('Microsoft Zira Desktop','+16%','+14%'); wren=@('Microsoft David Desktop','+22%','+10%'); voss=@('Microsoft David Desktop','-22%','-30%') }
$s = New-Object System.Speech.Synthesis.SpeechSynthesizer
$fmt = New-Object System.Speech.AudioFormat.SpeechAudioFormatInfo(22050,[System.Speech.AudioFormat.AudioBitsPerSample]::Sixteen,[System.Speech.AudioFormat.AudioChannel]::Mono)
$n=0
foreach($e in $j.radio.PSObject.Properties){ $i=0; foreach($l in $e.Value){ $h=$how[$l.who]; $s.SelectVoice($h[0]); $s.SetOutputToWaveFile((Join-Path $out "$($e.Name)_$i.wav"),$fmt)
 $s.SpeakSsml("<speak version='1.0' xml:lang='en-US'><prosody rate='$($h[1])' pitch='$($h[2])'>$($l.text)</prosody></speak>"); $s.SetOutputToNull(); $i++; $n++ } }
"$n radio lines"
