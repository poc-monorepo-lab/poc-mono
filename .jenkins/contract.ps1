# Jenkins: check de contrato de argumentos de los XAML de módulo (P29/E10) → estado `jenkins/contrato` en GitHub.
# Variables: CHANGE_ID, CHANGE_TARGET, GIT_URL, BUILD_URL (Jenkins) · GH_TOKEN (App)
$ErrorActionPreference = 'Stop'
$repoFull = ($env:GIT_URL -replace '^https://github.com/', '') -replace '\.git$', ''
$api = "https://api.github.com/repos/$repoFull"
$h = @{ Authorization = "Bearer $env:GH_TOKEN"; Accept = 'application/vnd.github+json' }
$sha = (Invoke-RestMethod "$api/pulls/$env:CHANGE_ID" -Headers $h).head.sha
function Set-Status([string]$state, [string]$desc) {
    $body = @{ state = $state; context = 'jenkins/contrato'; description = $desc.Substring(0, [Math]::Min(139, $desc.Length)); target_url = $env:BUILD_URL } | ConvertTo-Json
    Invoke-RestMethod -Method Post "$api/statuses/$sha" -Headers $h -Body $body | Out-Null
}
Set-Status 'pending' 'Comprobando contrato de módulos'
try {
    git fetch -q origin "+refs/heads/$($env:CHANGE_TARGET):refs/remotes/origin/$($env:CHANGE_TARGET)"
    $out = @(& pwsh -NoProfile -File ./.github/scripts/Test-ModuleContract.ps1 -Base "origin/$env:CHANGE_TARGET")
    $code = $LASTEXITCODE
    $out2 = @(& pwsh -NoProfile -File ./.github/scripts/Test-StepCalls.ps1 -Base "origin/$env:CHANGE_TARGET")   # D015
    if ($LASTEXITCODE) { $code = 1 }
    $out += $out2
    $out
} catch { $code = 2; $out = @("Error: $_") }
$summary = (@($out | Where-Object { $_ -match '^[✓✗] (contrato|llamadas)' }) -join ' · ')
if (-not $summary) { $summary = "$($out | Select-Object -Last 1)" }
Set-Status ($(if ($code -eq 0) { 'success' } else { 'failure' })) "$summary"
exit $code
