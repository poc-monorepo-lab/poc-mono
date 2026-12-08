# Check de llamadas de los steps tocados (E10b / D015): cada InvokeWorkflowFile de los XAML propios del step se valida
# contra el contrato del XAML invocado (copia de módulo o XAML del step): argumento existe, dirección, tipo, obligatorios.
# Solo bloquea errores NUEVOS respecto a Base (lo que ya estaba roto se informa como aviso). Mismo script en cliente y CI.
param([string]$Repo = '.', [Parameter(Mandatory)][string]$Base, [string]$Rev = 'HEAD', [string]$Report = '')   # -Report: fragmento markdown para el comentario del PR
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'XamlContract.psm1') -Force
function G { $rest = @($args | Select-Object -Skip 1); $o = & git -C $args[0] @rest; if ($LASTEXITCODE) { throw "git $rest" }; $o }

$mb = G $Repo merge-base $Base $Rev
$steps = @(G $Repo diff --name-only $mb $Rev | Where-Object { $_ -match '^((PROCESOS|AREAS)/[^/]+/[^/]+/[^/]+)/' } | ForEach-Object { $Matches[1] } | Sort-Object -Unique)
$tmp = Join-Path ([IO.Path]::GetTempPath()) "calls-$([guid]::NewGuid())"
$errs = 0; $warns = 0; $bad = 0
$rows = [System.Collections.Generic.List[object]]::new()
try {
    foreach ($s in $steps) {
        $dir = Join-Path $Repo $s
        if (-not (Test-Path $dir)) { continue }
        $now = @(Test-StepCalls $dir)
        $before = @()
        if (& git -C $Repo ls-tree $mb -- $s) {
            $bd = Join-Path $tmp ($s -replace '/', '_'); New-Item -ItemType Directory -Force $bd | Out-Null
            $tar = "$bd.tar"; G $Repo archive --format=tar "--output=$tar" "${mb}:$s" | Out-Null; tar -xf $tar -C $bd; if ($LASTEXITCODE) { throw 'tar' }
            $before = @(Test-StepCalls $bd | Where-Object level -eq 'error' | ForEach-Object msg)
        }
        $stepErr = 0
        foreach ($f in $now) {
            $kind = if ($f.level -eq 'error' -and $before -notcontains $f.msg) { 'error' } elseif ($f.level -eq 'error') { 'previo' } else { 'aviso' }
            $rows.Add([pscustomobject]@{ kind = $kind; step = (Split-Path $s -Leaf); msg = $f.msg })
            switch ($kind) {
                'error' { "::error::$(Split-Path $s -Leaf): $($f.msg)"; $errs++; $stepErr++ }
                'previo' { "  ⚠ $(Split-Path $s -Leaf): $($f.msg) (ya estaba en master)"; $warns++ }
                default { "  ⚠ $(Split-Path $s -Leaf): $($f.msg)"; $warns++ }
            }
        }
        if ($stepErr) { $bad++ }
    }
} finally { if (Test-Path $tmp) { Remove-Item -Recurse -Force $tmp } }
if ($Report -and $rows.Count) {
    function Row($x) {
        $at, $why = if ($x.msg -match '^(.*?): (.*)$') { $Matches[1], $Matches[2] } else { '', $x.msg }
        $bt = [char]96; $loc = (@($at -split ' → ' | Where-Object { $_ } | ForEach-Object { $bt + $_ + $bt })) -join ' → '
        '| ' + $bt + $x.step + $bt + ' | ' + $loc + ' | ' + $why + ' |'
    }
    $md = @()
    $e = @($rows | Where-Object kind -eq 'error')
    if ($e.Count) { $md += '#### ❌ Llamadas a XAML que no cuadran (bloquean el merge)', '', '| Step | Llamada | Problema |', '|---|---|---|'; $md += $e | ForEach-Object { Row $_ }; $md += '' }
    $wn = @($rows | Where-Object kind -ne 'error')
    if ($wn.Count) { $md += "<details><summary>⚠️ Avisos (no bloquean): $($wn.Count)</summary>", '', '| Step | Llamada | Aviso |', '|---|---|---|'; $md += $wn | ForEach-Object { $r = Row $_; if ($_.kind -eq 'previo') { $r -replace ' \|$', ' _(ya estaba en master)_ |' } else { $r } }; $md += '', '</details>', '' }
    $md -join "`n" | Set-Content $Report
}
if ($errs) { "✗ llamadas: $errs error(es) nuevo(s) en $bad step(s)"; exit 1 }
"✓ llamadas: $($steps.Count) step(s) revisado(s), $warns aviso(s)"
exit 0
