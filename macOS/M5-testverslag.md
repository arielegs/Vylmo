# Vylmo 0.5.0 · lokale Mac-installatie

De DMG is gecontroleerd en alleen-lezen gekoppeld. De geïnstalleerde app in ~/Applications is ad hoc ondertekend en slaagde voor de strenge codesign-controle. Er was geen Developer ID beschikbaar. De build is voor lokaal gebruik. Notarisatie en de volledige licentie- en broncodecontrole voor publieke verspreiding blijven open.

- [Finder](../docs/verification/installed-formats.txt) meldde de geïnstalleerde app als keuze voor alle 40 extensies. Er zijn geen standaardapps gewijzigd. De bevestiging van een nieuwe standaardapp is daarom niet getest.
- [Openen via macOS](../docs/verification/open-media.txt) is getest met een aparte kopie van de geïnstalleerde speler en een eigen bundel-ID voor testvoorkeuren. Het proces bleef bij negen wisselingen gelijk. De afspeeltijd liep op bij alle tien bestanden. De audiotest gebruikte stilte en meet geen geluidskwaliteit. In een eerdere ronde liep de gecombineerde focus- en afspeelcontrole vast ondanks 8,8 seconden opgeslagen voortgang. De herhaling registreerde beide apart en meldde tien keer voorgrondstatus.
- [Drie starts](../docs/verification/normal-launch.json) van de geïnstalleerde app waren zichtbaar en actief zonder Dock-klik.
- [4K HDR10 MP4](../docs/verification/installed.json) gebruikte VideoToolbox en EDR. De [hardwaretest](../docs/verification/hardware.json) en [softwaretest](../docs/verification/software.json) laadden de gebundelde libmpv zonder externe Homebrew-libraries in de laadlog. Er is geen tweede, schone Mac getest.

De oudere UI- en bibliotheekmetingen in docs/verification komen uit eerdere fasen. Zie [bouw- en testcommando’s](README.md#opnieuw-bouwen-en-testen).
