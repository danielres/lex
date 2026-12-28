# Authentication and space access

Alice can sign in successfully and see **no spaces**. Bob can leave a
Telegram group and **keep his space**. Charlie can disable Bob even if
Telegram still confirms that he belongs to the group.

Those outcomes follow from four separate decisions.

| Question | Authority |
| --- | --- |
| Who signed in? | An external identity resolves to one Lex user. |
| Why can this user join this space? | Space ownership or at least one current grant. |
| Can they enter now? | Their membership must be active and they must still be eligible. |
| What can they do inside? | The space-local membership's privileges and the resource's Ash policies. |

Jump to [example journeys](#2-example-journeys), [membership states](#3-membership-states),
[code map](#4-code-map) or [setup and operations](#5-setup-and-operations).
See [scaling.md](scaling.md) for queue capacity, transactions and deployment limits.

## 1. The records behind a space

```mermaid
erDiagram
    User ||--o{ ExternalIdentity : links
    User ||--o{ Membership : has
    Space ||--o{ Membership : contains
    User ||--o{ Grant : receives
    Space ||--o{ WhitelistedEmail : lists
    WhitelistedEmail o|--o| Grant : matches
    Space o|--o{ Grant : direct
    Source o|--o{ Grant : group
    Source ||--o{ SpaceSource : connects
    Space ||--o{ SpaceSource : accepts
    ExternalIdentity ||--o{ Verification : checks
    Source ||--o{ Verification : checks
```

1. **User** is a global account. **ExternalIdentity** stores a provider and
   its stable subject. Each subject belongs to one user within that provider.
   A user can link one identity per provider. Names and email addresses are
   unsuitable as identity keys.
2. **Membership** is the user's profile in one space. It carries their local
   display name, slug, first join date, status and privileges. Preserve this
   record when access ends so authorship and the profile survive.
3. **Grant** records a reason for eligibility. Each grant targets either one
   space directly or one source. A matched **WhitelistedEmail** creates a
   direct grant. The owner is eligible through ownership alone.
4. **Source** represents a Telegram group. **SpaceSource** connects that
   group to a space. One group grant can therefore make several spaces
   available. Multiple groups can independently provide the same space.
5. **Verification** tracks the next check, failed attempts and webhook
   cursor for an identity–group pair. Its existence says nothing about
   eligibility. The grant's `last_verified_at` determines freshness.

A source grant counts only while unrevoked, recently verified, connected
through an enabled link and backed by an available, enabled source. Direct
grants count until revoked. [Lex.Access](lib/lex/access.ex) owns these rules.

## 2. Example journeys

### 2.1. Alice chooses Continue with Google

1. Charlie has added Alice's address in **Admin → Access**. A member with
   `manage_members` can also use **Members → Manage access**. Adding an
   address records `inserted_at`. Charlie shares the sign-in link himself.
2. Alice posts to `/login/google`. [ProviderController](lib/lex_web/controllers/provider_controller.ex)
   stores the provider, current actor and login state in the session. Assent
   sends Alice to Google and handles the return to `/login/google/callback`.
3. [Identities.resolve/4](lib/lex/accounts/identities.ex) finds Alice by
   Google's subject or creates her user and identity. It updates her claims.
4. [WhitelistedEmails.sync_google/1](lib/lex/access/whitelisted_emails.ex)
   matches her verified address against pending entries across spaces.
   Each match records `matched_at` and the user, creates a grant and
   reconciles the membership. An unmatched address still permits sign-in.
5. Lex renews the session and redirects Alice to her saved destination or
   Home. Her new space offers **Choose a display name**. On acceptance,
   Lex rechecks eligibility and activates her membership.

Matching runs at Google authentication, including linking. Adding an address
after Alice signed in requires another Google sign-in. If the address changes
or loses verification, the next Google authentication revokes its old grant.
A matched entry stays bound to its original match. Remove and re-add it to
allow a new match. Refreshing Telegram access does not recheck Google.

### 2.2. Bob chooses Continue with Telegram

1. Lex starts a login at `/login/telegram`. Telegram returns Bob to
   `/sign-in?state=…` with signed data in the URL fragment.
2. [telegramCallback.js](assets/js/telegramCallback.js) clears the browser
   URL and posts the fields, state and CSRF token to `/login/telegram/callback`.
3. The controller checks the pending provider, actor and state. The
   [Telegram strategy](packages/ash_authentication_telegram/README.md)
   verifies the signed response through Assent with a 60-second window.
   The resolver rejects a reused or older authentication timestamp.
4. Once authentication succeeds, [Sync.refresh_user/1](lib/lex/access/telegram/sync.ex)
   queues group checks. This also happens after Google authentication if
   the same Lex account has Telegram linked.
5. Bob may reach Home before the worker finishes. A confirmed membership
   creates a group grant. Reconciliation provisions any newly eligible
   memberships and [HomeLive](lib/lex_web/live/home_live.ex) reloads the list
   on membership notifications.

### 2.3. Alice links Telegram to her existing account

Alice signs in with Google, opens **Account** from Home or the space navbar
and selects **Link Telegram**. The session binds this request to her current
user. Successful linking returns her to `/account`, where she can inspect
identities, spaces and access sources privately.

Starting a separate sign-in while signed out can create a second account.
Lex rejects linking a Telegram subject already owned by another user.
There is no account merge in this flow. The space slug `account` is reserved.

### 2.4. Charlie connects a Telegram group

**Prerequisites.** Charlie owns the Lex space, has linked Telegram and is the
Telegram group's creator as reported by Telegram. The bot must be a group
administrator. Making Charlie a group administrator alone is insufficient.

1. Charlie adds or promotes the bot. Telegram sends `my_chat_member` to
   `/webhooks/telegram`. [TelegramWebhookController](lib/lex_web/controllers/telegram_webhook_controller.ex)
   checks the configured secret. [Bot](lib/lex/access/telegram/bot.ex)
   records the group's availability and broadcasts a discovery update.
2. In **Admin → Access**, [AdminLive](lib/lex_web/live/admin_live.ex) loads
   connected groups and discovers available ones asynchronously.
   [Groups.discover/2](lib/lex/access/telegram/groups.ex) checks Charlie's
   creator status for each candidate. A group claimed by someone else is excluded.
3. Charlie selects **Connect**. Lex verifies creator status again, locks
   the source, checks ownership and availability, claims it if necessary,
   and enables the space connection. Existing grants are reconciled.
4. Lex queues discovery for linked Telegram identities, including people who
   joined before the bot arrived. Charlie can connect the same group to
   another space he owns.

**Disconnect** removes this route into one space. **Disable everywhere**
permanently disables the source across connected spaces and requires the
claimant. Losing bot administrator status instead invalidates previous
verification. Restoring bot access requires fresh membership checks.

### 2.5. Bob joins, leaves and returns

Suppose Garden accepts both Hikers and Cyclists. Workshop accepts only Hikers.

| Event | Garden | Workshop |
| --- | --- | --- |
| Bob joins Hikers and completes onboarding in both spaces | Active | Active |
| He also joins Cyclists | Two grants | One grant |
| He leaves Hikers | Active through Cyclists | Inactive |
| He leaves Cyclists | Inactive | Inactive |
| He rejoins Hikers | Existing profile, default privileges | Existing profile, default privileges |

A `chat_member` event identifies the group and person. For a known source and
linked identity, `Sync.observe/4` records the observation. A confirmed departure
revokes that group grant. Lex recomputes eligibility separately for each
affected space. The example assumes no other grants or administrative blocks.

If a join event was missed, Bob can sign in again or use **Refresh access**
beside **Your spaces**. Linked users see a 30-second button cooldown. This
queues discovery and preserves outstanding retries. Confirmed non-members
have no recurring check. A missed departure can be detected by the next
successful renewal. Delayed webhooks can temporarily disagree with polling.

### 2.6. Telegram stops responding

A timeout, unknown response or rate limit schedules a retry. The grant stays
usable until its last successful verification ages out. If Bob has no other
valid grant, he temporarily loses access but keeps his privileges. A successful
renewal restores eligibility. A confirmed departure from the last qualifying
group resets privileges. A valid Google grant keeps him eligible throughout.

### 2.7. Charlie disables Bob

In **Admin → Privileges**, Charlie disables Bob's active membership. Lex
resets the privileges and leaves the profile intact. A group renewal cannot
reactivate Bob. Charlie must **Reopen onboarding**, and Bob must still be
eligible and accept again. The same explicit reopening is required after a
user declines. Reopening alone creates no grant.

## 3. Membership states

```mermaid
stateDiagram-v2
    state eligible <<choice>>
    [*] --> invited: owner or first eligibility
    invited --> active: accept while eligible
    invited --> declined: decline
    active --> disabled: administrative suspension
    disabled --> invited: reopen onboarding
    declined --> invited: reopen onboarding
    active --> unverified: external proof expires
    invited --> unverified: external proof expires
    active --> inactive: last grant lost
    invited --> inactive: last grant lost
    unverified --> inactive: loss confirmed
    inactive --> unverified: pending external proof
    unverified --> eligible: proof restored
    inactive --> eligible: access regained
    eligible --> invited: onboarding required
    eligible --> active: already accepted
```

The diamond represents a decision made during reconciliation. Ownership guarantees
eligibility. Owners still complete onboarding and cannot decline or be disabled.

| Stored status | What the user can do |
| --- | --- |
| `:invited` | Choose a local name and accept while eligible. Non-owners may decline. |
| `:active` | Enter while eligible. Ash policies govern individual actions. |
| `:declined` | Wait for explicit reopening. |
| `:disabled` | Wait for an administrator to reopen onboarding. |
| `:unverified` | Wait for verification or another valid grant. Privileges survive. |
| `:inactive` | Regain eligibility. Confirmed loss resets privileges to `edit_own_member_page`. |

`joined_at` records the first completed onboarding. Older profiles may have
an unknown join date. `onboarding_required` remembers whether acceptance is
pending even across expiry and recovery. A profile slug alone cannot answer
that question.

## 4. Code map

| Starting question | Follow this code |
| --- | --- |
| Where does a login start? | [Router](lib/lex_web/router.ex), [ProviderConfig](lib/lex_web/provider_config.ex), [ProviderController](lib/lex_web/controllers/provider_controller.ex) |
| Who owns the provider subject? | [ExternalIdentity](lib/lex/accounts/external_identity.ex) and [Identities](lib/lex/accounts/identities.ex) |
| Why is a space listed? | [Access](lib/lex/access.ex), [Membership](lib/lex/accounts/membership.ex) and [Account](lib/lex/access/account.ex) |
| Can a member perform an action? | [Membership.Permissions](lib/lex/accounts/membership/permissions.ex) and the target resource's Ash policies |
| Why did a group grant change? | [Provider](lib/lex/access/telegram/provider.ex), [Sync](lib/lex/access/telegram/sync.ex), [SourceGrants](lib/lex/access/source_grants.ex) |
| Why did a membership change? | [Reconciliation.transition/2](lib/lex/access/reconciliation.ex) and [OnboardingLive](lib/lex_web/live/onboarding_live.ex) |
| Why did an open page close? | [LiveSpaceAccess](lib/lex_web/router/live_space_access.ex) and [CollaborationChannel](lib/lex_web/channels/collaboration_channel.ex) |

`Reconciliation.apply_changes/1` runs the grant change and membership updates
in one transaction. Its callback returns affected user and space IDs. After
commit it publishes account changes and dispatches Ash notifications.
Open space views and collaboration channels recheck access. UI visibility
alone never authorizes a write.

## 5. Setup and operations

### 5.1. Database

Use the repository's devenv shell. Generate and review Ash migrations and
snapshots, then apply them to the intended development and test databases.
Start with disposable data. Verify that `memberships.joined_at` and
`access_verifications.next_check_at` allow nulls. The latter represents
an idle job. The whitelist uses the existing invitation table and columns.

There is no automatic legacy backfill. Before enforcing grants on a populated
system, preserve user IDs referenced by authorship, establish grants for
non-owners and review removal of old user names and hues. The default for
`onboarding_required` is true. Set it to false for existing members who have
completed onboarding unless they need to accept again.

### 5.2. Providers

| Setting | Purpose |
| --- | --- |
| Public endpoint | Use the public HTTPS host for callbacks. |
| `GOOGLE_CLIENT_ID`, `GOOGLE_CLIENT_SECRET` | Register `https://<host>/login/google/callback` with Google. |
| `TELEGRAM_BOT_TOKEN` | Private token for Telegram login and membership checks. |
| `TELEGRAM_BOT_USERNAME` | Public username with or without the leading @. Configure the bot login domain for the same host. |
| `TELEGRAM_WEBHOOK_SECRET` | Separate random secret matching the webhook's `secret_token`. |

Register `https://<host>/webhooks/telegram` with both `my_chat_member` and
`chat_member` in `allowed_updates`. Use a separate bot per environment. Keep
credentials out of version control and logs. Exclude callback query strings
from reverse-proxy logs. The sign-in page is `/sign-in`. Development builds
with local accounts enabled also expose `/dev/auth/sign-in`.

**Trust assumption.** Lex accepts Google's verified-email claim for whitelist
matching in trusted communities. [Google warns](https://developers.google.com/identity/gsi/web/guides/verify-google-id-token)
that ownership of a third-party address may have changed since verification.
There is no independent email challenge or continuous Google ownership check.
The reusable Telegram package handles login proofs. Lex owns the account,
group connections, grants and permissions.

### 5.3. Verification and troubleshooting

- Configure `:verification_interval` and `:verification_ttl` under `:lex` in
  seconds. Defaults are 900 and 3,600. Retries wait 60, 300, then 900 seconds
  or longer if Telegram requests it. Keep enough margin for retries.
- Eligibility queries enforce the cutoff immediately. The expiry worker
  checks every 30 seconds even without a bot token. Tests disable both workers
  via `:telegram_sync`. Start with one application node.
- **Missing group in Admin.** Check the linked identity, creator status,
  bot administrator status, webhook secret and allowed updates.
- **Missing space on Home.** Inspect the account's providers, grants, group
  connections, last verification and membership status. Refresh Telegram
  access or authenticate again with Google as appropriate.
- **Many spaces disappearing together.** Check stale-verification warnings,
  failed tasks and the oldest due check. See [scaling.md](scaling.md).

### 5.4. Validation

Run `mix precommit` in the project and run the Telegram package's tests in
its directory. Simulated tests need no real provider credentials. Use the
two-group example above as a manual check with two open editors. Verify that
only the affected space closes, then repeat with a whitelist grant, a temporary
outage and a suspended membership. Check profile identity, first join date
and privileges on return.

For the original authentication series, inspect `git diff 456485f..f6e703b`
or `git log --oneline --reverse 456485f..f6e703b`.
