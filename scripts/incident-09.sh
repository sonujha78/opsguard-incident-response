#!/usr/bin/env bash
# Incident 9: expired TLS certificate, on a throwaway Nginx at port 8443.
set -uo pipefail
dir=$(mktemp -d)
trap 'docker rm -f opsguard-tls >/dev/null 2>&1; rm -rf "$dir"' EXIT

cert() {
  openssl req -x509 -newkey rsa:2048 -nodes -keyout "$dir/tls.key" -out "$dir/tls.crt" \
    -subj /CN=localhost -addext "subjectAltName=DNS:localhost" "$@" 2>/dev/null
}
check() {
  openssl x509 -in "$dir/tls.crt" -noout -enddate
  openssl x509 -in "$dir/tls.crt" -noout -checkend 604800
  curl -sS --cacert "$dir/tls.crt" -o /dev/null -w 'HTTP %{http_code}\n' https://localhost:8443/
}

cat > "$dir/tls.conf" << 'CONF'
server {
    listen 443 ssl;
    ssl_certificate /etc/nginx/conf.d/tls.crt;
    ssl_certificate_key /etc/nginx/conf.d/tls.key;
    location / { return 200 "ok\n"; }
}
CONF

cert -not_before 20250101000000Z -not_after 20250102000000Z
docker run -d --name opsguard-tls -p 127.0.0.1:8443:443 -v "$dir:/etc/nginx/conf.d:ro" nginx:1.28-alpine >/dev/null
sleep 2
echo "== 1. expired certificate"; check
echo "== 2. renew and reload"
cert -days 90
docker exec opsguard-tls nginx -s reload 2>/dev/null
sleep 2
check
