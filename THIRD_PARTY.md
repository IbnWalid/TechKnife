# Outils et code tiers

| Nom | Lien | Licence | Usage |
|---|---|---|---|
| Pester | https://github.com/pester/Pester | Apache 2.0 | Tests PowerShell (appelé, non copié) |
| PSScriptAnalyzer | https://github.com/PowerShell/PSScriptAnalyzer | MIT | Lint PowerShell (appelé, non copié) |
| ShellCheck | https://github.com/koalaman/shellcheck | GPL-3.0 | Lint Bash (appelé s'il est installé, jamais copié) |
| bats-core | https://github.com/bats-core/bats-core | MIT | Tests Bash (appelé, non copié) |
| actions/checkout | https://github.com/actions/checkout | MIT | CI : récupération du dépôt (épinglé par SHA) |
| actions/upload-artifact | https://github.com/actions/upload-artifact | MIT | CI : publication des résultats Pester (épinglé par SHA) |
| actionlint | https://github.com/rhysd/actionlint | MIT | Validation locale du workflow CI (appelé, non copié) |
| Contributor Covenant 2.1 (traduction française officielle) | https://www.contributor-covenant.org/fr/version/2/1/code_of_conduct/ | CC BY 4.0 | `CODE_OF_CONDUCT.md` : texte repris tel quel, avec l'attribution exigée par la licence ; seul le moyen de contact a été complété |
| gitleaks 8.30.1 | https://github.com/gitleaks/gitleaks | MIT | Scan des secrets sur tout l'historique (`tools/secrets.sh`, CI) : binaire officiel téléchargé à la demande dans un cache hors du dépôt, somme SHA-256 épinglée ; appelé, non copié |
| actions/attest-build-provenance | https://github.com/actions/attest-build-provenance | MIT | Publication : attestation de provenance du zip (épinglé par SHA) |
| actions/download-artifact | https://github.com/actions/download-artifact | MIT | Publication : récupération du paquet entre deux jobs (épinglé par SHA) |
