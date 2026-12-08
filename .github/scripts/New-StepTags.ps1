# Crea tags de versión automáticamente (steps y módulos).
# Módulos: por cada commit en From..To que cambie MODULOS/.versions/<M>.txt → tag <M>/v<versión> en ESE commit.
# Steps: crea tags de versión de step automáticamente: para cada step cuyo project.json cambió de projectVersion
# entre -From y -To, crea el tag <step>/v<projectVersion> en el commit -To (si no existe ya).
# Pensado para ejecutarse en CI en cada push a master (sustituye al tag manual de mantenimiento).
param([string]$Repo = '.', [Parameter(Mandatory)][string]$From, [string]$To = 'HEAD', [switch]$Push)
$ErrorActionPreference = 'Stop'
function G { $rest = @($args | Select-Object -Skip 1); $o = & git -C $args[0] @rest 2>$null; if ($LASTEXITCODE) { $null } else { $o } }
$created = @()
# Solo la línea de master (--first-parent: el commit de merge de cada PR, no sus commits intermedios) y, por módulo,
# solo la ÚLTIMA versión del push: un PR que pasó por v1.4.0 y acabó en v2.0.0 genera solo v2.0.0 (E10).
$last = [ordered]@{}
foreach ($c in @(G $Repo rev-list --first-parent --reverse "$From..$To")) {
    foreach ($f in @(G $Repo diff --name-only "$c^" $c -- 'MODULOS/.versions')) { $last[[IO.Path]::GetFileNameWithoutExtension($f)] = @{ c = $c; f = $f } }
}
foreach ($mod in $last.Keys) {
    $c = $last[$mod].c
    $ver = ((G $Repo show "${c}:$($last[$mod].f)") -join '').Trim()
    if (-not $ver) { continue }
    $tag = "$mod/v$ver"
    if (G $Repo rev-parse -q --verify "refs/tags/$tag") { "ya existe $tag"; continue }
    & git -C $Repo tag $tag $c; if ($LASTEXITCODE) { throw "tag $tag" }
    $created += $tag
}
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
