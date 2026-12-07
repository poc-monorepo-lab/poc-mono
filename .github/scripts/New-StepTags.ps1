# Crea tags de versión de step automáticamente: para cada step cuyo project.json cambió de projectVersion
# entre -From y -To, crea el tag <step>/v<projectVersion> en el commit -To (si no existe ya).
# Pensado para ejecutarse en CI en cada push a master (sustituye al tag manual de mantenimiento).
param([string]$Repo = '.', [Parameter(Mandatory)][string]$From, [string]$To = 'HEAD', [switch]$Push)
$ErrorActionPreference = 'Stop'
function G { $rest = @($args | Select-Object -Skip 1); $o = & git -C $args[0] @rest 2>$null; if ($LASTEXITCODE) { $null } else { $o } }
$created = @()
foreach ($f in @(G $Repo diff --name-only $From $To -- 'AREAS/*/*/*/project.json')) {
    $step = ($f -split '/')[3]
    $new = ((G $Repo show "${To}:$f") -join "`n" | ConvertFrom-Json).projectVersion
    $oldRaw = G $Repo show "${From}:$f"
    $old = if ($oldRaw) { (($oldRaw -join "`n") | ConvertFrom-Json).projectVersion } else { $null }
    if (-not $new -or $new -eq $old) { continue }
    $tag = "$step/v$new"
    if (G $Repo rev-parse -q --verify "refs/tags/$tag") { "ya existe $tag"; continue }
    & git -C $Repo tag $tag $To; if ($LASTEXITCODE) { throw "tag $tag" }
    $created += $tag
}
if ($Push -and $created) { & git -C $Repo push -q origin @($created | ForEach-Object { "refs/tags/$_" }); if ($LASTEXITCODE) { throw 'push de tags' } }
"tags creados: $($created.Count) $($created -join ' ')"
exit 0
