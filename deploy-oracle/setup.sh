#!/usr/bin/env bash
# Instala o Overleaf CE numa VM Ubuntu ARM (Oracle Always Free) com Docker + Caddy (HTTPS).
# Uso: sudo ./setup.sh <dominio> <dono-github>     ex.: sudo ./setup.sh meu-overleaf.duckdns.org viniciusbacon
# Antes: a imagem arm64 já deve existir (Actions > Build Overleaf CE (arm64)) e o
# pacote ghcr.io/<dono>/overleaf-ce estar público (ou faça `docker login ghcr.io`).
set -euo pipefail

DOMINIO="${1:?uso: setup.sh <dominio> <dono-github>}"
DONO="${2:?uso: setup.sh <dominio> <dono-github>}"
DONO="${DONO,,}"
DIR=/opt/overleaf-toolkit

# --- Docker e Caddy ---
if ! command -v docker >/dev/null; then
  curl -fsSL https://get.docker.com | sh
fi
if ! command -v caddy >/dev/null; then
  apt-get update
  apt-get install -y debian-keyring debian-archive-keyring apt-transport-https curl gpg
  curl -1sLf https://dl.cloudsmith.io/public/caddy/stable/gpg.key | gpg --dearmor -o /usr/share/keyrings/caddy-stable-archive-keyring.gpg
  curl -1sLf https://dl.cloudsmith.io/public/caddy/stable/debian.deb.txt \
    > /etc/apt/sources.list.d/caddy-stable.list
  apt-get update && apt-get install -y caddy
fi

# --- Toolkit oficial ---
[ -d "$DIR" ] || git clone https://github.com/overleaf/toolkit.git "$DIR"
cd "$DIR"
[ -f config/overleaf.rc ] || bin/init

# x86_64 usa a imagem oficial (sharelatex/sharelatex); ARM usa a imagem do fork.
if [ "$(uname -m)" = "aarch64" ]; then
  sed -i "s|^# *OVERLEAF_IMAGE_NAME=.*|OVERLEAF_IMAGE_NAME=ghcr.io/${DONO}/overleaf-ce|" config/overleaf.rc
  echo "arm64" > config/version
fi
sed -i "s|^OVERLEAF_LISTEN_IP=.*|OVERLEAF_LISTEN_IP=127.0.0.1|; s|^OVERLEAF_PORT=.*|OVERLEAF_PORT=8080|" config/overleaf.rc

# --- Variáveis do Overleaf (SMTP vai em /opt/overleaf-toolkit/config/variables.env) ---
sed -i "s|^OVERLEAF_APP_NAME=.*|OVERLEAF_APP_NAME=\"Overleaf do Vini\"|" config/variables.env
grep -q '^OVERLEAF_SITE_URL=' config/variables.env || cat >> config/variables.env <<EOF
OVERLEAF_SITE_URL=https://${DOMINIO}
OVERLEAF_BEHIND_PROXY=true
OVERLEAF_SECURE_COOKIE=true
# Criação de contas só pelo admin (/admin/register); sem cadastro público.
# Preencha o SMTP pra e-mails de convite e redefinição de senha:
# OVERLEAF_EMAIL_FROM_ADDRESS=voce@dominio.com
# OVERLEAF_EMAIL_SMTP_HOST=smtp-relay.brevo.com
# OVERLEAF_EMAIL_SMTP_PORT=587
# OVERLEAF_EMAIL_SMTP_USER=...
# OVERLEAF_EMAIL_SMTP_PASS=...
EOF

# --- Caddy: HTTPS automático (Let's Encrypt) ---
cat > /etc/caddy/Caddyfile <<EOF
${DOMINIO} {
	reverse_proxy 127.0.0.1:8080
}
EOF
systemctl reload caddy || systemctl restart caddy

# --- Firewall do Ubuntu da Oracle (as imagens vêm com iptables restritivo) ---
iptables -I INPUT -p tcp --dport 80 -j ACCEPT || true
iptables -I INPUT -p tcp --dport 443 -j ACCEPT || true
command -v netfilter-persistent >/dev/null && netfilter-persistent save || true

bin/up -d
echo
echo "Subindo (a 1ª vez demora uns minutos). Depois crie o admin em:"
echo "  https://${DOMINIO}/launchpad"
echo "e crie as contas dos colaboradores em  https://${DOMINIO}/admin/register"
echo "Lembre de abrir as portas 80 e 443 também na Security List da VCN (console da Oracle)."
