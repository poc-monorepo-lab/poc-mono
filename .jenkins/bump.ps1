# Jenkins: actualiza un módulo en sus consumidores y abre el PR (equivalente al workflow bump-module de Actions).
# Variables: MODULE, VERSION, AREA (opcional), REPO_FULL, GH_TOKEN (App) · MODULES_REPO (solo modelo B)
$ErrorActionPreference = 'Stop'
$m = $env:MODULE; $v = $env:VERSION; $area = $env:AREA
if ($m -notmatch '^[A-Z0-9_]+$' -or $v -notmatch '^\d+\.\d+\.\d+$' -or ($area -and $area -notmatch '^[A-Z0-9]+$')) { throw "parámetros no válidos: $m $v $area" }
$suffix = if ($area) { "-$area" } else { '' }
$branch = "bump-jenkins/$m-$v$suffix"
git config user.name 'poc-jenkins-modules[bot]'; git config user.email 'poc-jenkins-modules[bot]@users.noreply.github.com'
git switch -q -c $branch
$src = '.'
if ($env:MODULES_REPO) { git clone -q $env:MODULES_REPO _modulos; Add-Content .git/info/exclude '_modulos/'; $src = '_modulos' }
$report = [IO.Path]::GetTempFileName()
& ./.github/scripts/Update-ModuleConsumers.ps1 -Module $m -Version $v -Area $area -SourceRepo $src -Report $report
if (-not (git status --porcelain)) { 'Sin consumidores que actualizar'; exit 0 }
git add -A; git commit -q -m "Actualiza $m a v$v$suffix (Jenkins)"
git push -q origin $branch
if ($LASTEXITCODE) { throw 'push falló' }
$h = @{ Authorization = "Bearer $env:GH_TOKEN"; Accept = 'application/vnd.github+json' }
$body = @{ title = "Actualiza $m a v$v$suffix (Jenkins)"; head = $branch; base = 'master'; body = (Get-Content $report -Raw) } | ConvertTo-Json
$pr = Invoke-RestMethod -Method Post "https://api.github.com/repos/$env:REPO_FULL/pulls" -Headers $h -Body $body
"PR: $($pr.html_url)"
exit 0
