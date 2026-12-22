#!/system/bin/sh
# Corre NO TABLET como root (adb root). Nao apaga nada.
# uso: sh backup_device.sh <DEST> <ficheiro_lista_pacotes>
DEST="$1"; LIST="$2"
[ "$(id -u)" = "0" ] || { echo "ERRO: precisa de root (adb root)"; exit 1; }
[ -n "$DEST" ] && [ -f "$LIST" ] || { echo "uso: $0 DEST LISTA"; exit 1; }
mkdir -p "$DEST/apps" "$DEST/sistema" || { echo "ERRO: nao consigo criar $DEST"; exit 1; }
TMP=/data/local/tmp/bk.$$
log(){ echo "[$(date +%H:%M:%S)] $*"; }

# tar do conteudo de uma pasta de dados sem lib/cache/code_cache
tardir(){ # $1=pasta $2=saida.tgz
  [ -d "$1" ] || return 0
  ( cd "$1" && find . -mindepth 1 -maxdepth 1 ! -name lib ! -name cache ! -name code_cache > "$TMP" )
  if [ -s "$TMP" ]; then ( cd "$1" && tar -czf "$2" -T "$TMP" ) || log "  ERRO tar $1"; fi
  rm -f "$TMP"
}

OK=0; FAIL=0
while read -r p || [ -n "$p" ]; do
  p=$(echo "$p" | tr -d '\r ')
  case "$p" in ''|\#*) continue;; esac
  dump=$(dumpsys package "$p")
  cpath=$(echo "$dump" | grep -m1 'codePath=' | sed 's/.*codePath=//')
  if [ -z "$cpath" ] || [ ! -d "$cpath" ]; then log "AVISO $p nao instalado - ignorado"; FAIL=$((FAIL+1)); continue; fi
  log "$p"
  D="$DEST/apps/$p"; rm -rf "$D"; mkdir -p "$D/apk"
  am force-stop "$p"
  cp "$cpath"/*.apk "$D/apk/" || { log "  ERRO a copiar APK"; FAIL=$((FAIL+1)); continue; }
  tardir "/data/data/$p" "$D/data.tgz"
  tardir "/data/user_de/0/$p" "$D/user_de.tgz"
  [ -d "/data/media/0/Android/data/$p" ] && tar -czf "$D/ext_data.tgz" -C /data/media/0/Android/data "$p"
  [ -d "/data/media/0/Android/obb/$p" ]  && tar -cf  "$D/obb.tar"      -C /data/media/0/Android/obb  "$p"
  # permissoes concedidas (runtime + install; as nao alteraveis falham inofensivamente no restauro)
  echo "$dump" | grep -E '^ +[A-Za-z0-9_.]+: granted=true' | sed 's/:.*//; s/ //g' | sort -u > "$D/perms.txt"
  appops get "$p" 2>/dev/null > "$D/appops.txt"
  {
    echo "pkg=$p"
    echo "versionCode=$(echo "$dump" | grep -m1 'versionCode=' | sed 's/.*versionCode=//; s/ .*//')"
    echo "versionName=$(echo "$dump" | grep -m1 'versionName=' | sed 's/.*versionName=//')"
    echo "installer=$(pm list packages -i "$p" | grep "package:$p " | sed 's/.*installer=//')"
    echo "firstInstallTime=$(echo "$dump" | grep -m1 'firstInstallTime=' | sed 's/.*=//')"
  } > "$D/meta.txt"
  ( cd "$D" && find . -type f ! -name sha256.txt -exec sha256sum {} \; > sha256.txt )
  OK=$((OK+1))
done < "$LIST"

log "Definicoes do sistema"
S="$DEST/sistema"
settings list system > "$S/settings_system.txt"
settings list secure > "$S/settings_secure.txt"
settings list global > "$S/settings_global.txt"
getprop > "$S/getprop.txt"
pm list packages -f > "$S/pacotes_todos.txt"
pm list packages -d > "$S/pacotes_desativados.txt"
cp /data/misc/wifi/WifiConfigStore.xml "$S/" 2>/dev/null && ls -lZ /data/misc/wifi/WifiConfigStore.xml > "$S/WifiConfigStore.perm"
dumpsys account | grep -E 'Account \{' > "$S/contas.txt"
log "FIM: $OK apps guardadas, $FAIL com problemas -> $DEST"
