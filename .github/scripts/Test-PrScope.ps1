# Comprueba el alcance de un PR en el monorepo: convención de rama + qué steps/procesos toca.
#   Rama esperada:  <tipo>/<PROCESO o STEP>   tipo ∈ dev, fix, mant   (nombre exacto → una sola rama por step; lo refuerza el ruleset poc-nombres-rama)
#                   bump/… y bump-jenkins/… (bots) quedan exentos del límite de steps.
#   -Scope Step     → el PR solo puede tocar 1 step (el de la rama si la rama nombra un step)
#   -Scope Process  → puede tocar varios steps, pero de 1 solo proceso (el de la rama)
#   Ficheros fuera de AREAS/ (MODULOS/, .github/, .jenkins/…) → error salvo -AllowOutside.
param(
    [Parameter(Mandatory)][string]$Branch,
    [string]$Repo = '.',
    [string]$Base = 'origin/master',
    [string]$Rev = 'HEAD',
    [ValidateSet('Step', 'Process')][string]$Scope = 'Process',
    [switch]$AllowOutside
)
$ErrorActionPreference = 'Stop'
$gha = [bool]$env:GITHUB_ACTIONS
$errors = [System.Collections.Generic.List[string]]::new()
function Fail([string]$m) { $errors.Add($m); if ($gha) { Write-Output "::error::$m" } }

$stepRx = '^[A-Z0-9]{3}_\d+_\d{4}_[A-Z0-9_]+$'; $procRx = '^[A-Z0-9]{3}_\d+$'
$changed = @(& git -C $Repo diff --name-only "$Base...$Rev"); if ($LASTEXITCODE) { throw 'git diff falló' }

if ($Branch -match '^(bump|bump-jenkins)/') {
    "Rama de bot ($Branch): sin límite de steps · ficheros: $($changed.Count)"; exit 0
}
if ($Branch -notmatch '^(dev|fix|mant)/([^/]+)$') {
    Fail "Rama '$Branch' no sigue la convención <dev|fix|mant>/<PROCESO|STEP>"
    $target = $null
} else {
    $target = $Matches[2]
    if ($target -notmatch $stepRx -and $target -notmatch $procRx) { Fail "'$target' no es un nombre de proceso (AAA_101) ni de step (AAA_101_0100_X)" }
}

$steps = @{}; $outside = @()
foreach ($f in $changed) {
    $p = $f -split '/'
    if ($p[0] -eq 'AREAS' -and $p.Count -ge 5) { $steps[$p[3]] = $p[2] } else { $outside += $f }
}
$procs = @($steps.Values | Sort-Object -Unique)

if ($outside -and -not $AllowOutside) { Fail "El PR toca ficheros fuera de los steps: $(($outside | Select-Object -First 5) -join ', ')" }
if ($Scope -eq 'Step' -and $steps.Count -gt 1) { Fail "El PR toca $($steps.Count) steps (máx. 1): $($steps.Keys -join ', ')" }
if ($procs.Count -gt 1) { Fail "El PR toca $($procs.Count) procesos (máx. 1): $($procs -join ', ')" }
if ($target -match $stepRx -and $steps.Count -and -not $steps.ContainsKey($target)) { Fail "La rama es del step $target pero el PR toca: $($steps.Keys -join ', ')" }
if ($target -match $stepRx -and ($steps.Keys | Where-Object { $_ -ne $target })) { Fail "La rama es del step $target pero el PR toca también: $(($steps.Keys | Where-Object { $_ -ne $target }) -join ', ')" }
if ($target -match $procRx -and $procs.Count -and $procs -notcontains $target) { Fail "La rama es del proceso $target pero el PR toca: $($procs -join ', ')" }

"Rama: $Branch · steps: $($steps.Count) · procesos: $($procs -join ',') · fuera de steps: $($outside.Count) · errores: $($errors.Count)"
if ($errors.Count) { if (-not $gha) { $errors | ForEach-Object { "  ✗ $_" } }; exit 1 }
exit 0
