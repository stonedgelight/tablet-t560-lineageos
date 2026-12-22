<#
  Migracao de apps + dados + definicoes do Galaxy Tab E (SM-T561 / gtel3g) entre ROMs LineageOS.

  Modos:
    Inventario  - lista as apps do utilizador e compara com apps.csv
    CopiarPC    - so (re)copia o backup do micro SD para o PC, com verificacao
    Backup      - (ROM antiga) guarda APKs, dados, permissoes e definicoes no micro SD portatil
                  e copia tudo para .\backup no PC
    Restaurar   - (ROM nova) instala as apps (APK guardado -> Google Play automatica -> GitHub)
                  e injeta dados, permissoes e definicoes

  Exemplos:
    .\Tablet-Migracao.ps1 -Modo Backup
    .\Tablet-Migracao.ps1 -Modo Restaurar
    .\Tablet-Migracao.ps1 -Modo Restaurar -PreferirPlay -Wifi
  Requisitos na ROM nova: Opcoes de programador > Depuracao ADB + "ADB por rede" + Acesso root: "So ADB";
  conta Google adicionada se quiser instalacoes pela Play.
  Este script nunca formata, nunca apaga backups e nunca reinicia o tablet.
#>
[CmdletBinding()]
param(
  [Parameter(Mandatory)][ValidateSet('Inventario','Backup','CopiarPC','Restaurar')][string]$Modo,
  [string]$Ip,                                   # ex. <ip-do-tablet> (vazio = procura na rede pela porta 5555)
  [string]$Pasta,                                # vazio = pasta do script
  [switch]$SemCopiaPC,                           # Backup: nao copiar para o PC
  [switch]$PreferirPlay,                         # Restaurar: instalar apps "Play" pela Play Store (versao mais recente)
  [switch]$Wifi,                                 # Restaurar: repor redes Wi-Fi (efeito apos reiniciar)
  [switch]$SemDefinicoes,                        # Restaurar: nao aplicar definicoes do Android
  [int]$TimeoutPlayMin = 15,
  [string]$ModeloEsperado = 'SM-T56'             # padrao (regex) do modelo; se nao bater, so mostra um aviso
)
if (-not $Pasta) { $Pasta = Split-Path -Parent $MyInvocation.MyCommand.Path }
$ErrorActionPreference = 'Continue'   # o adb escreve avisos no stderr; erros tratados com throw
$Adb = (Get-Command adb -ErrorAction SilentlyContinue).Source
if (-not $Adb) { $Adb = "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe" }
if (-not (Test-Path $Adb)) { throw "adb nao encontrado" }
$Log = Join-Path $Pasta ("migracao_{0}_{1:yyyyMMdd_HHmmss}.log" -f $Modo, (Get-Date))
$Remote = '/data/local/tmp/t560'
$script:Dev = $null

function Say($m, $c = 'Gray') { $l = "[{0:HH:mm:ss}] {1}" -f (Get-Date), $m; Write-Host $l -ForegroundColor $c; Add-Content $Log $l }
function A { & $Adb -s $script:Dev @args 2>&1 | ForEach-Object { "$_" } }
function Sh([string]$cmd) { A shell $cmd }

# ---------- ligacao ----------
function Find-Tablet {
  $list = & $Adb devices | Select-String '\s(device|unauthorized)$'
  if ($Ip) { $target = if ($Ip -match ':') { $Ip } else { "${Ip}:5555" } }
  elseif ($list) { $target = ($list[0] -split '\s+')[0] }
  else {
    Say "A procurar a porta 5555 na rede local..."
    $nets = Get-NetIPAddress -AddressFamily IPv4 | Where-Object { $_.PrefixLength -eq 24 -and $_.IPAddress -notmatch '^(127|169\.254)\.' -and $_.InterfaceAlias -notmatch 'vEthernet' }
    foreach ($n in $nets) {
      $base = $n.IPAddress -replace '\.\d+$', ''
      $t = 1..254 | ForEach-Object { $c = New-Object Net.Sockets.TcpClient; [pscustomobject]@{ ip = "$base.$_"; c = $c; t = $c.ConnectAsync("$base.$_", 5555) } }
      Start-Sleep -Milliseconds 2500
      $hit = $t | Where-Object { $_.t.Status -eq 'RanToCompletion' -and $_.c.Connected } | Select-Object -First 1
      $t | ForEach-Object { $_.c.Dispose() }
      if ($hit) { $target = "$($hit.ip):5555"; break }
    }
    if (-not $target) { throw "Nenhum dispositivo com a porta 5555 aberta" }
  }
  if ($target -match ':') { & $Adb connect $target | Out-Null }
  $script:Dev = $target
  for ($i = 0; $i -lt 60; $i++) {
    $st = (& $Adb -s $target get-state 2>&1) -join ''
    if ($st -match '^device') { break }
    if ($i -eq 0) { Say "A aguardar autorizacao no ecra do tablet ($st)..." Yellow }
    Start-Sleep 2; if ($target -match ':') { & $Adb connect $target | Out-Null }
  }
  if (((& $Adb -s $target get-state 2>&1) -join '') -notmatch '^device') { throw "Tablet nao autorizado/ligado" }
  $model = (Sh 'getprop ro.product.model') -join ''
  Say "Ligado a $target ($model, Android $((Sh 'getprop ro.build.version.release') -join ''), $((Sh 'getprop ro.lineage.version') -join ''))" Green
  if ($model -notmatch $ModeloEsperado) { Write-Warning "Modelo inesperado: $model" }
}

function Ensure-Root {
  if (((Sh 'id -u') -join '') -eq '0') { return }
  Say "adbd sem root - a pedir 'adb root' (reinicia so o servico adb, nao o tablet)..."
  A root | Out-Null; Start-Sleep 4
  if ($script:Dev -match ':') { & $Adb connect $script:Dev | Out-Null; Start-Sleep 2 }
  if (((Sh 'id -u') -join '') -ne '0') {
    throw "Sem root. Ative: Definicoes > Sistema > Opcoes de programador > Acesso root = 'So ADB' (ou 'Apps e ADB') e volte a correr."
  }
}

function Get-SdRoot {
  $vol = Sh 'sm list-volumes public' | Where-Object { $_ -match 'public:\S+ mounted (\S+)' } | Select-Object -First 1
  if ($vol -and $vol -match 'mounted (\S+)') { return "/mnt/media_rw/$($Matches[1])" }
  return $null
}

function Push-Scripts {
  Sh "mkdir -p $Remote" | Out-Null
  foreach ($f in 'backup_device.sh', 'restore_device.sh', 'inventario.sh') {
    A push (Join-Path $Pasta $f) "$Remote/$f" | Out-Null
  }
  Sh "sed -i 's/\r$//' $Remote/*.sh" | Out-Null
}

function Get-Catalogo { Import-Csv (Join-Path $Pasta 'apps.csv') -Delimiter ';' }

function Write-List([string[]]$pkgs, [string]$name) {
  $tmp = Join-Path $env:TEMP $name
  [IO.File]::WriteAllText($tmp, (($pkgs -join "`n") + "`n"))
  A push $tmp "$Remote/$name" | Out-Null
  return "$Remote/$name"
}

# ---------- inventario ----------
function Invoke-Inventario {
  $rows = Sh "sh $Remote/inventario.sh" | Where-Object { $_ -match '\|' } | ForEach-Object {
    $f = $_ -split '\|'
    [pscustomobject]@{ Instalada_em = $f[0]; Pacote = $f[1]; Instalador = $f[2]; Versao = $f[3]; VersionCode = $f[4]; Atualizada_em = $f[5] }
  }
  $out = Join-Path $Pasta ("inventario_{0:yyyyMMdd_HHmm}.csv" -f (Get-Date))
  $rows | Export-Csv $out -Delimiter ';' -NoTypeInformation -Encoding UTF8
  $rows | Format-Table -AutoSize | Out-String | ForEach-Object { Write-Host $_; Add-Content $Log $_ }
  $cat = Get-Catalogo
  $novas = $rows | Where-Object { $_.Pacote -notin $cat.Pacote }
  if ($novas) { Say ("Apps fora do apps.csv (acrescente-as se as quiser migrar): " + ($novas.Pacote -join ', ')) Yellow }
  Say "Inventario guardado em $out" Green
  return $rows
}

# ---------- backup ----------
function Invoke-Backup {
  $sd = Get-SdRoot
  if (-not $sd) { throw "Nenhum micro SD portatil montado" }
  $dest = "$sd/T560_backup"
  $pkgs = (Get-Catalogo | Where-Object Restaurar -eq 'Sim').Pacote
  $lst = Write-List $pkgs 'lista_backup.txt'
  Say "Backup de $($pkgs.Count) apps para $dest ..." Cyan
  Sh "sh $Remote/backup_device.sh $dest $lst" | ForEach-Object { Say $_ }
  A push (Join-Path $Pasta 'apps.csv') "$dest/apps.csv" | Out-Null
  if (-not $SemCopiaPC) { Copy-BackupToPC $dest }
}

# Copia pasta a pasta, verifica contra o sha256.txt gerado NO TABLET e repete ate 3 vezes
function Copy-BackupToPC([string]$dest) {
  $root = Join-Path (Join-Path $Pasta 'backup') 'T560_backup'
  Say "A copiar o backup para o PC ($root)..." Cyan
  $dirs = @('sistema') + ((Sh "ls $dest/apps") | Where-Object { $_ -match '\S' } | ForEach-Object { "apps/$($_.Trim())" })
  $bad = @()
  foreach ($d in $dirs) {
    $local = Join-Path $root ($d -replace '/', '\')
    $ok = $false
    for ($try = 1; $try -le 3 -and -not $ok; $try++) {
      if (Test-Path $local) { Remove-Item $local -Recurse -Force }   # so a copia local desta pasta
      New-Item -ItemType Directory -Force (Split-Path $local) | Out-Null
      if ($script:Dev -match ':') { & $Adb connect $script:Dev | Out-Null }
      $out = (A pull "$dest/$d" (Split-Path $local)) -join ' '
      if ($LASTEXITCODE -ne 0) { Say "  $d tentativa $try falhou: $out" Yellow; Start-Sleep 3; continue }
      $ok = $true
      $man = Join-Path $local 'sha256.txt'
      if (Test-Path $man) {
        foreach ($line in Get-Content $man) {
          $h, $f = $line -split '\s+', 2
          $p = Join-Path $local (($f -replace '^\./', '') -replace '/', '\')
          if (-not (Test-Path $p) -or (Get-FileHash $p -Algorithm SHA256).Hash -ne $h.ToUpper()) { $ok = $false; Say "  $d SHA-256 diferente: $f (tentativa $try)" Yellow; break }
        }
      } else {
        $nT = [int]((Sh "find $dest/$d -type f | wc -l") -join '').Trim()
        $nP = (Get-ChildItem $local -Recurse -File).Count
        if ($nT -ne $nP) { $ok = $false; Say "  ${d}: $nP de $nT ficheiros (tentativa $try)" Yellow }
      }
    }
    if ($ok) { Say "  OK $d" } else { $bad += $d; Say "  FALHOU $d" Red }
  }
  Copy-Item (Join-Path $Pasta 'apps.csv') $root -Force
  if ($bad) { Say "Copia para o PC com falhas: $($bad -join ', ') (o backup no micro SD esta completo)" Red }
  else { Say "Copia no PC completa e verificada (SHA-256 ok em todas as apps)" Green }
}

# ---------- instalacoes por loja ----------
function Install-ViaPlay([string]$pkg) {
  if (-not ((Sh 'pm path com.android.vending') -join '')) { Say "  Play Store nao existe nesta ROM" Yellow; return $false }
  Say "  Play Store: a abrir $pkg"
  Sh "am start -a android.intent.action.VIEW -d 'market://details?id=$pkg' -p com.android.vending" | Out-Null
  $tapped = $false
  for ($i = 0; $i -lt 40 -and -not $tapped; $i++) {
    Start-Sleep 3
    $xml = (Sh 'uiautomator dump /data/local/tmp/ui.xml >/dev/null 2>&1; cat /data/local/tmp/ui.xml') -join ''
    if ($xml -match '(text|content-desc)="(Abrir|Open|Desinstalar|Uninstall|Jogar|Play)"' -and ((Sh "pm path $pkg") -join '')) { return $true }
    $m = [regex]::Match($xml, '<node[^>]*?(?:text|content-desc)="(?:Instalar|Install|Obter|Get)"[^>]*?bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"')
    if ($m.Success) {
      $x = ([int]$m.Groups[1].Value + [int]$m.Groups[3].Value) / 2; $y = ([int]$m.Groups[2].Value + [int]$m.Groups[4].Value) / 2
      Sh "input tap $x $y" | Out-Null; $tapped = $true; Say "  'Instalar' carregado"
    }
  }
  if (-not $tapped) { Say "  Botao Instalar nao encontrado (sessao Google iniciada? app compativel?)" Yellow; return $false }
  $end = (Get-Date).AddMinutes($TimeoutPlayMin)
  while ((Get-Date) -lt $end) { if ((Sh "pm path $pkg") -join '') { Start-Sleep 5; return $true }; Start-Sleep 5 }
  Say "  Timeout a instalar $pkg pela Play" Yellow; return $false
}

# Caso particular, deixado como exemplo: da loja "GitHub" so sabe instalar o SmartTube (org.smarttube.stable).
function Install-SmartTubeGitHub {
  [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
  try { $rel = Invoke-RestMethod 'https://api.github.com/repos/yuliskov/SmartTube/releases/latest' -Headers @{ 'User-Agent' = 'T560-migracao' } -ErrorAction Stop }
  catch { Say "  GitHub inacessivel: $($_.Exception.Message)" Yellow; return $false }
  $asset = $rel.assets | Where-Object name -match 'stable.*armeabi-v7a\.apk$' | Select-Object -First 1
  if (-not $asset) { $asset = $rel.assets | Where-Object name -match 'stable.*\.apk$' | Select-Object -First 1 }
  if (-not $asset) { Say "  Release do SmartTube sem APK stable" Yellow; return $false }
  $dir = Join-Path $Pasta 'downloads'; New-Item -ItemType Directory -Force $dir | Out-Null
  $f = Join-Path $dir $asset.name
  Say "  GitHub: a descarregar $($asset.name)"
  try { Invoke-WebRequest $asset.browser_download_url -OutFile $f -UseBasicParsing -ErrorAction Stop }
  catch { Say "  Falha no download: $($_.Exception.Message)" Yellow; return $false }
  $r = (A install -r $f) -join ' '
  Say "  $r"; return ($r -match 'Success')
}

# ---------- restauro ----------
function Invoke-Restaurar {
  $sd = Get-SdRoot
  $src = $null
  if ($sd -and ((Sh "ls $sd/T560_backup/apps 2>/dev/null") -join '')) { $src = "$sd/T560_backup" }
  else {
    $pc = Get-ChildItem $Pasta -Directory -Filter 'backup*' | Sort-Object Name -Descending |
          Where-Object { Test-Path (Join-Path $_.FullName 'T560_backup\apps') } | Select-Object -First 1
    if (-not $pc) { throw "Backup nao encontrado nem no micro SD nem em $Pasta\backup*" }
    $base = if ($sd) { $sd } else { '/data/local/tmp' }
    Say "A enviar backup do PC ($($pc.FullName)) para $base ..." Cyan
    A push (Join-Path $pc.FullName 'T560_backup') "$base/" | Select-Object -Last 1 | ForEach-Object { Say $_ }
    $src = "$base/T560_backup"
  }
  Say "Backup em uso: $src" Green

  $hasPlay = [bool]((Sh 'pm path com.android.vending') -join '')
  if ($hasPlay -and -not ((Sh 'dumpsys account') -match 'type=com\.google')) {
    Say "A Play Store existe mas nao ha conta Google. Adicione a conta no tablet para as instalacoes pela Play." Yellow
    Read-Host "Enter para continuar (as apps com APK guardado instalam-se na mesma)" | Out-Null
  }
  if (-not $hasPlay) { Say "ROM sem Google Play: apps instaladas so a partir dos APKs guardados." Yellow }

  $cat = Get-Catalogo | Where-Object Restaurar -eq 'Sim'
  $porLoja = @{}

  if ($PreferirPlay -and $hasPlay) {
    foreach ($a in $cat | Where-Object Loja -eq 'Play') {
      if (-not ((Sh "pm path $($a.Pacote)") -join '')) { Say "$($a.Nome)"; Install-ViaPlay $a.Pacote | Out-Null }
    }
  }

  $lst = Write-List $cat.Pacote 'lista_restauro.txt'
  Say "A instalar e injetar dados..." Cyan
  $res = @{}
  Sh "sh $Remote/restore_device.sh $src $lst apps" | ForEach-Object {
    if ($_ -match '^#R\|([^|]*)\|([^|]*)\|(.*)$') { $res[$Matches[2]] = @($Matches[1], $Matches[3]) } else { Say $_ }
  }

  # fallback: lojas
  $falta = $res.Keys | Where-Object { $res[$_][0] -in 'FALTA_INSTALAR', 'SEM_BACKUP' }
  $retry = @()
  foreach ($p in $falta) {
    $a = $cat | Where-Object Pacote -eq $p
    Say "$($a.Nome) ($p) nao instalada a partir do backup - loja: $($a.Loja)" Yellow
    $ok = switch ($a.Loja) {
      'Play'   { Install-ViaPlay $p }
      'GitHub' { if ($p -eq 'org.smarttube.stable') { Install-SmartTubeGitHub } else { $false } }
      default  { Say "  Sem instalacao automatica para $($a.Loja) - instale manualmente e volte a correr" Yellow; $false }
    }
    if ($ok -and $res[$p][0] -eq 'FALTA_INSTALAR') { $retry += $p }
  }
  if ($retry) {
    $l2 = Write-List $retry 'lista_dados.txt'
    Sh "sh $Remote/restore_device.sh $src $l2 dados" | ForEach-Object {
      if ($_ -match '^#R\|([^|]*)\|([^|]*)\|(.*)$') { $res[$Matches[2]] = @($Matches[1], $Matches[3]) } else { Say $_ }
    }
  }

  if (-not $SemDefinicoes) { Say "Definicoes do Android..." Cyan; Sh "sh $Remote/restore_device.sh $src $lst definicoes" | ForEach-Object { if ($_ -notmatch '^#R') { Say $_ } } }
  if ($Wifi) { Say "Redes Wi-Fi..." Cyan; Sh "sh $Remote/restore_device.sh $src $lst wifi" | ForEach-Object { Say $_ } }

  Say "===== RESUMO =====" Cyan
  foreach ($a in $cat) {
    $r = $res[$a.Pacote]; $st = if ($r) { $r[0] } else { '?' }
    $col = if ($st -eq 'OK') { 'Green' } else { 'Yellow' }
    Say ("{0,-16} {1,-26} {2}" -f $st, $a.Nome, $(if ($r) { $r[1] })) $col
  }
  Say "Por fazer a mao: iniciar sessao nas contas (Google, SmartTube...), widgets/ecra inicial, papel de parede." Cyan
  if ($Wifi) { Say "Reinicie o tablet quando quiser para carregar as redes Wi-Fi repostas." Cyan }
}

# ---------- main ----------
try {
  Find-Tablet
  Ensure-Root
  Push-Scripts
  switch ($Modo) {
    'Inventario' { Invoke-Inventario | Out-Null }
    'Backup'     { Invoke-Inventario | Out-Null; Invoke-Backup }
    'CopiarPC'   { $sd = Get-SdRoot; if (-not $sd) { throw 'Sem micro SD' }; Copy-BackupToPC "$sd/T560_backup" }
    'Restaurar'  { Invoke-Restaurar; Invoke-Inventario | Out-Null }
  }
} catch { Say "ERRO: $($_.Exception.Message)" Red; exit 1 }
finally { Say "Registo: $Log" Green }
