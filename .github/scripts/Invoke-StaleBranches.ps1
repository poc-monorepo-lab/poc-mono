# Limpieza de ramas de trabajo abandonadas (dev/*, fix/*, mant/*).
#   Sin commits desde >= WarnDays  → aviso (informe markdown: rama, autor, días).
#   Sin commits desde >= DeleteDays y sin PR abierto → se archiva en refs/archive/<rama> y se borra.
# -DryRun: solo informa. -OpenPrBranches: ramas con PR abierto (en CI se obtienen de la API).
param(
    [string]$Repo = '.',
    [int]$WarnDays = 30,
    [int]$DeleteDays = 45,
    [string[]]$OpenPrBranches = @(),
    [string]$Report = 'stale-report.md',
    [switch]$DryRun
)
$ErrorActionPreference = 'Stop'
$now = [DateTimeOffset]::UtcNow
$rows = foreach ($l in (& git -C $Repo for-each-ref --format='%(refname:lstrip=3)|%(committerdate:unix)|%(authorname)|%(authoremail)' 'refs/remotes/origin/dev' 'refs/remotes/origin/fix' 'refs/remotes/origin/mant')) {
    $b, $ts, $an, $ae = $l -split '\|'
    $days = [int](($now - [DateTimeOffset]::FromUnixTimeSeconds([long]$ts)).TotalDays)
    $action = if ($days -ge $DeleteDays -and $OpenPrBranches -notcontains $b) { 'borrar' } elseif ($days -ge $WarnDays) { 'avisar' } else { $null }
    if ($action) { [pscustomobject]@{ rama = $b; dias = $days; autor = "$an $ae"; accion = $action; pr = ($OpenPrBranches -contains $b) } }
}
$deleted = @()
foreach ($r in @($rows | Where-Object accion -eq 'borrar')) {
    if ($DryRun) { continue }
    & git -C $Repo push -q origin "refs/remotes/origin/$($r.rama):refs/archive/$($r.rama)" ":refs/heads/$($r.rama)"
    if ($LASTEXITCODE) { Write-Warning "no se pudo archivar/borrar $($r.rama)"; continue }
    $deleted += $r.rama
}
$md = @("## Ramas inactivas ($($now.ToString('yyyy-MM-dd')))", '', "Aviso a partir de $WarnDays días · borrado a partir de $DeleteDays días sin PR abierto (se archiva en ``refs/archive/<rama>``, recuperable).", '')
if ($rows) {
    $md += '| Rama | Días sin cambios | Autor | Acción |', '|---|---|---|---|'
    $md += $rows | Sort-Object dias -Descending | ForEach-Object { "| $($_.rama) | $($_.dias) | $($_.autor) | $(if ($_.accion -eq 'borrar') { if ($DryRun) { 'se borraría' } else { 'archivada y borrada' } } elseif ($_.pr) { 'aviso (tiene PR abierto)' } else { 'aviso' }) |" }
} else { $md += 'Ninguna.' }
$md -join "`n" | Set-Content $Report
"avisos: $(@($rows | Where-Object accion -eq 'avisar').Count) · borradas: $($deleted.Count) $(if ($DryRun) { '(simulación)' })"
exit 0
