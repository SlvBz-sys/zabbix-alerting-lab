#!/usr/bin/env bash
# Проверка доставки в self-hosted ntfy: публикация тестового JSON и (опционально)
# чтение из топика пользователем monitor.
#
# Пример:
#   NTFY_TOKEN='<токен zabbix>' scripts/test-ntfy.sh \
#     --url http://127.0.0.1:2586 --topic zabbix-alerts
#
#   NTFY_TOKEN='<токен zabbix>' NTFY_USER=monitor NTFY_PASS='<пароль monitor>' \
#     scripts/test-ntfy.sh --url http://127.0.0.1:2586 --topic zabbix-alerts --read
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: test-ntfy.sh --url URL --topic TOPIC [--read] [--title TEXT] [--message TEXT]

  --url URL       базовый URL ntfy (например, http://127.0.0.1:2586)
  --topic TOPIC   топик (например, zabbix-alerts)
  --read          дополнительно прочитать сообщение из топика (нужны NTFY_USER и NTFY_PASS)
  --title TEXT    заголовок тестового уведомления (по умолчанию "Zabbix test")
  --message TEXT  текст уведомления

Переменные окружения:
  NTFY_TOKEN      токен пользователя zabbix (право записи в топик); если не задан — без Authorization
  NTFY_USER       пользователь с правом чтения (для --read), например monitor
  NTFY_PASS       пароль пользователя для --read
EOF
}

die() { echo "test-ntfy: $*" >&2; exit 1; }

URL=""
TOPIC=""
READ=0
TITLE="Zabbix test"
MESSAGE="Test notification from zabbix-alerting-lab"
while [[ $# -gt 0 ]]; do
  case "$1" in
    --url) [[ $# -ge 2 ]] || die "--url требует значение"; URL=$2; shift 2 ;;
    --topic) [[ $# -ge 2 ]] || die "--topic требует значение"; TOPIC=$2; shift 2 ;;
    --read) READ=1; shift ;;
    --title) [[ $# -ge 2 ]] || die "--title требует значение"; TITLE=$2; shift 2 ;;
    --message) [[ $# -ge 2 ]] || die "--message требует значение"; MESSAGE=$2; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) die "неизвестный аргумент: $1" ;;
  esac
done

[[ -n "$URL" ]] || { usage >&2; die "не указан --url"; }
[[ -n "$TOPIC" ]] || { usage >&2; die "не указан --topic"; }
command -v curl >/dev/null || die "нужен curl"

# JSON собираем через python3, чтобы не ломаться на кавычках в тексте.
payload=$(python3 - "$TOPIC" "$TITLE" "$MESSAGE" <<'PY'
import json, sys
topic, title, message = sys.argv[1:4]
print(json.dumps({
    "topic": topic,
    "title": title,
    "message": message,
    "priority": 3,
    "tags": ["zabbix", "test"],
}))
PY
)

AUTH=()
if [[ -n "${NTFY_TOKEN:-}" ]]; then
  AUTH=(-H "Authorization: Bearer ${NTFY_TOKEN}")
fi

http_code=$(curl -sS -o /tmp/ntfy-test-response.txt -w '%{http_code}' \
  -X POST -H 'Content-Type: application/json' "${AUTH[@]}" \
  -d "$payload" "${URL%/}/")
[[ "$http_code" == "200" ]] || { cat /tmp/ntfy-test-response.txt >&2; die "publish failed: HTTP $http_code"; }
echo "publish OK: HTTP $http_code"

if [[ "$READ" == "1" ]]; then
  [[ -n "${NTFY_USER:-}" && -n "${NTFY_PASS:-}" ]] || die "для --read нужны NTFY_USER и NTFY_PASS"
  body=$(curl -sS -u "${NTFY_USER}:${NTFY_PASS}" "${URL%/}/${TOPIC}/json?poll=1&since=1m")
  if grep -q '"topic":"'"$TOPIC"'"' <<< "$body"; then
    echo "read OK: message is visible in topic $TOPIC"
  else
    echo "read FAILED: message not found in topic $TOPIC" >&2
    exit 1
  fi
fi
