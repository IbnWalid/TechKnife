# .TOOLKIT
# Name: Impression
# Category: Diagnostic
# Level: N1
# Platform: Windows
# RequiresAdmin: false
# ModifiesSystem: false
# Description: Spouleur d'impression, travaux bloqués, imprimante par défaut, imprimantes et ports.
# .ENDTOOLKIT

<#
.SYNOPSIS
    Diagnostic des problèmes d'impression courants (lecture seule).
.DESCRIPTION
    Vérifications : service Spouleur d'impression, travaux bloqués dans les files d'attente
    (anciens ou en erreur), imprimante par défaut (présente, en ligne), liste des imprimantes
    et de leurs ports (adresse des imprimantes réseau). Aucun travail n'est supprimé et
    aucun service n'est relancé : c'est le rôle du module « Débloquer l'impression ».
.PARAMETER DryRun
    Sans effet : le module ne fait que lire.
.PARAMETER Force
    Sans effet : aucune confirmation n'est nécessaire en lecture seule.
.PARAMETER Report
    Format du rapport : Html (par défaut), Txt, Both ou None.
.EXAMPLE
    .\Get-TKPrinterDiagnostic.ps1
#>
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Force',
    Justification = 'Paramètre du contrat des modules ; sans objet en lecture seule.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'DryRun',
    Justification = 'Paramètre du contrat des modules ; sans objet en lecture seule.')]
[CmdletBinding()]
param(
    [switch] $DryRun,

    [switch] $Force,

    [ValidateSet('Html', 'Txt', 'Both', 'None')]
    [string] $Report = 'Html'
)

$script:TKRacineOutil = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
Import-Module -Name (Join-Path (Join-Path $script:TKRacineOutil 'core') 'TechKnife.Core.psm1')

# Imprimantes logicielles (fichier PDF, XPS, OneNote, fax) : pas de matériel derrière.
$script:TKImpVirtuelles = '^(PORTPROMPT:|SHRFAX:|nul:|XPSPort:|FILE:)|OneNote|Print to PDF|XPS Document Writer|^Fax$'

# --- Lectures (lecture seule, simulées dans les tests) -------------------------

function Get-TKImpSpooler {
    <# .SYNOPSIS Service Spouleur d'impression (Win32_Service). #>
    [CmdletBinding()]
    param()
    Get-CimInstance -ClassName Win32_Service -Filter "Name='Spooler'" -ErrorAction Stop
}

function Get-TKImpPrinter {
    <# .SYNOPSIS Imprimantes installées (Win32_Printer). #>
    [CmdletBinding()]
    param()
    @(Get-CimInstance -ClassName Win32_Printer -ErrorAction Stop)
}

function Get-TKImpJob {
    <# .SYNOPSIS Travaux d'impression en attente (Win32_PrintJob). #>
    [CmdletBinding()]
    param()
    @(Get-CimInstance -ClassName Win32_PrintJob -ErrorAction Stop)
}

function Get-TKImpTcpPort {
    <# .SYNOPSIS Ports d'imprimantes réseau TCP/IP (Win32_TCPIPPrinterPort). #>
    [CmdletBinding()]
    param()
    @(Get-CimInstance -ClassName Win32_TCPIPPrinterPort -ErrorAction Stop)
}

# --- Évaluations (sans accès au système) --------------------------------------

function Get-TKImpSpoolerCheck {
    <# .SYNOPSIS Service Spouleur d'impression. #>
    [CmdletBinding()]
    param(
        $Service
    )
    if ($null -eq $Service) {
        return New-TKCheck -Id 'impression-spouleur' -Category 'Spouleur' -Name 'Spouleur d''impression' -Status Critique `
            -Finding 'Le service Spouleur d''impression est introuvable.' `
            -Explanation 'Sans spouleur, aucune impression n''est possible et les imprimantes n''apparaissent plus.' `
            -Advice @('Escalader en N2 : le service a peut-être été supprimé par un outil de « nettoyage ».')
    }
    if ([string] $Service.State -eq 'Running') {
        return New-TKCheck -Id 'impression-spouleur' -Category 'Spouleur' -Name 'Spouleur d''impression' -Status OK `
            -Finding 'Le service Spouleur d''impression fonctionne.'
    }
    $constat = "Le service Spouleur d'impression est arrêté (démarrage : $($Service.StartMode), code de sortie : $($Service.ExitCode))."
    $correction = 'Repair-TKPrintSpooler'
    $conseils = @('Lancer la correction « Débloquer l''impression », qui relance le spouleur.',
        'S''il s''arrête à nouveau tout seul, un pilote d''imprimante défectueux est probable : escalader en N2.')
    if ([string] $Service.StartMode -eq 'Disabled') {
        # Désactivation peut-être volontaire : aucune correction automatique.
        $correction = ''
        $conseils = @('Demander pourquoi le service a été désactivé (certains serveurs le désactivent volontairement par sécurité).',
            'Sur un poste de travail qui doit imprimer, escalader en N2 pour le réactiver.')
    }
    return New-TKCheck -Id 'impression-spouleur' -Category 'Spouleur' -Name 'Spouleur d''impression' -Status Critique -Finding $constat -Remediation $correction `
        -Explanation 'Le spouleur reçoit les documents à imprimer et les envoie aux imprimantes. Arrêté, plus aucune impression ne part et la liste des imprimantes peut paraître vide.' `
        -Advice $conseils
}

function Get-TKImpJobCheck {
    <# .SYNOPSIS Travaux bloqués : anciens ou en erreur. #>
    [CmdletBinding()]
    param(
        [AllowEmptyCollection()]
        [object[]] $Jobs = @()
    )
    if ($Jobs.Count -eq 0) {
        return New-TKCheck -Id 'impression-travaux-bloques' -Category 'Files d''attente' -Name 'Travaux bloqués' -Status OK `
            -Finding 'Aucun travail en attente dans les files d''impression.'
    }
    $minutes = Get-TKThreshold -Name 'ImpressionTravailAncienMinutes'
    $limite = (Get-Date).AddMinutes(-$minutes)
    $donnees = @($Jobs | ForEach-Object {
            $date = $null
            if ($_.TimeSubmitted) { $date = [datetime] $_.TimeSubmitted }
            [pscustomobject]@{
                'Imprimante' = ([string] $_.Name -split ',')[0]
                'Document'   = [string] $_.Document
                'Envoyé le'  = $(if ($date) { $date.ToString('dd/MM/yyyy HH:mm') } else { 'inconnu' })
                'État'       = [string] $_.JobStatus
                'Bloqué'     = $(if (($date -and $date -lt $limite) -or [string] $_.JobStatus -match 'Error|Erreur|Offline|Paper|Papier') { 'oui' } else { 'non' })
            }
        })
    $bloques = @($donnees | Where-Object { $_.'Bloqué' -eq 'oui' })
    if ($bloques.Count -eq 0) {
        return New-TKCheck -Id 'impression-travaux-bloques' -Category 'Files d''attente' -Name 'Travaux bloqués' -Status Info `
            -Finding "$($Jobs.Count) travail(aux) en cours d'impression, aucun bloqué." -Data $donnees
    }
    $imprimantes = @($bloques | ForEach-Object { $_.Imprimante } | Select-Object -Unique)
    return New-TKCheck -Id 'impression-travaux-bloques' -Category 'Files d''attente' -Name 'Travaux bloqués' -Status Attention -Remediation 'Repair-TKPrintSpooler' `
        -Finding "$($bloques.Count) travail(aux) bloqué(s) (plus de $minutes minutes ou en erreur) sur : $($imprimantes -join ', ')." `
        -Explanation 'Un document bloqué en tête de file empêche souvent tous les suivants de s''imprimer : l''utilisateur relance l''impression, et la file s''allonge.' `
        -Advice @('Vérifier l''imprimante : allumée, papier, bourrage, message sur son écran.',
            'Avec l''accord de l''utilisateur, annuler le document bloqué depuis la file d''attente (Paramètres > Imprimantes > Ouvrir la file d''attente).',
            'Si l''annulation reste « en cours de suppression », lancer la correction « Débloquer l''impression » : elle vide toutes les files du poste.') -Data $donnees
}

function Get-TKImpDefaultCheck {
    <# .SYNOPSIS Imprimante par défaut : présente et en ligne. #>
    [CmdletBinding()]
    param(
        [AllowEmptyCollection()]
        [object[]] $Printers = @()
    )
    $defaut = @($Printers | Where-Object { $_.Default }) | Select-Object -First 1
    if ($null -eq $defaut) {
        return New-TKCheck -Id 'impression-imprimante-defaut' -Category 'Imprimantes' -Name 'Imprimante par défaut' -Status Info `
            -Finding 'Aucune imprimante par défaut n''est définie.' `
            -Advice @('Si l''utilisateur imprime souvent sur la même imprimante, la définir par défaut (Paramètres > Imprimantes et scanners).')
    }
    if ($defaut.WorkOffline) {
        return New-TKCheck -Id 'impression-imprimante-defaut' -Category 'Imprimantes' -Name 'Imprimante par défaut' -Status Attention `
            -Finding "L'imprimante par défaut « $($defaut.Name) » est hors connexion." `
            -Explanation 'Windows considère l''imprimante comme injoignable : les documents restent en file d''attente sans s''imprimer.' `
            -Advice @('Vérifier qu''elle est allumée et connectée au même réseau (ou au câble USB).',
                'Pour une imprimante réseau, vérifier son adresse dans la vérification « Imprimantes et ports » ci-dessous.',
                'Désactiver l''option « Utiliser l''imprimante hors connexion » dans sa file d''attente si elle est cochée.')
    }
    if ([string] $defaut.Name -match $script:TKImpVirtuelles -or [string] $defaut.PortName -match $script:TKImpVirtuelles) {
        return New-TKCheck -Id 'impression-imprimante-defaut' -Category 'Imprimantes' -Name 'Imprimante par défaut' -Status Info `
            -Finding "L'imprimante par défaut est une imprimante logicielle : « $($defaut.Name) »." `
            -Explanation 'Les documents imprimés sans choisir d''imprimante deviennent des fichiers (PDF, XPS) au lieu de sortir sur papier : l''utilisateur peut croire que l''impression ne marche pas.' `
            -Advice @('Avec l''utilisateur, définir par défaut l''imprimante physique qu''il utilise.')
    }
    return New-TKCheck -Id 'impression-imprimante-defaut' -Category 'Imprimantes' -Name 'Imprimante par défaut' -Status OK `
        -Finding "Imprimante par défaut : « $($defaut.Name) », en ligne."
}

function Get-TKImpListCheck {
    <# .SYNOPSIS Imprimantes installées et leurs ports, pour information. #>
    [CmdletBinding()]
    param(
        [AllowEmptyCollection()]
        [object[]] $Printers = @(),

        [AllowEmptyCollection()]
        [object[]] $TcpPorts = @()
    )
    $physiques = @($Printers | Where-Object { [string] $_.Name -notmatch $script:TKImpVirtuelles -and [string] $_.PortName -notmatch $script:TKImpVirtuelles })
    if ($physiques.Count -eq 0) {
        return New-TKCheck -Id 'impression-imprimantes-ports' -Category 'Imprimantes' -Name 'Imprimantes et ports' -Status Info `
            -Finding 'Aucune imprimante physique installée (seulement des imprimantes logicielles).'
    }
    $donnees = @($physiques | ForEach-Object {
            $port = [string] $_.PortName
            $tcp = @($TcpPorts | Where-Object { [string] $_.Name -eq $port }) | Select-Object -First 1
            $type = 'local ou USB'
            $adresse = ''
            if ($tcp) { $type = 'réseau (TCP/IP)'; $adresse = "$($tcp.HostAddress):$($tcp.PortNumber)" }
            elseif ($port -like 'WSD-*') { $type = 'réseau (WSD, détection automatique)' }
            elseif ($port -like '\\*' -or $_.Network) { $type = 'partagée par un serveur' }
            [pscustomobject]@{ 'Imprimante' = [string] $_.Name; 'Port' = $port; 'Type' = $type; 'Adresse' = $adresse; 'Hors connexion' = $(if ($_.WorkOffline) { 'oui' } else { 'non' }) }
        })
    return New-TKCheck -Id 'impression-imprimantes-ports' -Category 'Imprimantes' -Name 'Imprimantes et ports' -Status Info `
        -Finding "$($physiques.Count) imprimante(s) physique(s) : $(($donnees | ForEach-Object { "$($_.Imprimante) ($($_.Type))" }) -join ', ')." `
        -Explanation 'Une imprimante réseau en TCP/IP est jointe par son adresse : si celle-ci change (box remplacée, DHCP), l''impression échoue. Les ports WSD retrouvent l''imprimante automatiquement mais sont parfois moins stables.' `
        -Advice @('Si une imprimante réseau ne répond plus, comparer l''adresse ci-dessus avec celle affichée sur l''imprimante (menu réseau ou page de configuration).') -Data $donnees
}

# --- Définitions et point d'entrée ---------------------------------------------

function Get-TKPrinterChecks {
    <# .SYNOPSIS Définitions des vérifications du module. #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '',
        Justification = 'Renvoie la liste des vérifications du module.')]
    [CmdletBinding()]
    param()
    @(
        @{ Id = 'impression-spouleur'; Category = 'Spouleur'; Name = 'Spouleur d''impression'; Remediation = 'Repair-TKPrintSpooler'; Script = {
                Get-TKImpSpoolerCheck -Service (Get-TKImpSpooler) }
        },
        @{ Id = 'impression-travaux-bloques'; Category = 'Files d''attente'; Name = 'Travaux bloqués'; Remediation = 'Repair-TKPrintSpooler'; Script = {
                Get-TKImpJobCheck -Jobs @(Get-TKImpJob) }
        },
        @{ Id = 'impression-imprimante-defaut'; Category = 'Imprimantes'; Name = 'Imprimante par défaut'; Script = {
                Get-TKImpDefaultCheck -Printers @(Get-TKImpPrinter) }
        },
        @{ Id = 'impression-imprimantes-ports'; Category = 'Imprimantes'; Name = 'Imprimantes et ports'; Script = {
                Get-TKImpListCheck -Printers @(Get-TKImpPrinter) -TcpPorts @(Get-TKImpTcpPort) }
        }
    )
}

function Invoke-TKPrinterDiagnostic {
    <# .SYNOPSIS Point d'entrée du module. Code retour : 0 OK, 1 erreur, 2 hors Windows. #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [string] $Report = 'Html'
    )
    if (-not (Test-TKIsWindows)) {
        Write-TKLog -Level Warning -Message 'Ce module ne fonctionne que sous Windows.'
        return 2
    }
    return (Invoke-TKDiagnostic -Title 'Impression' -ModuleId 'Get-TKPrinterDiagnostic' `
            -Root $script:TKRacineOutil -Report $Report -Checks (Get-TKPrinterChecks))
}

if ($MyInvocation.InvocationName -ne '.') {
    exit (Invoke-TKPrinterDiagnostic -Report $Report)
}
