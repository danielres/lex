#!/usr/bin/env bash

DATA_URL="https://${PHX_HOST:?}/webhooks/telegram"

echo "DATA_URL: $DATA_URL"
echo "TELEGRAM_WEBHOOK_SECRET: ${TELEGRAM_WEBHOOK_SECRET:0:4}..."

curl -sS --config - \
  --data-urlencode 'allowed_updates=["my_chat_member","chat_member"]' <<EOF
url = "https://api.telegram.org/bot${TELEGRAM_BOT_TOKEN:?}/setWebhook"
data = "url=$DATA_URL"
data = "secret_token=${TELEGRAM_WEBHOOK_SECRET:?}"
EOF
