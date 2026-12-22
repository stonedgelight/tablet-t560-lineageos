#!/system/bin/sh
# Corre NO TABLET (ROM nova) como root.
# uso: sh restore_device.sh <SRC> <lista_pacotes> <modo>
#   modo: apps       -> instala (do APK guardado) + injeta dados/permissoes
#         dados      -> so injeta dados/permissoes (app ja instalada, ex. via Play)
#         definicoes -> aplica a lista segura de definicoes do Android
#         wifi       -> copia WifiConfigStore.xml (precisa de reiniciar depois)
# Saida para o PC: linhas "#R|<estado>|<pacote>|<detalhe>"
SRC="$1"; LIST="$2"; MODE="$3"
# Valores forcados no modo "definicoes" (alterar aqui):
FUSO="Europe/Lisbon"     # fuso horario (persist.sys.timezone)
WIFI_SLEEP_POLICY=2      # 2 = o Wi-Fi nunca adormece
STAY_ON_PLUGGED=7        # 7 = ecra aceso enquanto carrega, com qualquer carregador
[ "$(id -u)" = "0" ] || { echo "ERRO: precisa de root (adb root)"; exit 1; }
[ -d "$SRC/apps" ] || { echo "ERRO: backup nao encontrado em $SRC"; exit 1; }
TMP=/data/local/tmp/rs.$$; mkdir -p "$TMP"
log(){ echo "[$(date +%H:%M:%S)] $*"; }
res(){ echo "#R|$1|$2|$3"; }

INSTALLER=""
pm path com.android.vending >/dev/null 2>&1 && INSTALLER="-i com.android.vending"

installed_vc(){ dumpsys package "$1" | grep -m1 'versionCode=' | sed 's/.*versionCode=//; s/ .*//'; }

install_apks(){ # $1=pkg $2=pasta apk
  sid=$(pm install-create -r $INSTALLER | sed 's/.*\[\(.*\)\].*/\1/')
  case "$sid" in ''|*[!0-9]*) log "  ERRO install-create: $sid"; return 1;; esac
  for a in "$2"/*.apk; do
    sz=$(stat -c %s "$a"); n=$(basename "$a")
    cat "$a" | pm install-write -S "$sz" "$sid" "$n" - >/dev/null || { pm install-abandon "$sid"; return 1; }
  done
  pm install-commit "$sid" | grep -q Success
}

fixperm_tree(){ # $1=pasta  $2=uid  -> dono, cache gid, contexto SELinux da pasta-mae
  ctx=$(ls -Zd "$1" | awk '{print $1}')
  for e in "$1"/* "$1"/.[!.]*; do
    [ -e "$e" ] || continue
    [ "$(basename "$e")" = "lib" ] && continue
    chown -R "$2:$2" "$e"; chcon -R "$ctx" "$e"
  done
  for c in cache code_cache; do
    [ -d "$1/$c" ] && { chown "$2:$(( $2 + 10000 ))" "$1/$c"; chmod 2771 "$1/$c"; }
  done
}

relink_libs(){ # $1=pkg $2=uid -> symlinks nos dados que apontavam para a pasta lib da instalacao antiga
  L="$(dirname "$(pm path "$1" | head -1 | cut -d: -f2)")/lib"
  [ -d "$L" ] || return 0
  find "/data/data/$1" -type l 2>/dev/null | while read -r s; do
    t=$(readlink "$s"); [ -e "$t" ] && continue
    case "$t" in /data/app/*/lib/*) ;; *) continue;; esac
    n=${t#*/lib/}
    [ -e "$L/$n" ] && ln -sfn "$L/$n" "$s" && chown -h "$2:$2" "$s" && log "  symlink religado: ${s#/data/data/$1/}"
  done
}

inject_data(){ # $1=pkg $2=pasta backup
  p=$1; B=$2
  uid=$(stat -c %u "/data/data/$p" 2>/dev/null)
  [ -n "$uid" ] && [ "$uid" -ge 10000 ] || { log "  ERRO uid de $p"; return 1; }
  am force-stop "$p"
  pm clear "$p" >/dev/null
  if [ -f "$B/data.tgz" ]; then tar -xzf "$B/data.tgz" -C "/data/data/$p" && fixperm_tree "/data/data/$p" "$uid"; fi
  if [ -f "$B/user_de.tgz" ] && [ -d "/data/user_de/0/$p" ]; then
    tar -xzf "$B/user_de.tgz" -C "/data/user_de/0/$p" && fixperm_tree "/data/user_de/0/$p" "$uid"; fi
  relink_libs "$p" "$uid"
  # dados externos: extrair para tmp e copiar pela vista /sdcard (o sdcardfs trata do dono)
  for f in ext_data.tgz:data obb.tar:obb; do
    arq=${f%%:*}; dst=${f##*:}
    [ -f "$B/$arq" ] || continue
    rm -rf "$TMP/x"; mkdir -p "$TMP/x"
    case "$arq" in *.tgz) tar -xzf "$B/$arq" -C "$TMP/x";; *) tar -xf "$B/$arq" -C "$TMP/x";; esac
    mkdir -p "/sdcard/Android/$dst" && cp -r "$TMP/x/$p" "/sdcard/Android/$dst/"
  done
  # permissoes e appops relevantes
  [ -f "$B/perms.txt" ] && while read -r perm; do pm grant "$p" "$perm" 2>/dev/null; done < "$B/perms.txt"
  for op in SYSTEM_ALERT_WINDOW WRITE_SETTINGS REQUEST_INSTALL_PACKAGES GET_USAGE_STATS RUN_IN_BACKGROUND PICTURE_IN_PICTURE; do
    m=$(grep -m1 "^$op:" "$B/appops.txt" 2>/dev/null | sed 's/^[^:]*: *//; s/[;, ].*//')
    case "$m" in allow|ignore|deny) appops set "$p" "$op" "$m";; esac
  done
  return 0
}

case "$MODE" in
apps|dados)
  while read -r p || [ -n "$p" ]; do
    p=$(echo "$p" | tr -d '\r ')
    case "$p" in ''|\#*) continue;; esac
    B="$SRC/apps/$p"
    if [ ! -d "$B" ]; then res SEM_BACKUP "$p" ""; continue; fi
    log "$p"
    bvc=$(grep '^versionCode=' "$B/meta.txt" | cut -d= -f2)
    ivc=$(installed_vc "$p")
    if [ "$MODE" = apps ] && [ -z "$ivc" ]; then
      if ls "$B"/apk/*.apk >/dev/null 2>&1 && { install_apks "$p" "$B/apk" || { log "  1a tentativa falhou, a repetir"; sleep 5; install_apks "$p" "$B/apk"; }; }; then
        ivc=$(installed_vc "$p"); log "  instalada do APK guardado (vc $ivc)"
      else
        res FALTA_INSTALAR "$p" "apk ausente ou falhou"; continue
      fi
    fi
    [ -z "$ivc" ] && { res FALTA_INSTALAR "$p" ""; continue; }
    if [ -n "$bvc" ] && [ "$ivc" -lt "$bvc" ]; then
      res VERSAO_ANTIGA "$p" "instalada $ivc < backup $bvc - dados nao injetados"; continue; fi
    if inject_data "$p" "$B"; then res OK "$p" "vc $ivc"; else res ERRO_DADOS "$p" ""; fi
  done < "$LIST"
  ;;
definicoes)
  S="$SRC/sistema"
  apply(){ # $1=ns $2=lista de chaves
    for k in $2; do
      line=$(grep -m1 "^$k=" "$S/settings_$1.txt") || continue
      v=${line#*=}; [ "$v" = "null" ] && continue
      settings put "$1" "$k" "$v" && log "  $1 $k=$v"
    done
  }
  apply system "screen_off_timeout screen_brightness screen_brightness_mode font_scale accelerometer_rotation user_rotation sound_effects_enabled haptic_feedback_enabled lockscreen_sounds_enabled dtmf_tone"
  apply secure "accessibility_enabled enabled_accessibility_services enabled_notification_listeners show_ime_with_hard_keyboard screensaver_enabled screensaver_components location_mode"
  apply global "auto_time auto_time_zone window_animation_scale transition_animation_scale animator_duration_scale data_roaming"
  # ADB por rede estavel: Wi-Fi nunca adormece, ecra aceso enquanto carrega
  settings put global wifi_sleep_policy "$WIFI_SLEEP_POLICY"; settings put global stay_on_while_plugged_in "$STAY_ON_PLUGGED"; log "  wifi_sleep_policy=$WIFI_SLEEP_POLICY stay_on_while_plugged_in=$STAY_ON_PLUGGED"
  # fuso: o do backup pode vir errado do sistema antigo; usar o valor de FUSO
  setprop persist.sys.timezone "$FUSO" && log "  fuso horario $FUSO"
  loc=$(grep -m1 '\[persist.sys.locale\]' "$S/getprop.txt" | sed 's/.*: \[\(.*\)\]/\1/')
  [ -n "$loc" ] && setprop persist.sys.locale "$loc" && log "  idioma $loc (efeito apos reiniciar)"
  res OK definicoes ""
  ;;
wifi)
  W=/data/misc/wifi/WifiConfigStore.xml
  [ -f "$SRC/sistema/WifiConfigStore.xml" ] || { res ERRO wifi "sem ficheiro no backup"; exit 1; }
  [ -f "$W" ] && cp "$W" "$W.antes_restauro"
  cp "$SRC/sistema/WifiConfigStore.xml" "$W" && chown system:system "$W" && chmod 600 "$W" && restorecon "$W"
  res OK wifi "reinicie o tablet para carregar as redes"
  ;;
*) echo "modo invalido: $MODE"; exit 1;;
esac
rm -rf "$TMP"
