# Telegram setup

Lex uses the same bot for two things.

- **Sign-in.** The bot’s login domain tells Telegram where people can
  sign in or link their Telegram account.
- **Group access.** Lex discovers Telegram groups through the bot’s
  webhook and checks who belongs to each connected group.

Sign-in can work even when the webhook is missing. For how group
membership affects access to a space, see [auth.md](auth.md).

## 1. Set up the bot

Run the commands below in Bash from the project root.

1. Send `/newbot` to [@BotFather](https://t.me/BotFather) and follow
   the prompts. Keep the bot’s username and token.
2. Choose a public HTTPS host. For local development, start a
   [Cloudflare Quick Tunnel] in a separate terminal and leave it running.

   ```bash
   cloudflared tunnel --url http://localhost:4000
   ```

3. Send `/setdomain` to @BotFather, select the bot and enter the
   [login domain] without `https://` or a path, e.g. `example.trycloudflare.com`.
4. Generate a webhook secret once. Lex uses it to verify incoming requests.

   ```bash
   openssl rand -hex 32
   ```

5. Fill in these entries in your local `.env`. Keep the token and secret
   private.

   ```dotenv
   PHX_HOST=example.trycloudflare.com
   TELEGRAM_BOT_USERNAME=example_bot
   TELEGRAM_BOT_TOKEN=<token from BotFather>
   TELEGRAM_WEBHOOK_SECRET=<generated secret>
   ```

6. With the project’s direnv hook enabled, reload the environment and
   restart Phoenix.

   ```bash
   direnv reload
   mix phx.server
   ```

Open Lex at the public HTTPS URL. If you already have a Lex account,
sign in to it and choose **Account → Link Telegram**.

## 2. Register the webhook

Each bot has one webhook. Registering a new URL replaces the previous
one, so use separate bots for development and production.

In another Bash terminal with the same environment, register the
[webhook] for just two types of [updates].

- `my_chat_member` tells Lex when the bot joins, leaves or changes roles.
- `chat_member` tells Lex when someone else joins or leaves. Telegram
  sends these updates only when the bot is an administrator.

```bash
curl -sS --config - \
  --data-urlencode 'allowed_updates=["my_chat_member","chat_member"]' <<EOF
url = "https://api.telegram.org/bot${TELEGRAM_BOT_TOKEN:?}/setWebhook"
data = "url=https://${PHX_HOST:?}/webhooks/telegram"
data = "secret_token=${TELEGRAM_WEBHOOK_SECRET:?}"
EOF
```

Telegram should return `"ok":true`.

### Check webhook status

Run [getWebhookInfo][webhook status] to see where Telegram sends events.

```bash
curl -sS --config - <<EOF | jq
url = "https://api.telegram.org/bot${TELEGRAM_BOT_TOKEN:?}/getWebhookInfo"
EOF
```

Check that `result.url` is `https://<your host>/webhooks/telegram` and
`result.allowed_updates` lists both event types.

## 3. Connect a Telegram group to a space

1. Make sure you own the Lex space and the Telegram account linked to
   your Lex account owns the Telegram group.
2. Add the bot to the Telegram group. Choose its role in Telegram.
   - **Member.** Keep [privacy mode] enabled in @BotFather so the bot
     can’t read ordinary conversations. Lex checks membership periodically.
   - **Administrator.** Promote the bot for faster access changes when
     people join or leave. Administrators can read group messages even
     with privacy mode enabled. Lex requests only membership updates.
3. In the Lex space, open **Admin → Access → Telegram groups**.
   Find the group under **Available**, check the role badge and click
   **Connect**.

You can change the bot’s role later without reconnecting the group.
Telegram only [guarantees membership checks] for administrator bots.

## 4. When the tunnel hostname changes

1. Update `PHX_HOST` in `.env`, reload the environment in both Bash
   terminals and restart Phoenix.
2. Update the login domain with `/setdomain` in @BotFather.
3. Repeat [webhook registration](#2-register-the-webhook) with the same
   secret. Check the new URL.
4. If you also use Google sign-in, register
   `https://<new host>/login/google/callback` with Google.

## 5. Troubleshooting

**“Bot domain invalid”**

Check that the hostname in your browser, `PHX_HOST` and the bot’s login
domain all match. Restart Phoenix after changing `PHX_HOST`.

**Group missing from Admin → Access**

Check the ownership requirements in section 3. Being a Telegram group
administrator alone is insufficient. If Lex can’t confirm ownership,
retry later or promote the bot to administrator and retry.

If you added the bot before the webhook worked, check the [webhook
status](#check-webhook-status). For a group you haven’t connected yet,
remove and re-add the bot, then restore its intended role. Look for
these lines in the Phoenix logs.

```text
POST /webhooks/telegram
Sent 200
```

**Pending updates or no requests in Phoenix**

Run the [getWebhookInfo command](#check-webhook-status) in section 2.
Look for `result.pending_update_count` and `result.last_error_message`.
If the count stays above zero, check that the tunnel is running
and Telegram can reach the endpoint without a browser login or prompt.

**Phoenix returns HTTP 403**

Check that Phoenix has `TELEGRAM_WEBHOOK_SECRET` and that the shell
registering the webhook uses the same value. Reload both environments,
restart Phoenix and register the webhook again.

**A connected group shows “Unavailable”**

Check that the bot is still a member or administrator of the Telegram
group. Removing the bot suspends access through that group in every
connected space. Adding it back triggers fresh membership checks.

**Access changes are delayed**

With a member bot, people who join or rejoin a Telegram group may need
to click **Refresh access** on Home. Once Telegram confirms someone has
left, Lex stops checking that person’s membership in the group.

Lex rechecks confirmed members every 15 minutes by default. Failed checks
retry after 1 minute, then 5 minutes, then every 15 minutes. Telegram can
request a longer delay. A successful check keeps the grant valid for
one hour by default.

Configure `:verification_interval` and `:verification_ttl` in seconds
under `:lex`. If many people lose access at once, check the bot’s role,
failed checks and the oldest overdue verification. See [scaling.md](scaling.md).

[Cloudflare Quick Tunnel]: https://developers.cloudflare.com/tunnel/get-started/quick-tunnels/
[login domain]: https://core.telegram.org/widgets/login-legacy
[webhook]: https://core.telegram.org/bots/api#setwebhook
[updates]: https://core.telegram.org/bots/api#update
[webhook status]: https://core.telegram.org/bots/api#getwebhookinfo
[privacy mode]: https://core.telegram.org/bots/features#privacy-mode
[guarantees membership checks]: https://core.telegram.org/bots/api#getchatmember
