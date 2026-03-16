;; GavelMark
;; Profiles arbitrator fairness, domain expertise, and resolution efficiency
;; for on-chain dispute markets.

;; ============================================================
;; CONSTANTS
;; ============================================================

(define-constant CONTRACT-OWNER tx-sender)

;; Error codes
(define-constant ERR-NOT-OWNER             (err u100))
(define-constant ERR-NOT-AUTHORIZED        (err u101))
(define-constant ERR-ALREADY-REGISTERED   (err u102))
(define-constant ERR-NOT-REGISTERED       (err u103))
(define-constant ERR-DISPUTE-NOT-FOUND    (err u104))
(define-constant ERR-DISPUTE-CLOSED       (err u105))
(define-constant ERR-DISPUTE-OPEN         (err u106))
(define-constant ERR-INVALID-DOMAIN       (err u107))
(define-constant ERR-INVALID-SCORE        (err u108))
(define-constant ERR-ALREADY-REVIEWED     (err u109))
(define-constant ERR-NOT-PARTY            (err u110))
(define-constant ERR-SELF-ASSIGN          (err u111))
(define-constant ERR-ALREADY-ASSIGNED     (err u112))
(define-constant ERR-NOT-ASSIGNED         (err u113))
(define-constant ERR-INVALID-OUTCOME      (err u114))
(define-constant ERR-INSUFFICIENT-STAKE   (err u115))
(define-constant ERR-COOLDOWN-ACTIVE      (err u116))
(define-constant ERR-DOMAIN-EXISTS        (err u117))
(define-constant ERR-MAX-DOMAINS-REACHED  (err u118))

;; Dispute status codes
(define-constant STATUS-OPEN       u1)
(define-constant STATUS-ASSIGNED   u2)
(define-constant STATUS-RESOLVED   u3)
(define-constant STATUS-APPEALED   u4)
(define-constant STATUS-CLOSED     u5)

;; Scoring bounds (1-100 inclusive)
(define-constant MIN-SCORE u1)
(define-constant MAX-SCORE u100)

;; Stake and fee parameters (in micro-STX)
(define-constant MIN-ARBITRATOR-STAKE    u1000000)   ;; 1 STX
(define-constant DISPUTE-FILING-FEE     u500000)     ;; 0.5 STX
(define-constant RESOLUTION-REWARD      u250000)     ;; 0.25 STX

;; Timing parameters (in blocks)
(define-constant REVIEW-WINDOW          u1440)  ;; ~10 days at ~10 min/block
(define-constant RESOLUTION-DEADLINE    u2016)  ;; ~14 days
(define-constant COOLDOWN-BLOCKS        u144)   ;; ~1 day

;; Domain limits
(define-constant MAX-DOMAINS u16)

;; ============================================================
;; DATA MAPS AND VARS
;; ============================================================

;; Global counters
(define-data-var next-dispute-id   uint u1)
(define-data-var next-domain-id    uint u1)
(define-data-var total-disputes    uint u0)
(define-data-var total-arbitrators uint u0)

;; Domain registry: domain-id -> domain info
(define-map domains
  { domain-id: uint }
  {
    name:        (string-ascii 64),
    description: (string-ascii 256),
    active:      bool,
    created-at:  uint
  }
)

;; Reverse lookup: domain name -> domain-id
(define-map domain-name-index
  { name: (string-ascii 64) }
  { domain-id: uint }
)

;; Arbitrator profiles
(define-map arbitrators
  { arbitrator: principal }
  {
    registered-at:        uint,
    stake:                uint,
    active:               bool,
    total-assigned:       uint,
    total-resolved:       uint,
    total-appealed:       uint,
    ;; Cumulative score numerators (divided by total-reviews for averages)
    fairness-score-sum:   uint,
    expertise-score-sum:  uint,
    efficiency-score-sum: uint,
    total-reviews:        uint,
    last-assigned-block:  uint
  }
)

;; Arbitrator domain expertise declarations
;; arbitrator + domain-id -> expertise level (1-100)
(define-map arbitrator-domains
  { arbitrator: principal, domain-id: uint }
  { declared-expertise: uint, verified: bool }
)

;; Disputes
(define-map disputes
  { dispute-id: uint }
  {
    claimant:         principal,
    respondent:       principal,
    arbitrator:       (optional principal),
    domain-id:        uint,
    status:           uint,
    description-hash: (buff 32),
    filed-at:         uint,
    assigned-at:      uint,
    resolved-at:      uint,
    resolution-hash:  (buff 32),
    outcome:          uint,   ;; 0=none 1=claimant-wins 2=respondent-wins 3=split
    appealed:         bool,
    filing-fee-paid:  uint
  }
)

;; Review records: dispute-id + reviewer -> review
(define-map reviews
  { dispute-id: uint, reviewer: principal }
  {
    fairness-score:   uint,
    expertise-score:  uint,
    efficiency-score: uint,
    comment-hash:     (buff 32),
    reviewed-at:      uint
  }
)

;; Track which disputes a principal has filed or responded to
(define-map principal-disputes
  { principal: principal, dispute-id: uint }
  { role: (string-ascii 16) }   ;; "claimant" or "respondent"
)

;; Authorized market contracts that can file disputes programmatically
(define-map authorized-markets
  { market: principal }
  { authorized: bool, added-at: uint }
)

;; ============================================================
;; PRIVATE HELPERS
;; ============================================================

(define-private (is-owner)
  (is-eq tx-sender CONTRACT-OWNER)
)

(define-private (is-authorized-market (caller principal))
  (default-to false
    (get authorized (map-get? authorized-markets { market: caller }))
  )
)

(define-private (arbitrator-exists (who principal))
  (is-some (map-get? arbitrators { arbitrator: who }))
)

(define-private (domain-exists (did uint))
  (match (map-get? domains { domain-id: did })
    entry (get active entry)
    false
  )
)

(define-private (valid-score (score uint))
  (and (>= score MIN-SCORE) (<= score MAX-SCORE))
)

(define-private (get-dispute-or-err (dispute-id uint))
  (match (map-get? disputes { dispute-id: dispute-id })
    d (ok d)
    ERR-DISPUTE-NOT-FOUND
  )
)

;; Safe division returning 0 when denominator is 0
(define-private (safe-div (num uint) (den uint))
  (if (is-eq den u0) u0 (/ num den))
)

;; Update arbitrator aggregate scores after a new review
(define-private (apply-review
    (arbitrator principal)
    (fairness   uint)
    (expertise  uint)
    (efficiency uint))
  (match (map-get? arbitrators { arbitrator: arbitrator })
    profile
      (map-set arbitrators
        { arbitrator: arbitrator }
        (merge profile {
          fairness-score-sum:   (+ (get fairness-score-sum   profile) fairness),
          expertise-score-sum:  (+ (get expertise-score-sum  profile) expertise),
          efficiency-score-sum: (+ (get efficiency-score-sum profile) efficiency),
          total-reviews:        (+ (get total-reviews profile) u1)
        })
      )
    false
  )
)

;; ============================================================
;; OWNER FUNCTIONS
;; ============================================================

;; Register a new dispute domain
(define-public (add-domain
    (name        (string-ascii 64))
    (description (string-ascii 256)))
  (begin
    (asserts! (is-owner) ERR-NOT-OWNER)
    (asserts! (is-none (map-get? domain-name-index { name: name })) ERR-DOMAIN-EXISTS)
    (asserts! (< (var-get next-domain-id) (+ MAX-DOMAINS u1)) ERR-MAX-DOMAINS-REACHED)
    (let ((did (var-get next-domain-id)))
      (map-set domains
        { domain-id: did }
        {
          name:        name,
          description: description,
          active:      true,
          created-at:  stacks-block-height
        }
      )
      (map-set domain-name-index { name: name } { domain-id: did })
      (var-set next-domain-id (+ did u1))
      (ok did)
    )
  )
)

;; Deactivate a domain
(define-public (deactivate-domain (domain-id uint))
  (begin
    (asserts! (is-owner) ERR-NOT-OWNER)
    (match (map-get? domains { domain-id: domain-id })
      entry
        (begin
          (map-set domains
            { domain-id: domain-id }
            (merge entry { active: false })
          )
          (ok true)
        )
      ERR-INVALID-DOMAIN
    )
  )
)

;; Authorize an external market contract to file disputes
(define-public (authorize-market (market principal))
  (begin
    (asserts! (is-owner) ERR-NOT-OWNER)
    (map-set authorized-markets
      { market: market }
      { authorized: true, added-at: stacks-block-height }
    )
    (ok true)
  )
)

;; Revoke a market's authorization
(define-public (revoke-market (market principal))
  (begin
    (asserts! (is-owner) ERR-NOT-OWNER)
    (map-set authorized-markets
      { market: market }
      { authorized: false, added-at: stacks-block-height }
    )
    (ok true)
  )
)

;; Force-close a stale dispute (owner safety valve)
(define-public (admin-close-dispute (dispute-id uint))
  (begin
    (asserts! (is-owner) ERR-NOT-OWNER)
    (let ((d (try! (get-dispute-or-err dispute-id))))
      (asserts! (not (is-eq (get status d) STATUS-CLOSED)) ERR-DISPUTE-CLOSED)
      (map-set disputes
        { dispute-id: dispute-id }
        (merge d { status: STATUS-CLOSED })
      )
      (ok true)
    )
  )
)

;; ============================================================
;; ARBITRATOR REGISTRATION
;; ============================================================

;; Register as an arbitrator by staking STX
(define-public (register-arbitrator)
  (begin
    (asserts! (not (arbitrator-exists tx-sender)) ERR-ALREADY-REGISTERED)
    (try! (stx-transfer? MIN-ARBITRATOR-STAKE tx-sender (as-contract tx-sender)))
    (map-set arbitrators
      { arbitrator: tx-sender }
      {
        registered-at:        stacks-block-height,
        stake:                MIN-ARBITRATOR-STAKE,
        active:               true,
        total-assigned:       u0,
        total-resolved:       u0,
        total-appealed:       u0,
        fairness-score-sum:   u0,
        expertise-score-sum:  u0,
        efficiency-score-sum: u0,
        total-reviews:        u0,
        last-assigned-block:  u0
      }
    )
    (var-set total-arbitrators (+ (var-get total-arbitrators) u1))
    (ok true)
  )
)

;; Add additional stake (increases credibility)
(define-public (add-stake (amount uint))
  (begin
    (asserts! (arbitrator-exists tx-sender) ERR-NOT-REGISTERED)
    (asserts! (> amount u0) ERR-INSUFFICIENT-STAKE)
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    (match (map-get? arbitrators { arbitrator: tx-sender })
      profile
        (begin
          (map-set arbitrators
            { arbitrator: tx-sender }
            (merge profile { stake: (+ (get stake profile) amount) })
          )
          (ok (+ (get stake profile) amount))
        )
      ERR-NOT-REGISTERED
    )
  )
)

;; Deactivate own arbitrator profile and withdraw stake
(define-public (deactivate-arbitrator)
  (begin
    (asserts! (arbitrator-exists tx-sender) ERR-NOT-REGISTERED)
    (match (map-get? arbitrators { arbitrator: tx-sender })
      profile
        (let ((stake-amount (get stake profile)))
          (map-set arbitrators
            { arbitrator: tx-sender }
            (merge profile { active: false, stake: u0 })
          )
          (as-contract
            (stx-transfer? stake-amount tx-sender tx-sender)
          )
        )
      ERR-NOT-REGISTERED
    )
  )
)

;; Declare expertise in a domain
(define-public (declare-domain-expertise (domain-id uint) (level uint))
  (begin
    (asserts! (arbitrator-exists tx-sender) ERR-NOT-REGISTERED)
    (asserts! (domain-exists domain-id) ERR-INVALID-DOMAIN)
    (asserts! (valid-score level) ERR-INVALID-SCORE)
    (map-set arbitrator-domains
      { arbitrator: tx-sender, domain-id: domain-id }
      { declared-expertise: level, verified: false }
    )
    (ok true)
  )
)

;; Owner can verify an arbitrator's domain expertise
(define-public (verify-domain-expertise (arbitrator principal) (domain-id uint))
  (begin
    (asserts! (is-owner) ERR-NOT-OWNER)
    (match (map-get? arbitrator-domains { arbitrator: arbitrator, domain-id: domain-id })
      entry
        (begin
          (map-set arbitrator-domains
            { arbitrator: arbitrator, domain-id: domain-id }
            (merge entry { verified: true })
          )
          (ok true)
        )
      ERR-INVALID-DOMAIN
    )
  )
)

;; ============================================================
;; DISPUTE LIFECYCLE
;; ============================================================

;; File a new dispute
(define-public (file-dispute
    (respondent       principal)
    (domain-id        uint)
    (description-hash (buff 32)))
  (begin
    (asserts! (not (is-eq tx-sender respondent)) ERR-SELF-ASSIGN)
    (asserts! (domain-exists domain-id) ERR-INVALID-DOMAIN)
    (try! (stx-transfer? DISPUTE-FILING-FEE tx-sender (as-contract tx-sender)))
    (let ((did (var-get next-dispute-id)))
      (map-set disputes
        { dispute-id: did }
        {
          claimant:         tx-sender,
          respondent:       respondent,
          arbitrator:       none,
          domain-id:        domain-id,
          status:           STATUS-OPEN,
          description-hash: description-hash,
          filed-at:         stacks-block-height,
          assigned-at:      u0,
          resolved-at:      u0,
          resolution-hash:  0x0000000000000000000000000000000000000000000000000000000000000000,
          outcome:          u0,
          appealed:         false,
          filing-fee-paid:  DISPUTE-FILING-FEE
        }
      )
      (map-set principal-disputes
        { principal: tx-sender, dispute-id: did }
        { role: "claimant" }
      )
      (map-set principal-disputes
        { principal: respondent, dispute-id: did }
        { role: "respondent" }
      )
      (var-set next-dispute-id  (+ did u1))
      (var-set total-disputes   (+ (var-get total-disputes) u1))
      (ok did)
    )
  )
)

;; File a dispute on behalf of parties (authorized market contracts only)
(define-public (file-dispute-for
    (claimant         principal)
    (respondent       principal)
    (domain-id        uint)
    (description-hash (buff 32)))
  (begin
    (asserts! (is-authorized-market tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (not (is-eq claimant respondent)) ERR-SELF-ASSIGN)
    (asserts! (domain-exists domain-id) ERR-INVALID-DOMAIN)
    (let ((did (var-get next-dispute-id)))
      (map-set disputes
        { dispute-id: did }
        {
          claimant:         claimant,
          respondent:       respondent,
          arbitrator:       none,
          domain-id:        domain-id,
          status:           STATUS-OPEN,
          description-hash: description-hash,
          filed-at:         stacks-block-height,
          assigned-at:      u0,
          resolved-at:      u0,
          resolution-hash:  0x0000000000000000000000000000000000000000000000000000000000000000,
          outcome:          u0,
          appealed:         false,
          filing-fee-paid:  u0
        }
      )
      (map-set principal-disputes
        { principal: claimant, dispute-id: did }
        { role: "claimant" }
      )
      (map-set principal-disputes
        { principal: respondent, dispute-id: did }
        { role: "respondent" }
      )
      (var-set next-dispute-id (+ did u1))
      (var-set total-disputes  (+ (var-get total-disputes) u1))
      (ok did)
    )
  )
)

;; Arbitrator self-assigns to an open dispute
(define-public (assign-self (dispute-id uint))
  (begin
    (asserts! (arbitrator-exists tx-sender) ERR-NOT-REGISTERED)
    (let ((profile (unwrap! (map-get? arbitrators { arbitrator: tx-sender }) ERR-NOT-REGISTERED))
          (d       (try! (get-dispute-or-err dispute-id))))
      (asserts! (get active profile) ERR-NOT-AUTHORIZED)
      (asserts! (is-eq (get status d) STATUS-OPEN) ERR-DISPUTE-CLOSED)
      (asserts! (not (is-eq tx-sender (get claimant d))) ERR-SELF-ASSIGN)
      (asserts! (not (is-eq tx-sender (get respondent d))) ERR-SELF-ASSIGN)
      (asserts! (is-none (get arbitrator d)) ERR-ALREADY-ASSIGNED)
      ;; Enforce per-arbitrator cooldown
      (asserts!
        (or
          (is-eq (get last-assigned-block profile) u0)
          (>= stacks-block-height
              (+ (get last-assigned-block profile) COOLDOWN-BLOCKS))
        )
        ERR-COOLDOWN-ACTIVE
      )
      (map-set disputes
        { dispute-id: dispute-id }
        (merge d {
          arbitrator:  (some tx-sender),
          status:      STATUS-ASSIGNED,
          assigned-at: stacks-block-height
        })
      )
      (map-set arbitrators
        { arbitrator: tx-sender }
        (merge profile {
          total-assigned:      (+ (get total-assigned profile) u1),
          last-assigned-block: stacks-block-height
        })
      )
      (ok true)
    )
  )
)

;; Assigned arbitrator resolves a dispute
(define-public (resolve-dispute
    (dispute-id      uint)
    (outcome         uint)
    (resolution-hash (buff 32)))
  (begin
    ;; outcome: 1=claimant-wins, 2=respondent-wins, 3=split
    (asserts! (and (>= outcome u1) (<= outcome u3)) ERR-INVALID-OUTCOME)
    (let ((d (try! (get-dispute-or-err dispute-id))))
      (asserts! (is-eq (get status d) STATUS-ASSIGNED) ERR-DISPUTE-CLOSED)
      (asserts! (is-eq (some tx-sender) (get arbitrator d)) ERR-NOT-ASSIGNED)
      (map-set disputes
        { dispute-id: dispute-id }
        (merge d {
          status:          STATUS-RESOLVED,
          resolved-at:     stacks-block-height,
          resolution-hash: resolution-hash,
          outcome:         outcome
        })
      )
      (match (map-get? arbitrators { arbitrator: tx-sender })
        profile
          (map-set arbitrators
            { arbitrator: tx-sender }
            (merge profile {
              total-resolved: (+ (get total-resolved profile) u1)
            })
          )
        false
      )
      ;; Pay out resolution reward from filing fee (if fee was paid)
      (if (> (get filing-fee-paid d) u0)
        (as-contract
          (stx-transfer? RESOLUTION-REWARD tx-sender tx-sender)
        )
        (ok true)
      )
    )
  )
)

;; A dispute party appeals a resolved dispute
(define-public (appeal-dispute (dispute-id uint))
  (let ((d (try! (get-dispute-or-err dispute-id))))
    (asserts! (is-eq (get status d) STATUS-RESOLVED) ERR-DISPUTE-OPEN)
    (asserts! (not (get appealed d)) ERR-DISPUTE-CLOSED)
    (asserts!
      (or
        (is-eq tx-sender (get claimant d))
        (is-eq tx-sender (get respondent d))
      )
      ERR-NOT-PARTY
    )
    ;; Must appeal within review window
    (asserts!
      (<= stacks-block-height (+ (get resolved-at d) REVIEW-WINDOW))
      ERR-DISPUTE-CLOSED
    )
    (map-set disputes
      { dispute-id: dispute-id }
      (merge d { status: STATUS-APPEALED, appealed: true })
    )
    ;; Increment arbitrator appeal count
    (match (get arbitrator d)
      arb
        (match (map-get? arbitrators { arbitrator: arb })
          profile
            (map-set arbitrators
              { arbitrator: arb }
              (merge profile {
                total-appealed: (+ (get total-appealed profile) u1)
              })
            )
          false
        )
      false
    )
    (ok true)
  )
)

;; Close a resolved (non-appealed) dispute after the review window passes
(define-public (close-dispute (dispute-id uint))
  (let ((d (try! (get-dispute-or-err dispute-id))))
    (asserts! (is-eq (get status d) STATUS-RESOLVED) ERR-DISPUTE-OPEN)
    (asserts!
      (> stacks-block-height (+ (get resolved-at d) REVIEW-WINDOW))
      ERR-DISPUTE-OPEN
    )
    (map-set disputes
      { dispute-id: dispute-id }
      (merge d { status: STATUS-CLOSED })
    )
    (ok true)
  )
)

;; ============================================================
;; REVIEW SYSTEM
;; ============================================================

;; A dispute party submits a scored review for the assigned arbitrator
(define-public (submit-review
    (dispute-id       uint)
    (fairness-score   uint)
    (expertise-score  uint)
    (efficiency-score uint)
    (comment-hash     (buff 32)))
  (begin
    (asserts! (valid-score fairness-score)   ERR-INVALID-SCORE)
    (asserts! (valid-score expertise-score)  ERR-INVALID-SCORE)
    (asserts! (valid-score efficiency-score) ERR-INVALID-SCORE)
    (let ((d (try! (get-dispute-or-err dispute-id))))
      ;; Only resolved or closed disputes can be reviewed
      (asserts!
        (or
          (is-eq (get status d) STATUS-RESOLVED)
          (is-eq (get status d) STATUS-CLOSED)
        )
        ERR-DISPUTE-OPEN
      )
      ;; Only dispute parties may leave reviews
      (asserts!
        (or
          (is-eq tx-sender (get claimant d))
          (is-eq tx-sender (get respondent d))
        )
        ERR-NOT-PARTY
      )
      ;; Must be within review window
      (asserts!
        (<= stacks-block-height (+ (get resolved-at d) REVIEW-WINDOW))
        ERR-DISPUTE-CLOSED
      )
      ;; One review per party per dispute
      (asserts!
        (is-none (map-get? reviews { dispute-id: dispute-id, reviewer: tx-sender }))
        ERR-ALREADY-REVIEWED
      )
      ;; Arbitrator must be assigned
      (let ((arb (unwrap! (get arbitrator d) ERR-NOT-ASSIGNED)))
        (map-set reviews
          { dispute-id: dispute-id, reviewer: tx-sender }
          {
            fairness-score:   fairness-score,
            expertise-score:  expertise-score,
            efficiency-score: efficiency-score,
            comment-hash:     comment-hash,
            reviewed-at:      stacks-block-height
          }
        )
        (apply-review arb fairness-score expertise-score efficiency-score)
        (ok true)
      )
    )
  )
)

;; ============================================================
;; READ-ONLY FUNCTIONS
;; ============================================================

;; Get arbitrator profile with computed averages and performance rates
(define-read-only (get-arbitrator-profile (arbitrator principal))
  (match (map-get? arbitrators { arbitrator: arbitrator })
    profile
      (let ((reviews-count (get total-reviews profile)))
        (ok {
          arbitrator:          arbitrator,
          registered-at:       (get registered-at profile),
          stake:               (get stake profile),
          active:              (get active profile),
          total-assigned:      (get total-assigned profile),
          total-resolved:      (get total-resolved profile),
          total-appealed:      (get total-appealed profile),
          total-reviews:       reviews-count,
          avg-fairness:        (safe-div (get fairness-score-sum   profile) reviews-count),
          avg-expertise:       (safe-div (get expertise-score-sum  profile) reviews-count),
          avg-efficiency:      (safe-div (get efficiency-score-sum profile) reviews-count),
          ;; Resolution rate (resolved / assigned) expressed as basis points (0-10000)
          resolution-rate-bps: (safe-div
                                  (* (get total-resolved profile) u10000)
                                  (get total-assigned profile)),
          ;; Appeal rate (appealed / resolved) expressed as basis points (0-10000)
          appeal-rate-bps:     (safe-div
                                  (* (get total-appealed profile) u10000)
                                  (get total-resolved profile))
        })
      )
    ERR-NOT-REGISTERED
  )
)

;; Get an arbitrator's declared (and optionally verified) domain expertise
(define-read-only (get-arbitrator-domain-expertise (arbitrator principal) (domain-id uint))
  (match (map-get? arbitrator-domains { arbitrator: arbitrator, domain-id: domain-id })
    entry (ok entry)
    ERR-INVALID-DOMAIN
  )
)

;; Get full dispute record
(define-read-only (get-dispute (dispute-id uint))
  (match (map-get? disputes { dispute-id: dispute-id })
    d (ok d)
    ERR-DISPUTE-NOT-FOUND
  )
)

;; Get a specific review by dispute and reviewer
(define-read-only (get-review (dispute-id uint) (reviewer principal))
  (match (map-get? reviews { dispute-id: dispute-id, reviewer: reviewer })
    r (ok r)
    ERR-DISPUTE-NOT-FOUND
  )
)

;; Get domain info by ID
(define-read-only (get-domain (domain-id uint))
  (match (map-get? domains { domain-id: domain-id })
    d (ok d)
    ERR-INVALID-DOMAIN
  )
)

;; Look up a domain by its name
(define-read-only (get-domain-by-name (name (string-ascii 64)))
  (match (map-get? domain-name-index { name: name })
    idx
      (match (map-get? domains { domain-id: (get domain-id idx) })
        d (ok d)
        ERR-INVALID-DOMAIN
      )
    ERR-INVALID-DOMAIN
  )
)

;; Check whether a principal is an active, registered arbitrator
(define-read-only (is-active-arbitrator (who principal))
  (match (map-get? arbitrators { arbitrator: who })
    profile (get active profile)
    false
  )
)

;; Return a principal's role ("claimant" or "respondent") in a dispute
(define-read-only (get-dispute-role (who principal) (dispute-id uint))
  (map-get? principal-disputes { principal: who, dispute-id: dispute-id })
)

;; Global platform statistics
(define-read-only (get-global-stats)
  (ok {
    total-disputes:    (var-get total-disputes),
    total-arbitrators: (var-get total-arbitrators),
    next-dispute-id:   (var-get next-dispute-id),
    next-domain-id:    (var-get next-domain-id)
  })
)

;; Check whether an arbitrator is eligible to self-assign (active + past cooldown)
(define-read-only (can-assign (arbitrator principal))
  (match (map-get? arbitrators { arbitrator: arbitrator })
    profile
      (and
        (get active profile)
        (or
          (is-eq (get last-assigned-block profile) u0)
          (>= stacks-block-height
              (+ (get last-assigned-block profile) COOLDOWN-BLOCKS))
        )
      )
    false
  )
)

;; Blocks remaining before the resolution deadline for an assigned dispute
(define-read-only (blocks-until-deadline (dispute-id uint))
  (match (map-get? disputes { dispute-id: dispute-id })
    d
      (if (is-eq (get status d) STATUS-ASSIGNED)
        (let ((deadline (+ (get assigned-at d) RESOLUTION-DEADLINE)))
          (if (>= stacks-block-height deadline)
            (ok u0)
            (ok (- deadline stacks-block-height))
          )
        )
        (ok u0)
      )
    ERR-DISPUTE-NOT-FOUND
  )
)

;; Check whether an external market contract is authorized
(define-read-only (is-market-authorized (market principal))
  (is-authorized-market market)
)
