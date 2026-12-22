<#
  Verifica no PC, sem precisar do tablet, a integridade de tudo o que foi guardado:
   - backup\T560_backup\apps\*  contra o sha256.txt gerado no tablet
   - backup\TWRP\...            contra os .md5 gravados pelo TWRP
   - o zip da ROM na pasta-mae  contra o SHA-256 indicado (opcional)
  uso: .\Verificar-Backup.ps1 [-RomZip <nome-do-zip-da-rom> -RomSha <sha256-do-zip>]
#>
param([string]$Pasta, [string]$RomZip, [string]$RomSha)
if (-not $Pasta) { $Pasta = Split-Path -Parent $MyInvocation.MyCommand.Path }
$ok = 0; $bad = @()
function Chk($path, $alg, $exp) {
  if (-not (Test-Path $path)) { $script:bad += "FALTA $path"; return }
  if ((Get-FileHash $path -Algorithm $alg).Hash -eq $exp.ToUpper()) { $script:ok++ } else { $script:bad += "DIFERENTE $path" }
}

$apps = Join-Path $Pasta 'backup\T560_backup\apps'
if (Test-Path $apps) {
  foreach ($d in Get-ChildItem $apps -Directory) {
    $man = Join-Path $d.FullName 'sha256.txt'
    if (-not (Test-Path $man)) { $bad += "SEM MANIFESTO $($d.Name)"; continue }
    foreach ($l in Get-Content $man) { $h, $f = $l -split '\s+', 2; Chk (Join-Path $d.FullName (($f -replace '^\./', '') -replace '/', '\')) SHA256 $h }
  }
  Write-Host "Apps: $((Get-ChildItem $apps -Directory).Count) pastas verificadas"
} else { $bad += "FALTA $apps" }

$twrp = Join-Path $Pasta 'backup\TWRP'
if (Test-Path $twrp) {
  $m = Get-ChildItem $twrp -Recurse -Filter *.md5
  foreach ($f in $m) { Chk ($f.FullName -replace '\.md5$', '') MD5 ((Get-Content $f.FullName -Raw) -replace '^\s*([0-9a-fA-F]{32}).*', '$1').Trim() }
  Write-Host "TWRP: $($m.Count) imagens verificadas"
} else { $bad += "FALTA $twrp" }

if ($RomZip -and $RomSha) {
  $zip = Get-ChildItem (Split-Path $Pasta) -Filter $RomZip -ErrorAction SilentlyContinue | Select-Object -First 1
  if ($zip) { Chk $zip.FullName SHA256 $RomSha; Write-Host "ROM: $($zip.FullName)" } else { Write-Host "ROM: zip nao encontrado na pasta-mae (opcional)" -ForegroundColor Yellow }
} else { Write-Host "ROM: nao verificada (indique -RomZip e -RomSha)" -ForegroundColor Yellow }

if ($bad) { $bad | ForEach-Object { Write-Host $_ -ForegroundColor Red }; Write-Host "$ok ficheiros corretos, $($bad.Count) com problemas" -ForegroundColor Red; exit 1 }
Write-Host "Tudo correto: $ok ficheiros conferem" -ForegroundColor Green
