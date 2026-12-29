# volume-mixer

Lautstärke-Mixer für die Mac-Menüleiste: regelt jede App einzeln von 0 bis 150 %, dazu Stummschalten und die Gesamtlautstärke. Die Einstellungen bleiben je App gespeichert.

## Was du brauchst

- macOS 14.2 oder neuer
- Apples Command Line Tools: `xcode-select --install` (Xcode selbst ist nicht nötig)

## Installieren

```bash
git clone https://github.com/JustCodeX/volume-mixer.git
cd volume-mixer
./build.sh
cp -R build/AudioVolumeManager.app /Applications/
open /Applications/AudioVolumeManager.app
```

Das Regler-Symbol erscheint in der Menüleiste. Beim ersten Verstellen einer App fragt macOS nach der Freigabe für Systemaudio. Später findest du sie unter Systemeinstellungen › Datenschutz & Sicherheit › Bildschirm- & Systemaudioaufnahme.

## Gut zu wissen

- In der Liste stehen Apps, die gerade Ton abspielen oder schon verstellt wurden.
- Doppelklick auf die Prozentzahl setzt eine App auf 100 % zurück.
- Für den Autostart die App unter Systemeinstellungen › Allgemein › Anmeldeobjekte hinzufügen.
- Nach jedem Neubau kann macOS die Freigabe erneut verlangen, weil die App nur lokal signiert ist.

## So funktioniert es

Weicht eine App von 100 % ab, fängt der Mixer ihren Ton über Core Audio Process Taps ab, schaltet das Original stumm und gibt ihn mit neuer Lautstärke wieder aus. Aufgenommen oder verschickt wird nichts. Einen zusätzlichen Audiotreiber braucht es nicht.

[MIT-Lizenz](LICENSE)
