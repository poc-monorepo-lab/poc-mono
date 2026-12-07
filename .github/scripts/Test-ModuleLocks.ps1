# Verifica los modules.lock.json de los steps (se ejecuta en CI y en local). Autónomo: sin dependencias.
# Por cada entrada del manifiesto:
#   1. el tag <M>/v<versión> existe en el repo de módulos y apunta al commit declarado
#   2. el árbol del módulo en ese tag coincide con el declarado
#   3. la copia en el step es idéntica (mismo hash de árbol)
# Y además: toda carpeta bajo Modules/ (o Utilities/) del step está declarada en el manifiesto.
# -Base <rev>: solo revisa los steps con cambios respecto a <rev> (PR). Sin -Base: todos.
param(
    [string]$Repo = '.',            # repo de procesos
    [string]$SourceRepo = '.',      # repo de módulos (el mismo si es monorepo único); con tags
    [string]$Base,
    [string]$Rev = 'HEAD'
)
$ErrorActionPreference = 'Stop'
# Sin parámetros declarados a propósito: PowerShell enlazaría opciones de git (-r, -q…) a ellos.
function G { $rest = @($args | Select-Object -Skip 1); $o = & git -C $args[0] @rest 2>$null; if ($LASTEXITCODE) { $null } else { $o } }
$gha = [bool]$env:GITHUB_ACTIONS
$errors = [System.Collections.Generic.List[string]]::new()
function Fail([string]$file, [string]$msg) {
    $errors.Add("$file :: $msg")
    if ($gha) { Write-Output "::error file=$file::$msg" }
}

$locks = @(G $Repo ls-tree -r --name-only $Rev | Where-Object { $_ -like '*/modules.lock.json' })
if ($Base) {
    $changed = @(G $Repo diff --name-only "$Base...$Rev")
    $locks = @($locks | Where-Object { $step = (Split-Path $_ -Parent) -replace '\\', '/'; $changed | Where-Object { $_.StartsWith("$step/") } })
}

foreach ($l in $locks) {
    $step = (Split-Path $l -Parent) -replace '\\', '/'
    try { $lock = (G $Repo show "${Rev}:$l") -join "`n" | ConvertFrom-Json } catch { Fail $l 'manifiesto ilegible'; continue }
    foreach ($e in $lock.modules) {
        $tag = "$($e.name)/v$($e.version)"
        $tagCommit = G $SourceRepo rev-parse --verify -q "$tag^{commit}"
        if (-not $tagCommit) { Fail $l "$($e.name): no existe el tag $tag en el repo de módulos"; continue }
        if ($tagCommit -ne $e.commit) { Fail $l "$($e.name): el commit declarado no es el del tag $tag" }
        $tagTree = G $SourceRepo rev-parse "${tag}:$($e.path)"
        if ($tagTree -ne $e.tree) { Fail $l "$($e.name): la huella (tree) declarada no corresponde a $tag" }
        $copy = G $Repo rev-parse "${Rev}:$step/$($e.target)"
        if ($copy -ne $tagTree) { Fail "$step/$($e.target)" "$($e.name): la copia del step no es idéntica a $tag (¿editada a mano o sin sincronizar?)" }
    }
    # Copias no declaradas (incluye módulos sueltos en Modules/)
    $declared = @($lock.modules.target)
    foreach ($entry in @(G $Repo ls-tree --name-only "${Rev}:$step/Modules" | Where-Object { $_ })) {
        if ($declared -notcontains "Modules/$entry") { Fail "$step/Modules/$entry" 'contenido en Modules/ no declarado en modules.lock.json' }
    }
}

"Manifiestos revisados: $($locks.Count) · errores: $($errors.Count)"
if ($errors.Count) { if (-not $gha) { $errors | ForEach-Object { "  ✗ $_" } }; exit 1 }
exit 0   # explícito: si no, pwsh devuelve el $LASTEXITCODE del último git (p. ej. ls-tree de un Modules/ inexistente)
