# WordPress-Integrationsumgebung mit Reverse Proxy

Erweiterung unserer Docker-Umgebung (WordPress, phpMyAdmin, Wiki, Grafana) um einen
**Reverse Proxy mit grafischer Oberfläche**: [Nginx Proxy Manager](https://nginxproxymanager.com/) (NPM).

Alle Dienste sind jetzt über **Subdomains mit HTTPS** erreichbar statt über einzelne Ports.
phpMyAdmin ist zusätzlich mit **Basic Auth** geschützt.

| Dienst | Adresse | Container (intern) |
|---|---|---|
| WordPress | https://wp.localhost | `wordpress:80` |
| phpMyAdmin | https://pma.localhost (Basic Auth) | `phpmyadmin:80` |
| Wiki (Wiki.js) | https://wiki.localhost | `wiki:3000` |
| Grafana | https://grafana.localhost | `grafana:3000` |
| Proxy Manager (UI) | http://localhost:81 | `npm:81` |

> Lokale Lernumgebung – alle Passwörter sind Demo-Werte und stehen deshalb hier im README.
> Niemals so produktiv einsetzen.

## Projektstruktur

```
.
├── docker-compose.yml        # erweiterte Compose-Datei (NPM + MariaDB für NPM)
├── proxy/
│   ├── data/                 # NPM-Daten (wird zur Laufzeit vom Container befüllt)
│   ├── letsencrypt/          # Zertifikate (wird zur Laufzeit befüllt)
│   ├── certs/                # selbstsigniertes Zertifikat (wird von setup-npm.sh erzeugt, nicht im Repo)
│   └── setup-npm.sh          # richtet Zertifikat, Access List und Proxy Hosts per NPM-API ein
└── docs/screenshots/         # Screenshots für diese Doku
```

## Neue Services

1. **Nginx Proxy Manager** – `jc21/nginx-proxy-manager:2`
   - Port **80** (HTTP, leitet auf HTTPS um), **443** (HTTPS), **81** (Admin-UI)
   - einziger Container, der Ports nach außen freigibt
2. **MariaDB für NPM** – `mariadb:10.5`
   - wird nur vom NPM genutzt und enthält nur Proxy-Manager-Daten (nicht WordPress)

Alle Dienste laufen im gleichen Docker-Netzwerk `wp-net`:

```yaml
networks:
  default:
    name: wp-net
```

## Starten

```bash
docker compose up -d
./proxy/setup-npm.sh     # nur beim ersten Start: Zertifikat + Proxy Hosts anlegen
```

`*.localhost` zeigt bei Linux, Windows und macOS automatisch auf den eigenen Rechner – ein
Eintrag in der `hosts`-Datei ist nicht nötig. Der Browser warnt einmal pro Subdomain vor dem
selbstsignierten Zertifikat („Erweitert → Weiter zu …“).

## Zugangsdaten (Demo)

| Wo | Benutzer | Passwort |
|---|---|---|
| Proxy Manager UI (http://localhost:81) | `admin@example.com` | `npm-demo-pass` |
| Basic Auth vor phpMyAdmin | `pmaadmin` | `pma-demo-pass` |
| phpMyAdmin / MariaDB WordPress | `wordpress` | `wp-demo-pass` |
| Grafana | `admin` | `grafana-demo-pass` |

## So haben wir die Proxy Hosts eingerichtet

Im Proxy Manager (http://localhost:81) – das Skript `proxy/setup-npm.sh` macht genau diese
Schritte über die NPM-API, damit jedes Teammitglied die gleiche Konfiguration bekommt:

1. **Zertifikat hochladen:** *Certificates → Add Certificate → Custom Certificate*.
   Ein selbstsigniertes Zertifikat (OpenSSL) mit allen Subdomains als SAN
   (`wp.localhost`, `pma.localhost`, `wiki.localhost`, `grafana.localhost`).
   Let's Encrypt funktioniert für `.localhost` nicht, weil die Domain aus dem Internet nicht
   erreichbar ist.
2. **Access List für phpMyAdmin:** *Access Lists → Add Access List*, Name
   „phpMyAdmin Basic Auth“, unter *Authorization* Benutzer `pmaadmin` mit Passwort,
   unter *Access* „allow all“.
3. **Proxy Hosts anlegen:** *Hosts → Proxy Hosts → Add Proxy Host*, je Dienst:
   - *Details:* Domain (z. B. `wp.localhost`), Scheme `http`, Forward Hostname = Containername
     (`wordpress`), Forward Port = interner Port (`80`), *Block Common Exploits* und
     *Websockets Support* an. Bei `pma.localhost` zusätzlich *Access List* =
     „phpMyAdmin Basic Auth“.
   - *SSL:* Zertifikat „localhost (self-signed)“, **Force SSL** (Auto-Redirect HTTP → HTTPS)
     und HTTP/2 an.

## Warum keine Ports mehr nötig sind

Früher hatte jeder Dienst einen eigenen Port nach außen (z. B. `8080` WordPress, `8081`
phpMyAdmin, `3000` Wiki …). Jetzt nimmt **nur noch der Proxy Manager** Anfragen auf 80/443
an. Er schaut auf den angefragten Hostnamen (z. B. `pma.localhost`) und leitet die Anfrage
über das gemeinsame Docker-Netzwerk `wp-net` an den passenden Container weiter. Dort sind
die Dienste über ihren **Containernamen** erreichbar (Docker-DNS), daher braucht kein
Container mehr ein Port-Mapping.

Vorteile: eine einheitliche Adresse pro Dienst statt Port-Nummern, HTTPS und Zugriffsschutz
zentral an einer Stelle, weniger offene Ports und damit weniger Angriffsfläche.

## Tests

```bash
docker compose up -d
```

| Test | Ergebnis |
|---|---|
| https://wp.localhost | WordPress-Installer erscheint ✅ |
| https://pma.localhost | Passwortabfrage (Basic Auth) erscheint ✅ |
| https://wiki.localhost | Wiki erreichbar (Wiki.js-Einrichtung) ✅ |
| https://grafana.localhost | Grafana Dashboard ✅ |
| http://… (alle vier) | 301-Umleitung auf https ✅ |
| Ports 8080/8081/3000/3001/3306 | nicht mehr erreichbar ✅ |

Schnelltest im Terminal:

```bash
for h in wp pma wiki grafana; do
  curl -sk -o /dev/null -w "$h: %{http_code}\n" https://$h.localhost/
done
```

## Screenshots

### Proxy Manager

| | |
|---|---|
| ![NPM Login](docs/screenshots/07-npm-login.png) | ![NPM Dashboard](docs/screenshots/08-npm-dashboard.png) |
| ![Proxy Hosts](docs/screenshots/09-npm-proxy-hosts.png) | ![Proxy Host Details](docs/screenshots/10-npm-proxy-host-details.png) |
| ![Proxy Host SSL](docs/screenshots/11-npm-proxy-host-ssl.png) | ![Access List](docs/screenshots/12-npm-access-list.png) |

### Dienste über HTTPS

| | |
|---|---|
| ![WordPress](docs/screenshots/01-wordpress-https.png) | ![phpMyAdmin Passwortabfrage](docs/screenshots/02-phpmyadmin-passwortabfrage.png) |
| ![phpMyAdmin](docs/screenshots/03-phpmyadmin-nach-basic-auth.png) | ![Wiki](docs/screenshots/04-wiki-https.png) |
| ![Grafana Login](docs/screenshots/05-grafana-https.png) | ![Grafana Dashboard](docs/screenshots/06-grafana-dashboard.png) |

Das „Nicht sicher“ in der Adressleiste kommt vom selbstsignierten Zertifikat – die Verbindung
ist trotzdem per TLS verschlüsselt.
