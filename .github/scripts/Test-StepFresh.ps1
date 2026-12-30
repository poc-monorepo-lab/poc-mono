# Check "al-dia": ¿ha cambiado master, desde que salió la rama, algún step/módulo que toca la rama?
# No exige estar al día con TODO master (con >1000 steps sería continuo): solo con lo propio.
# Unidad = carpeta del step, módulo (MODULOS/<M> + su versión) o, fuera de ahí, el propio fichero.
# Mismo step pero ficheros distintos → aviso (0). Mismo fichero en los dos lados → 1: GitHub mezclaría las líneas o daría conflicto;
# se sale con "Subir" en el cliente (Cancelar o Pisar). -SoloAviso: nunca devuelve 1.
param([string]$Repo = '.', [string]$Rev = 'HEAD', [string]$Base = 'origin/master', [switch]$SoloAviso)
$ErrorActionPreference = 'Stop'
# '--' va entre comillas: PowerShell se come el -- suelto al llamar a una función
function G { $rest = @($args | Select-Object -Skip 1); $o = & git -C $args[0] @rest 2>&1; if ($LASTEXITCODE) { throw "git $($rest -join ' '): $o" }; $o | ForEach-Object { "$_" } }
function Unit([string]$f) {
    if ($f -match '^((AREAS|PROCESOS)/[^/]+/[^/]+/[^/]+)/') { return $Matches[1] }
    if ($f -match '^MODULOS/\.versions/(.+)\.txt$') { return "MODULOS/$($Matches[1])" }
    if ($f -match '^(MODULOS/[^/]+)/') { return $Matches[1] }
    $f
}
$mb = G $Repo merge-base $Rev $Base
# --no-renames: si master movió o renombró la carpeta, la ruta antigua debe aparecer como cambiada
$mine = @(G $Repo diff --name-only --no-renames $mb $Rev)
$units = @($mine | ForEach-Object { Unit $_ } | Sort-Object -Unique)
$theirs = @(G $Repo diff --name-only --no-renames $mb $Base)
$bad = @($units | Where-Object { $u = $_; $theirs | Where-Object { (Unit $_) -eq $u } })
"Unidades de la rama: $($units.Count) · cambiadas también en master: $($bad.Count) · commits de master por delante: $(G $Repo rev-list --count "$mb..$Base")"
$clash = $false
foreach ($u in $bad) {
    $same = @($mine | Where-Object { $f = $_; (Unit $f) -eq $u -and $theirs -contains $f -and "$(& git -C $Repo rev-parse -q --verify "${Rev}:$f" 2>$null)" -ne "$(& git -C $Repo rev-parse -q --verify "${Base}:$f" 2>$null)" })
    if ($same) { $clash = $true; "  ✗ $u · mismos ficheros: $(($same | ForEach-Object { $_.Substring([Math]::Min($u.Length + 1, $_.Length)) }) -join ', ')" } else { "  ⚠ $u · otros ficheros del mismo step" }
    $paths = @($u; if ($u -match '^MODULOS/([^/]+)$') { "MODULOS/.versions/$($Matches[1]).txt" })
    G $Repo log --first-parent --format='      %h %an, %as: %s' "$mb..$Base" '--' @paths
}
if ($clash -and -not $SoloAviso) { exit 1 }
exit 0
