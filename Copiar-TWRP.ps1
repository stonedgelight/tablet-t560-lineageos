<#
  Copia a pasta TWRP do micro SD do tablet para .\backup\TWRP no PC, com verificacao MD5.
  - Ficheiros pequenos: adb pull, ate 5 tentativas.
  - Ficheiros grandes (> 64 MB): blocos de 32 MB via "adb exec-out dd"; cada bloco e verificado
    com MD5 calculado no tablet e repetido se falhar (uma queda do Wi-Fi custa no maximo um bloco).
  - No fim cada imagem e comparada com o .md5 gravado pelo TWRP.
  - Ficheiros ja copiados e corretos sao saltados: pode voltar a correr-se depois de uma falha.
  Nao cria nem apaga nada no tablet.
  uso: .\Copiar-TWRP.ps1 -Dev <ip>:5555      (o endereco do tablet no adb; ver "adb devices")
#>
param([Parameter(Mandatory)][string]$Dev, [string]$Pasta, [int]$BlocoMB = 32, [int]$Tentativas = 8)
if (-not $Pasta) { $Pasta = Split-Path -Parent $MyInvocation.MyCommand.Path }
$Adb = (Get-Command adb -ErrorAction SilentlyContinue).Source
if (-not $Adb) { $Adb = "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe" }
$Log = Join-Path $Pasta ("copiar_twrp_{0:yyyyMMdd_HHmmss}.log" -f (Get-Date))
function Say($m, $c = 'Gray') { $l = "[{0:HH:mm:ss}] {1}" -f (Get-Date), $m; Write-Host $l -ForegroundColor $c; Add-Content $Log $l }

function Reconnect { & $Adb connect $Dev 2>&1 | Out-Null }
# Corre um comando no tablet ate obter uma resposta que respeite o padrao (a ligacao Wi-Fi cai com frequencia)
function ShTry([string]$c, [string]$pattern) {
  for ($i = 1; $i -le 20; $i++) {
    $o = ((& $Adb -s $Dev shell $c 2>&1 | ForEach-Object { "$_" }) -join "`n").Trim()
    if ($o -match $pattern) { return $o }
    Reconnect; Start-Sleep 3
  }
  throw "Sem resposta valida do tablet para: $c"
}
function Md5Of([string]$s) { if ($s -match '([0-9a-fA-F]{32})') { $Matches[1].ToUpper() } else { $null } }
function LocalMd5([string]$p) { (Get-FileHash $p -Algorithm MD5).Hash }

Reconnect
$vol = ShTry 'sm list-volumes public' 'mounted \S+'
$null = $vol -match 'public:\S+ mounted (\S+)'
$sdTwrp = "/mnt/media_rw/$($Matches[1])/TWRP"
$files = (ShTry "cd $sdTwrp && find . -type f && echo FIM" 'FIM') -split "`n" |
         Where-Object { $_ -match '^\./' } | ForEach-Object { $_.Substring(2).Trim() } | Sort-Object
$dest = Join-Path $Pasta 'backup\TWRP'
Say "A copiar $($files.Count) ficheiros de $sdTwrp para $dest" Cyan

$falhas = @()
foreach ($rel in $files) {
  try {
    $remote = "$sdTwrp/$rel"
    $local = Join-Path $dest ($rel -replace '/', '\')
    New-Item -ItemType Directory -Force (Split-Path $local) | Out-Null
    $tam = [int64](ShTry "stat -c %s '$remote'" '^\d+$')
    # MD5 de referencia: o .md5 do TWRP; senao, calculado no tablet
    $esperado = $null
    if ($rel -notmatch '\.md5$' -and ($files -contains "$rel.md5")) { $esperado = Md5Of (ShTry "cat '$remote.md5'" '[0-9a-fA-F]{32}') }
    if (-not $esperado) { $esperado = Md5Of (ShTry "md5sum '$remote'" '^[0-9a-fA-F]{32}') }

    if ((Test-Path $local) -and (Get-Item $local).Length -eq $tam -and (LocalMd5 $local) -eq $esperado) { Say "  ja existe e esta correto: $rel"; continue }

    if ($tam -le 64MB) {
      $ok = $false
      for ($t = 1; $t -le $Tentativas -and -not $ok; $t++) {
        Reconnect
        & $Adb -s $Dev pull $remote $local 2>&1 | Out-Null
        if ($LASTEXITCODE -eq 0 -and (Test-Path $local) -and (Get-Item $local).Length -eq $tam -and (LocalMd5 $local) -eq $esperado) { $ok = $true }
        else { Say "  $rel tentativa $t falhou" Yellow; Start-Sleep 3 }
      }
      if (-not $ok) { throw "esgotadas as tentativas" }
    } else {
      $bs = $BlocoMB * 1MB
      $n = [int][Math]::Ceiling($tam / $bs)
      $partsDir = "$local.partes"; New-Item -ItemType Directory -Force $partsDir | Out-Null
      Say ("  {0}: {1:N0} MB em {2} blocos de {3} MB" -f $rel, ($tam / 1MB), $n, $BlocoMB) Cyan
      for ($i = 0; $i -lt $n; $i++) {
        $part = Join-Path $partsDir ('{0:D4}' -f $i)
        $tamBloco = [Math]::Min($bs, $tam - [int64]$i * $bs)
        $md5Bloco = Md5Of (ShTry "dd if='$remote' bs=1048576 skip=$($i * $BlocoMB) count=$BlocoMB 2>/dev/null | md5sum" '^[0-9a-fA-F]{32}')
        if ((Test-Path $part) -and (Get-Item $part).Length -eq $tamBloco -and (LocalMd5 $part) -eq $md5Bloco) { continue }
        $ok = $false
        for ($t = 1; $t -le $Tentativas -and -not $ok; $t++) {
          Reconnect
          # cmd /c para o redirecionamento ser binario (o PowerShell 5.1 corrompe binarios em pipes)
          cmd /c "`"$Adb`" -s $Dev exec-out `"dd if='$remote' bs=1048576 skip=$($i * $BlocoMB) count=$BlocoMB 2>/dev/null`" > `"$part`"" 2>$null
          if ((Test-Path $part) -and (Get-Item $part).Length -eq $tamBloco -and (LocalMd5 $part) -eq $md5Bloco) { $ok = $true }
          else { Say "    bloco $($i+1)/$n tentativa $t falhou" Yellow; Start-Sleep 3 }
        }
        if (-not $ok) { throw "bloco $($i+1)/$n falhou $Tentativas vezes" }
        Say ("    bloco {0}/{1} ok" -f ($i + 1), $n)
      }
      # montar o ficheiro final
      $out = [IO.File]::Create($local)
      try { for ($i = 0; $i -lt $n; $i++) { $in = [IO.File]::OpenRead((Join-Path $partsDir ('{0:D4}' -f $i))); $in.CopyTo($out); $in.Close() } }
      finally { $out.Close() }
      if ((Get-Item $local).Length -ne $tam -or (LocalMd5 $local) -ne $esperado) { Remove-Item $local -Force; throw "ficheiro montado nao confere com o MD5 do TWRP" }
      Remove-Item $partsDir -Recurse -Force   # so os blocos temporarios no PC
    }
    Say ("  OK {0} ({1:N0} MB, MD5 {2})" -f $rel, ($tam / 1MB), $esperado.ToLower()) Green
  } catch { $falhas += $rel; Say "  FALHOU ${rel}: $($_.Exception.Message)" Red }
}
if ($falhas) { Say "Copia incompleta: $($falhas -join ', '). Volte a correr o script (salta o que ja esta certo)." Red; exit 1 }
Say "Pasta TWRP copiada e verificada: todos os ficheiros conferem por MD5" Green
