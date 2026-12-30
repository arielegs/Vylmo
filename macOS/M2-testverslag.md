# M2 · Local Video Player 0.2.0

30 december 2026 · MacBook Pro met M3 Pro · macOS 15.8.5 · Swift 6.1.2 · Command Line Tools · libmpv 0.42.0

## Opstarten zonder Dock-klik

Bij **drie van de drie starts** stond de app vanzelf vooraan met een zichtbaar hoofdvenster van 1080 × 600. De [starttest](Tests/NormalLaunch.swift) opende telkens een nieuwe instantie van build 3 via Launch Services, zonder argumenten, muisklikken of toetsaanslagen. De test koppelde de vensterlijst van macOS aan het procesnummer van de nieuwe app. Na nog eens 900 ms was de app steeds actief.

| Start | Tijd tot waarneming van het actieve venster | Na 900 ms nog actief |
|---|---:|---|
| 1 | 0,363 s | Ja |
| 2 | 0,330 s | Ja |
| 3 | 0,410 s | Ja |

De [metingen](../docs/verification/normal-launch.json) beginnen bij de startaanvraag en omvatten de tijd tot de eerstvolgende controle. Ze meten de zichtbaarheid van het venster. De [aparte 4K-starttest](../docs/verification/launch.json) bevestigde ook dat het venster bij de eerste controle actief was en de beeldinhoud veranderde. De app gebruikte direct VideoToolbox met 10-bits P010. Beide controles zijn uitgevoerd met het nieuwe macOS-pictogram.

## Video, audio en ondertitels

De overige tests zijn uitgevoerd met dezelfde spelercode vóór het vervangen van het pictogram. De links openen de metingen per fragment.

| Bestand | Actieve decoder | Uitvoer | Resultaat |
|---|---|---|---|
| [H.264 1080p30](../docs/verification/hardware.json) | VideoToolbox | SDR | Geslaagd |
| [H.264 1080p30 met hardware uit](../docs/verification/software.json) | Software | SDR | Geslaagd |
| [HEVC Main 10 4K24 MKV](../docs/verification/hdr-mkv.json) | VideoToolbox | HDR10 via EDR | Geslaagd |
| [HEVC Main 10 4K24 MP4](../docs/verification/hdr-mp4.json) | VideoToolbox | HDR10 via EDR | Geslaagd |
| [HEVC Main 10 4K24 MP4 met SDR ingeschakeld](../docs/verification/sdr-map.json) | VideoToolbox | SDR | Geslaagd |
| [AV1 10-bit 4K24 MKV](../docs/verification/av1.json) | VideoToolbox | SDR | Geslaagd |

De waarde van `hwdec-current` bevestigt de gekozen decoder tijdens het afspelen. De decoderteller meldde bij alle meetpunten nul overgeslagen beelden. Bij geforceerde SDR meldde de uitvoerteller na het gesimuleerde ontwaken één overgeslagen beeld. Na het heropenen kunnen tellers opnieuw beginnen. Deze korte tests geven geen totaalcijfers voor een hele film.

De [referentiemeting met AVFoundation](../docs/verification/reference.json) gaf voor de vier PQ-vlakken ongeveer 10, 100, 401 en 1004 cd/m². In de Metal-uitvoer waren die vlakken 0,048×, 0,472×, 1,909× en 4,793× SDR-wit. Met geforceerde SDR bleven de twee helderste vlakken op 0,898× en 0,944×. De meting bevestigt het verschil in de beeldbuffer. De fysieke helderheid van het scherm is niet gemeten.

Het MKV-fragment wisselde van AAC naar AC3 en van Nederlandse SRT naar Engelse ASS. De test controleerde de spoorkeuze na zoeken en gesimuleerd ontwaken. Alle [16 bedieningscontroles](../docs/verification/ui.txt) slaagden, waaronder pauzeren, hervatten, de zijbalk, venstergrootte en het annuleren van de bestandskiezer. De tweede video werd via het spelermodel geladen.

## Nog op echte hardware te controleren

De test stuurde slaap- en ontwaakmeldingen binnen de testapp. Echte slaapstand, vergrendelen en wisselen van fysiek scherm blijven open. Speel voor die controles HDR10.mkv af, wissel van spoor en controleer per situatie of bewegend beeld, geluid en ondertitels terugkomen. Herhaal met gepauzeerd beeld en controleer of positie en pauzestand behouden blijven. Controleer bij een SDR-scherm ook de omschakeling naar SDR.

De bundel is lokaal ad hoc ondertekend. De Windows-bestanden bevatten alleen de pictogrammen en het conversiescript. Zie de [bouw- en testcommando’s](README.md#opnieuw-bouwen-en-testen).
