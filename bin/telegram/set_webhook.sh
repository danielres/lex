#!/usr/bin/env bash

URL="https://api.telegram.org/bot${TELEGRAM_BOT_TOKEN:?}/setWebhook"
DATA_URL="url=https://${PHX_HOST:?}/webhooks/telegram"

echo "URL: $URL"
echo "DATA_URL: $DATA_URL"
echo "TELEGRAM_WEBHOOK_SECRET: ${TELEGRAM_WEBHOOK_SECRET:0:4}..."

curl -sS --config - \
  --data-urlencode 'allowed_updates=["my_chat_member","chat_member"]' <<EOF
url = "https://api.telegram.org/bot${TELEGRAM_BOT_TOKEN:?}/setWebhook"
data = "url=https://${PHX_HOST:?}/webhooks/telegram"
data = "secret_token=${TELEGRAM_WEBHOOK_SECRET:?}"
EOF
