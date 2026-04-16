#!/usr/bin/env bash
set -euo pipefail

# ─── Цвета ───
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m'

ok()   { echo -e "${GREEN}[✓]${NC} $1"; }
skip() { echo -e "${YELLOW}[–]${NC} $1 (уже сделано)"; }
info() { echo -e "    $1"; }
fail() { echo -e "${RED}[✗]${NC} $1"; exit 1; }

# ─── Проверка root ───
if [[ $EUID -ne 0 ]]; then
  fail "Запусти от root:  sudo bash setup-new-vps.sh"
fi

echo ""
echo "══════════════════════════════════════"
echo "  Настройка нового VPS"
echo "══════════════════════════════════════"
echo ""

# ─── 1. Алиасы в .bashrc ───
BASHRC="/root/.bashrc"

declare -A ALIASES=(
  [c]='clear'
  [dps]='docker ps'
  [dsp]='docker system prune -f -a'
  [dim]='docker images'
)

added_any=false
for name in "${!ALIASES[@]}"; do
  cmd="${ALIASES[$name]}"
  if ! grep -qF "alias ${name}=" "$BASHRC" 2>/dev/null; then
    echo "alias ${name}='${cmd}'" >> "$BASHRC"
    added_any=true
  fi
done

if $added_any; then
  ok "Алиасы добавлены в $BASHRC"
else
  skip "Алиасы в $BASHRC"
fi

# ─── 2. Docker ───
if command -v docker &>/dev/null; then
  skip "Docker ($(docker --version | awk '{print $3}' | tr -d ','))"
else
  info "Удаляю старые пакеты Docker (если есть)..."
  for pkg in docker.io docker-compose docker-compose-v2 docker-doc podman-docker containerd runc; do
    apt remove -y "$pkg" 2>/dev/null || true
  done

  info "Устанавливаю зависимости..."
  apt update -qq
  apt install -y -qq ca-certificates curl >/dev/null

  info "Добавляю GPG-ключ Docker..."
  install -m 0755 -d /etc/apt/keyrings
  curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
  chmod a+r /etc/apt/keyrings/docker.asc

  info "Добавляю репозиторий Docker..."
  tee /etc/apt/sources.list.d/docker.sources >/dev/null <<EOF
Types: deb
URIs: https://download.docker.com/linux/ubuntu
Suites: $(. /etc/os-release && echo "${UBUNTU_CODENAME:-$VERSION_CODENAME}")
Components: stable
Architectures: $(dpkg --print-architecture)
Signed-By: /etc/apt/keyrings/docker.asc
EOF

  info "Устанавливаю Docker Engine..."
  apt update -qq
  apt install -y -qq docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin >/dev/null

  ok "Docker установлен ($(docker --version | awk '{print $3}' | tr -d ','))"
fi

# ─── 3. Пользователь pharaoh ───
USERNAME="pharaoh"

if id "$USERNAME" &>/dev/null; then
  skip "Пользователь $USERNAME"
else
  adduser --disabled-password --gecos "" "$USERNAME"
  ok "Пользователь $USERNAME создан (без пароля)"
fi

# Группы
for group in sudo docker; do
  if id -nG "$USERNAME" | grep -qw "$group"; then
    skip "$USERNAME в группе $group"
  else
    usermod -aG "$group" "$USERNAME"
    ok "$USERNAME добавлен в группу $group"
  fi
done

# ─── 4. Nginx ───
if dpkg -l nginx 2>/dev/null | grep -q '^ii'; then
  skip "Nginx"
else
  info "Устанавливаю Nginx..."
  apt install -y -qq nginx >/dev/null
  ok "Nginx установлен"
fi

# ─── 5. Алиасы для pharaoh ───
USER_BASHRC="/home/${USERNAME}/.bashrc"

added_any=false
for name in "${!ALIASES[@]}"; do
  cmd="${ALIASES[$name]}"
  if ! grep -qF "alias ${name}=" "$USER_BASHRC" 2>/dev/null; then
    echo "alias ${name}='${cmd}'" >> "$USER_BASHRC"
    added_any=true
  fi
done

chown "$USERNAME:$USERNAME" "$USER_BASHRC"

if $added_any; then
  ok "Алиасы скопированы в $USER_BASHRC"
else
  skip "Алиасы в $USER_BASHRC"
fi

# ─── Итог ───
echo ""
echo "══════════════════════════════════════"
echo -e "  ${GREEN}Готово!${NC}"
echo "══════════════════════════════════════"
echo ""
echo -e "  Переключаюсь на ${USERNAME}..."
echo ""

exec su - "$USERNAME"
