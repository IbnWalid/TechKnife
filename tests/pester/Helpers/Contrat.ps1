# Contrôle statique du contrat des modules de correction (CONTRIBUTING.md, docs/decisions.md DEC-021).

function Get-TKContratAnomalie {
    <#
    .SYNOPSIS
        Écarts d'un module de correction par rapport au contrat, trouvés en lisant son code.
    .OUTPUTS
        Une phrase par anomalie ; rien si le module est conforme.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Path
    )

    $erreurs = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($Path, [ref] $null, [ref] $erreurs)
    if ($erreurs) {
        return "erreur de syntaxe : $($erreurs[0].Message)"
    }
    $id = [System.IO.Path]::GetFileNameWithoutExtension($Path)
    $nom = $id -replace '^[A-Za-z]+-TK', ''
    $types = @{
        Commande = [System.Management.Automation.Language.CommandAst]
        Fonction = [System.Management.Automation.Language.FunctionDefinitionAst]
        Membre   = [System.Management.Automation.Language.InvokeMemberExpressionAst]
        Texte    = [System.Management.Automation.Language.StringConstantExpressionAst]
    }
    $chercher = {
        param($Type)
        $attendu = $Type
        @($ast.FindAll({ param($n) $n -is $attendu }.GetNewClosure(), $true))
    }

    # Commandes interdites : suppression directe, texte exécuté, arrêt ou redémarrage.
    $interdites = @('Remove-Item', 'rm', 'del', 'erase', 'rd', 'ri', 'rmdir', 'Invoke-Expression', 'iex',
        'Restart-Computer', 'Stop-Computer', 'shutdown', 'shutdown.exe', 'cmd', 'cmd.exe', 'Start-Process',
        'powershell', 'powershell.exe', 'pwsh', 'pwsh.exe', 'Set-ExecutionPolicy', 'Clear-EventLog', 'wevtutil',
        'wevtutil.exe', 'Clear-Content', 'Register-ScheduledTask')
    foreach ($c in (& $chercher $types.Commande)) {
        $commande = $c.GetCommandName()
        if (-not $commande) {
            "ligne $($c.Extent.StartLineNumber) : commande construite à l'exécution ($($c.Extent.Text))"
        }
        elseif ($interdites -contains $commande) {
            "ligne $($c.Extent.StartLineNumber) : commande interdite $commande"
        }
    }
    foreach ($m in (& $chercher $types.Membre)) {
        if (@('Delete', 'Kill', 'InvokeScript', 'Create') -contains [string] $m.Member -and $m.Static) {
            "ligne $($m.Extent.StartLineNumber) : appel interdit $($m.Extent.Text)"
        }
    }
    foreach ($t in (& $chercher $types.Texte)) {
        if ($t.Value -match '^[/-](logoff|boot|r|reboot)$') {
            "ligne $($t.Extent.StartLineNumber) : déconnexion ou redémarrage automatique ($($t.Value))"
        }
    }

    $fonctions = @(& $chercher $types.Fonction | ForEach-Object { $_.Name })
    foreach ($attendue in @("Get-TK${nom}Plan", "Invoke-TK$nom")) {
        if ($fonctions -notcontains $attendue) {
            "fonction $attendue absente"
        }
    }
    $appels = @(& $chercher $types.Commande | ForEach-Object { $_.GetCommandName() })
    if ($appels -notcontains 'Invoke-TKRemediation') {
        'le plan ne passe pas par Invoke-TKRemediation'
    }
    $parametres = @()
    if ($ast.ParamBlock) {
        $parametres = @($ast.ParamBlock.Parameters | ForEach-Object { $_.Name.VariablePath.UserPath })
    }
    foreach ($p in @('DryRun', 'Force', 'Report')) {
        if ($parametres -notcontains $p) {
            "paramètre -$p absent"
        }
    }
    $aide = $ast.GetHelpContent()
    if (-not $aide -or -not $aide.Synopsis -or -not $aide.Description -or $aide.Examples.Count -eq 0) {
        'aide incomplète (.SYNOPSIS, .DESCRIPTION et .EXAMPLE attendus)'
    }
    if ($ast.Extent.Text -notmatch "InvocationName -ne '\.'") {
        'point d''entrée non protégé'
    }
}
