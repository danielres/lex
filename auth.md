# Authentication and space access

## 1. The big picture

- One Lex account per user
- One or more external identities per account (Google, Telegram)
- One membership for each space the user has joined

Alice can link Google and Telegram to the same account. Her display name
and privileges can differ by space.

```text
External identities
  Google account   ──┐                      ┌── Gardeners space (Alice)
                     ├─ Alice's Lex account ┤
  Telegram account ──┘                      └── Runners space   (Ali)
```

When Alice signs in, Lex matches her Google or Telegram identity to her
Lex account. She can sign in even if she has no spaces.

A **grant** gives someone permission to join a space.

Alice receives a grant in either of these cases.

- Her verified Google email matches a whitelisted address.
- Telegram confirms she belongs to a connected Telegram group.

Lex creates Alice’s membership only when she joins the space.
Alice can ignore spaces she doesn’t want to join.

**Space owners can always join their own spaces.**
Their membership can’t be disabled.

Everyone else needs both of the following to enter a space.

1. At least one valid **grant**.
2. An active membership in that space.

If an administrator disables Alice’s membership, she loses access to that
space even if her grant is still valid.

Regular members never see Alice’s account details. Her membership is her
public persona within each space.

## 2. How people join

### 2.1. Alice chooses "Continue with Google"

1. Charlie owns the Gardeners space. He whitelists Alice’s email.
2. Alice signs in with Google using that email.
3. Alice can now join the Gardeners space.

The whitelist shows **Invited** until the account linked to that email
has joined the space. **Joined** means the person has joined before,
even if their membership is now disabled.

### 2.2. Charlie connects the Hikers Telegram group to the Gardeners space

Before connecting the group, Charlie must meet three requirements.

- Own the Gardeners space.
- Be the creator of the Hikers Telegram group.
- Link Telegram to his Lex account.

1. Charlie adds the Lex bot to the Hikers Telegram group.
2. In the Gardeners space, he opens **Admin → Access** and clicks "Connect"
   next to the Hikers Telegram group.

Anyone in the Hikers Telegram group can now join the Gardeners space.

> Lex currently requires the bot to be a group administrator.
> [Support for both bot roles](#33-telegram-bot-roles) is planned.

### 2.3. Bob chooses "Continue with Telegram"

1. Bob belongs to the Hikers Telegram group.
2. Bob signs in with Telegram.
3. Once Telegram confirms his membership in the Hikers Telegram group,
   Bob can join the Gardeners space.

### 2.4. Alice adds a second sign-in method

1. Alice signs in with Google.
2. In **Account**, she clicks "Link Telegram".

Both sign-in methods now open Alice’s existing Lex account.

Choosing "Continue with Telegram" while signed out can create a second
account. Lex can’t merge accounts.

## 3. What happens when access changes

### 3.1. Bob leaves a Telegram group

Two Telegram groups give Bob access to the Gardeners space.

1. Bob leaves the Hikers Telegram group. He keeps access through the
   Cyclists Telegram group.
2. Bob leaves the Cyclists Telegram group. He loses access to
   the Gardeners space.

Bob’s profile and ratings remain visible. If he rejoins either Telegram
group, he can enter the Gardeners space again with the same privileges.

### 3.2. What if Bob still belongs to the Telegram group?

**Telegram stops responding.** By default, Bob’s grant remains valid for
one hour after the last successful check. If it expires and Bob has no
other grant, he temporarily loses access. He keeps his privileges.

**Charlie disables Bob’s membership in the Gardeners space.** Bob loses
access immediately. His profile and ratings are hidden. Rejoining a
Telegram group won’t restore access.

Charlie can click "Enable" under **Admin → Privileges**. If Bob has a
valid grant, he can enter again without rejoining the space. His privileges
stay unchanged unless an administrator edits them.

### 3.3. Telegram bot roles

**Planned behavior.** Charlie can change the bot’s role in Telegram
without reconnecting the group or interrupting anyone’s access.

- **Member.** With [privacy mode] enabled, the bot can’t read ordinary
  conversations. Lex checks membership periodically. New members may need
  to click "Refresh access" on Home.
- **Administrator.** The bot can read group messages. Telegram also sends
  [membership updates], so access usually changes immediately.

Telegram only [guarantees membership lookups] for administrator bots.
With a member bot, failed checks can delay or interrupt access.

### 3.4. What if Charlie disconnects the Hikers Telegram group?

- **Disconnect** ends access through that group for one space.
- **Removing the bot** suspends access through that Telegram group.

Other grants still count in each space.

## 4. Where to look in the code

- **Which account did Alice sign in to?**
  - [ProviderController] handles sign-in.
  - [Identities] finds Alice by provider and provider user ID.

- **Why can Alice join a space?**
  - [Access] checks ownership, [email grants] and [Telegram grants].

- **Who can connect a Telegram group?**
  - [Groups] checks who owns the space and who created the Telegram group.
  - [Bot] tracks the bot’s status in the group.

- **How does Lex know Bob still belongs to the Hikers Telegram group?**
  - [Sync] checks membership periodically and handles Telegram updates.

- **Why did Bob lose access?**
  - [Changes] notifies affected accounts after grant changes.
  - [Open views] and [editors] recheck grants and [memberships].

- **Can Alice edit a page?**
  - Check [membership permissions] and the page’s Ash policies.

## 5. Configuration and troubleshooting

### 5.1. Provider setup

Use the public HTTPS host for callbacks and a separate bot per environment.
Keep secrets and callback query strings out of logs.

- **Google**
  - Set `GOOGLE_CLIENT_ID` and `GOOGLE_CLIENT_SECRET`.
  - Register `https://<host>/login/google/callback`.

- **Telegram login**
  - Set `TELEGRAM_BOT_TOKEN` and `TELEGRAM_BOT_USERNAME`.
  - Configure the bot’s login domain for the same host.

- **Telegram events**
  - Register `https://<host>/webhooks/telegram`.
  - Request only `my_chat_member` and `chat_member`.
  - Set the webhook’s `secret_token` to match `TELEGRAM_WEBHOOK_SECRET`.

### 5.2. Why is a space missing?

Check the linked accounts and grants under **Account**.

- **Google.** Sign in with Google again. Lex checks the whitelist when
  you sign in with Google or link Google. A changed or unverified address
  loses its grant. Remove and re-add the whitelist entry to match it again.
- **Telegram.** If you rejoined a Telegram group, click "Refresh access"
  on Home.
- **Disabled membership.** Ask an administrator to click
  "Enable" under **Admin → Privileges**. You still need a valid grant.

Lex trusts Google’s email verification. [Google warns]
that third-party addresses can change hands after verification.

### 5.3. Telegram troubleshooting

If a Telegram group is missing from **Admin → Access**, check the owner’s
linked Telegram account, group creator status, bot role and webhook settings.

If many people lose access at once, check the bot’s status, failed checks
and the oldest overdue verification. See [scaling.md](scaling.md).

Lex checks group membership every 15 minutes by default. Failed checks
retry after 1 minute, then 5 minutes, then every 15 minutes. Telegram can
request a longer delay. Configure `:verification_interval` and
`:verification_ttl` in seconds under `:lex`.

[privacy mode]: https://core.telegram.org/bots/features#privacy-mode
[membership updates]: https://core.telegram.org/bots/api#update
[guarantees membership lookups]: https://core.telegram.org/bots/api#getchatmember
[ProviderController]: lib/lex_web/controllers/provider_controller.ex
[Identities]: lib/lex/accounts/identities.ex
[Access]: lib/lex/access.ex
[email grants]: lib/lex/access/whitelisted_emails.ex
[Telegram grants]: lib/lex/access/source_grants.ex
[Groups]: lib/lex/access/telegram/groups.ex
[Bot]: lib/lex/access/telegram/bot.ex
[Sync]: lib/lex/access/telegram/sync.ex
[Changes]: lib/lex/access/changes.ex
[memberships]: lib/lex/accounts/membership.ex
[Open views]: lib/lex_web/router/live_space_access.ex
[editors]: lib/lex_web/channels/collaboration_channel.ex
[Membership permissions]: lib/lex/accounts/membership/permissions.ex
[Google warns]: https://developers.google.com/identity/gsi/web/guides/verify-google-id-token
