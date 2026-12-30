# Что случилось с игрой, когда проверка на эмуляторе упала: журнал игры и слова самой системы. Игру, которая зависла,
# она снимает молча, поэтому спрашиваем, чего она не дождалась и на чём стоял главный поток.
adb logcat -d -s MurEpisode AndroidRuntime ActivityTaskManager libc:F DEBUG:F
adb logcat -d -b events -s am_anr am_crash am_kill
adb shell "su 0 sh -c 'cat /data/anr/*'" | awk '
  /^----- pid/ { ours = main = 0 }
  /^Cmd line: com[.]glitchcore/ { ours = 1; print }
  /^"/ { main = /^"main"/ }
  ours && main'
