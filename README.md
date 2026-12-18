# InnoPlay

InnoPlay verbindet ein iPhone, iPad oder Android-Gerät mit der InnoTune-Musiksteuerung im lokalen Netzwerk. Der Server liefert die bisherige Weboberfläche unter `/m/`. Wer die Oberfläche aktualisiert, muss die Handy-App dafür nicht neu veröffentlichen.

## Server finden

Beim ersten Start den lokalen Netzwerkzugriff erlauben und den gewünschten Server antippen. Die Liste zeigt sofort bestätigte Treffer an. Nach drei Sekunden endet der Suchlauf. Eine IP-Adresse oder ein lokaler Name lässt sich auch direkt eingeben.

Ein Rack mit deaktiviertem Musikserver und ohne erreichbares InnoPlay auf dem LMS-Port erscheint nicht als eigene Anlage. Bei mehreren bestätigten Servern lädt die App im Hintergrund bis zu drei Beispielnamen aus den verbundenen Zonen je Server nach. Die Adresse bleibt sichtbar, auch wenn ein älterer Server keine Zonennamen liefert. Die technische Gerätekennung bleibt intern.

Im Menü der Musiksteuerung führt **Verbindung trennen** zurück zur Suche und löscht die gespeicherte Serverauswahl. Der Link `innodeeplink://home` funktioniert auch im Verbindungsfehler der Weboberfläche. Musik und Zonen auf dem Server bleiben unverändert.

Beim nächsten Start prüft die App den zuletzt gewählten Server parallel zur Suche. Raspberrys mit eigener InnoPlay-Kennung werden auch nach einem IP-Wechsel erkannt. Ältere Systeme ohne diese Kennung werden anhand der bisherigen Adresse und der erreichbaren InnoPlay-Oberfläche wiedererkannt. Bei mehreren Altanlagen mit wechselnden Adressen die Auswahl nach einem Netzwerkwechsel prüfen. Die Kennung dient der Zuordnung, sie authentifiziert den Server nicht. Die Steuerung ist für ein vertrauenswürdiges lokales IPv4-Netz ausgelegt.

| Zugang | Verwendung |
|---|---|
| Bonjour `_innotune._tcp` | Neue Pi-Images, HTTP-Port 9000, Pfad `/m/` |
| Bonjour `_workstation._tcp` | iOS prüft gezielt ältere InnoTune-Hostnamen, sofern Avahi sie ankündigt |
| `innotune.local` | Zusätzlicher Versuch für vorhandene Standardinstallationen |
| LMS über UDP 3483 | Android und dafür freigeschaltete iOS-Builds. Anfragen nach 0, 400 und 1200 ms |
| Manuelle Eingabe | Lokale IPv4-Adresse oder lokaler Hostname, optional mit Port |

Die App prüft den Seitentitel vor dem Öffnen und folgt bei der Suche keinen Weiterleitungen. Die optionale Gerätekennung kommt von `/innoplay.json` am HTTP-Port 80. Das Tinkerboard benötigt diese Datei nicht. Der Server liefert weiterhin die Zonen, die Musikquellen und die Playersteuerung.

## Unter Windows testen

Flutter 3.44.5 und Dart 3.12.2. Die Android-Testversion hat die eigene Paketkennung `at.innotune.innoplayweb.test` und kann neben der alten App installiert werden.

```powershell
flutter pub get --enforce-lockfile
flutter analyze --no-pub
flutter test --no-pub
flutter build apk --debug --no-pub
```

Die Testdatei liegt unter `build/app/outputs/flutter-apk/app-debug.apk`. Für eine gezielte Prüfung im eigenen LAN erwartet `dart run tool/check_lan.dart` eine oder mehrere lokale IP-Adressen als Argumente. Der Test sendet die LMS-Suchanfrage und prüft nur die angegebenen Server. Er verändert die Wiedergabe nicht.

## iOS mit Codemagic

InnoPlay 2.0 setzt mindestens iOS 15 oder iPadOS 15 voraus. Diese Mindestversion gilt in allen drei Xcode-Konfigurationen (Debug, Profile und Release).

Das Flutter-Projekt und [codemagic.yaml](codemagic.yaml) liegen gemeinsam im Hauptverzeichnis. Die beiden Workflows starten ausschließlich manuell. Der erste Build auf macOS prüft die native Integration.

1. In Codemagic das App-Repository verbinden, die YAML-Konfiguration auswählen und zuerst `ios-check` ausführen. Dieser Workflow benötigt keine Apple-Schlüssel und lädt nichts hoch.
2. Der TestFlight-Workflow verwendet die bestehende Apple-Verbindung `InnoCharge Codemagic`. Prüfen, ob sie Zugriff auf **InnoPlay** hat. Unter **Code signing identities** ein gültiges App-Store-Profil für `at.innotune.ip` und das zugehörige Apple-Distribution-Zertifikat prüfen. Schlüssel, Kennwörter und Profile bleiben außerhalb des Repositories.
3. Standardmäßig verwendet iOS Bonjour und direkte lokale Zugriffe. Erst mit genehmigter Apple-Berechtigung **Multicast Networking** und erneuertem Profil die Codemagic-Umgebungsvariable `IOS_LMS_BROADCAST=true` setzen. Der Workflow ergänzt dann den signierten Anspruch und kontrolliert ihn vor dem Upload. Die automatische Suche bei älteren Servern ohne passenden Bonjour-Namen hängt davon ab.
4. `ios-testflight` baut und prüft die IPA und lädt sie zu App Store Connect hoch. Die Buildnummer ist die Codemagic-Projektnummer plus 18. Interne Tester in TestFlight separat auswählen. Keine automatische Einreichung zur Prüfung oder Veröffentlichung.

Vor der Freigabe auf einem echten iPhone den ersten Netzwerkdialog, zwei gleichnamige Server, einen Offline-Server, den WLAN-Wechsel, die Rückkehr aus dem Hintergrund und die Musiksteuerung auf Pi und Tinkerboard prüfen. Beim Wechsel von der alten nativen App den Server einmal neu auswählen. Für einen Android-Store-Release die bisherige Signierung und den aktuell veröffentlichten Versionscode abgleichen. Der Android-Teststand umfasst die Serversuche und die Webansicht. Die separate Android-Funktion zum Teilen von Medien-URLs aus anderen Apps ist in dieser Fassung nicht enthalten.

- Apple-Berechtigung [https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.networking.multicast](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.networking.multicast)
- iOS-Signierung [https://docs.codemagic.io/yaml-code-signing/signing-ios/](https://docs.codemagic.io/yaml-code-signing/signing-ios/)
- App Store Connect [https://docs.codemagic.io/yaml-publishing/app-store-connect/](https://docs.codemagic.io/yaml-publishing/app-store-connect/)
