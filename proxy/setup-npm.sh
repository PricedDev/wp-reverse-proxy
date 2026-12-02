#!/usr/bin/env bash
# Richtet den Nginx Proxy Manager per API genauso ein, wie es in der UI (http://localhost:81)
# von Hand geht: Zertifikat hochladen, Access List für phpMyAdmin, vier Proxy Hosts.
# Aufruf (nach "docker compose up -d"):  ./proxy/setup-npm.sh
set -euo pipefail
cd "$(dirname "$0")"

API=http://127.0.0.1:81/api
NPM_USER=admin@example.com
NPM_PASS=npm-demo-pass
PMA_USER=pmaadmin
PMA_PASS=pma-demo-pass

# 1. Selbstsigniertes Zertifikat erzeugen (falls noch nicht vorhanden)
if [ ! -f certs/localhost.crt ]; then
  mkdir -p certs
  openssl req -x509 -newkey rsa:2048 -nodes -days 825 \
    -keyout certs/localhost.key -out certs/localhost.crt \
    -subj "/CN=wp.localhost/O=WP-Umgebung (lokal)" \
    -addext "subjectAltName=DNS:wp.localhost,DNS:pma.localhost,DNS:wiki.localhost,DNS:grafana.localhost,DNS:npm.localhost"
fi

# 2. Anmelden (warten, bis die NPM-API bereit ist)
for _ in $(seq 1 30); do
  TOKEN=$(curl -sf "$API/tokens" -H 'Content-Type: application/json' \
    -d "{\"identity\":\"$NPM_USER\",\"secret\":\"$NPM_PASS\"}" | jq -r .token) && break
  sleep 2
done
[ -n "${TOKEN:-}" ] || { echo "NPM-API nicht erreichbar"; exit 1; }
auth=(-H "Authorization: Bearer $TOKEN")
json=(-H 'Content-Type: application/json')

# 3. Zertifikat als "Custom Certificate" anlegen und hochladen
CERT_ID=$(curl -sf "${auth[@]}" "$API/nginx/certificates" | jq -r '.[] | select(.nice_name=="localhost (self-signed)") | .id' | head -1)
if [ -z "$CERT_ID" ]; then
  CERT_ID=$(curl -sf "${auth[@]}" "${json[@]}" "$API/nginx/certificates" \
    -d '{"provider":"other","nice_name":"localhost (self-signed)"}' | jq -r .id)
  curl -sf "${auth[@]}" "$API/nginx/certificates/$CERT_ID/upload" \
    -F certificate=@certs/localhost.crt -F certificate_key=@certs/localhost.key >/dev/null
fi
echo "Zertifikat: ID $CERT_ID"

# 4. Access List (Basic Auth) für phpMyAdmin
ACL_ID=$(curl -sf "${auth[@]}" "$API/nginx/access-lists" | jq -r '.[] | select(.name=="phpMyAdmin Basic Auth") | .id' | head -1)
if [ -z "$ACL_ID" ]; then
  ACL_ID=$(curl -sf "${auth[@]}" "${json[@]}" "$API/nginx/access-lists" -d "{
    \"name\":\"phpMyAdmin Basic Auth\",\"satisfy_any\":false,\"pass_auth\":false,
    \"items\":[{\"username\":\"$PMA_USER\",\"password\":\"$PMA_PASS\"}],
    \"clients\":[{\"address\":\"all\",\"directive\":\"allow\"}]}" | jq -r .id)
fi
echo "Access List: ID $ACL_ID"

# 5. Proxy Hosts: Domain -> Container:Port, SSL erzwungen (HTTP -> HTTPS)
add_host() { # domain host port access_list_id
  if curl -sf "${auth[@]}" "$API/nginx/proxy-hosts" | jq -e ".[] | select(.domain_names[0]==\"$1\")" >/dev/null; then
    echo "Proxy Host $1 existiert bereits"; return
  fi
  curl -sf "${auth[@]}" "${json[@]}" "$API/nginx/proxy-hosts" -d "{
    \"domain_names\":[\"$1\"],\"forward_scheme\":\"http\",\"forward_host\":\"$2\",\"forward_port\":$3,
    \"access_list_id\":$4,\"certificate_id\":$CERT_ID,\"ssl_forced\":true,\"http2_support\":true,
    \"hsts_enabled\":false,\"block_exploits\":true,\"allow_websocket_upgrade\":true,
    \"caching_enabled\":false,\"advanced_config\":\"\",\"locations\":[],\"meta\":{}}" >/dev/null
  echo "Proxy Host $1 -> $2:$3 angelegt"
}
add_host wp.localhost      wordpress  80   0
add_host pma.localhost     phpmyadmin 80   "$ACL_ID"
add_host wiki.localhost    wiki       3000 0
add_host grafana.localhost grafana    3000 0
