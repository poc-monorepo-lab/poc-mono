# Lleva una corrección hecha en la COPIA de un módulo dentro de un step al módulo original (monorepo único, modelo A).
# Pensado para mantenimiento (push directo). Hace dos commits locales; el push y los tags quedan para el usuario/CI.
#   1. Parche = diferencias entre la versión que tenía el step (lock.tree) y la copia editada.
#   2. Se aplica con fusión a 3 bandas sobre MODULOS/<M> actual (no pisa versiones posteriores del módulo).
#   3. Sube la versión del módulo (MODULOS/.versions/<M>.txt) → commit 1.
#   4. Actualiza el step a esa versión (lock + copia completa desde commit 1) → commit 2.
param(
    [string]$Repo = '.',
    [Parameter(Mandatory)][string]$Step,
    [Parameter(Mandatory)][string]$Module,
    [ValidateSet('patch', 'minor', 'major')][string]$Bump = 'patch',
    [string]$Message = 'corrección desde step'
)
$ErrorActionPreference = 'Stop'
function G { $rest = @($args | Select-Object -Skip 1); $o = & git -C $args[0] @rest; if ($LASTEXITCODE) { throw "git $rest" }; $o }
$Repo = (Resolve-Path $Repo).Path

$lockFile = Get-ChildItem (Join-Path $Repo 'AREAS') -Recurse -Filter modules.lock.json | Where-Object { $_.Directory.Name -eq $Step } | Select-Object -First 1
if (-not $lockFile) { throw "No encuentro el step $Step" }
$stepRel = [IO.Path]::GetRelativePath($Repo, $lockFile.Directory.FullName) -replace '\\', '/'
$lock = Get-Content $lockFile.FullName -Raw | ConvertFrom-Json
$e = $lock.modules | Where-Object name -eq $Module
if (-not $e) { throw "$Step no usa $Module" }
$copyRel = "$stepRel/$($e.target)"; $modRel = "MODULOS/$Module"

# Árbol de la copia editada (sin tocar el índice real)
$tmpIdx = Join-Path ([IO.Path]::GetTempPath()) "idx-$([guid]::NewGuid())"
$env:GIT_INDEX_FILE = $tmpIdx
try { G $Repo read-tree --empty | Out-Null; G $Repo add -f -- $copyRel | Out-Null; $copyTree = G $Repo write-tree --prefix="$copyRel/" }
finally { Remove-Item Env:GIT_INDEX_FILE; Remove-Item $tmpIdx -ErrorAction SilentlyContinue }
if ($copyTree -eq $e.tree) { "La copia de $Module en $Step no tiene cambios respecto a v$($e.version)"; exit 0 }

# Parche base(v del step) → copia editada, aplicado con 3 bandas sobre MODULOS/<M>
$patch = Join-Path ([IO.Path]::GetTempPath()) "fix-$([guid]::NewGuid()).patch"
& git -C $Repo diff --binary --full-index --src-prefix=a/$modRel/ --dst-prefix=b/$modRel/ "--output=$patch" $e.tree $copyTree
& git -C $Repo apply --3way --index $patch
$ok = $LASTEXITCODE -eq 0; Remove-Item $patch
if (-not $ok) {
    & git -C $Repo reset -q -- $modRel; & git -C $Repo checkout -q HEAD -- $modRel   # dejar el repo como estaba
    throw "Conflicto al llevar el cambio a $modRel (el módulo cambió en lo mismo desde v$($e.version)). Resolver a mano." }

# Nueva versión del módulo
$vf = Join-Path $Repo "MODULOS/.versions/$Module.txt"
$cur = if (Test-Path $vf) { (Get-Content $vf -Raw).Trim() } else {
    (G $Repo tag -l "$Module/v*" | ForEach-Object { [version]($_ -replace '^.*/v', '') } | Sort-Object | Select-Object -Last 1).ToString() }
$v = [version]$cur
$new = switch ($Bump) { 'major' { "$($v.Major + 1).0.0" } 'minor' { "$($v.Major).$($v.Minor + 1).0" } default { "$($v.Major).$($v.Minor).$($v.Build + 1)" } }
New-Item -ItemType Directory -Force (Split-Path $vf) | Out-Null; Set-Content $vf $new -NoNewline
G $Repo add -- "MODULOS/.versions/$Module.txt" | Out-Null
G $Repo commit -q -m "$Module v${new}: $Message (desde $Step)" | Out-Null
$c1 = G $Repo rev-parse HEAD

# El step pasa a la nueva versión (copia completa desde commit 1: incluye también versiones intermedias del módulo)
$e.version = $new; $e.commit = $c1; $e.tree = G $Repo rev-parse "${c1}:$modRel"
$lock | ConvertTo-Json -Depth 5 | Set-Content $lockFile.FullName
$dest = Join-Path $Repo $copyRel; Remove-Item -Recurse -Force $dest; New-Item -ItemType Directory $dest | Out-Null
$tar = Join-Path ([IO.Path]::GetTempPath()) "m-$([guid]::NewGuid()).tar"
G $Repo archive --format=tar "--output=$tar" "${c1}:$modRel" | Out-Null; tar -xf $tar -C $dest; Remove-Item $tar
G $Repo add -A -- $stepRel | Out-Null
G $Repo commit -q -m "${Step}: actualiza $Module a v$new" | Out-Null
"$Module $cur → $new (commit $($c1.Substring(0,8))) · $Step actualizado. Falta: push (CI crea el tag $Module/v$new)."
exit 0
