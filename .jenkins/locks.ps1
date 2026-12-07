# Jenkins: comprobación de manifiestos de un PR y publicación del estado `jenkins/locks` en GitHub.
# Variables: CHANGE_ID, CHANGE_TARGET, GIT_URL, BUILD_URL (Jenkins) · GH_TOKEN (App) · MODULES_REPO (solo modelo B)
$ErrorActionPreference = 'Stop'
$repoFull = ($env:GIT_URL -replace '^https://github.com/', '') -replace '\.git$', ''
$api = "https://api.github.com/repos/$repoFull"
$h = @{ Authorization = "Bearer $env:GH_TOKEN"; Accept = 'application/vnd.github+json' }
$sha = (Invoke-RestMethod "$api/pulls/$env:CHANGE_ID" -Headers $h).head.sha
function Set-Status([string]$state, [string]$desc) {
    $body = @{ state = $state; context = 'jenkins/locks'; description = $desc.Substring(0, [Math]::Min(139, $desc.Length)); target_url = $env:BUILD_URL } | ConvertTo-Json
    Invoke-RestMethod -Method Post "$api/statuses/$sha" -Headers $h -Body $body | Out-Null
}
Set-Status 'pending' 'Comprobando manifiestos'
try {
    git fetch -q --tags origin "+refs/heads/$($env:CHANGE_TARGET):refs/remotes/origin/$($env:CHANGE_TARGET)"
    $src = '.'
    if ($env:MODULES_REPO) { if (Test-Path _modulos) { Remove-Item -Recurse -Force _modulos }; git clone -q $env:MODULES_REPO _modulos; $src = '_modulos' }
    $out = & pwsh -NoProfile -File ./.github/scripts/Test-ModuleLocks.ps1 -SourceRepo $src -Base "origin/$env:CHANGE_TARGET"
    $code = $LASTEXITCODE
    $out
} catch { $code = 2; $out = @("Error: $_") }
$summary = ($out | Where-Object { $_ -like 'Manifiestos revisados*' } | Select-Object -Last 1) ?? ($out | Select-Object -Last 1)
Set-Status ($(if ($code -eq 0) { 'success' } else { 'failure' })) "$summary"
exit $code
