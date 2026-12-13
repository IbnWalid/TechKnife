# Tests du socle TechKnife : journal technique et journal d'intervention.

BeforeAll {
    $script:Racine = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    Import-Module -Name (Join-Path (Join-Path $script:Racine 'core') 'TechKnife.Core.psm1') -Force
}

AfterAll {
    Remove-Module -Name TechKnife.Core -ErrorAction SilentlyContinue
}

Describe 'Write-TKLog' {
    BeforeEach {
        $script:Env = Initialize-TKEnvironment -Root (Join-Path $TestDrive ([guid]::NewGuid().ToString('N')))
        $script:FichierLog = Join-Path $script:Env.LogDir ('techknife-' + (Get-Date -Format 'yyyyMMdd') + '.log')
        Mock -ModuleName TechKnife.Core Write-TKConsole { }
    }

    It 'écrit dans logs/techknife-AAAAMMJJ.log avec un horodatage ISO 8601 et le niveau' {
        Write-TKLog -Message 'Démarrage du diagnostic' -Level Info
        $script:FichierLog | Should -Exist
        $ligne = @(Get-Content -LiteralPath $script:FichierLog -Encoding UTF8)[-1]
        $ligne | Should -Match '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3}(Z|[+-]\d{2}:\d{2}) \[INFO\] Démarrage du diagnostic$'
    }

    It 'accepte les niveaux <Niveau>' -ForEach @(
        @{ Niveau = 'Info' }, @{ Niveau = 'Warning' }, @{ Niveau = 'Error' }, @{ Niveau = 'Success' }, @{ Niveau = 'Debug' }
    ) {
        Write-TKLog -Message "Niveau $Niveau" -Level $Niveau
        (Get-Content -LiteralPath $script:FichierLog -Raw -Encoding UTF8) | Should -Match ('\[' + $Niveau.ToUpperInvariant() + '\]')
    }

    It 'refuse un niveau inconnu' {
        { Write-TKLog -Message 'x' -Level 'Bavard' } | Should -Throw
    }

    It 'affiche via la fonction d''UI dédiée' {
        Write-TKLog -Message 'Visible' -Level Success
        Should -Invoke -ModuleName TechKnife.Core Write-TKConsole -Times 1 -Exactly -ParameterFilter {
            $Message -eq 'Visible' -and $Level -eq 'Success'
        }
    }

    It 'n''affiche rien avec -NoConsole' {
        Write-TKLog -Message 'Discret' -NoConsole
        Should -Invoke -ModuleName TechKnife.Core Write-TKConsole -Times 0 -Exactly
    }

    It 'ne plante jamais si le fichier ne peut pas être écrit' {
        # logs/ remplacé par un fichier : l'écriture du journal échoue réellement.
        Remove-Item -LiteralPath $script:Env.LogDir -Recurse -Force
        Set-Content -LiteralPath $script:Env.LogDir -Value 'occupé'
        { Write-TKLog -Message 'Perdu' -Level Error -ErrorAction Stop } | Should -Not -Throw
    }
}
