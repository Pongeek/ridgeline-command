Add-Type -AssemblyName System.Speech
$out = $args[0]
# id = lines (each line is one take); said by three voices at different pitch and speed
$L = [ordered]@{
 contact = 'Contact!','Contact front!','Enemy! Open fire!','I see them! Right there!'
 tank = 'Tank! Tank!','Enemy armor! Get down!'
 heli = 'Gunship! Take cover!','Enemy helicopter!'
 sniper = 'Sniper! Stay low!'
 reload = 'Reloading!','Changing mag!','Cover me, reloading!'
 grenade = 'Grenade out!','Frag out!'
 incoming = 'Grenade! Move!'
 down = 'Man down!','He is hit! Medic!','We lost one!'
 hit = 'I am hit!','Medic! I need a medic!'
 kill = 'Got him!','He is down!','Target down!'
 suppressed = 'We are pinned down!','Keep your head down!'
 moving = 'Moving!','On the move!','Copy, moving up!'
 attack = 'Attacking!','Going after them!','Copy, engaging!'
 follow = 'On you!','Right behind you!'
 hold = 'Holding here!','Copy, holding!'
 building = 'Getting inside!','Taking the building!'
 clear = 'Clear!','All clear!'
}
$voices = 'Microsoft David Desktop','Microsoft Zira Desktop'
$s = New-Object System.Speech.Synthesis.SpeechSynthesizer
$fmt = New-Object System.Speech.AudioFormat.SpeechAudioFormatInfo(22050,[System.Speech.AudioFormat.AudioBitsPerSample]::Sixteen,[System.Speech.AudioFormat.AudioChannel]::Mono)
$n=0
foreach($k in $L.Keys){ $i=0; foreach($t in $L[$k]){ $v=0; foreach($vn in $voices){
  $f = Join-Path $out ("{0}_{1}_{2}.wav" -f $k,$i,$v)
  $s.SelectVoice($vn); $s.Volume=100; $s.SetOutputToWaveFile($f,$fmt)
  $s.SpeakSsml("<speak version='1.0' xml:lang='en-US'><prosody rate='+35%' pitch='+12%' volume='x-loud'><emphasis level='strong'>$t</emphasis></prosody></speak>")
  $s.SetOutputToNull(); $n++; $v++ }; $i++ } }
"$n shouts"
