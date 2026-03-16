# GavelMark

GavelMark is a Clarity smart contract deployed on the Stacks blockchain that profiles arbitrator fairness, domain expertise, and resolution efficiency for on-chain dispute markets. It provides a transparent, on-chain reputation layer that dispute market protocols can integrate to surface trustworthy arbitrators and hold them accountable through verifiable performance metrics.

---

## Table of Contents

- [Overview](#overview)
- [Features](#features)
- [Architecture](#architecture)
- [Contract Constants](#contract-constants)
- [Error Codes](#error-codes)
- [Data Structures](#data-structures)
- [Contract Functions](#contract-functions)
  - [Owner Functions](#owner-functions)
  - [Arbitrator Registration](#arbitrator-registration)
  - [Dispute Lifecycle](#dispute-lifecycle)
  - [Review System](#review-system)
  - [Read-Only Functions](#read-only-functions)
- [Dispute Status Flow](#dispute-status-flow)
- [Scoring and Metrics](#scoring-and-metrics)
- [Economic Parameters](#economic-parameters)
- [Installation](#installation)
- [Testing](#testing)
- [Deployment](#deployment)
- [Integration Guide](#integration-guide)
- [Security Considerations](#security-considerations)

---

## Overview

GavelMark acts as a reputation oracle and dispute registry for on-chain arbitration. Arbitrators stake STX to register, self-assign to open disputes, and accumulate scored reviews from disputing parties. All profile data — average fairness, expertise, and efficiency ratings, alongside resolution and appeal rates — is computed and readable on-chain, making it composable with any dispute market contract.

External market contracts can be authorized by the contract owner to file disputes programmatically on behalf of their users, enabling seamless integration into larger DeFi or governance ecosystems.

---

## Features

- **Arbitrator staking and profiles** — Arbitrators post a minimum STX stake to register. Stake amount is publicly visible and contributes to credibility signals.
- **Domain expertise declarations** — Arbitrators declare self-assessed expertise levels across up to 16 configurable domains. The contract owner can verify these declarations on-chain.
- **Structured dispute lifecycle** — Disputes move through defined statuses: Open, Assigned, Resolved, Appealed, and Closed, with block-height-based deadlines enforced at every transition.
- **Cooldown enforcement** — A per-arbitrator cooldown period (~1 day) prevents spam self-assignments.
- **Scored review system** — After resolution, disputing parties submit three-dimensional scores (fairness, expertise, efficiency) within a ~10-day review window. Scores accumulate on the arbitrator profile.
- **Computed on-chain metrics** — Average scores, resolution rate (basis points), and appeal rate (basis points) are derived on-chain from cumulative sums, requiring no off-chain indexing.
- **Authorized market integrations** — External dispute market contracts can be authorized to file disputes programmatically without paying the filing fee directly.
- **Admin safety valve** — The contract owner can force-close stale or problematic disputes.
- **Resolution rewards** — A portion of the filing fee is paid to the arbitrator upon resolution as an economic incentive.

---

## Architecture

```
Contract Owner
    |
    +-- Manages domains (add, deactivate)
    +-- Authorizes/revokes external market contracts
    +-- Verifies arbitrator domain expertise
    +-- Force-closes stale disputes

Arbitrators
    |
    +-- Register by staking STX
    +-- Declare domain expertise
    +-- Self-assign to open disputes (with cooldown)
    +-- Resolve disputes and earn rewards

Disputing Parties (Claimant / Respondent)
    |
    +-- File disputes (with filing fee)
    +-- Appeal resolved disputes (within review window)
    +-- Submit scored reviews (within review window)

Authorized Market Contracts
    |
    +-- File disputes on behalf of parties (no direct filing fee)
```

---

## Contract Constants

| Constant | Value | Description |
|---|---|---|
| `MIN-ARBITRATOR-STAKE` | 1,000,000 uSTX (1 STX) | Minimum stake required to register as an arbitrator |
| `DISPUTE-FILING-FEE` | 500,000 uSTX (0.5 STX) | Fee paid when filing a dispute directly |
| `RESOLUTION-REWARD` | 250,000 uSTX (0.25 STX) | Reward paid to arbitrator upon resolving a fee-paid dispute |
| `REVIEW-WINDOW` | 1,440 blocks (~10 days) | Window after resolution during which reviews and appeals are accepted |
| `RESOLUTION-DEADLINE` | 2,016 blocks (~14 days) | Expected resolution window after assignment |
| `COOLDOWN-BLOCKS` | 144 blocks (~1 day) | Minimum blocks between an arbitrator's consecutive self-assignments |
| `MAX-DOMAINS` | 16 | Maximum number of dispute domains the platform supports |
| `MIN-SCORE` | 1 | Minimum valid score in any review dimension |
| `MAX-SCORE` | 100 | Maximum valid score in any review dimension |

---

## Error Codes

| Code | Constant | Description |
|---|---|---|
| u100 | `ERR-NOT-OWNER` | Caller is not the contract owner |
| u101 | `ERR-NOT-AUTHORIZED` | Caller is not an authorized market contract |
| u102 | `ERR-ALREADY-REGISTERED` | Arbitrator is already registered |
| u103 | `ERR-NOT-REGISTERED` | Arbitrator is not registered |
| u104 | `ERR-DISPUTE-NOT-FOUND` | No dispute exists with the given ID |
| u105 | `ERR-DISPUTE-CLOSED` | Dispute is already closed or the action window has passed |
| u106 | `ERR-DISPUTE-OPEN` | Dispute has not yet reached the required status for this action |
| u107 | `ERR-INVALID-DOMAIN` | Domain ID does not exist or is inactive |
| u108 | `ERR-INVALID-SCORE` | Score is outside the valid 1–100 range |
| u109 | `ERR-ALREADY-REVIEWED` | Caller has already submitted a review for this dispute |
| u110 | `ERR-NOT-PARTY` | Caller is not the claimant or respondent of the dispute |
| u111 | `ERR-SELF-ASSIGN` | A party cannot be both arbitrator and disputant in the same case |
| u112 | `ERR-ALREADY-ASSIGNED` | Dispute already has an assigned arbitrator |
| u113 | `ERR-NOT-ASSIGNED` | Caller is not the assigned arbitrator for this dispute |
| u114 | `ERR-INVALID-OUTCOME` | Outcome value is not 1 (claimant wins), 2 (respondent wins), or 3 (split) |
| u115 | `ERR-INSUFFICIENT-STAKE` | Stake amount provided is zero |
| u116 | `ERR-COOLDOWN-ACTIVE` | Arbitrator must wait before self-assigning again |
| u117 | `ERR-DOMAIN-EXISTS` | A domain with that name already exists |
| u118 | `ERR-MAX-DOMAINS-REACHED` | The platform has reached the maximum of 16 domains |

---

## Data Structures

### Arbitrator Profile

Stored in the `arbitrators` map, keyed by principal.

| Field | Type | Description |
|---|---|---|
| `registered-at` | uint | Block height of registration |
| `stake` | uint | Current staked amount in uSTX |
| `active` | bool | Whether the arbitrator is currently active |
| `total-assigned` | uint | Total disputes self-assigned |
| `total-resolved` | uint | Total disputes resolved |
| `total-appealed` | uint | Total resolved disputes subsequently appealed |
| `fairness-score-sum` | uint | Cumulative sum of all fairness scores received |
| `expertise-score-sum` | uint | Cumulative sum of all expertise scores received |
| `efficiency-score-sum` | uint | Cumulative sum of all efficiency scores received |
| `total-reviews` | uint | Total number of reviews received |
| `last-assigned-block` | uint | Block height of last self-assignment (for cooldown) |

### Dispute Record

Stored in the `disputes` map, keyed by `dispute-id`.

| Field | Type | Description |
|---|---|---|
| `claimant` | principal | Address of the party initiating the dispute |
| `respondent` | principal | Address of the opposing party |
| `arbitrator` | optional principal | Assigned arbitrator, if any |
| `domain-id` | uint | Domain category of the dispute |
| `status` | uint | Current status code (1–5) |
| `description-hash` | buff 32 | Hash of the off-chain dispute description |
| `filed-at` | uint | Block height when filed |
| `assigned-at` | uint | Block height when arbitrator was assigned |
| `resolved-at` | uint | Block height when dispute was resolved |
| `resolution-hash` | buff 32 | Hash of the off-chain resolution document |
| `outcome` | uint | Resolution outcome: 0=none, 1=claimant wins, 2=respondent wins, 3=split |
| `appealed` | bool | Whether the resolution has been appealed |
| `filing-fee-paid` | uint | Filing fee collected (0 for market-filed disputes) |

### Review Record

Stored in the `reviews` map, keyed by `dispute-id` and `reviewer`.

| Field | Type | Description |
|---|---|---|
| `fairness-score` | uint | Score (1–100) for arbitrator impartiality |
| `expertise-score` | uint | Score (1–100) for domain knowledge demonstrated |
| `efficiency-score` | uint | Score (1–100) for timeliness and process quality |
| `comment-hash` | buff 32 | Hash of an optional off-chain comment |
| `reviewed-at` | uint | Block height when review was submitted |

---

## Contract Functions

### Owner Functions

#### `add-domain`

```clarity
(add-domain (name (string-ascii 64)) (description (string-ascii 256)))
```

Registers a new dispute domain on the platform.

- **Parameters:**
  - `name` — Unique domain name, up to 64 characters.
  - `description` — Human-readable description, up to 256 characters.
- **Returns:** `(ok uint)` — The newly assigned domain ID.
- **Restrictions:** Caller must be contract owner. Name must be unique. Cannot exceed `MAX-DOMAINS` (16).

---

#### `deactivate-domain`

```clarity
(deactivate-domain (domain-id uint))
```

Marks an existing domain as inactive. Disputes in inactive domains cannot be newly filed, but existing disputes are unaffected.

- **Parameters:**
  - `domain-id` — The ID of the domain to deactivate.
- **Returns:** `(ok true)`
- **Restrictions:** Caller must be contract owner. Domain must exist.

---

#### `authorize-market`

```clarity
(authorize-market (market principal))
```

Grants an external contract the ability to call `file-dispute-for` on behalf of parties.

- **Parameters:**
  - `market` — Principal address of the market contract to authorize.
- **Returns:** `(ok true)`
- **Restrictions:** Caller must be contract owner.

---

#### `revoke-market`

```clarity
(revoke-market (market principal))
```

Revokes a previously authorized market contract's filing permission.

- **Parameters:**
  - `market` — Principal address of the market contract to revoke.
- **Returns:** `(ok true)`
- **Restrictions:** Caller must be contract owner.

---

#### `admin-close-dispute`

```clarity
(admin-close-dispute (dispute-id uint))
```

Force-closes any non-closed dispute. Intended as a safety valve for stale or problematic disputes.

- **Parameters:**
  - `dispute-id` — ID of the dispute to close.
- **Returns:** `(ok true)`
- **Restrictions:** Caller must be contract owner. Dispute must not already be closed.

---

### Arbitrator Registration

#### `register-arbitrator`

```clarity
(register-arbitrator)
```

Registers the caller as an arbitrator by transferring `MIN-ARBITRATOR-STAKE` (1 STX) to the contract. Creates an initial profile with all counters and score sums set to zero.

- **Parameters:** None.
- **Returns:** `(ok true)`
- **Restrictions:** Caller must not already be registered. Caller must have sufficient STX balance.

---

#### `add-stake`

```clarity
(add-stake (amount uint))
```

Transfers additional STX to the contract to increase the arbitrator's staked amount. Higher stake signals greater commitment and can be used as an off-chain credibility signal.

- **Parameters:**
  - `amount` — Amount in uSTX to add. Must be greater than zero.
- **Returns:** `(ok uint)` — The new total stake balance.
- **Restrictions:** Caller must be a registered arbitrator.

---

#### `deactivate-arbitrator`

```clarity
(deactivate-arbitrator)
```

Deactivates the caller's arbitrator profile and returns the full staked amount to the caller. A deactivated arbitrator cannot self-assign to new disputes.

- **Parameters:** None.
- **Returns:** `(ok true)` on successful stake withdrawal.
- **Restrictions:** Caller must be a registered arbitrator.

---

#### `declare-domain-expertise`

```clarity
(declare-domain-expertise (domain-id uint) (level uint))
```

Records the caller's self-assessed expertise level in a given domain. The declaration is unverified by default and can be promoted to verified by the contract owner.

- **Parameters:**
  - `domain-id` — ID of the domain.
  - `level` — Self-assessed expertise level from 1 to 100.
- **Returns:** `(ok true)`
- **Restrictions:** Caller must be a registered arbitrator. Domain must be active. Level must be in range 1–100.

---

#### `verify-domain-expertise`

```clarity
(verify-domain-expertise (arbitrator principal) (domain-id uint))
```

Marks an arbitrator's domain expertise declaration as verified by the contract owner, providing an additional trust signal to dispute parties.

- **Parameters:**
  - `arbitrator` — Principal of the arbitrator.
  - `domain-id` — ID of the domain to verify.
- **Returns:** `(ok true)`
- **Restrictions:** Caller must be contract owner. Expertise declaration must exist.

---

### Dispute Lifecycle

#### `file-dispute`

```clarity
(file-dispute (respondent principal) (domain-id uint) (description-hash (buff 32)))
```

Opens a new dispute, paying the `DISPUTE-FILING-FEE` (0.5 STX) to the contract. The description content is stored off-chain; only its 32-byte hash is recorded on-chain.

- **Parameters:**
  - `respondent` — Principal of the opposing party. Cannot be the caller.
  - `domain-id` — Active domain that categorizes the dispute.
  - `description-hash` — 32-byte hash of the off-chain dispute description document.
- **Returns:** `(ok uint)` — The newly assigned dispute ID.
- **Restrictions:** Caller cannot be the same as respondent. Domain must be active. Caller must have sufficient STX for the filing fee.

---

#### `file-dispute-for`

```clarity
(file-dispute-for (claimant principal) (respondent principal) (domain-id uint) (description-hash (buff 32)))
```

Opens a dispute on behalf of two parties. No filing fee is charged at the contract level; the calling market contract is responsible for its own fee logic.

- **Parameters:**
  - `claimant` — Principal of the disputing party.
  - `respondent` — Principal of the opposing party.
  - `domain-id` — Active domain category.
  - `description-hash` — 32-byte hash of the off-chain description.
- **Returns:** `(ok uint)` — The newly assigned dispute ID.
- **Restrictions:** Caller must be an authorized market contract. Claimant and respondent must be different principals. Domain must be active.

---

#### `assign-self`

```clarity
(assign-self (dispute-id uint))
```

Allows a registered, active arbitrator to self-assign to an open dispute. The arbitrator cannot be a party (claimant or respondent) to the dispute. A per-arbitrator cooldown of `COOLDOWN-BLOCKS` (~1 day) is enforced between assignments.

- **Parameters:**
  - `dispute-id` — ID of the open dispute to assign.
- **Returns:** `(ok true)`
- **Restrictions:** Caller must be active and registered. Dispute must be in `STATUS-OPEN`. No arbitrator must already be assigned. Caller must not be the claimant or respondent. Cooldown period must have passed since the last assignment.

---

#### `resolve-dispute`

```clarity
(resolve-dispute (dispute-id uint) (outcome uint) (resolution-hash (buff 32)))
```

Allows the assigned arbitrator to record the resolution outcome. If a filing fee was paid, the arbitrator receives `RESOLUTION-REWARD` (0.25 STX).

- **Parameters:**
  - `dispute-id` — ID of the assigned dispute.
  - `outcome` — Resolution decision: `1` = claimant wins, `2` = respondent wins, `3` = split.
  - `resolution-hash` — 32-byte hash of the off-chain resolution rationale document.
- **Returns:** `(ok true)`
- **Restrictions:** Caller must be the assigned arbitrator. Dispute must be in `STATUS-ASSIGNED`. Outcome must be 1, 2, or 3.

---

#### `appeal-dispute`

```clarity
(appeal-dispute (dispute-id uint))
```

Allows a claimant or respondent to appeal a resolved dispute within the `REVIEW-WINDOW` (~10 days). Each dispute may only be appealed once. Appeal increments the arbitrator's `total-appealed` counter, which factors into their appeal-rate metric.

- **Parameters:**
  - `dispute-id` — ID of the resolved dispute.
- **Returns:** `(ok true)`
- **Restrictions:** Caller must be the claimant or respondent. Dispute must be in `STATUS-RESOLVED` and not already appealed. Current block height must be within the review window.

---

#### `close-dispute`

```clarity
(close-dispute (dispute-id uint))
```

Transitions a resolved, non-appealed dispute to `STATUS-CLOSED` after the review window has expired. Can be called by anyone once the window has passed.

- **Parameters:**
  - `dispute-id` — ID of the resolved dispute.
- **Returns:** `(ok true)`
- **Restrictions:** Dispute must be in `STATUS-RESOLVED`. Current block height must be after the review window deadline.

---

### Review System

#### `submit-review`

```clarity
(submit-review
  (dispute-id uint)
  (fairness-score uint)
  (expertise-score uint)
  (efficiency-score uint)
  (comment-hash (buff 32)))
```

Submits a three-dimensional scored review for the assigned arbitrator of a dispute. Scores are accumulated into the arbitrator's cumulative sums, which are used to derive on-chain averages. Each party may submit one review per dispute.

- **Parameters:**
  - `dispute-id` — ID of the resolved or closed dispute.
  - `fairness-score` — Impartiality score from 1 to 100.
  - `expertise-score` — Domain knowledge score from 1 to 100.
  - `efficiency-score` — Process quality and timeliness score from 1 to 100.
  - `comment-hash` — 32-byte hash of an optional off-chain comment.
- **Returns:** `(ok true)`
- **Restrictions:** All scores must be in range 1–100. Dispute must be resolved or closed. Caller must be the claimant or respondent. Must be within the review window. Caller must not have already reviewed this dispute.

---

### Read-Only Functions

#### `get-arbitrator-profile`

```clarity
(get-arbitrator-profile (arbitrator principal))
```

Returns the full arbitrator profile including computed on-chain averages and performance rates.

- **Returns:**
  ```
  {
    arbitrator,
    registered-at,
    stake,
    active,
    total-assigned,
    total-resolved,
    total-appealed,
    total-reviews,
    avg-fairness,          ;; fairness-score-sum / total-reviews
    avg-expertise,         ;; expertise-score-sum / total-reviews
    avg-efficiency,        ;; efficiency-score-sum / total-reviews
    resolution-rate-bps,   ;; (total-resolved / total-assigned) * 10000
    appeal-rate-bps        ;; (total-appealed / total-resolved) * 10000
  }
  ```

---

#### `get-arbitrator-domain-expertise`

```clarity
(get-arbitrator-domain-expertise (arbitrator principal) (domain-id uint))
```

Returns an arbitrator's declared expertise level and verification status for a specific domain.

- **Returns:** `{ declared-expertise: uint, verified: bool }`

---

#### `get-dispute`

```clarity
(get-dispute (dispute-id uint))
```

Returns the full dispute record for a given ID.

---

#### `get-review`

```clarity
(get-review (dispute-id uint) (reviewer principal))
```

Returns a specific review submitted by a reviewer for a given dispute.

---

#### `get-domain`

```clarity
(get-domain (domain-id uint))
```

Returns domain metadata (name, description, active flag, creation block) for a given domain ID.

---

#### `get-domain-by-name`

```clarity
(get-domain-by-name (name (string-ascii 64)))
```

Returns domain metadata looked up by its string name rather than numeric ID.

---

#### `is-active-arbitrator`

```clarity
(is-active-arbitrator (who principal))
```

Returns `true` if the given principal is a registered and currently active arbitrator.

---

#### `get-dispute-role`

```clarity
(get-dispute-role (who principal) (dispute-id uint))
```

Returns the role (`"claimant"` or `"respondent"`) of a given principal in a dispute, or `none` if they have no role.

---

#### `get-global-stats`

```clarity
(get-global-stats)
```

Returns platform-wide counters: total disputes filed, total registered arbitrators, next dispute ID, and next domain ID.

---

#### `can-assign`

```clarity
(can-assign (arbitrator principal))
```

Returns `true` if the arbitrator is active and has passed their cooldown period, meaning they are eligible to self-assign to a new dispute.

---

#### `blocks-until-deadline`

```clarity
(blocks-until-deadline (dispute-id uint))
```

Returns the number of blocks remaining before the resolution deadline for an assigned dispute. Returns `u0` if the deadline has passed or the dispute is not in `STATUS-ASSIGNED`.

---

#### `is-market-authorized`

```clarity
(is-market-authorized (market principal))
```

Returns `true` if the given principal is an authorized market contract.

---

## Dispute Status Flow

```
file-dispute / file-dispute-for
           |
           v
      STATUS-OPEN (1)
           |
      assign-self
           |
           v
    STATUS-ASSIGNED (2)
           |
     resolve-dispute
           |
           v
    STATUS-RESOLVED (3)
          / \
 appeal-dispute  close-dispute
        /           \
       v             v
STATUS-APPEALED (4)  STATUS-CLOSED (5)
```

`admin-close-dispute` can transition any non-closed dispute directly to `STATUS-CLOSED`.

---

## Scoring and Metrics

All scoring is performed using integer arithmetic. Averages are computed by dividing the cumulative score sum by the total number of reviews. A safe division helper returns `u0` when the denominator is zero, preventing division-by-zero errors for arbitrators who have not yet received any reviews.

**Average scores** (each in the range 0–100):

```
avg-fairness   = fairness-score-sum   / total-reviews
avg-expertise  = expertise-score-sum  / total-reviews
avg-efficiency = efficiency-score-sum / total-reviews
```

**Rate metrics** (expressed in basis points, 0–10000, where 10000 = 100%):

```
resolution-rate-bps = (total-resolved * 10000) / total-assigned
appeal-rate-bps     = (total-appealed * 10000) / total-resolved
```

A high `resolution-rate-bps` indicates the arbitrator completes most cases they take on. A low `appeal-rate-bps` indicates parties tend to accept the arbitrator's decisions rather than challenge them.

---

## Economic Parameters

| Action | Amount |
|---|---|
| Register as arbitrator | 1 STX deposited to contract |
| File a dispute directly | 0.5 STX deposited to contract |
| Resolve a fee-paid dispute | 0.25 STX released to arbitrator |
| Deactivate arbitrator | Full stake returned to arbitrator |

Market-filed disputes (`file-dispute-for`) do not require the filing fee at the contract level. Fee collection and distribution for those disputes is the responsibility of the calling market contract.

---

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) v2.0 or later
- [Node.js](https://nodejs.org/) v18 or later (for Clarinet's test runner)
- Git

### Clone and Initialize

```bash
git clone <your-repository-url>
cd gavelmark
```

### Install Clarinet

```bash
# macOS via Homebrew
brew install clarinet

# Or via the install script
curl -L https://raw.githubusercontent.com/hirosystems/clarinet/main/install.sh | sh
```

### Verify Installation

```bash
clarinet --version
```

### Set Up the Project

If starting from scratch, initialize a Clarinet project and add the contract:

```bash
clarinet new gavelmark
cd gavelmark
clarinet contract new gavelmark
```

Copy the contract source into `contracts/gavelmark.clar`, then verify the project structure is valid:

```bash
clarinet check
```

A successful check produces no errors, confirming all syntax and type constraints are satisfied.

---

## Testing

### Run the Test Suite

```bash
clarinet test
```

### Interactive Console

To manually invoke contract functions against a simulated blockchain:

```bash
clarinet console
```

Example console session:

```clarity
;; Register as an arbitrator
(contract-call? .gavelmark register-arbitrator)

;; Add a domain (as contract owner)
(contract-call? .gavelmark add-domain "DeFi" "Decentralized finance disputes")

;; Declare expertise in domain 1
(contract-call? .gavelmark declare-domain-expertise u1 u85)

;; File a dispute against another party
(contract-call? .gavelmark file-dispute 'ST1SJ3DTE5DN7X54YDH5D64R3BCB6A2AG2ZQ8YPD5 u1 0xdeadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeef)

;; Self-assign to dispute 1
(contract-call? .gavelmark assign-self u1)

;; Resolve dispute 1 with outcome 1 (claimant wins)
(contract-call? .gavelmark resolve-dispute u1 u1 0xabcdefabcdefabcdefabcdefabcdefabcdefabcdefabcdefabcdefabcdefabcd)

;; Read arbitrator profile
(contract-call? .gavelmark get-arbitrator-profile tx-sender)
```

---

## Deployment

### Testnet Deployment

1. Configure your Clarinet project with a testnet deployment plan. Edit `deployments/default.devnet-plan.yaml` or create a testnet plan:

```yaml
id: 0
name: testnet-deployment
network: testnet
stacks-node: "https://api.testnet.hiro.so"
bitcoin-node: "https://api.testnet.hiro.so"
plan:
  batches:
    - id: 0
      transactions:
        - contract-publish:
            contract-name: gavelmark
            expected-sender: <YOUR-TESTNET-ADDRESS>
            cost: 10000
            path: contracts/gavelmark.clar
```

2. Fund your testnet wallet at the [Stacks Testnet Faucet](https://explorer.hiro.so/sandbox/faucet?chain=testnet).

3. Run the deployment:

```bash
clarinet deployments apply --manifest deployments/testnet.yaml
```

### Mainnet Deployment

1. Ensure your wallet has sufficient STX for transaction fees.

2. Run a final check before deployment:

```bash
clarinet check
```

3. Create and apply a mainnet deployment plan:

```bash
clarinet deployments apply --manifest deployments/mainnet.yaml
```

4. After deployment, record the contract address and call `add-domain` to configure the initial set of dispute domains before opening the platform to users.

### Post-Deployment Setup Checklist

- [ ] Call `add-domain` for each initial domain category.
- [ ] Call `authorize-market` for each integrated dispute market contract.
- [ ] Verify arbitrator domain expertise declarations as appropriate.
- [ ] Confirm `get-global-stats` returns expected initial values.
- [ ] Test the end-to-end dispute lifecycle on testnet before mainnet go-live.

---

## Integration Guide

External dispute market contracts wishing to file disputes programmatically must:

1. Be authorized by the GavelMark contract owner via `authorize-market`.
2. Call `file-dispute-for` with the claimant and respondent principals, the active `domain-id`, and a `description-hash`.
3. Store the returned `dispute-id` to track the dispute status via `get-dispute`.

To surface arbitrator quality data in your market UI, call `get-arbitrator-profile` with the arbitrator principal. The returned `avg-fairness`, `avg-expertise`, `avg-efficiency`, `resolution-rate-bps`, and `appeal-rate-bps` fields are suitable for display without any off-chain processing.

To check whether an arbitrator is eligible to self-assign before presenting them as an option, call `can-assign`.

---

## Security Considerations

- **On-chain data minimization** — Dispute descriptions and resolution rationale are stored off-chain. Only 32-byte hashes are committed on-chain, preventing sensitive content exposure while preserving integrity guarantees.
- **Conflict-of-interest prevention** — The contract explicitly prevents any party (claimant or respondent) from becoming the arbitrator for the same dispute via `ERR-SELF-ASSIGN`.
- **Cooldown enforcement** — Per-arbitrator cooldowns prevent a single actor from rapidly monopolizing dispute assignments.
- **Review integrity** — Only verified dispute parties can submit reviews, and each party is limited to one review per dispute. Reviews are time-gated to the review window.
- **Stake as sybil deterrent** — The minimum stake requirement raises the economic cost of registering disposable arbitrator accounts.
- **Safe arithmetic** — All division operations use `safe-div`, which returns zero rather than failing when the denominator is zero, ensuring read-only profile queries do not revert for new arbitrators.
- **Market authorization scope** — Authorized markets can file disputes but cannot modify arbitrator profiles, domain configurations, or any other platform state. Market authorization should be granted only to audited, trusted contracts.