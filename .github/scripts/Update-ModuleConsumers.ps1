# Actualiza un módulo a una versión en todos sus consumidores (o los de un área / lista de steps).
# Para cada step afectado: reescribe la entrada del modules.lock.json y vuelve a copiar el módulo desde el tag.
# Autónomo (CI y local). Escribe un informe markdown en -Report.
param(
    [Parameter(Mandatory)][string]$Module,
    [Parameter(Mandatory)][string]$Version,
    [string]$Repo = '.',            # repo de procesos (working tree)
    [string]$SourceRepo = '.',      # repo de módulos con tags (el mismo si es monorepo único)
    [string]$Area = '',             # opcional: solo steps de esta área (AAA…)
    [string[]]$Steps = @(),         # opcional: solo estos steps
    [string]$Report = 'bump-report.md'
)
$ErrorActionPreference = 'Stop'
function G { $rest = @($args | Select-Object -Skip 1); $o = & git -C $args[0] @rest; if ($LASTEXITCODE) { throw "git $rest" }; $o }

$tag = "$Module/v$Version"
$commit = G $SourceRepo rev-parse --verify "$tag^{commit}"
$rows = [System.Collections.Generic.List[object]]::new()

$locks = Get-ChildItem (Join-Path $Repo 'AREAS') -Recurse -Filter modules.lock.json
foreach ($lf in $locks) {
    $stepDir = $lf.Directory.FullName; $stepName = $lf.Directory.Name; $stepArea = $lf.Directory.Parent.Parent.Name
    if ($Area -and $stepArea -ne $Area) { continue }
    if ($Steps.Count -and $Steps -notcontains $stepName) { continue }
    $lock = Get-Content $lf.FullName -Raw | ConvertFrom-Json
    $e = $lock.modules | Where-Object name -eq $Module
    if (-not $e -or $e.version -eq $Version) { continue }
    $from = $e.version
    $e.version = $Version; $e.commit = $commit; $e.tree = G $SourceRepo rev-parse "${tag}:$($e.path)"
    $lock | ConvertTo-Json -Depth 5 | Set-Content $lf.FullName
    $dest = Join-Path $stepDir $e.target
    if (Test-Path $dest) { Remove-Item -Recurse -Force $dest }
    New-Item -ItemType Directory -Force $dest | Out-Null
    $tar = Join-Path ([IO.Path]::GetTempPath()) "bump-$([guid]::NewGuid()).tar"
    G $SourceRepo archive --format=tar "--output=$tar" "${tag}:$($e.path)" | Out-Null
    tar -xf $tar -C $dest; if ($LASTEXITCODE) { throw 'tar' }; Remove-Item $tar
    $rows.Add([pscustomobject]@{ area = $stepArea; step = $stepName; from = $from })
}

$md = @("## Actualización de $Module a v$Version", '', "Tag: ``$tag`` · commit ``$($commit.Substring(0,10))`` · steps actualizados: **$($rows.Count)**", '')
if ($rows.Count) {
    $md += '| Área | Step | Versión anterior |', '|---|---|---|'
    $md += $rows | Sort-Object area, step | ForEach-Object { "| $($_.area) | $($_.step) | $($_.from) |" }
}
$md += '', 'Revisar: el diff muestra el cambio real del módulo en cada step. Publicar en Orchestrator solo los steps de esta lista tras el merge.'
$md -join "`n" | Set-Content $Report
"$Module → v$Version · steps actualizados: $($rows.Count)"
