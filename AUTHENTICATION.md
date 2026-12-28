# Authentication and space access

## 1. Prepare Lexical

1.1. Use the repository's devenv shell. This branch changes Ash resource
definitions. Generate and review migrations and snapshots before starting the
application. Use a disposable development database for the first run.

1.2. The schema assumes a fresh development dataset. No upgrade or backfill is
included for legacy users or memberships. On a populated system, preserve
the user IDs referenced by existing authorship records and establish explicit
grants for existing non-owner members before enabling enforcement. Review
removal of user display names and hues before applying any generated migration.

1.3. Apply the reviewed migrations to the intended development and test
databases. Run `mix precommit` and the tests in the Telegram package. Provider
credentials are unnecessary for the simulated tests.

## 2. Configure sign-in

2.1. Set the public HTTPS endpoint URL. Register
`https://<host>/login/google/callback` with Google and supply
`GOOGLE_CLIENT_ID` and `GOOGLE_CLIENT_SECRET` at runtime. The callback uses
Assent and resolves a user by provider and subject. Only verified Google
email addresses qualify for whitelist matching. Matching runs at Google sign-in or
linking. If the address changes or loses verification, its grant is revoked on
the next Google authentication. Remove and re-add the entry to allow a new match.

2.2. Configure the Telegram bot login domain for the same host. Set
`TELEGRAM_BOT_TOKEN` and `TELEGRAM_BOT_USERNAME` to the public bot username
(with or without `@`). Supply a separate random `TELEGRAM_WEBHOOK_SECRET`.
Register the bot webhook at `https://<host>/webhooks/telegram` with the
matching secret_token and allowed_updates containing both
`my_chat_member` and `chat_member`. Keep credentials out of version control
and request logs. Exclude callback query strings from reverse-proxy logs. Use a separate bot per environment.

2.3. The sign-in page is `/sign-in`. Development users are available at
`/dev/auth/sign-in` in enabled builds. To use multiple providers, sign in
with the first one, open **Account** from Home or the space navbar and select
**Link Google** or **Link Telegram**. The private page at `/account` also
lists current access sources. The space slug `account` is reserved. Signing in
separately creates independent users. Existing accounts cannot be merged
through this flow.

## 3. Manage spaces

3.1. Create a space, choose a local display name and open **Admin → Access**.
Link Telegram and add the bot as an administrator to a Telegram group that you created.
The group appears automatically under **Available**. Select **Connect**.
Repeat in other spaces you own. A group can supply access to multiple spaces.

3.2. **Disconnect** affects one space. **Disable everywhere** permanently
disables a claimed source across its connected spaces. A source may be
disabled globally only by its claimant through the owner controls.

3.3. Under **Admin → Access** or **Members → Manage access**, add or remove
whitelisted Google account addresses. Share the sign-in address yourself.
The user chooses a space-specific name on first entry. The existing `:invited` membership
state represents pending onboarding, including Telegram eligibility.

3.4. Open **Admin → Privileges** to review how members gained access,
change individual privileges and manage membership status.

3.5. The owner retains access. Other members need an active membership and
at least one current grant. Confirmed loss of the last grant preserves the
profile and authorship and resets privileges to defaults. Administrative
suspension takes precedence over external membership.

3.6. The whitelist records when an address was added in `inserted_at` and
when a verified identity matched it in `matched_at`. The Ash fields map to
the existing invitation table and columns. Add the nullable `memberships.joined_at`
column and the boolean `memberships.onboarding_required` through the normal migration workflow. Reopening onboarding requires acceptance again, even after verification recovers. It records first onboarding
completion for any access source. Older profiles have an unknown join date.

## 4. Verify synchronization

4.1. Verification records persist pending checks. Allow null values in
`access_verifications.next_check_at` before deploying this change. A confirmed
non-member has no scheduled check until discovery or a Telegram join event.
Connecting a group queues discovery for existing Telegram identities.
The default interval for confirmed members is
900 seconds and the maximum verification age is 3600 seconds. Configure
`:verification_interval` and `:verification_ttl` under `:lex` in seconds.
Retries use 60, 300 and 900 seconds, subject to provider rate limits.
Discovery preserves outstanding retries and checks that are already due.
The expiry worker checks every 30 seconds, even without a bot token. Eligibility queries apply the
cutoff directly. Temporary expiry preserves privileges until a confirmed loss.

4.2. Watch for stale-verification and verification-failure warnings. Check the
webhook secret, bot administrator status and worker health.
Signing in automatically queues checks for the linked Telegram identity.
Linked users can also select **Refresh access** beside **Your spaces** on Home
if a Telegram join event was missed. The button has a 30-second cooldown.
The worker is disabled in tests. Use one application node for the initial
rollout. Queue polling and live cursor allocation currently run per node.

4.3. Exercise two groups and two spaces with an independent test account.
Connect the first group to both spaces and the second to only one. Remove
the user from the first group with both editors open. Only the space without
another grant should close. Remove the final grant and verify that rejoining
restores the original profile with default privileges. Repeat with a whitelisted
email address, an owner suspension, and a temporary verification outage.

## 5. Review the change

5.1. Inspect the complete series with `git diff 456485f..HEAD` or read the
commits in order with `git log --oneline --reverse 456485f..HEAD`.

5.2. The reusable Telegram strategy lives in
`packages/ash_authentication_telegram`. Lexical owns account resolution,
provider linking and the access domain. Cursor colors are ephemeral and
allocated per live collaboration room.
