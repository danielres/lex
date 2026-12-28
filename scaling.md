# Scaling Lex

**Start with one application node and PostgreSQL.** The first questions to ask
are how long a renewal waits in the Telegram queue and how much work one access
change causes. Total registered users alone tell us little about either.

See [authentication and space access](AUTHENTICATION.md) for the user journeys. The
capacity numbers below are estimates from the code. No production benchmark
or database query plan was available for this review.

## 1. What grows with the community?

| Operation | Work today |
| --- | --- |
| Sign in with a linked Telegram identity or refresh Home | Schedule a check for each available, claimed group with a live space connection. |
| Connect a group | Schedule a check for every linked Telegram identity, including people in unrelated spaces. |
| Renew access | Recheck confirmed identity–group pairs every 15 minutes by default. Multiple spaces sharing a group share the check. |
| Change a grant | Reconcile the affected user in each connected space. |
| Lose a group or expire many grants | Reconcile potentially many users across many spaces in one transaction. |
| Change the bot's group status | Every open Access admin view may repeat group discovery. |

**Example.** With 1,000 linked identities, 50 groups and two memberships per
person, polling every possible pair would cost 50,000 checks per cycle. Once
discovery settles, about 2,000 renewals remain, a 96% reduction. Sign-ins,
manual refreshes, new connections, retries and admin checks add work.

### 1.1. Optimizations already in place

- [Sync](lib/lex/access/telegram/sync.ex) keeps one durable job per identity
  and source. Absence clears the schedule and retains the webhook cursor.
  Discovery preserves due work and outstanding retries. Disconnected groups
  are excluded from sign-in discovery and worker polling.
- [SourceGrants](lib/lex/access/source_grants.ex) renews a current grant
  without reconciling memberships. Expiry clears the verification timestamp
  once, groups expired grants by source and loads connections once per group.
  The old timestamp is lost. A subsequent successful check restores it.
- [Reconciliation](lib/lex/access/reconciliation.ex) deduplicates affected
  user and space pairs, skips unchanged membership writes and publishes after
  commit. Account details can change even when membership status stays active.

### 1.2. Remaining discovery cost

Inactive jobs still occupy rows. Storage can approach identities × groups.
Scheduling currently loads candidates and performs individual upserts in the
calling process. Connecting a large group can therefore delay the admin response
even before the worker makes its first request. Measure scheduling duration
separately from queue delay. If needed, select only IDs and queue work in
bounded batches. Preserve the unique pair and retry deadlines.

[Bot](lib/lex/access/telegram/bot.ex) broadcasts bot status events globally,
including when a duplicate produced no change. Ordinary member events skip
this broadcast. Ten open admin views with 50 candidates each could trigger
500 calls to [Groups.discover/2](lib/lex/access/telegram/groups.ex).
An unclaimed group has no space to target. If this becomes frequent, first
consider sending just the changed group ID. Alternatively, investigate
resolving the creator when the bot becomes an administrator and notifying
that identity's sessions. Handle transfers and recheck ownership at connection.

## 2. Telegram throughput and expiry

[Worker](lib/lex/access/telegram/worker.ex) takes up to 40 due jobs, oldest
first, with four concurrent tasks and a 15-second task timeout. A completed
full batch triggers another pass immediately. A partial batch or task failure
leaves a five-second pause. A handled provider failure counts as completed work
because its retry has been scheduled.

[Provider](lib/lex/access/telegram/provider.ex) shares a single
[RateLimiter](lib/lex/rate_limiter.ex) key across verification, discovery
and ownership checks. Permits are spaced 100 ms apart **per node**. This is a
Lex setting. Telegram's [broadcast limits](https://core.telegram.org/bots/faq#my-bot-is-hitting-limits-how-do-i-avoid-this)
describe sending messages. They do not establish a quota for `getChatMember`.

### 2.1. Estimate capacity

For a sustained backlog, let `L` be seconds per check including database work
but excluding the limiter wait. A useful upper bound in checks per second is
`min(10, 4 / L)`. The old worker paused after every batch, giving approximately
`40 / (5 + 10 × L)`. Multiply by 900 for the default renewal interval.

| L | Previous checks per 15 min | Current upper bound per 15 min |
| --- | ---: | ---: |
| 100 ms | 6,000 | 9,000 |
| 250 ms | 4,800 | 9,000 |
| 500 ms | 3,600 | 7,200 |
| 1 second | 2,400 | 3,600 |

Actual throughput falls with uneven request durations, batch boundaries,
contention, competing admin calls and retries. At 500 ms, a burst of 10,000
checks takes at least about 21 minutes to drain. At one second it takes at
least about 42 minutes. Neither estimate includes new arrivals.

### 2.2. Protect renewals

The default safety margin is **60 minutes of validity − 15 minutes until
renewal = 45 minutes**. A healthy member can temporarily lose access if
discovery keeps their renewal waiting beyond this margin. Retries consume
the same budget. Monitor the age of the oldest overdue renewal and the time
remaining before its grant expires. If the margin regularly shrinks, reserve
some capacity for renewals while keeping discovery moving.

A limiter wait exceeding five seconds yields an unknown observation.
Telegram [retry_after](https://core.telegram.org/bots/api#responseparameters)
extends the affected job's backoff. Other callers can still send requests.
If 429s persist, investigate a shared cooldown. Avoid blocking all groups for
a restriction that only affects one. Increasing concurrency alone cannot
raise the ten-per-second permit ceiling.

## 3. Database work and locks

### 3.1. Measure the reads

The schema enforces uniqueness for verification pairs, active source grants
and space connections. These indexes start with the source ID. They do little
for an ordered scan across all due jobs. Inspect query plans with realistic
proportions of dormant jobs, revoked grants and disconnected groups.

| Symptom | First query to inspect | Candidate if measurements justify it |
| --- | --- | --- |
| Slow idle polling | `Sync.run_due/0` | Partial index on `next_check_at` where it is present |
| Expiry scans getting slower | `SourceGrants.expire/0` | Index `last_verified_at` for unrevoked, verified source grants |
| Slow space lists or permission checks | [Access.eligible_spaces/1](lib/lex/access.ex) | Inspect user-first grant and space-first connection lookups |

Indexes on verification timestamps add work to every renewal. Compare write
cost and query time before adopting them.

### 3.2. Keep transactions short

The worker calls Telegram before locking the verification row. It checks
`updated_at` again so a stale poll can be discarded. Applying an observation
locks the source and current grant. This serializes updates to a popular
group even for different members.

Reconciliation sorts pairs and locks each user before reading the membership
and recomputing eligibility. One user across several spaces repeats that work.
Expiry locks all stale grants in a single transaction. Disconnecting one space
currently builds all affected pairs for the group before filtering to that space.

Measure lock waits, pool checkout time, transaction duration and affected
pairs per operation. First narrow disconnect queries to the requested space.
For large outages, investigate bounded expiry batches with a consistent lock
order. Keep grant changes and their membership transitions atomic and emit
notifications after commit. Avoid moving network calls inside transactions.

## 4. Before adding another node

[Lex.Application](lib/lex/application.ex) starts these processes on every
node. Cluster discovery and PubSub alone do not assign exclusive ownership.

1. **Verification and expiry.** Two workers can fetch the same jobs and both
   call Telegram before the stale-result check. The local rate limit also
   multiplies by node count. Start with one designated worker node and
   coordinate all bot requests, including admin calls. For failover, consider
   expiring database claims with crash recovery. Never hold a row lock while
   waiting for Telegram.
2. **Live editing.** [Document registration](lib/lex/collaboration.ex),
   [contributor tracking](lib/lex/collaboration/contributors.ex) and
   [cursor allocation](lib/lex/collaboration/cursor_colors.ex) are local.
   Route all participants for a document to one owner or coordinate the state.
   Browser session affinity alone can put two editors on different nodes.
3. **Delivery and connections.** Verify cross-node membership revocation in
   both LiveViews and collaboration channels. Check presence after reconnect,
   node failure and restart. Budget PostgreSQL connections across all nodes
   using `POOL_SIZE` (default 10 in production).

## 5. What to measure next

Start with queue age and renewal headroom, then measure provider latency,
429s, limiter timeouts, completed checks per second and stale grant counts.
Correlate spikes with sign-ins, group connections and database lock waits.
These are proposed measurements. Current warnings cover stale verifications
and failed tasks, but a normal retry can occur without a warning.

Use a simulated provider for load tests. Exercise a large group connection
during routine renewals, a provider outage followed by recovery, and a
disconnect during a pending poll. Verify that unrelated spaces stay usable,
temporary expiry preserves privileges and confirmed departures revoke access.
