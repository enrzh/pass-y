#!/usr/bin/env python3
"""Builds the Pass-Y website: the home page and the privacy policy, in German (/) and English (/en/).

Run `python3 scripts/home.py` after a change, push the branch gh-pages, then run `scripts/mirror-aiity.sh`.
The privacy pages are made from PRIVACY.md on origin/main, so that file stays the only source of the policy.
Describe only what the version on the App Store does. Labels in quotation marks are the app's own, per language.
"""
import html
import re
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
STORE = "https://apps.apple.com/app/id6839952908"
REPO = "https://github.com/enrzh/pass-y"
MAIL = "support@aiity.de"

# Every text is (German, English).
META = {
    "title": ("Pass-Y — Passwortmanager für deinen Vaultwarden-Server", "Pass-Y — Password manager for your Vaultwarden server"),
    "description": ("Pass-Y ist ein nativer, quelloffener Passwortmanager für iPhone, iPad und Apple Watch. Er verbindet sich mit deinem eigenen Vaultwarden-Server. Kostenlos, kein Konto bei uns, kein Tracking.",
                    "Pass-Y is a native, open-source password manager for iPhone, iPad and Apple Watch. It connects to your own Vaultwarden server. Free, no account with us, no tracking."),
    "h1": ("Deine Passwörter, dein Server.", "Your passwords, your server."),
    "lead": ("Pass-Y ist ein ruhiger, nativer Passwortmanager für deinen eigenen Vaultwarden-Server. Für iPhone, iPad und Apple Watch.",
             "Pass-Y is a calm, native password manager for your own Vaultwarden server. For iPhone, iPad and Apple Watch."),
    "fine": ("Ab iOS 26 · Kostenlos, kein Abo · Open Source · Kein Konto bei uns, kein Tracking", "iOS 26 and later · Free, no subscription · Open source · No account with us, no tracking"),
}

HOME = ("Tresor mit Karten, Ordnern und Suche", "The vault with cards, folders and search")
DARK = ("Der Tresor im dunklen Modus", "The vault in dark mode")
CODES = ("Liste der Verifizierungscodes mit Restzeit", "List of verification codes with the time left")
LOGIN = ("Ein Login mit Passwort, Verifizierungscode und Website", "A login with password, verification code and website")
CUSTOMIZE = ("Die Seite „Anpassen“ mit Vorschau, Kartenfarben und Listen", "The Customize page with its preview, card colors and lists")
COLORS = ("Der Tresor mit farbigen Karten", "The vault with colored cards")

# Tiles: drawing, id of the section it opens (index), headline, text.
TILES = [
    ("server", 4, ("Dein Server", "Your server"), ("Adresse eingeben, anmelden, fertig.", "Enter its address, log in, done.")),
    ("code", 2, ("Codes inklusive", "Codes included"), ("Verifizierungscodes neben dem Passwort.", "Verification codes next to the password.")),
    ("fill", 1, ("Über der Tastatur", "Above the keyboard"), ("AutoFill in Safari und in Apps.", "AutoFill in Safari and in apps.")),
    ("copy", 3, ("Server weg? Tresor da.", "Server down? Vault open."), ("Mit der iCloud-Offline-Kopie.", "With the iCloud offline copy.")),
    ("colors", 0, ("Deine Ordnung", "Your own order"), ("Karten, Bereiche und Farben.", "Cards, sections and colors.")),
    ("open", 4, ("Open Source", "Open source"), ("Jede Zeile ist auf GitHub nachzulesen.", "Every line is there to read on GitHub.")),
]

# Sections: German id, English id, name in the contents, headline, intro, phones, points.
SECTIONS = [
    ("tresor", "vault", ("Tresor", "Vault"), ("Alles an seinem Platz", "Everything in its place"),
     ("Der Tresor sieht aus, wie du es vom iPhone kennst, und du bestimmst, was oben steht.", "The vault looks the way you know from iPhone, and you decide what comes first."),
     [("colors", COLORS), ("customize", CUSTOMIZE)], [
        (("Mehr als Logins", "More than logins"), ("Karten, Identitäten, sichere Notizen und SSH-Schlüssel, dazu Anhänge.", "Cards, identities, secure notes and SSH keys, plus attachments.")),
        (("Finden", "Find"), ("Suche, Ordner und Favoriten. Was du löschst, liegt erst im Papierkorb.", "Search, folders and favorites. What you delete goes to the trash first.")),
        (("„Anpassen“", "Customize"), ("Wähle, was als Karte erscheint, in welcher Reihenfolge und in welchen Farben. Leere Karten blenden sich aus.", "Choose what shows as a card, in which order and in which colors. Empty cards stay hidden.")),
        (("Gemeinsam", "Together"), ("Organisationen und Sammlungen deines Servers, und Send zum Teilen von Text und Dateien.", "Your server's organizations and collections, and Send for sharing text and files.")),
     ]),
    ("anmelden", "sign-in", ("Anmelden", "Sign in"), ("Anmelden, ohne zu tippen", "Sign in without typing"),
     ("", ""), [("login", LOGIN)], [
        (("AutoFill", "AutoFill"), ("Pass-Y schlägt das passende Login direkt über der Tastatur vor, in Safari und in Apps.", "Pass-Y suggests the matching login right above the keyboard, in Safari and in apps.")),
        (("Passkeys", "Passkeys"), ("Sichere sie in deinem Tresor und melde dich damit an.", "Save them in your vault and sign in with them.")),
        (("Entsperren", "Unlock"), ("Mit Face ID, Touch ID oder PIN. Wann sich der Tresor sperrt, legst du fest.", "With Face ID, Touch ID or a PIN. You decide when the vault locks.")),
        (("Antippen genügt", "One tap"), ("Ein Tipp auf eine Zeile kopiert sie.", "Tap a row to copy it.")),
        (("Datenlecks", "Breaches"), ("Prüfe, ob ein Passwort in bekannten Lecks steht. Das Passwort selbst wird dabei nie gesendet.", "Check whether a password appears in known breaches. The password itself is never sent.")),
        (("Generator", "Generator"), ("Passwörter, Passphrasen und Benutzernamen, auch mit E-Mail-Alias.", "Passwords, passphrases and usernames, with email aliases too.")),
     ]),
    ("codes", "codes", ("Codes", "Codes"), ("Der zweite Faktor liegt daneben", "The second factor is right there"),
     ("", ""), [("codes", CODES)], [
        (("Alle auf einer Seite", "All on one page"), ("Die Verifizierungscodes (TOTP) deiner Logins mit der Zeit, die ihnen bleibt.", "The verification codes (TOTP) of your logins with the time they have left.")),
        (("Einrichten", "Set up"), ("Scanne den QR-Code der Website oder gib den Schlüssel ein.", "Scan the website's QR code or type in the key.")),
        (("Ausfüllen", "Fill in"), ("Auch Codes kommen über die Tastatur. Läuft einer gleich ab, nimmt Pass-Y den nächsten.", "Codes come from the keyboard too. If one is about to expire, Pass-Y uses the next.")),
        (("Am Handgelenk", "On your wrist"), ("Auf Wunsch zeigt auch die Apple Watch deine Codes.", "If you like, your Apple Watch shows your codes too.")),
     ]),
    ("offline", "offline", ("Offline", "Offline"), ("Wenn der Server mal weg ist", "When the server is away"),
     ("Wer selbst hostet, kennt das. Pass-Y ist darauf vorbereitet.", "If you self-host, you know the feeling. Pass-Y is ready for it."), [], [
        (("„iCloud-Offline-Kopie“", "iCloud offline copy"), ("Schaltest du sie ein, liegt dein verschlüsselter Tresor zusätzlich in deiner eigenen iCloud. Antwortet der Server nicht, öffnet ihn die normale Anmeldung daraus, auch auf einem neuen Gerät.", "Turn it on and your encrypted vault is also kept in your own iCloud. If the server doesn't answer, the normal login opens it from there, even on a new device.")),
        (("Weiter bearbeiten", "Keep editing"), ("Neue und geänderte persönliche Einträge bleiben verschlüsselt auf dem Gerät und gehen an den Server, sobald er wieder da ist.", "New and edited personal items stay encrypted on the device and go to the server once it is back.")),
        (("„Verschlüsselte Sicherung“", "Encrypted backup"), ("Automatisch in einen Ordner deiner Wahl, mit eigenem Passwort. Die Datei lässt sich in jeden Bitwarden- oder Vaultwarden-Tresor importieren.", "Automatically to a folder you choose, with its own password. The file can be imported into any Bitwarden or Vaultwarden vault.")),
     ]),
    ("server", "server", ("Server", "Server"), ("Ein Client, kein Dienst", "A client, not a service"),
     ("Pass-Y bringt keinen Speicher und keine Konten mit. Es spricht mit dem Server, den du angibst.", "Pass-Y comes with no storage and no accounts. It talks to the server you name."), [], [
        (("Vaultwarden", "Vaultwarden"), ("Dafür ist Pass-Y gemacht, und damit ist es am gründlichsten getestet. Andere Bitwarden-kompatible Server gehen auch.", "This is what Pass-Y is made for and tested with most. Other Bitwarden-compatible servers work too.")),
        (("Bitwarden-Cloud", "Bitwarden cloud"), ("Auf dem ersten Bildschirm kannst du auch bitwarden.com oder bitwarden.eu wählen. Das Konto legst du auf deren Website an.", "On the first screen you can also choose bitwarden.com or bitwarden.eu. You create that account on their website.")),
        (("Offener Code", "Open code"), (f"Pass-Y basiert auf dem Bitwarden-Client für iOS und steht unter der GPLv3. Die Verschlüsselung kommt unverändert aus dem SDK von Bitwarden. <a href=\"{REPO}\">Code auf GitHub</a>", f"Pass-Y is based on the Bitwarden iOS client and licensed under the GPLv3. Encryption comes unchanged from Bitwarden's SDK. <a href=\"{REPO}\">Code on GitHub</a>")),
     ]),
]

DEVICES = [
    ("iPad", ("Derselbe Tresor mit mehr Platz, hochkant und quer.", "The same vault with more room, upright and sideways."), "ipad", ("Der Tresor auf dem iPad", "The vault on iPad")),
    ("Apple Watch", ("Deine Verifizierungscodes am Handgelenk. Einschalten unter Einstellungen → Sonstiges → „Mit Uhr verbinden“.", "Your verification codes on your wrist. Turn it on under Settings → Other → Connect to Watch."), "watch", ("Logins mit Verifizierungscodes auf der Apple Watch", "Logins with verification codes on Apple Watch")),
]

PRIVACY = [
    ("Wir bekommen keine Daten aus der App. Es gibt kein Konto bei uns.", "We receive no data from the app. There is no account with us."),
    ("Dein Tresor wird auf deinem Gerät verschlüsselt, bevor er an deinen Server geht.", "Your vault is encrypted on your device before it goes to your server."),
    ("Keine Werbung, keine Analyse, kein Tracking, keine Absturzberichte.", "No ads, no analytics, no tracking, no crash reports."),
    ("iCloud-Kopie, Sicherung und Mitteilungen sind aus, bis du sie einschaltest.", "iCloud copy, backup and notifications are off until you turn them on."),
]

HELP = [
    (("Was brauche ich für Pass-Y?", "What do I need to use Pass-Y?"),
     ("Ein iPhone oder iPad mit iOS 26 oder neuer und ein Konto auf einem Vaultwarden- oder Bitwarden-kompatiblen Server. Pass-Y bietet selbst keine Konten an.",
      "An iPhone or iPad with iOS 26 or later and an account on a Vaultwarden or Bitwarden-compatible server. Pass-Y has no accounts of its own.")),
    (("Ich kann mich nicht anmelden.", "I can't log in."),
     ("Prüfe die Serveradresse, samt Pfad wie <code>/vault</code>, falls dein Server einen nutzt. Das Zertifikat muss gültig sein und die Uhr deines Geräts stimmen.",
      "Check the server address, including a path such as <code>/vault</code> if your server uses one. The certificate has to be valid and your device's clock correct.")),
    (("AutoFill schlägt nichts vor.", "AutoFill suggests nothing."),
     ("Schalte Pass-Y in den iOS-Einstellungen unter Allgemein → Automatisch ausfüllen &amp; Passwörter ein.", "Turn on Pass-Y in iOS Settings under General → AutoFill &amp; Passwords.")),
    (("Wie importiere ich meine Passwörter?", "How do I import my passwords?"),
     ("Über den Web-Tresor deines Servers oder mit der Passwort-Übertragung von iOS zwischen Apps.", "Use your server's web vault, or the iOS password transfer between apps.")),
    (("Ich habe mein Master-Passwort vergessen.", "I forgot my master password."),
     ("Es lässt sich nicht wiederherstellen, auch nicht von uns. Frag, wer deinen Server betreibt, welche Möglichkeiten dein Konto hat.",
      "It can't be recovered, not by us either. Ask whoever runs your server what options your account has.")),
    (("Was fehlt in der iCloud-Offline-Kopie?", "What is missing from the iCloud offline copy?"),
     ("Anhänge, Sends, der Papierkorb und Einträge von Organisationen. Sie öffnet sich nur mit deinem Master-Passwort, also wähle ein starkes.",
      "Attachments, Sends, the trash and organization items. It opens only with your master password, so choose a strong one.")),
    (("Gehört Pass-Y zu Bitwarden?", "Is Pass-Y part of Bitwarden?"),
     ("Nein. Pass-Y ist ein unabhängiges Projekt und weder mit Bitwarden, Inc. noch mit dem Vaultwarden-Projekt verbunden.", "No. Pass-Y is an independent project and is not affiliated with Bitwarden, Inc. or the Vaultwarden project.")),
]

W = {
    "skip": ("Zum Inhalt", "Skip to content"), "features": ("Funktionen", "Features"), "help": ("Hilfe", "Help"), "privacy": ("Datenschutz", "Privacy"),
    "get": ("Im App Store laden", "Download on the App Store"), "see": ("Code auf GitHub", "Code on GitHub"), "toc": ("Auf dieser Seite", "On this page"),
    "devices": ("Geräte", "Devices"), "devices_h": ("Auch groß und ganz klein", "Also large, and very small"), "private": ("Privatsphäre", "Privacy"),
    "private_h": ("Was dir gehört, bleibt bei dir", "What is yours stays with you"), "news": ("Änderungen", "Changelog"), "contact": ("Kontakt", "Contact"),
    "imprint": ("Impressum", "Legal notice"), "home": ("Startseite", "Home"), "cta": ("Nimm deine Passwörter mit nach Hause.", "Bring your passwords home."),
    "more": ("Alles Weitere steht in der <a href=\"privacy.html\">Datenschutzerklärung</a>.", "The <a href=\"privacy.html\">privacy policy</a> has the rest."),
    "note": ("Pass-Y ist nicht mit Bitwarden, Inc. oder dem Vaultwarden-Projekt verbunden. „Bitwarden“ ist eine Marke von Bitwarden, Inc.", "Pass-Y is not affiliated with Bitwarden, Inc. or the Vaultwarden project. “Bitwarden” is a trademark of Bitwarden, Inc."),
    "gen_h": ("Probier den Generator.", "Try the generator."), "gen_p": ("So entsteht in Pass-Y ein neues Passwort.", "This is how a new password is made in Pass-Y."),
    "gen_fine": ("Entsteht in deinem Browser und wird nirgendwohin gesendet.", "Made in your browser and sent nowhere."),
    "len": ("Länge", "Length"), "digits": ("Ziffern", "Digits"), "symbols": ("Sonderzeichen", "Symbols"), "new": ("Neues Passwort", "New password"),
}
SITE_NOTE = (
    "<h2>Diese Website</h2><p>Diese Seiten setzen keine Cookies, messen nichts und laden nichts von Dritten. Zum Ausliefern verarbeitet der jeweilige Server (aiity.de oder GitHub Pages) technisch notwendige Verbindungsdaten wie deine IP-Adresse. Passwörter aus dem Generator auf der Startseite entstehen in deinem Browser und werden nicht übertragen.</p>",
    "<h2>This website</h2><p>These pages set no cookies, measure nothing and load nothing from third parties. To deliver them, the server in question (aiity.de or GitHub Pages) processes technically necessary connection data such as your IP address. Passwords from the generator on the home page are made in your browser and are not transmitted.</p>",
)


def words(lang):
    n = 0 if lang == "de" else 1
    return n, ("" if n == 0 else "../"), ("en/" if n == 0 else "../"), lambda pair: pair[n]


def page(lang, title, description, body, nav, other, home=False, twin=""):
    n, base, _, t = words(lang)
    css = f'\n  <link rel="stylesheet" href="{base}home.css">' if home else ""
    script = f'<script src="{base}home.js"></script>\n' if home else ""
    here = "https://enrzh.github.io/pass-y/" + ("" if n == 0 else "en/") + twin
    return f'''<!doctype html>
<!-- Built by scripts/home.py: change the texts there. -->
<html lang="{lang}">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>{title}</title>
  <meta name="description" content="{description}">
  <meta name="color-scheme" content="light dark">
  <meta property="og:title" content="{title}">
  <meta property="og:description" content="{description}">
  <meta property="og:type" content="website">
  <meta property="og:url" content="{here}">
  <meta property="og:image" content="https://enrzh.github.io/pass-y/images/{lang}/share.jpg">
  <meta property="og:image:width" content="1200">
  <meta property="og:image:height" content="630">
  <meta property="og:image:alt" content="{t(META["title"])}">
  <meta name="twitter:card" content="summary_large_image">
  <link rel="canonical" href="{here}">
  <link rel="alternate" hreflang="{"en" if n == 0 else "de"}" href="{other}">
  <link rel="icon" href="{base}images/icon.png">
  <link rel="stylesheet" href="{base}site.css">{css}
</head>
<body{' class="home"' if home else ""}>
  <a class="skip" href="#main">{t(W["skip"])}</a>
  <header class="top"><div class="wrap bar"><a class="brand" href="./"><img src="{base}images/icon.png" width="32" height="32" alt="">Pass-Y</a><nav aria-label="Navigation">{nav}</nav></div></header>
{body}
  <footer class="foot"><div class="wrap"><p>Pass-Y · {("Teil von", "Part of")[n]} <a href="https://aiity.de/{"de/" if n == 0 else ""}">aiity</a></p><nav aria-label="{("Fußzeile", "Footer")[n]}"><a href="{STORE}">App Store</a><a href="{REPO}">GitHub</a><a href="{REPO}/blob/main/CHANGELOG.md">{t(W["news"])}</a><a href="privacy.html">{t(W["privacy"])}</a><a href="https://aiity.de/impressum">{t(W["imprint"])}</a><a href="mailto:{MAIL}?subject=Pass-Y">{t(W["contact"])}</a></nav><p class="note">{t(W["note"])}</p></div></footer>
{script}</body>
</html>
'''


def home(lang):
    n, base, other, t = words(lang)
    sid = lambda s: s[n]
    ids = {"devices": ("geraete", "devices")[n], "private": ("privat", "private")[n], "help": ("hilfe", "help")[n]}

    def img(file, size, alt, lazy=True):
        return f'<img src="{base}images/{lang}/{file}.jpg" width="{size[0]}" height="{size[1]}" alt="{t(alt)}"{" loading=" + chr(34) + "lazy" + chr(34) if lazy else ""}>'

    def phone(name, alt, lazy=True):
        return f'<div class="phone">{img("iphone-" + name, (660, 1434), alt, lazy)}</div>'

    def points(items, cls="points"):
        return f'<dl class="{cls}">' + "".join(f"<div><dt>{t(h)}</dt><dd>{t(p)}</dd></div>" for h, p in items) + "</dl>"

    def dot(text):
        return text[:-1] + '<span class="dot">.</span>'

    flips = 0
    sections = ""
    for s in SECTIONS:
        head = f'<h2 id="{sid(s)}-h">{t(s[3])}</h2>' + (f'<p class="intro">{t(s[4])}</p>' if t(s[4]) else "")
        if s[5]:
            flips += 1
            cls = "split" + (" flip" if flips % 2 == 0 else "") + (" pair" if len(s[5]) > 1 else "")
            inner = f'<div class="{cls}"><div class="phones">{"".join(phone(*p) for p in s[5])}</div><div>{head}{points(s[6])}</div></div>'
        else:
            inner = head + points(s[6], "points cards")
        sections += f'    <section id="{sid(s)}" class="part" aria-labelledby="{sid(s)}-h"><div class="wrap">{inner}</div></section>\n'

    art = {
        "server": '<p class="field" dir="ltr">vault.example.com</p>',
        "code": '<p class="code">847 503<i class="ring"></i></p>',
        "fill": f'<p class="chip"><b>alex.miller</b><span>{("Passwort für example.com", "Password for example.com")[n]}</span></p>',
        "copy": '<div class="copy" aria-hidden="true"><i></i><i></i></div>',
        "colors": '<div class="cards4" aria-hidden="true"><i></i><i></i><i></i><i></i></div>',
        "open": '<p class="lic">GPLv3</p>',
    }
    tiles = "".join(f'<li class="tile"><a href="#{sid(SECTIONS[at])}"><div class="art">{art[kind]}</div><h3>{t(h)}</h3><p>{t(p)}</p></a></li>' for kind, at, h, p in TILES)
    toc = [(sid(s), t(s[2])) for s in SECTIONS] + [(ids["devices"], t(W["devices"])), (ids["private"], t(W["private"])), (ids["help"], t(W["help"]))]
    shots = {"ipad": lambda alt: f'<div class="screen">{img("ipad-home", (1400, 1112), alt)}</div>', "watch": lambda alt: f'<div class="watch">{img("watch", (416, 496), alt)}</div>'}
    devices = "".join(
        f'<figure class="device">{"" if kind == "ipad" else caption}{shots[kind](alt)}{caption if kind == "ipad" else ""}</figure>'
        for name, text, kind, alt in DEVICES
        for caption in [f"<figcaption><h3>{name}</h3><p>{t(text)}</p></figcaption>"])
    nav = (f'<a href="#{sid(SECTIONS[0])}">{t(W["features"])}</a><a href="#{ids["devices"]}">{t(W["devices"])}</a><a href="#{ids["help"]}">{t(W["help"])}</a>'
           f'<a href="{REPO}">GitHub</a><a href="{other}" hreflang="{"en" if n == 0 else "de"}">{"English" if n == 0 else "Deutsch"}</a><a class="btn small" href="{STORE}">App Store</a>')
    body = f'''  <main id="main">
    <div class="hero">
      <div class="wrap">
        <h1>{dot(t(META["h1"]))}</h1>
        <p class="lead">{t(META["lead"])}</p>
        <div class="actions"><a class="btn" href="{STORE}">{t(W["get"])}</a><a class="btn ghost" href="{REPO}">{t(W["see"])}</a></div>
        <p class="fine">{t(META["fine"])}</p>
      </div>
      <div class="stage"><div class="trio">{phone("codes", CODES, False)}{phone("home", HOME, False)}{phone("dark", DARK, False)}</div></div>
    </div>

    <section class="demo" aria-labelledby="demo-h"><div class="wrap">
      <h2 id="demo-h">{dot(t(W["gen_h"]))}</h2>
      <p class="intro">{t(W["gen_p"])}</p>
      <form class="gen">
        <output>W<b>3</b>v<b>35</b>mPIfCIcR<b>1</b></output>
        <div class="gen-row">
          <label class="len">{t(W["len"])} <input type="range" name="len" min="8" max="40" value="18"><b>18</b></label>
          <label><input type="checkbox" name="digits" checked>{t(W["digits"])}</label>
          <label><input type="checkbox" name="symbols" checked>{t(W["symbols"])}</label>
          <button class="btn">{t(W["new"])}</button>
        </div>
      </form>
      <p class="fine">{t(W["gen_fine"])}</p>
    </div></section>

    <div class="wrap"><ul class="tiles">{tiles}</ul></div>

    <nav class="toc" aria-label="{t(W["toc"])}"><div class="wrap">{"".join(f'<a href="#{i}">{name}</a>' for i, name in toc)}</div></nav>

{sections}
    <section id="{ids["devices"]}" class="part" aria-labelledby="{ids["devices"]}-h"><div class="wrap">
      <h2 id="{ids["devices"]}-h">{t(W["devices_h"])}</h2>
      <div class="gear">{devices}</div>
    </div></section>

    <section id="{ids["private"]}" class="part" aria-labelledby="{ids["private"]}-h"><div class="wrap"><div class="panel">
      <h2 id="{ids["private"]}-h">{t(W["private_h"])}</h2>
      <div><ul>{"".join(f"<li>{t(p)}</li>" for p in PRIVACY)}</ul>
      <p>{t(W["more"])}</p></div>
    </div></div></section>

    <section id="{ids["help"]}" class="part" aria-labelledby="{ids["help"]}-h"><div class="narrow">
      <h2 id="{ids["help"]}-h">{t(W["help"])}</h2>
      <div class="faq">{"".join(f"<details><summary>{t(q)}</summary><p>{t(a)}</p></details>" for q, a in HELP)}</div>
      <p class="contact">{("Fragen, Fehler oder Ideen? Schreib an", "Questions, bugs or ideas? Write to")[n]} <a href="mailto:{MAIL}?subject=Pass-Y">{MAIL}</a> {("oder öffne ein", "or open an")[n]} <a href="{REPO}/issues">Issue {("auf", "on")[n]} GitHub</a>. {("Schick nie Passwörter, Wiederherstellungscodes oder Exporte.", "Never send passwords, recovery codes or exports.")[n]}</p>
    </div></section>

    <div class="end"><img src="{base}images/icon.png" width="96" height="96" alt="" loading="lazy"><h2>{dot(t(W["cta"]))}</h2><a class="btn" href="{STORE}">{t(W["get"])}</a></div>
  </main>'''
    return page(lang, t(META["title"]), t(META["description"]), body, nav, other, home=True)


def markdown(text):
    """The few forms PRIVACY.md uses: headings, paragraphs, bullets, bold, code and links."""
    def inline(s):
        s = html.escape(" ".join(s.split()), quote=False)
        s = re.sub(r"`([^`]+)`", r"<code>\1</code>", s)
        s = re.sub(r"\*\*(.+?)\*\*", r"<b>\1</b>", s)
        return re.sub(r"\[([^\]]+)\]\(([^)]+)\)", r'<a href="\2">\1</a>', s)
    out = []
    for block in re.split(r"\n\s*\n|\n(?=#)", text.strip()):
        block = block.strip()
        if block.startswith("#"):
            first, _, rest = block.partition("\n")
            out.append(f"<h2>{inline(first.lstrip('# '))}</h2>" + (f"<p>{inline(rest)}</p>" if rest.strip() else ""))
        elif block.startswith("- "):
            out.append("<ul>" + "".join(f"<li>{inline(i)}</li>" for i in re.split(r"\n- ", block[2:])) + "</ul>")
        elif block and block != "---":
            out.append(f"<p>{inline(block)}</p>")
    return "\n    ".join(out)


def privacy(lang, source):
    n, base, _, t = words(lang)
    english, german = source.split("## Datenschutzerklärung (Deutsch)")
    if n == 0:
        stand, _, text = german.strip().partition("\n\n")
        heading = "Datenschutzerklärung"
    else:
        stand, _, text = english.split("\n", 1)[1].strip().partition("\n\n")
        stand = stand.split(" [")[0]
        heading = "Privacy Policy"
    other = "en/privacy.html" if n == 0 else "../privacy.html"
    nav = f'<a href="./">{t(W["home"])}</a><a href="{other}" hreflang="{"en" if n == 0 else "de"}">{"English" if n == 0 else "Deutsch"}</a>'
    body = f'''  <main id="main" class="wrap doc">
    <h1>{heading}</h1>
    <p class="meta">{("Für die App <b>Pass-Y</b> (im App Store „Pass-Y Vaultwarden“) und diese Seite", "For the app <b>Pass-Y</b> (“Pass-Y Vaultwarden” on the App Store) and this website")[n]} · {stand.rstrip(".")}</p>
    {markdown(text)}
    {SITE_NOTE[n]}
  </main>'''
    return page(lang, f"{heading} — Pass-Y", ("Datenschutzerklärung für Pass-Y: kein Konto bei uns, kein Tracking.", "Privacy policy for Pass-Y: no account with us, no tracking.")[n], body, nav, other, twin="privacy.html")


policy = subprocess.run(["git", "show", "origin/main:PRIVACY.md"], cwd=ROOT, check=True, capture_output=True, text=True).stdout
for lang, folder in (("de", ROOT), ("en", ROOT / "en")):
    (folder / "index.html").write_text(home(lang), encoding="utf-8")
    (folder / "privacy.html").write_text(privacy(lang, policy), encoding="utf-8")
print("index.html, privacy.html, en/index.html, en/privacy.html")
