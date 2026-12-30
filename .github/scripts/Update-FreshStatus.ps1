# Publica el estado `al-dia` en TODOS los PR abiertos a master (lo llama el workflow al-dia.yml).
# Se evalúan todos en cada ejecución: un check normal no se repite cuando avanza master, y así da igual si GitHub agrupa ejecuciones.
# Rojo solo si master ha cambiado algún fichero que también cambia el PR (Test-StepFresh.ps1).
# El contenido de los PR solo se lee con git; nunca se ejecuta nada suyo.
param([Parameter(Mandatory)][string]$Repository, [string]$Repo = '.', [string]$Base = 'master', [string]$Context = 'al-dia', [switch]$DryRun)
$ErrorActionPreference = 'Stop'
& git -C $Repo fetch -q origin "+refs/heads/${Base}:refs/remotes/origin/$Base"; if ($LASTEXITCODE) { throw 'fetch de master' }
$json = & gh pr list -R $Repository --base $Base --state open --limit 1000 --json number,headRefOid; if ($LASTEXITCODE) { throw 'lista de PR' }
$fail = 0
foreach ($pr in @($json | ConvertFrom-Json)) {
    try {
        & git -C $Repo fetch -q origin "+refs/pull/$($pr.number)/head:refs/al-dia/$($pr.number)"; if ($LASTEXITCODE) { throw 'fetch del PR' }
        $sha = "$(& git -C $Repo rev-parse "refs/al-dia/$($pr.number)")"
        $o = @(& pwsh -NoProfile -File (Join-Path $PSScriptRoot 'Test-StepFresh.ps1') -Repo $Repo -Rev $sha -Base "origin/$Base" 2>&1 | ForEach-Object { "$_" }); $c = $LASTEXITCODE
        if ("$o" -notmatch 'Unidades de la rama' -or ($c -and "$o" -notmatch '✗')) { throw "comprobación fallida: $o" }
        $names = { param($m) @($o | Where-Object { $_ -match "^\s+$m " } | ForEach-Object { ($_ -replace "^\s+$m ", '' -split ' · ')[0] | Split-Path -Leaf }) -join ', ' }
        $state = 'success'; $desc = 'Nadie ha cambiado en master lo que toca este PR'
        if ($c) { $state = 'failure'; $desc = "master ha cambiado los mismos ficheros en $(& $names '✗'): vuelve a Subir desde el cliente" }
        elseif ("$o" -match '⚠') { $desc = "Aviso: master tiene otros cambios en $(& $names '⚠')" }
    } catch { $state = 'error'; $desc = 'No se ha podido comprobar (ver el log de al-dia)'; $sha = $pr.headRefOid; $fail++; Write-Output "  $($_.Exception.Message)" }
    if ($desc.Length -gt 140) { $desc = $desc.Substring(0, 137) + '...' }
    "#$($pr.number) $($sha.Substring(0,7)) → $state · $desc"
    if ($DryRun) { continue }
    # Solo si cambia (GitHub limita el número de estados por commit)
    $prev = & gh api "repos/$Repository/commits/$sha/status" --jq ".statuses[] | select(.context==`"$Context`") | .state + `"|`" + .description"
    if ("$prev" -eq "$state|$desc") { continue }
    & gh api -X POST "repos/$Repository/statuses/$sha" -f state=$state -f context=$Context -f description=$desc | Out-Null
    if ($LASTEXITCODE) { "  no se ha podido publicar el estado"; $fail++ }
}
exit [int][bool]$fail
