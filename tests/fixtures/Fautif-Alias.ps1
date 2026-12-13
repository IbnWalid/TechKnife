# Fautif : utilise des alias (gci, %) au lieu des noms complets des cmdlets.
gci -Path . | % { $_.Name }
