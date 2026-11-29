# Pass-Y Privacy Policy

Effective 28 November 2026. [Deutsche Fassung](#datenschutzerklärung-deutsch)

Pass-Y is a password manager app for iPhone, iPad and Apple Watch. It connects to a server that you choose. The
provider of the app is aiity ([legal notice](https://aiity.de/impressum/)), contact: support@aiity.de.

## What the developer collects

Nothing. Pass-Y has no developer-run account system, no analytics, no advertising, no tracking and no crash
reporting. The developer receives no data from the app.

## Your vault and your server

Your account data and vault are sent to the server whose address you enter (for example your own Vaultwarden
server) and are stored there and, for offline use, on your device. Vault contents are encrypted on your device before
they are uploaded. Whoever runs the server is responsible for the data held there. If your server shows website icons,
the app asks your server for them, and your server may ask an external icon service. If you choose bitwarden.com or
bitwarden.eu, your data goes to Bitwarden, Inc. under their privacy policy, including a device identifier (and the
push token if you allow notifications), and website icons are requested from Bitwarden's icon service (you can switch
website icons off).

## Optional connections to other services

These happen only when you use the feature:

- **Password breach check** (Have I Been Pwned, `api.pwnedpasswords.com`): when you check a password, and during
  account registration if the option is on. Only the first five characters of the password's SHA-1 hash are sent, never
  the password.
- **Email alias services** (for example addy.io or SimpleLogin): only if you set up the username generator with your
  own API key for such a service. The key and the alias request go to that service.
- **Sign-in providers** (for example Duo or your single sign-on provider): when your account uses them.
- **iCloud**: if you switch on "Sync layout with iCloud", the Customize settings of the app (card order, sections,
  colours, folder identifiers, whether website icons are shown) are stored in your own iCloud account. This switch
  stores no passwords, vault items or account data there. You can switch it off at any time.
- **iCloud offline copy**: see below.

Each of these services has its own privacy policy.

## Encrypted backup

Off by default. If you switch on Settings > Vault > Encrypted backup, Pass-Y writes a copy of your vault only to the
folder you pick (on your device, in iCloud Drive or another Files provider you choose). The file is encrypted with the
backup password you set; nothing else receives it. The backup password stays in this device's keychain.

## iCloud offline copy

Off by default. If you switch on Settings > Vault > iCloud offline copy, Pass-Y stores your vault in the encrypted form
your server already holds in the app's own iCloud container of your iCloud account (not visible in Files) and on this
device, so a login can open your vault when the server cannot be reached. The copy contains the encrypted items and
folders, your encrypted account keys, the key derivation settings, your e-mail address, the server address and the
time of the copy. It opens only with your master password; there is no extra key and no sign-in token in it, and no
plain text. Attachments, Sends, the trash and organization items are not included. Logging out keeps the copy;
switching it off and deleting your account delete it. Anyone who can read your iCloud data
and knows or guesses your master password can open it, so use a strong master password.

## Changes made while the server is unreachable

Items you add or edit while your server cannot be reached are kept encrypted on this device until they are sent to your
server, also if you log out meanwhile; deleting your account removes them.

## On your device

Camera, NFC, Face ID and Touch ID are used only for scanning codes and cards, security keys and unlocking. This data
does not leave your device. Diagnostic logs stay on the device unless you share them yourself.

## Support

If you write to support@aiity.de, your email address and message are used to answer you.

## Notifications about login requests

Off by default. If you switch it on, Pass-Y sends Apple's push token for this device to the server of your
account. If that server uses the Pass-Y push relay, the relay stores the token with your user and device ids and,
for each login request, sends Apple a notification with a fixed text, the user id and the request id. No vault
data is sent. Switching it off removes the token from your server and the relay.

## Your control

Remove an account in the app (log out) to delete its data from the device (the iCloud offline copy and changes not yet sent stay, see above). Delete your account on the server in
Settings > Account security > Delete account. Deleting the app removes its local data; an iCloud offline copy stays in
your iCloud until you delete it (turn the switch off, or in the iOS Settings under your name > iCloud > Manage
storage). For rights under the GDPR
concerning data you sent to the developer, write to support@aiity.de.

## Changes

Changes to this policy are published in this file; its history is public in the repository.

---

## Datenschutzerklärung (Deutsch)

Stand 28. November 2026.

Pass-Y ist ein Passwortmanager für iPhone, iPad und Apple Watch, der sich mit einem Server deiner Wahl verbindet.
Anbieter der App ist aiity ([Impressum](https://aiity.de/impressum/)), Kontakt: support@aiity.de.

**Was der Entwickler erhebt:** Nichts. Es gibt keine Konten beim Entwickler, keine Analyse, keine Werbung, kein
Tracking und keine Absturzberichte. Der Entwickler erhält keine Daten aus der App.

**Tresor und Server:** Konto- und Tresordaten gehen an den Server, dessen Adresse du eingibst (zum Beispiel dein
eigener Vaultwarden-Server), und liegen dort sowie für die Offline-Nutzung auf deinem Gerät. Tresorinhalte werden vor
dem Hochladen auf deinem Gerät verschlüsselt. Verantwortlich für die Daten auf dem Server ist, wer ihn betreibt.
Website-Symbole fragt die App bei deinem Server an; dieser kann dafür einen externen Dienst nutzen. Wählst du
bitwarden.com oder bitwarden.eu, gehen deine Daten nach deren Datenschutzbestimmungen an Bitwarden, Inc., samt
Gerätekennung (und Push-Token, wenn du Mitteilungen erlaubst); Website-Symbole kommen dann vom Symboldienst von
Bitwarden (abschaltbar).

**Optionale Verbindungen,** nur wenn du die Funktion nutzt:

- **Prüfung auf Datenlecks** (Have I Been Pwned): beim Prüfen eines Passworts und bei der Registrierung, wenn die
  Option aktiv ist. Gesendet werden nur die ersten fünf Zeichen des SHA-1-Hashes, nie das Passwort.
- **E-Mail-Alias-Dienste** (etwa addy.io oder SimpleLogin): nur mit deinem eigenen API-Schlüssel im
  Benutzernamen-Generator.
- **Anmeldedienste** (etwa Duo oder Single Sign-on), wenn dein Konto sie verwendet.
- **iCloud:** Bei aktivem „Layout in iCloud sichern" werden die Anpassen-Einstellungen (Reihenfolge der Karten,
  Bereiche, Farben, Ordner-Kennungen, ob Website-Symbole angezeigt werden) in deiner eigenen iCloud gespeichert. Dieser
  Schalter speichert dort keine Passwörter, Tresoreinträge oder Kontodaten. Jederzeit abschaltbar.
- **iCloud-Offline-Kopie:** siehe unten.

**Verschlüsselte Sicherung:** Standardmäßig aus. Schaltest du sie ein, schreibt Pass-Y eine Kopie deines Tresors nur
in den Ordner, den du wählst (auf dem Gerät, in iCloud Drive oder bei einem anderen Dateien-Anbieter). Die Datei ist
mit deinem Sicherungspasswort verschlüsselt; niemand sonst erhält sie. Das Passwort bleibt im Schlüsselbund dieses
Geräts.

**iCloud-Offline-Kopie:** Standardmäßig aus. Schaltest du Einstellungen > Tresor > iCloud-Offline-Kopie ein, legt
Pass-Y deinen Tresor in der verschlüsselten Form, die auch dein Server hat, im eigenen iCloud-Container der App in deiner
iCloud (in Dateien nicht sichtbar) und auf diesem Gerät ab, damit eine Anmeldung deinen Tresor öffnen kann, wenn der
Server nicht erreichbar ist. Die Kopie enthält die verschlüsselten Einträge und Ordner, deine verschlüsselten
Kontoschlüssel, die Einstellungen der Schlüsselableitung, deine E-Mail-Adresse, die Serveradresse und den Zeitpunkt.
Sie öffnet sich nur mit deinem Master-Passwort; sie enthält keinen zusätzlichen Schlüssel, kein Anmelde-Token und
keinen Klartext. Anhänge, Sends, Papierkorb und Einträge von Organisationen sind nicht enthalten. Beim Abmelden bleibt
sie erhalten; Ausschalten und das Löschen des Kontos löschen sie. Wer deine iCloud-Daten
lesen kann und dein Master-Passwort kennt oder errät, kann sie öffnen; wähle daher ein starkes Master-Passwort.

**Änderungen ohne Server:** Einträge, die du ohne erreichbaren Server anlegst oder änderst, bleiben verschlüsselt auf
dem Gerät, bis sie an deinen Server gesendet sind, auch wenn du dich zwischenzeitlich abmeldest; das Löschen des Kontos entfernt sie.

**Auf dem Gerät:** Kamera, NFC, Face ID und Touch ID dienen nur zum Scannen, für Sicherheitsschlüssel und zum
Entsperren. Diese Daten verlassen das Gerät nicht. Diagnoseprotokolle bleiben auf dem Gerät, außer du teilst sie
selbst.

**Support:** Schreibst du an support@aiity.de, werden deine Adresse und Nachricht zur Beantwortung verwendet.

**Deine Kontrolle:** Abmelden entfernt die Kontodaten vom Gerät (die iCloud-Offline-Kopie und noch nicht gesendete Änderungen bleiben, siehe oben). Das Konto auf dem Server löschst du unter
Einstellungen > Kontosicherheit > Konto löschen. Eine iCloud-Offline-Kopie bleibt nach dem Löschen der App in deiner
iCloud, bis du sie löschst (Schalter ausschalten oder in den iOS-Einstellungen unter deinem Namen > iCloud >
Speicher verwalten). Für Rechte nach der DSGVO zu Daten, die du an den Entwickler
gesendet hast, schreibe an support@aiity.de.

### Mitteilungen zu Anmeldeanfragen

Standardmäßig aus. Schaltest du sie ein, sendet Pass-Y Apples Push-Token dieses Geräts an den Server deines Kontos.
Nutzt der Server den Push-Relay von Pass-Y, speichert dieser das Token mit deiner Benutzer- und Gerätekennung und
schickt Apple je Anmeldeanfrage eine Mitteilung mit festem Text, Benutzerkennung und Anfragekennung. Tresordaten
werden nicht gesendet. Beim Ausschalten wird das Token auf deinem Server und im Relay entfernt.
