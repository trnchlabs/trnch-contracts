# trnch security review: TrnchExclusionRegistry, TrnchHeatAnchor, TrnchTiaAnchor

Prepared for the trnch team by HEY Research Lab, at trnch's request. Free, independent, and limited to the code below.
This is a record of what we reviewed and what we found. It is not an audit and not a statement that the code is free
of bugs.

- Repository: github.com/trnchlabs/trnch-contracts
- Commit reviewed: `883ccfc5fe1027980fa499ee9518f40f8a30b8e9` (HEAD of `main`, 27 Nov 2026 13:28 UTC, "feat:
  TrnchHeatAnchor and TrnchExclusionRegistry")
- Scope: `src/TrnchExclusionRegistry.sol`, `src/TrnchHeatAnchor.sol`, `src/TrnchTiaAnchor.sol` (472 lines), the three
  test suites (973 lines), the three deploy scripts (125 lines) and the README.
- Deployed on Robinhood Chain (4663):
  - TrnchExclusionRegistry `0x4eB7399C64780c1026bBEa809fa3f59fceC6229d`
  - TrnchHeatAnchor `0x0f070f1BEab8Fb5fC703d0af994B1e5FECBd49A5`
  - TrnchTiaAnchor `0x9d354891Df149B93293262B91161a10b61c884A3`
- Owner of all three: the Safe `0xe1F2aBa69cfD0C6973d037426D4391FE64b2Fc2e` (2 of 3)
- Review date: 2 Dec 2026. Chain reads at block 127,769,777 (2 Dec 2026, 00:53:37 UTC).

## Results at a glance

| ID | Title | Severity | CVSS 3.1 | CWE |
|---|---|---|---|---|
| L-1 | The registry's hot key alone can lift every flag and flag any address; the owner has no stop and no write of its own | Low | 3.8 | CWE-654, CWE-799 |
| L-2 | TrnchTiaAnchor takes any past day at any later time and keeps no time of writing | Low | 2.7 | CWE-841, CWE-223 |
| L-3 | A stolen anchor key takes each slot or day the second it opens; a wrong root can never be marked or replaced | Low | 3.8 | CWE-654, CWE-693 |
| I-1 … I-9 | Notes and hardening (below) | Info | – | – |

No Critical, High or Medium finding.

The three contracts match the repository byte for byte, metadata hash included. Only the publisher key of each
contract can write to it, only the Safe can replace a key, and a replaced key is locked out in the same transaction.
Ownership is two-step and cannot be renounced. None of the three makes an external call, takes ETH, handles a token,
checks a signature or can be upgraded, so there is nothing to re-enter, replay or drain. Roots are write-once. The
leaves trnch published for a Heat slot rebuild the root on chain, and two day files of the track record hash to the
values on chain.

What is left is the trust model. Each contract is written by one hot key, and the three Lows are about what that key
can do alone and what the owner can do afterwards. The registry's own comment already tells integrators to treat it
as an advisory signal from one key. We agree with that comment, and L-1 shows why it matters.

## Funds at risk

None in these contracts. All three hold 0 ETH, refuse ETH, and have no function that moves a token
(`build/onchain-state.txt`, `test_check_noEtherAccepted_noUpgradePath`).

The exposure is indirect and sits with whoever reads the registry:

- An app that hides or blocks flagged tokens would hide or block any token the registry key flags (L-1).
- An app that treats `categoryOf(token) == 0` as "screened and fine" would show a known honeypot again after a revoke,
  and shows every token trnch has not screened yet (L-1, I-3).

We did not find a third-party contract that reads the registry on chain. trnch.fun/security says tokens kept out of
the Heat cannot be traded through the trnch API. We did not test whether that check reads the chain or the trnch
database.

## Method

- Read every line of the three contracts, the three test suites, the deploy scripts and the README, and the
  OpenZeppelin v5.7.0 files they import (`Ownable`, `Ownable2Step`, `Context`).
- Rebuilt the three contracts with solc 0.8.28+commit.7893614a (optimizer 200 runs, evmVersion prague, ipfs metadata,
  forge-std v1.16.2 and OpenZeppelin v5.7.0 as the README says) and compared the result with `eth_getCode` and with
  the input of each deployment transaction.
- Ran the project's 71 tests locally: all pass (`build/project-tests.txt`).
- Read roles, settings, balances and the owner Safe with `eth_call`, `eth_getCode` and `eth_getStorageAt` at one
  pinned block, and downloaded every event the three contracts have emitted (37, 1,285 and 6,677 logs) with their
  block times and senders. All read-only, on the public Robinhood Chain RPC.
- Read the public pages the contracts point to (trnch.fun/registry, /security, /heat/proof, /tia) and downloaded two
  day files of the public track record to check them against the chain. No sign-in, no write, six requests in all.
- Proved the findings and the checks on a local anvil fork of Robinhood Chain on 127.0.0.1 (pinned at block
  127,769,777), against the live registry, the live anchors and the live Safe. Where a test says "stolen key" it is a
  local prank of the publisher address. We sent no transaction to the live chain.
- Blockscout answered our source lookup with a bot check. We did not go round it and used Sourcify for the
  verified-source comparison.

## Deployed bytecode

The deployed code matches the source at this commit (`build/bytecode-check.txt`).

```
TrnchTiaAnchor          0x9d35…84A3  runtime 2,260 bytes  match=True  creation input == built creation code + arguments: True
TrnchHeatAnchor         0x0f07…49A5  runtime 2,486 bytes  match=True  creation input == built creation code + arguments: True
TrnchExclusionRegistry  0x4eB7…229d  runtime 4,365 bytes  match=True  creation input == built creation code + arguments: True
```

The comparison is exact, with no immutable slots to mask (there are none) and the metadata hash included. The
metadata hash also covers the source text, so the three `src` files and the three OpenZeppelin files on chain are the
files of the commit and of the v5.7.0 tag. One detail for anyone repeating this: the hash covers forge's
auto-detected remapping list, and its order differs between the 20 Nov and 27 Nov builds. `build/bytecode-check.py`
uses each deployment's own list.

| Contract | Deploy tx (block, time UTC) | Sender | Constructor arguments |
|---|---|---|---|
| TrnchTiaAnchor | `0x3b2ce99e…9128fc` (119,009,598, 20 Nov 11:18:04) | `0x6197…6692`, nonce 0 | owner = Safe, publisher = `0x6197…6692` |
| TrnchHeatAnchor | `0x9b19b4a5…7d000f` (124,270,919, 27 Nov 13:08:01) | `0x0242…ACCC`, nonce 0 | owner = Safe, publisher = `0x19fd…254e` |
| TrnchExclusionRegistry | `0x5fb5df64…89cb9c` (124,272,009, 27 Nov 13:09:56) | `0x0242…ACCC`, nonce 1 | owner = Safe, publisher = `0xC0d0…Dbfc` |

Sourcify holds all three as `exact_match` for creation and runtime code (`build/sourcify/`), and the sources it
stores are byte for byte the files we built from. The README's line "Files here are byte-for-byte the deployed
source" holds.

## On-chain configuration

Read at block 127,769,777 (`build/onchain-state.txt`).

| Role | Holder | Note |
|---|---|---|
| Owner (all three) | Safe `0xe1F2…Fc2e`, 2 of 3 | Safe v1.5.0. The singleton `0xEdd1…7C7e` and the fallback handler `0x3EfC…77f4` have the same code as on Ethereum mainnet at the same addresses. No module, no guard. Safe nonce 3. |
| Pending owner | none on all three | |
| Registry publisher | `0xC0d0F6df65489dB48891A4958e2D16a4fD4FDbfc` | EOA, nonce 2,370, 0.0053 ETH |
| Heat publisher | `0x19fd618ea39b071c81d946dB7D3443942297254e` | EOA, nonce 1,283, 0.0082 ETH |
| TIA publisher | `0x6197151D178F35b9E5538A09df245EC7cC816692` | EOA, nonce 36, 0.0020 ETH. Also the account that deployed the TIA anchor. |
| Deployer of the Heat anchor and the registry | `0x02429E2B658522585b325cf8c006db089075ACCC` | EOA, nonce 2 (the two deployments). No role. |

Each contract has its own hot key, so one stolen key reaches one contract. That is a good choice. The only admin
events ever emitted are the constructors' `OwnershipTransferred` and `PublisherUpdated`: no key has been rotated and
ownership has not moved.

What each role can do:

| Power | Who |
|---|---|
| `flag`, `revoke`, `revokeBatch` (registry) | the registry publisher only. Not the owner. |
| `anchor` (Heat, TIA) | that contract's publisher only. Not the owner. |
| `setPublisher`, `transferOwnership` | the Safe only |
| `acceptOwnership` | the pending owner only |
| `renounceOwnership` | nobody (reverts) |
| Pause, upgrade, delete an entry, replace a root, move funds | nobody. No such function exists. |

What the chain holds so far (`build/logs-summary.txt`, `build/registry-history.txt`, `build/heat-late.txt`):

- Registry, since 27 Nov 13:55 UTC: 6,663 `Flagged` and 12 `Revoked` events in 2,363 transactions, every one sent by
  the publisher key. 6,652 tokens were flagged at some point and 6,641 are flagged now. By category: SCAM_CONTRACT
  2,054, LINKED_TO_PAST_RUG 4,158 (62.6%), HEAVY_SELL_TAX 161, CANNOT_SELL 142, COORDINATED_LAUNCH 36, COPYCAT 9,
  LIQUIDITY_PULLED 38, DUMPED 43, OTHER_RISK 0. Revisions run 1, 2, 3 in order on every token.
- Heat anchor, since slot 5,985,951 (27 Nov 13:15 UTC): 1,283 of 1,292 slots anchored. The root usually lands 62 to 97
  seconds after the slot starts (median 81, 95th percentile 97). Nine slots were never anchored and can no longer be.
- TIA anchor: 35 days, 28 Oct to 1 Dec, no gap. Days from 20 Nov on were anchored at 00:43 UTC the next day. The 23
  days from 28 Oct to 19 Nov were all anchored on 20 Nov between 11:28:55 and 11:29:05 UTC (L-2).

---

## L-1: The registry's hot key alone can lift every flag and flag any address (Low, 3.8)

`CVSS:3.1/AV:N/AC:L/PR:H/UI:N/S:U/C:N/I:L/A:L` · CWE-654 (Reliance on a Single Factor in a Security Decision),
CWE-799 (Improper Control of Interaction Frequency)

Privileges are High because the attacker needs the publisher key, or control of the backend that holds it. We kept
scope unchanged and the impact Low because the registry describes itself as advisory. For an integrator that blocks
on it, the impact is that integrator's own.

**Where.** `TrnchExclusionRegistry.sol` lines 113–138 (`flag`), 141–162 (`revoke`, `revokeBatch`), 220–224
(`setPublisher`, the owner's only function besides ownership).

**What happens.** The publisher is a hot key on the backend. `flag` and `revokeBatch` take 100 tokens a call and
have no limit per hour or per day, no delay, and no check on what the token is. The owner cannot write, cannot pause
and cannot undo. So whoever holds the key can, within a few blocks:

1. *Lift every flag.* 6,641 live flags are 67 `revokeBatch` calls. The 100-token `flag` batches trnch sent on 27 Nov
   cost 0.000053 ETH each (`build/gas-runway.txt`), and a revoke is cheaper, so the whole list costs under 0.004 ETH.
   The key holds 0.0053 ETH, so the thief does not need to bring any funds. After that `categoryOf` and `isFlagged`
   read 0 and false for every known honeypot and scam contract on the list.
2. *Flag anything.* Any address is accepted, with or without code: the token ranked first in trnch's own Heat, a
   stablecoin, a Stock Token, a competitor's token, trnch's own Safe. Each then reads as SCAM_CONTRACT or CANNOT_SELL
   to every app that asks.

The Safe's only answer is `setPublisher`. A 2-of-3 Safe answers in hours, and Robinhood Chain produces about ten
blocks a second. After the rotation the new key has to rebuild the list by hand from the event history: 67 batches to
re-flag, plus one revoke for each address the thief flagged. Nothing on chain separates the thief's writes from
genuine ones. They are the same events from the same address, and the repaired entries show `revisions` 3 and a new
`flaggedAt`. The first flag time survives only in the events.

**Proof** (`test_L1_registryKeyAlone_liftsFlagsAndFlagsAnyAddress`, local fork, live registry and live Safe):

```
live flags in the 200-token sample before: 200
categoryOf() is 0 for all 200 after two calls from the publisher key
gas of one revokeBatch of 100 (execution only): 664303
rank 1 of the Heat now reads category 4 (CANNOT_SELL)
after the repair, entryOf(token).revisions: 3
  flaggedAt moved from 1795787726 to 1796194417
```

The same test shows the Safe calling `revoke` and `flag` (both revert `NotPublisher`) and `pause()` (no such
function), then rotating the key and the old key being refused.

**What this means for integrators.** The contract comment says it: "do not hard-revert on it … never as the only gate
on funds". The same holds in the other direction: a `0` is not a clearance (I-3).

**Fix.** None of these can be added to the deployed contract, which has no upgrade path. They are for a next version,
and the list can be re-seeded in 67 batches.

1. Give the owner a stop. A `paused` flag that only the Safe sets and that `flag`, `revoke` and `revokeBatch` check.
   Reads keep working. Expose it, so an integrator can treat a paused registry as "unknown".
2. Limit revokes on chain. trnch has revoked 12 times in five days against 6,663 flags. A cap of, say, 50 revokes per
   UTC day, or revokes from the Safe or a second key only, would have cost nothing so far and stops the mass lift.
3. Limit flags on chain. The busiest day was the first, 3,347 flags; since then 567 to 1,203 a day. A daily cap a few
   times above that bounds the other direction.
4. Let the owner keep a short never-flag list (wrapped ETH, the main stablecoins, Stock Tokens) that `flag` refuses.
5. Let the owner revoke directly, so a repair does not wait for a new backend key.
6. Hold the key in a signing service that reads each transaction before it signs and applies the same caps, as
   trnch.fun/security describes for the payout key, not as a raw key in the app's environment.
7. Store a `lastWriteAt` (I-3) and say in the guide how to tell a live registry from a stale one.

## L-2: TrnchTiaAnchor takes any past day at any later time and keeps no time of writing (Low, 2.7)

`CVSS:3.1/AV:N/AC:L/PR:H/UI:N/S:U/C:N/I:L/A:N` · CWE-841 (Improper Enforcement of Behavioral Workflow), CWE-223
(Omission of Security-relevant Information)

Privileges are High because only the publisher key can write. The impact is on the integrity of the record for days
that are still open; nothing becomes unavailable.

**Where.** `TrnchTiaAnchor.sol` lines 47–55 (`anchor`), 27 (`_roots` holds the root only), 74–83 (`_validDay`, any
date from 2000-01-01).

**What happens.** `anchor` refuses a day that has not ended. It has no rule for how old a day may be. Any finished
day that has no root yet can be written at any time, and the contract stores nothing about when. `rootOf(day)`
returns the same kind of value for a day anchored 43 minutes after it ended and for a day anchored a year later.
TrnchHeatAnchor does both things the TIA anchor lacks: it refuses a slot older than `MAX_LAG` and it stores
`anchoredAt`.

The contract comment says anyone can check that the record "was not rewritten afterwards". That holds from the
moment a day is written, and the contract does not show that moment.

This is how the first 23 days got on chain (`build/logs-summary.txt`):

```
day 20261028 anchored 2026-11-20 11:28:55 UTC,   539.48 h after the day ended
…
day 20261119 anchored 2026-11-20 11:29:05 UTC,    11.48 h after the day ended
day 20261120 anchored 2026-11-21 00:43:14 UTC,     0.72 h after the day ended
```

trnch.fun/tia says those days were frozen at 00:17 UTC the next day (28 to 30 Oct on 31 Oct), and marks all of them
"On chain" in the same way as later days. The chain can confirm only that their hashes have not changed since 20 Nov
11:29 UTC. For 23 of the 35 days, what happened between the freeze and 20 Nov rests on trnch's word. We have no sign
that anything was changed. The point is that the anchor cannot show it either way, and the page does not say so.

The same opening stays for the future. A day the backend misses can be filled in at any later time. The 9,797 days
from 2000-01-01 to 2026-10-27 are open too. With L-3, a stolen key can write a root for any of them and it stays.

**Proof** (`test_L2_tiaTakesAnyPastDay_andKeepsNoTimeOfWriting`): the publisher key anchors 20261027, 20260101 and
20000101 at the fork block, then a skipped day 400 days later. `anchoredAt(uint32)` does not exist on the contract.

```
a skipped day was anchored 400 days later: 20261202
rootOf(20261027), rootOf(20000101) and rootOf(20261028) all read as plain roots; no time is stored
```

**Fix.**

1. Today, without a new contract: on /tia, show next to each day the time its `Anchored` transaction was mined, and
   say in one line that days up to 19 Nov were anchored on 20 Nov. Anyone verifying should read the block time of the
   `Anchored(day, root)` event, not only `rootOf`.
2. In a next version: store `anchoredAt` per day as the Heat anchor does, and refuse a day older than a few days
   (for example 7). If history must be loaded at deployment, do it through a separate owner-only function with its
   own event, so backfilled days are marked as such on chain.

## L-3: A stolen anchor key takes each slot or day the second it opens (Low, 3.8)

`CVSS:3.1/AV:N/AC:L/PR:H/UI:N/S:U/C:N/I:L/A:L` · CWE-654 (Reliance on a Single Factor in a Security Decision),
CWE-693 (Protection Mechanism Failure)

Privileges are High because the attacker needs an anchor key. Availability is Low because the true root of each
taken slot or day can never be recorded.

**Where.** `TrnchHeatAnchor.sol` lines 100–111; `TrnchTiaAnchor.sol` lines 47–55.

**What happens.** Both anchors are write-once, which is the point of them. Both also accept the current slot, or the
day that just ended, from its first second. The backend writes later: 62 to 97 seconds into the slot for the Heat,
00:43 UTC for the TIA day. A key holder who writes first wins, the backend's own write reverts `AlreadyAnchored`, and
the wrong root is permanent. The owner can rotate the key but has no function to replace, remove or mark an entry.

The comment on `anchor` says a future slot is refused "so a stolen publisher key cannot reserve future slots". That
is true, and the protection is 62 seconds deep. Until the Safe rotates the key, the thief takes every slot as it
opens, one cheap transaction every five minutes, and every day at midnight. Each of those entries then disagrees with
the leaves trnch publishes, for good, and from outside it reads as trnch having changed its own record.

**Proof** (`test_L3_anchorKeyAlone_takesTheSlotAndTheDay_ownerCannotCorrect`): a write at second 0 of the next slot
and at 00:00:00 UTC, the backend's write refused, the Safe rotating the key, the new key refused too.

```
Heat slot 5987243 keeps the thief's root after the key rotation
TIA day 20261202 keeps the thief's root after the key rotation
```

**Fix.** In a next version, give the owner a `dispute(slot)` / `dispute(day)` that sets a flag and emits an event and
never touches the root. The record stays append-only, and trnch can mark the entries written while a key was out of
its hands. A view such as `isDisputed(slot)` lets verifiers and contracts see it. Key handling as in L-1, point 6.

---

## Info notes and hardening

**I-1. A Heat root is accepted until 65 minutes after its slot started.** `MAX_LAG = 12` lets slot `s` be anchored
while the current slot is at most `s + 12`, that is until 3,899 seconds after the slot began
(`test_I1_heatRootAcceptedUntil65MinutesAfterSlotStart`). The header comment says "within about an hour", which is
right. The comment on `anchor` says "no root can be written with hindsight", which is more than the code gives. On
chain, 15 of 1,283 roots were written after their slot had ended. Eight of them are the first eight slots, written
together at launch on 27 Nov 13:56 UTC, up to 41.5 minutes late. The other seven are 6 minutes late, at 00:30, 08:30
and 16:30 UTC (`build/heat-late.txt`). `anchoredAt(slot)` exposes this and the proof page shows it. Anyone using a
root as evidence of what the Heat showed at a time should check `anchoredAt(slot) − slot × 300` against their own
tolerance. A next version could set `MAX_LAG` to 2 or 3.

**I-2. A proof for one leaf shows membership, not the ranking.** The root does not commit to the number of leaves, and
OpenZeppelin's `MerkleProof.verify` accepts a proof of any depth. A publisher can anchor one root over two rankings,
and a proof then verifies for two different rank-1 tokens in the same slot
(`test_I2_oneRootHoldsTwoRankOneLeaves`). Rebuilding the root from the full published list, as
trnch.fun/heat/proof does, is not affected: a list that hides half the tree does not rebuild the root. It matters for
the use the contract comment suggests, a contract checking one leaf. Such a contract learns that the leaf is in the
tree, not that the token held that rank. Fix in a next version: anchor the leaf count with the root (for example
`root = keccak256(abi.encode(count, merkleRoot))`, or a second field), and have single-leaf verifiers check the proof
length against it. The leaf itself is well formed: double hashed, fixed-size `abi.encode`, with a domain tag and the
slot inside, so a leaf cannot be replayed in another slot or passed off as an inner node. The tag has no chain id or
contract address; add them if the anchor ever runs on a second chain.

**I-3. `categoryOf == 0` means "not flagged", and that covers five different cases.** Never seen by trnch; seen and
shown; revoked; seen less than a minute or two ago (trnch.fun/tia gives about one minute from seen to decision); and
everything launched after the publisher stopped writing. The contract has no heartbeat and no last-write time, so a
registry whose key ran out of gas or whose backend is down looks the same as a quiet hour. The registry key holds
enough for about six days of writes at this week's rate and the Heat key for about twenty (`build/gas-runway.txt`),
so this is a practical question. Flags are also per address: a redeployed copy of a flagged contract reads 0 until it
is seen again, and an upgradeable token can change after it was screened. Suggestions: store `lastWriteAt` on each
write; say in the guide and in the comment that 0 is "no flag on record", never "checked"; tell integrators to look at
the newest `Flagged` event before they trust a 0 on a new token.

**I-4. A later category replaces an earlier one, and a rug label was replaced by a milder one ten times.** All ten
category changes on chain are LIQUIDITY_PULLED (7) to HEAVY_SELL_TAX (3), 56 to 186 seconds after the first flag
(`build/registry-history.txt`). A reader of `categoryOf` then sees "heavy sell tax" on a token whose liquidity was
pulled, and `flaggedAt` restarts. The contract does what it is told; this looks like an ordering quirk in the
backend. If it is not intended, keep the more serious category when two detectors disagree. Also for the record: all
12 revokes use reason 1 (CLEARED_ON_REVIEW). Eleven lift HEAVY_SELL_TAX after 30 minutes to 18 hours and one lifts
COPYCAT after an hour. One token was flagged again five hours after its revoke.

**I-5. The README is behind the code in three places.**

- "Publisher: a dedicated hot key that can only anchor a day that has already ended" describes the TIA anchor only.
  The Heat key can anchor the current slot and the last hour. The registry key can flag and revoke any address at any
  time. The README is where an integrator looks first, so it should say so.
- Two of the three addresses in the README table are not valid EIP-55: `0x0F070F1beAB8fB5fC703d0Af994B1e5FECBd49A5`
  and `0x4eB7399C64780c1026bBEA809FA3f59FCEc6229D`. The right forms are `0x0f070f1BEab8Fb5fC703d0af994B1e5FECBd49A5`
  and `0x4eB7399C64780c1026bBEa809fa3f59fceC6229d`. viem's `isAddress` returns false for the README forms and
  Sourcify's API refused them in our run. The addresses on trnch.fun are lowercase and work.
- The deploy scripts say the Heat anchor and the registry are deployed from the Safe through `CreateCall`, and that
  the TIA deployer key "has no role afterwards". On chain the first two were deployed by the EOA `0x0242…ACCC` and
  the TIA anchor by its own publisher key. Neither changes who controls the contracts (the constructor sets the Safe
  as owner). It is only worth aligning the comments.

**I-6.** Withdrawn from this copy at trnch's request (it concerned the off-chain screener, which is outside this review).

**I-7. What the TIA anchor covers, from the public format.** The value on chain is the SHA-256 of the day file. We
rebuilt it for 2026-11-21 and 2026-10-28 from the public JSONL and both match `rootOf`
(`build/tia-day-hash-check.txt`); the 34 hashes shown on /tia match the chain (`build/tia-page-vs-chain.txt`). Three
things a reader of that page may not expect:

- The "Merkle root" column on /tia is a different value and is not anchored. A per-token proof from the API reaches
  the chain only if the verifier also downloads the whole day, checks its SHA-256 against `rootOf(day)` and rebuilds
  the Merkle root from it.
- That tree pairs an odd last node with itself. In this construction a list with an odd number of entries and the
  same list with its last entry repeated have the same root, so a per-token proof alone cannot rule out a duplicate.
- `rugAt` and `rugTx` are in the file and outside the hash. The decision and its time are anchored. Which tokens
  count as rugs, and so the "kept out" percentage, is not. The page says rugs are read live from the chain, which is a
  fair reason. It could say in the same place that the percentage is not covered by the anchor.

**I-8. Small things in the registry.** `flag` accepts an address with no code. A token or ETH sent to any of the
three contracts by mistake cannot be recovered (ETH is refused; an ERC-20 transfer is not). Seven of the registry
key's 2,370 transactions are not registry writes that succeeded; we could not see what they were without an indexer.
Nine Heat slots have no root and never will (`build/logs-summary.txt`); the proof page should show those as "not
anchored", which `rootOf == 0` already says.

**I-9. The Safe.** 2 of 3, current Safe version, no module and no guard, which is a reasonable owner for contracts of
this kind. All three contracts share it. The three owners are EOAs. From the chain we cannot tell how those keys are
held or by how many people. One of them is an account with 391 transactions; owner keys are better kept on hardware
and apart from everyday wallets. `setPublisher` is the only urgent action the Safe will ever need here, so it is
worth a dry run: time how long two signers take to rotate a key.

## The README's claims, one by one

| Claim | What we found |
|---|---|
| "Owner: a Safe multisig, two-step ownership, renounce disabled." | Holds. Safe v1.5.0, 2 of 3, on all three contracts. |
| "Publisher: a dedicated hot key that can only anchor a day that has already ended." | Holds for the TIA anchor. Does not describe the Heat anchor or the registry (I-5). Each contract does have its own key. |
| "No funds, no payable function, no upgrade." | Holds. |
| "The deployed source is verified on Blockscout." | Not checked on Blockscout (bot check). Sourcify holds an exact match for all three. |
| "Files here are byte-for-byte the deployed source." | Holds. |
| Registry comment: "History is append-only: a revoke never deletes anything." | Holds for the events. `entryOf` keeps the last state only: a re-flag overwrites `flaggedAt` and clears the revoke fields, as the comment on `flag` says. |
| Heat comment: "A root, once set, never changes." | Holds. |
| Heat comment: "a stolen publisher key cannot reserve future slots" | Holds for future slots. The current slot is open from its first second (L-3). |
| Heat comment: "no root can be written with hindsight" | Up to 65 minutes of it (I-1). |
| TIA comment: anyone can check the record was not rewritten afterwards | From the time a day was anchored, which the contract does not store (L-2). |

## What we checked and found sound

**Access control**

- Only the publisher of a contract can write to it. A stranger, the Safe, the deployer and the other two contracts'
  keys are all refused (`test_check_onlyThePublisherWrites`). `msg.sender` only; no `tx.origin`.
- Only the Safe can call `setPublisher` and `transferOwnership`. A replaced key is refused from the next call. The
  zero address is refused as publisher (`test_check_onlyTheSafeRotates_twoStepOwnership_noRenounce`).
- Ownership moves only when the new owner accepts. `renounceOwnership` reverts for the owner too.
- Every write on chain so far came from the expected key.

**No funds, no upgrade, no outside calls**

- No `payable`, `receive` or `fallback`; a transfer and a call with value both revert; balances are 0.
- Not proxies: the EIP-1967 implementation and admin slots are empty, and there is no `delegatecall`,
  `selfdestruct` or assembly in the three files or the imported ones. No immutables.
- None of the three contracts calls another contract. There is no reentrancy surface.
- No signature, permit or `ecrecover` anywhere, so no replay surface.

**Loops and arithmetic**

- The only loops are over a batch, capped at `MAX_BATCH = 100`. The 100-token batches on chain used 2.65M gas.
- Solidity 0.8.28 checked arithmetic, no `unchecked` block. `revisions` is a `uint32` that reverts, not wraps, after
  4.29 billion writes to one token. `uint40` timestamps. The slot comparison in the Heat anchor is done in `uint256`
  and cannot overflow. No known compiler bug of 0.8.28 applies (no transient storage, no via-IR).

**Write-once roots and the calendar**

- A second write to a slot or a day reverts, as do a zero root, a future slot, today's day and dates that do not
  exist (`test_check_rootsAreWriteOnce_noFutureWrites`).
- We walked every day from 2000-01-01 to 2999-12-31 with an independent calendar: `_validDay` accepts all 365,243 and
  nothing else we tried, and `_daysFromCivil` returns the right day number for each
  (`test_check_tiaCalendarAgreesWithAnIndependentCalendar`). The day boundary is `block.timestamp`, which the
  sequencer sets; we treat the sequencer as honest about time.

**Registry bookkeeping**

- A batch is all or nothing: one zero address or one category outside 1–9 reverts the whole call.
- Re-sending a `flag` batch or a `revokeBatch` changes nothing and emits nothing. `revoke` of a token that is not
  flagged reverts.
- One event per change, with consecutive revisions on all 6,652 tokens. `entryOf` on chain agrees with the event
  history for the tokens we compared.

**Published data against the chain**

- The 11 leaves and the salt trnch published for Heat slot 5,987,237 rebuild the root on chain, with the leaf format
  and the tree the contract comment describes (`test_check_publishedHeatLeavesRebuildTheOnChainRoot`).
- TIA: see I-7.

**Tests.** The project's 71 tests pass. They cover the access rules, the write-once rule, the day and slot bounds
and the leaf format, with fuzzing on each. There is no test that runs against the deployed contracts; ours do.

## Not covered

- The off-chain screener (TIA), the backend that builds the roots and holds the hot keys, and how those keys are
  stored.
- The trnch site, API, MCP server, bot and the swap path through third-party routers, Earn on Morpho, the treasury
  Safe and the payout signing service. trnch runs no router or fee contract of its own, and none was in scope.
- The Safe contracts themselves, beyond the configuration read above.
- Whether Blockscout shows the source as verified.
- Anything after commit `883ccfc5`.
