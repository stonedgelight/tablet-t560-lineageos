#!/system/bin/sh
# Lista apps do utilizador: firstInstall|pacote|instalador|versionName|versionCode|lastUpdate
pm list packages -3 -i | sed 's/^package://; s/  installer=/|/' | while IFS='|' read -r p i; do
  d=$(dumpsys package "$p")
  fi=$(echo "$d" | grep -m1 'firstInstallTime=' | sed 's/.*=//')
  lu=$(echo "$d" | grep -m1 'lastUpdateTime=' | sed 's/.*=//')
  v=$(echo "$d" | grep -m1 'versionName=' | sed 's/.*=//')
  vc=$(echo "$d" | grep -m1 'versionCode=' | sed 's/.*versionCode=//; s/ .*//')
  echo "$fi|$p|$i|$v|$vc|$lu"
done | sort
