# Check de PR (P29/E10): por cada módulo cambiado entre Base y Rev, compara el contrato de argumentos de sus XAML.
# Cambio incompatible (argumento quitado, tipo/dirección cambiados, nuevo obligatorio, XAML quitado) → exige subir versión MAYOR
# en MODULOS/.versions/<M>.txt; si no, falla. Compatibles (nuevo opcional) → solo informa.
param([string]$Repo = '.', [Parameter(Mandatory)][string]$Base, [string]$Rev = 'HEAD', [string]$Report = '')   # -Report: fragmento markdown para el comentario del PR
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'XamlContract.psm1') -Force
function G { $rest = @($args | Select-Object -Skip 1); $o = & git -C $args[0] @rest; if ($LASTEXITCODE) { throw "git $rest" }; $o }
function Major($rev, $m) { $v = & git -C $Repo show "${rev}:MODULOS/.versions/$m.txt" 2>$null; if ($LASTEXITCODE) { return $null }; [int](("$v".Trim()) -split '\.')[0] }

$mods = @(G $Repo diff --name-only $Base $Rev -- 'MODULOS/' | Where-Object { $_ -notlike 'MODULOS/.versions/*' } | ForEach-Object { ($_ -split '/')[1] } | Sort-Object -Unique)
$errors = 0
$md = @()
function Tbl($list) { '| XAML | Argumento | Cambio |', '|---|---|---|'; $list | ForEach-Object { "| ``$($_.file)`` | ``$($_.arg)`` | $($_.kind) $($_.detail) |" } }
foreach ($m in $mods) {
    $p = "MODULOS/$m"
    if (-not (& git -C $Repo ls-tree $Base -- $p)) { "  ${m}: módulo nuevo (sin contrato previo)"; continue }
    $ch = @(Compare-ModuleContract $Repo $Base $Rev $p)
    $brk = @($ch | Where-Object breaking)
    foreach ($c in $ch) { "  {0} {1}/{2}: {3} {4} {5}" -f $(if ($c.breaking) { '✗' } else { '·' }), $m, $c.file, $c.arg, $c.kind, $c.detail }
    $mb = Major $Base $m; $mr = Major $Rev $m
    if ($brk.Count -and -not ($mr -gt $mb)) {
        $errors++
        "::error::$m rompe el contrato ($($brk.Count) cambio(s) incompatible(s)) sin subir versión mayor (v$mb.x → v$mr.x)"
        $md += "#### ❌ ``$m`` rompe el contrato sin subir versión mayor", '', "Versión propuesta v$mr.x; con cambios incompatibles debe ser **v$($mb + 1).0.0** (``MODULOS/.versions/$m.txt``). Los steps que usen lo cambiado no se actualizarán en el bump.", ''
        $md += Tbl $brk; $md += ''
    }
    elseif ($brk.Count) {
        "  $m`: incompatible con versión mayor nueva (v$mr) → el bump solo actualizará los steps compatibles"
        $md += "<details><summary>ℹ️ ``$m`` v$mr.x: cambio incompatible con versión mayor (correcto). El bump solo actualizará los steps compatibles</summary>", ''; $md += Tbl $brk; $md += '', '</details>', ''
    }
    else { "  $m`: contrato compatible ($($ch.Count) cambio(s) compatibles)" }
}
if ($Report -and $md.Count) { $md -join "`n" | Set-Content $Report }
if ($errors) { "✗ contrato: $errors módulo(s) con cambios incompatibles sin versión mayor"; exit 1 }
"✓ contrato: $($mods.Count) módulo(s) revisado(s)"
exit 0
