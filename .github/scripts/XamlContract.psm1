# Contrato de argumentos de los XAML de módulo (P29 / E10).
# - Get-XamlContract: argumentos declarados (<x:Members>) de un XAML.
# - Get-XamlInvocations: llamadas InvokeWorkflowFile de un XAML y argumentos que pasa.
# - Compare-ModuleContract: cambios de contrato de un módulo entre dos revisiones git.
# - Test-StepContract: ¿un step puede pasar a la versión nueva sin tocar sus XAML?
# Los tipos se normalizan resolviendo el prefijo XML a su namespace (sd:DataTable ≡ sd1:DataTable).
$script:XamlNs = 'http://schemas.microsoft.com/winfx/2006/xaml'

function Read-Xml([string]$Text) { [xml]($Text.TrimStart([char]0xFEFF)) }

function Resolve-XamlType($Node, [string]$Type) {
    $Type -replace '([A-Za-z_]\w*):([A-Za-z_][\w.]*)', {
        $ns = $Node.GetNamespaceOfPrefix($_.Groups[1].Value)
        if ($ns) { "{$ns}$($_.Groups[2].Value)" } else { $_.Value }
    }
}

function Get-XamlContract([string]$Text) {
    $root = (Read-Xml $Text).DocumentElement
    $cls = $root.GetAttribute('Class', $script:XamlNs)
    $c = [ordered]@{}
    $members = @($root.ChildNodes | Where-Object { $_.LocalName -eq 'Members' -and $_.NamespaceURI -eq $script:XamlNs })
    foreach ($p in @($members.ChildNodes | Where-Object { $_.LocalName -eq 'Property' })) {
        $n = $p.GetAttribute('Name'); $t = $p.GetAttribute('Type')
        if ($t -match '^(In|Out|InOut)Argument\((.*)\)$') { $dir = $Matches[1]; $type = $Matches[2] } else { $dir = 'Prop'; $type = $t }
        $c[$n] = [pscustomobject]@{
            dir      = $dir
            type     = Resolve-XamlType $p $type
            required = $p.SelectNodes(".//*[local-name()='RequiredArgumentAttribute']").Count -gt 0
            default  = @($root.Attributes | Where-Object { $_.LocalName -eq "$cls.$n" }).Count -gt 0
        }
    }
    $c
}

function Get-XamlInvocations([string]$Text) {
    $doc = Read-Xml $Text
    foreach ($i in $doc.SelectNodes("//*[local-name()='InvokeWorkflowFile']")) {
        $f = $i.GetAttribute('WorkflowFileName')
        $a = @{}
        foreach ($e in $i.SelectNodes("*[local-name()='InvokeWorkflowFile.Arguments']/*")) {
            $a[$e.GetAttribute('Key', $script:XamlNs)] = [pscustomobject]@{ dir = $e.LocalName -replace 'Argument$'; type = Resolve-XamlType $e $e.GetAttribute('TypeArguments', $script:XamlNs) }
        }
        [pscustomobject]@{
            file    = ($f -replace '\\', '/')
            dynamic = $f -match '^\s*\[' -or $f -notmatch '\.xaml$'
            display = $i.GetAttribute('DisplayName')
            args    = $a
        }
    }
}

function Format-XamlType([string]$T) { $T -replace '{http://schemas.microsoft.com/winfx/2006/xaml}', 'x:' -replace '{clr-namespace:([^;}]*)[^}]*}', '$1.' }

function Compare-XamlContract($Old, $New) {
    # Devuelve los cambios de un XAML: kind, arg, breaking, detail.
    foreach ($n in $Old.Keys) {
        $o = $Old[$n]; $w = $New[$n]
        if (-not $w) { [pscustomobject]@{ arg = $n; kind = 'quitado'; breaking = $true; detail = "$($o.dir) $(Format-XamlType $o.type)" }; continue }
        if ($o.dir -ne $w.dir) { [pscustomobject]@{ arg = $n; kind = 'dirección'; breaking = $true; detail = "$($o.dir) → $($w.dir)" } }
        elseif ($o.type -ne $w.type) { [pscustomobject]@{ arg = $n; kind = 'tipo'; breaking = $true; detail = "$(Format-XamlType $o.type) → $(Format-XamlType $w.type)" } }
        elseif ($w.required -and -not $o.required -and -not $w.default) { [pscustomobject]@{ arg = $n; kind = 'pasa a obligatorio'; breaking = $true; detail = '' } }
    }
    foreach ($n in $New.Keys | Where-Object { -not $Old.Contains($_) }) {
        $w = $New[$n]
        $req = $w.dir -ne 'Out' -and $w.required -and -not $w.default
        [pscustomobject]@{ arg = $n; kind = $(if ($req) { 'nuevo obligatorio' } else { 'nuevo opcional' }); breaking = $req; detail = "$($w.dir) $(Format-XamlType $w.type)" }
    }
}

function Get-GitText($Repo, $Spec) { (& git -C $Repo show $Spec) -join "`n" }

function Get-ModuleContract($Repo, $Rev, $Path) {
    $r = @{}
    foreach ($f in @(& git -C $Repo ls-tree -r --name-only $Rev -- "$Path/" | Where-Object { $_ -like '*.xaml' })) {
        $r[$f.Substring($Path.Length + 1)] = Get-XamlContract (Get-GitText $Repo "${Rev}:$f")
    }
    $r
}

function Compare-ModuleContract($Repo, $OldRev, $NewRev, $Path) {
    # Cambios del módulo entre dos revisiones (tags o commits). file = ruta relativa al módulo.
    $old = Get-ModuleContract $Repo $OldRev $Path; $new = Get-ModuleContract $Repo $NewRev $Path
    foreach ($f in $old.Keys) {
        if (-not $new.ContainsKey($f)) { [pscustomobject]@{ file = $f; arg = '*'; kind = 'xaml quitado'; breaking = $true; detail = '' }; continue }
        foreach ($c in @(Compare-XamlContract $old[$f] $new[$f])) { $c | Add-Member file $f -PassThru }
    }
}

function Test-StepContract($StepDir, $Target, $Changes) {
    # Problemas que impiden actualizar el step: llamadas del step (fuera de la copia del módulo) a XAML del módulo con cambios incompatibles.
    $Target = $Target -replace '\\', '/'
    $brk = @($Changes | Where-Object breaking)
    if (-not $brk.Count) { return @() }   # sin cambios incompatibles, nada puede romper (ni las llamadas dinámicas)
    $tdir = [IO.Path]::GetFullPath((Join-Path $StepDir $Target)).TrimEnd('\', '/') + [IO.Path]::DirectorySeparatorChar
    $problems = foreach ($xf in Get-ChildItem $StepDir -Recurse -Filter *.xaml | Where-Object { -not $_.FullName.StartsWith($tdir, [StringComparison]::OrdinalIgnoreCase) }) {
        $rel = [IO.Path]::GetRelativePath($StepDir, $xf.FullName) -replace '\\', '/'
        foreach ($inv in @(Get-XamlInvocations (Get-Content $xf.FullName -Raw))) {
            if ($inv.dynamic) { "${rel}: llamada con ruta dinámica '$($inv.file)' → no analizable"; continue }
            if (-not $inv.file.StartsWith("$Target/", [StringComparison]::OrdinalIgnoreCase)) { continue }
            $f = $inv.file.Substring($Target.Length + 1)
            foreach ($c in $brk | Where-Object { $_.file -eq $f }) {
                $hit = switch ($c.kind) {
                    'xaml quitado' { $true }
                    'nuevo obligatorio' { -not $inv.args.ContainsKey($c.arg) }
                    'pasa a obligatorio' { -not $inv.args.ContainsKey($c.arg) }
                    default { $inv.args.ContainsKey($c.arg) }   # quitado, tipo, dirección: solo rompe si el step lo pasa
                }
                if ($hit) { "$rel → ${f}: $($c.arg) $($c.kind) $($c.detail)".TrimEnd() }
            }
        }
    }
    @($problems)
}

Export-ModuleMember -Function Get-XamlContract, Get-XamlInvocations, Compare-XamlContract, Compare-ModuleContract, Test-StepContract
