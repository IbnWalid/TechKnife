# Seuils des vérifications TechKnife (lus par Get-TKThreshold).
# Mêmes noms et mêmes valeurs que config/seuils.conf (version Bash) : un test le vérifie.
# Modifiez une valeur ici ET dans seuils.conf. Unités dans le nom : Pct (%), Jours, Sec, Ms, Mo, C (°C).
@{
    # Espace libre d'un volume : en dessous, « à surveiller » puis « critique ».
    DisqueLibreAttentionPct            = 20
    DisqueLibreCritiquePct             = 10
    # Inodes libres d'un système de fichiers Linux.
    InodesLibreAttentionPct            = 20
    InodesLibreCritiquePct             = 10
    # Temps depuis le dernier démarrage.
    UptimeAttentionJours               = 30
    # Mémoire vive utilisée.
    MemoireUtiliseeAttentionPct        = 85
    MemoireUtiliseeCritiquePct         = 95
    # Fichier d'échange (Windows) ou swap (Linux) utilisé.
    EchangeUtiliseAttentionPct         = 80
    # Charge moyenne sur 5 minutes rapportée au nombre de processeurs (100 = tous occupés).
    ChargeParCpuAttentionPct           = 100
    ChargeParCpuCritiquePct            = 200
    # Période d'analyse des journaux d'événements.
    EvenementsJours                    = 7
    # Dépassements de délai DNS (DNS Client 1014) au-delà desquels on alerte.
    DnsDelaisAttention                 = 5
    # Linux : erreurs du journal système depuis le démarrage (journalctl -p err -b).
    JournalErreursAttention            = 20
    # Âge du dernier correctif installé.
    MiseAJourAttentionJours            = 35
    MiseAJourCritiqueJours             = 60
    # Âge des signatures de l'antivirus.
    SignaturesAttentionJours           = 3
    SignaturesCritiqueJours            = 7
    # Âge de la dernière analyse antivirus.
    AnalyseAntivirusAttentionJours     = 14
    # Décalage d'heure avec la source de temps (Kerberos tolère 5 minutes par défaut).
    DecalageHeureAttentionSec          = 60
    DecalageHeureCritiqueSec           = 300
    # Stratégies de groupe : dernière application réussie trop ancienne (jours).
    StrategiesAttentionJours           = 7
    # Signal Wi-Fi (qualité en %).
    WifiSignalAttentionPct             = 50
    WifiSignalCritiquePct              = 30
    # Usure de la batterie (capacité perdue par rapport à l'origine).
    BatterieUsureAttentionPct          = 30
    BatterieUsureCritiquePct           = 50
    # Disques physiques : usure (%) et température (°C).
    DisqueUsureAttentionPct            = 80
    DisqueUsureCritiquePct             = 95
    DisqueTemperatureAttentionC        = 55
    DisqueTemperatureCritiqueC         = 65
    # Dossiers qui gonflent souvent (TEMP, cache des mises à jour, Téléchargements).
    DossierVolumineuxAttentionMo       = 5000
    # Nettoyage : seuls les fichiers temporaires de plus de N jours sont supprimés.
    NettoyageAncienneteJours           = 7
    # Nettoyage Linux : journaux systemd conservés N jours (journalctl --vacuum-time).
    JournauxConservationJours          = 30
    # Programmes lancés au démarrage de la session.
    ProgrammesDemarrageAttention       = 15
    # Travaux d'impression bloqués depuis plus de N minutes.
    ImpressionTravailAncienMinutes     = 60
    # Certificats qui expirent bientôt.
    CertificatExpirationJours          = 30
    # Remplissage d'une étendue DHCP.
    DhcpEtendueAttentionPct            = 80
    DhcpEtendueCritiquePct             = 95
    # Délais d'attente des tests réseau.
    PingDelaiMs                        = 1000
    ConnexionDelaiMs                   = 3000
    # Nombre de processus affichés dans les classements CPU et mémoire.
    ProcessusAffiches                  = 5
}
