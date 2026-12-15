#!/usr/bin/env bash
# Деплой / первичный запуск продакшн-стенда
# Запускать с самого сервера 192.168.2.122 из директории репозитория

set -euo pipefail

cd "$(dirname "$0")"

# --- проверки до любых действий ---

if ! command -v docker >/dev/null 2>&1; then
    echo "❌ Docker не установлен. См. README.md → установка."
    exit 1
fi

if ! docker compose version >/dev/null 2>&1; then
    echo "❌ Docker Compose v2 не найден. См. README.md → установка."
    exit 1
fi

if [ ! -f .env ]; then
    echo "❌ .env не найден. Скопируй .env.example в .env и заполни."
    echo "   cp .env.example .env && \${EDITOR:-nano} .env"
    exit 1
fi

# --- подгружаем .env чтобы убедиться, что всё задано ---

set -a
# shellcheck disable=SC1091
source .env
set +a

: "${GHCR_OWNER:?не задан в .env}"
: "${DB_PASSWORD:?не задан в .env}"
: "${API_TOKEN:?не задан в .env}"
: "${MAX_BOT_TOKEN:?не задан в .env}"

if [ "$DB_PASSWORD" = "CHANGE_ME" ] || [ "$API_TOKEN" = "CHANGE_ME" ] || [ "$MAX_BOT_TOKEN" = "CHANGE_ME" ]; then
    echo "❌ В .env остались значения CHANGE_ME. Подставь реальные секреты."
    exit 1
fi

# --- логин в GHCR (если образы приватные) ---

if [ -n "${GHCR_TOKEN:-}" ] && [ -n "${GHCR_USER:-}" ]; then
    echo "→ Логин в ghcr.io..."
    echo "$GHCR_TOKEN" | docker login ghcr.io -u "$GHCR_USER" --password-stdin
fi

# --- preflight: virtual-disk RO bind (no remount, no auto-create) ---

if [ ! -d /mnt/vdisk2 ]; then
    echo "  ✗ virtual-disk bind source missing (host RO mount required)"
    exit 1
fi
if ! findmnt -n -o OPTIONS /mnt/vdisk2 2>/dev/null | grep -Eq '(^|,)ro(,|$)'; then
    echo "  ✗ virtual-disk host mount is not read-only"
    exit 1
fi
echo "  ✓ virtual-disk host RO mount present"

# --- собственно деплой ---

echo "→ Пулл новых образов..."
docker compose pull

echo "→ Запуск/перезапуск сервисов..."
docker compose up -d

echo "→ Очистка образов без тегов..."
docker image prune -f >/dev/null

# --- health check ---

# проверка, что бот не упал и тоже в running
if [ "$(docker inspect -f '{{.State.Status}}' medkvadrat-max-bot 2>/dev/null)" != "running" ]; then
    echo "  ✗ max-bot не в состоянии running"
    docker compose logs max-bot --tail=50
    exit 1
fi
echo "  ✓ max-bot в running"

if [ "$(docker inspect -f '{{.State.Status}}' medkvadrat-staff-dash-proxy 2>/dev/null)" != "running" ]; then
    echo "  ✗ staff-dash-proxy не в состоянии running"
    docker compose logs staff-dash-proxy --tail=50
    exit 1
fi
echo "  ✓ staff-dash-proxy в running"

if ! ss -lnt | grep -q '127.0.0.1:8082'; then
    echo "  ✗ api-gateway не слушает loopback :8082"
    exit 1
fi
echo "  ✓ api-gateway loopback :8082"

echo ""
echo "✓ Деплой завершён"
echo ""
docker compose ps
