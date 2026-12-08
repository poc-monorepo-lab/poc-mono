# Jenkins: check de contrato (P29/E10) y de llamadas de los steps (D015) → estado `jenkins/contrato` en GitHub
# + comentario único en el PR con el detalle (se actualiza en cada ejecución; al quedar limpio se marca como resuelto).
# Variables: CHANGE_ID, CHANGE_TARGET, GIT_URL, BUILD_URL (Jenkins) · GH_TOKEN (App)
$ErrorActionPreference = 'Stop'
$repoFull = ($env:GIT_URL -replace '^https://github.com/', '') -replace '\.git$', ''
$api = "https://api.github.com/repos/$repoFull"
$h = @{ Authorization = "Bearer $env:GH_TOKEN"; Accept = 'application/vnd.github+json' }
$pr = Invoke-RestMethod "$api/pulls/$env:CHANGE_ID" -Headers $h
$sha = $pr.head.sha
function Set-Status([string]$state, [string]$desc) {
    $body = @{ state = $state; context = 'jenkins/contrato'; description = $desc.Substring(0, [Math]::Min(139, $desc.Length)); target_url = $env:BUILD_URL } | ConvertTo-Json
    Invoke-RestMethod -Method Post "$api/statuses/$sha" -Headers $h -Body $body | Out-Null
}
function Set-Comment([string]$md) {
    # Un solo comentario por PR, localizado por la marca. Sin $md y sin comentario previo → no hace nada.
    $mark = '<!-- jenkins/contrato -->'
    $prev = @(Invoke-RestMethod "$api/issues/$env:CHANGE_ID/comments?per_page=100" -Headers $h) | ForEach-Object { $_ } | Where-Object { $_.body -like "$mark*" } | Select-Object -First 1
    if (-not $md) {
        if (-not $prev) { return }
        $md = "### ✅ jenkins/contrato: resuelto`n`nTodo cuadra en ``$($sha.Substring(0,7))``. [Build]($env:BUILD_URL)"
    }
    $body = @{ body = "$mark`n$md" } | ConvertTo-Json
    if ($prev) { Invoke-RestMethod -Method Patch "$api/issues/comments/$($prev.id)" -Headers $h -Body $body | Out-Null }
    else { Invoke-RestMethod -Method Post "$api/issues/$env:CHANGE_ID/comments" -Headers $h -Body $body | Out-Null }
}
Set-Status 'pending' 'Comprobando contrato de módulos y llamadas'
$r1 = [IO.Path]::GetTempFileName(); $r2 = [IO.Path]::GetTempFileName()
try {
    git fetch -q origin "+refs/heads/$($env:CHANGE_TARGET):refs/remotes/origin/$($env:CHANGE_TARGET)"
    $out = @(& pwsh -NoProfile -File ./.github/scripts/Test-ModuleContract.ps1 -Base "origin/$env:CHANGE_TARGET" -Report $r1)
    $code = $LASTEXITCODE
    $out2 = @(& pwsh -NoProfile -File ./.github/scripts/Test-StepCalls.ps1 -Base "origin/$env:CHANGE_TARGET" -Report $r2)   # D015
    if ($LASTEXITCODE) { $code = 1 }
    $out += $out2
    $out
} catch { $code = 2; $out = @("Error: $_") }
$summary = (@($out | Where-Object { $_ -match '^[✓✗] (contrato|llamadas)' }) -join ' · ')
if (-not $summary) { $summary = "$($out | Select-Object -Last 1)" }
$detail = ((Get-Content $r1, $r2 -Raw -ErrorAction SilentlyContinue) -join "`n").Trim()
$md = ''
if ($detail) {
    $head = if ($code) { '### ❌ jenkins/contrato: no se puede integrar' } else { '### ⚠️ jenkins/contrato: correcto, con avisos' }
    $fix = if ($code) { "`n**Cómo arreglarlo:** corrige las llamadas en Studio (o la versión del módulo) y sube de nuevo; este comentario se actualiza solo." } else { '' }
    $md = "$head`n`n$detail`n$fix`n`n<sub>Commit ``$($sha.Substring(0,7))`` · [Build de Jenkins]($env:BUILD_URL)</sub>"
}
try { Set-Comment $md } catch { "Aviso: no se pudo escribir el comentario: $_" }
Set-Status ($(if ($code -eq 0) { 'success' } else { 'failure' })) "$summary"
Remove-Item $r1, $r2 -ErrorAction SilentlyContinue
exit $code
