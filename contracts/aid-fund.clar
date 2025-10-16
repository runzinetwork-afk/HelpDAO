;; HelpDAO Aid Fund Contract
;; Manages community aid fund, member registry, and aid requests

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_INSUFFICIENT_FUNDS (err u101))
(define-constant ERR_INVALID_AMOUNT (err u102))
(define-constant ERR_MEMBER_NOT_FOUND (err u103))
(define-constant ERR_MEMBER_ALREADY_EXISTS (err u104))
(define-constant ERR_INVALID_REQUEST (err u105))
(define-constant ERR_REQUEST_NOT_FOUND (err u106))
(define-constant ERR_REQUEST_LIMIT_EXCEEDED (err u107))
(define-constant ERR_INVALID_PARAMETERS (err u108))
(define-constant ERR_MEMBER_NOT_VERIFIED (err u109))

;; Aid fund constants
(define-constant MAX_AID_AMOUNT u5000000) ;; 5 STX maximum aid per request
(define-constant MIN_CONTRIBUTION u100000) ;; 0.1 STX minimum contribution
(define-constant MAX_REQUESTS_PER_MEMBER u3) ;; Maximum 3 requests per member
(define-constant REQUEST_COOLDOWN_PERIOD u144) ;; ~24 hours in blocks
(define-constant EMERGENCY_AID_THRESHOLD u500000) ;; 0.5 STX emergency threshold

;; Data variables
(define-data-var total-fund-balance uint u0)
(define-data-var next-request-id uint u1)
(define-data-var total-members uint u0)
(define-data-var total-contributions uint u0)
(define-data-var total-aid-distributed uint u0)
(define-data-var emergency-reserve uint u0)

;; Member registry
(define-map community-members
  principal
  {
    name: (string-ascii 50),
    address: (string-ascii 100),
    registration-time: uint,
    total-contributed: uint,
    total-received: uint,
    request-count: uint,
    last-request-time: uint,
    verified: bool,
    reputation-score: uint
  }
)

;; Aid requests
(define-map aid-requests
  uint
  {
    requester: principal,
    amount: uint,
    reason: (string-ascii 500),
    category: (string-ascii 50),
    submission-time: uint,
    status: (string-ascii 20),
    urgency: (string-ascii 20),
    community-notes: (string-ascii 200)
  }
)

;; Contribution history
(define-map contribution-history
  { contributor: principal, timestamp: uint }
  {
    amount: uint,
    transaction-type: (string-ascii 20)
  }
)

;; Member verification tracking
(define-map verification-requests
  principal
  {
    verifier: principal,
    verification-time: uint,
    notes: (string-ascii 200)
  }
)

;; Fund allocation tracking
(define-map fund-allocations
  uint ;; request-id
  {
    allocated-amount: uint,
    allocation-time: uint,
    distributor: principal
  }
)

;; Public Functions

;; Register as a community member
(define-public (register-member (name (string-ascii 50)) (address (string-ascii 100)))
  (let
    (
      (member tx-sender)
      (current-time u1)
    )
    ;; Validation checks
    (asserts! (> (len name) u0) ERR_INVALID_PARAMETERS)
    (asserts! (> (len address) u0) ERR_INVALID_PARAMETERS)
    (asserts! (is-none (map-get? community-members member)) ERR_MEMBER_ALREADY_EXISTS)
    
    ;; Create member record
    (map-set community-members member {
      name: name,
      address: address,
      registration-time: current-time,
      total-contributed: u0,
      total-received: u0,
      request-count: u0,
      last-request-time: u0,
      verified: false,
      reputation-score: u50 ;; Starting reputation score
    })
    
    ;; Update counters
    (var-set total-members (+ (var-get total-members) u1))
    
    (print {action: "member-registered", member: member, name: name})
    (ok true)
  )
)

;; Contribute STX to the community aid fund
(define-public (contribute-to-fund (amount uint))
  (let
    (
      (contributor tx-sender)
      (current-time u1)
      (member-data (unwrap! (map-get? community-members contributor) ERR_MEMBER_NOT_FOUND))
    )
    ;; Validation checks
    (asserts! (>= amount MIN_CONTRIBUTION) ERR_INVALID_AMOUNT)
    (asserts! (>= (stx-get-balance contributor) amount) ERR_INSUFFICIENT_FUNDS)
    
    ;; Transfer STX to contract
    (try! (stx-transfer? amount contributor (as-contract tx-sender)))
    
    ;; Update fund balance and member data
    (var-set total-fund-balance (+ (var-get total-fund-balance) amount))
    (var-set total-contributions (+ (var-get total-contributions) amount))
    
    ;; Update member contribution record
    (map-set community-members contributor (merge member-data {
      total-contributed: (+ (get total-contributed member-data) amount)
    }))
    
    ;; Record contribution history
    (map-set contribution-history 
      { contributor: contributor, timestamp: current-time }
      {
        amount: amount,
        transaction-type: "contribution"
      }
    )
    
    ;; Allocate 10% to emergency reserve
    (let
      (
        (reserve-amount (/ amount u10))
      )
      (var-set emergency-reserve (+ (var-get emergency-reserve) reserve-amount))
    )
    
    (print {action: "fund-contribution", contributor: contributor, amount: amount})
    (ok true)
  )
)

;; Submit an aid request
(define-public (submit-aid-request 
    (amount uint)
    (reason (string-ascii 500))
    (category (string-ascii 50))
    (urgency (string-ascii 20))
  )
  (let
    (
      (requester tx-sender)
      (request-id (var-get next-request-id))
      (current-time u1)
      (member-data (unwrap! (map-get? community-members requester) ERR_MEMBER_NOT_FOUND))
    )
    ;; Validation checks
    (asserts! (> amount u0) ERR_INVALID_AMOUNT)
    (asserts! (<= amount MAX_AID_AMOUNT) ERR_INVALID_AMOUNT)
    (asserts! (> (len reason) u0) ERR_INVALID_PARAMETERS)
    (asserts! (get verified member-data) ERR_MEMBER_NOT_VERIFIED)
    (asserts! (< (get request-count member-data) MAX_REQUESTS_PER_MEMBER) ERR_REQUEST_LIMIT_EXCEEDED)
    
    ;; Check cooldown period for non-emergency requests
    (if (not (is-eq urgency "emergency"))
      (asserts! (> current-time (+ (get last-request-time member-data) REQUEST_COOLDOWN_PERIOD)) 
        (err u110)) ;; Cooldown not met
      true
    )
    
    ;; Check if enough funds available
    (asserts! (>= (var-get total-fund-balance) amount) ERR_INSUFFICIENT_FUNDS)
    
    ;; Create aid request
    (map-set aid-requests request-id {
      requester: requester,
      amount: amount,
      reason: reason,
      category: category,
      submission-time: current-time,
      status: "pending",
      urgency: urgency,
      community-notes: ""
    })
    
    ;; Update member data
    (map-set community-members requester (merge member-data {
      request-count: (+ (get request-count member-data) u1),
      last-request-time: current-time
    }))
    
    ;; Update counters
    (var-set next-request-id (+ request-id u1))
    
    (print {action: "aid-request-submitted", request-id: request-id, requester: requester, amount: amount})
    (ok request-id)
  )
)

;; Disburse aid to approved requests (owner only)
(define-public (disburse-aid (request-id uint))
  (let
    (
      (request (unwrap! (map-get? aid-requests request-id) ERR_REQUEST_NOT_FOUND))
      (requester (get requester request))
      (amount (get amount request))
      (member-data (unwrap! (map-get? community-members requester) ERR_MEMBER_NOT_FOUND))
      (current-time u1)
    )
    ;; Only contract owner or verified community members can disburse
    (asserts! (or 
      (is-eq tx-sender CONTRACT_OWNER)
      (and 
        (is-some (map-get? community-members tx-sender))
        (get verified (unwrap-panic (map-get? community-members tx-sender)))
      )
    ) ERR_UNAUTHORIZED)
    
    ;; Check request is pending
    (asserts! (is-eq (get status request) "pending") (err u111))
    
    ;; Check sufficient funds
    (asserts! (>= (var-get total-fund-balance) amount) ERR_INSUFFICIENT_FUNDS)
    
    ;; Transfer aid to requester
    (try! (as-contract (stx-transfer? amount tx-sender requester)))
    
    ;; Update fund balance and tracking
    (var-set total-fund-balance (- (var-get total-fund-balance) amount))
    (var-set total-aid-distributed (+ (var-get total-aid-distributed) amount))
    
    ;; Update request status
    (map-set aid-requests request-id (merge request {
      status: "disbursed"
    }))
    
    ;; Update member received amount
    (map-set community-members requester (merge member-data {
      total-received: (+ (get total-received member-data) amount)
    }))
    
    ;; Record fund allocation
    (map-set fund-allocations request-id {
      allocated-amount: amount,
      allocation-time: current-time,
      distributor: tx-sender
    })
    
    (print {action: "aid-disbursed", request-id: request-id, recipient: requester, amount: amount})
    (ok true)
  )
)

;; Verify community member (owner or existing verified members only)
(define-public (verify-member (member principal) (notes (string-ascii 200)))
  (let
    (
      (verifier tx-sender)
      (current-time u1)
      (member-data (unwrap! (map-get? community-members member) ERR_MEMBER_NOT_FOUND))
    )
    ;; Authorization check
    (asserts! (or 
      (is-eq verifier CONTRACT_OWNER)
      (and 
        (is-some (map-get? community-members verifier))
        (get verified (unwrap-panic (map-get? community-members verifier)))
      )
    ) ERR_UNAUTHORIZED)
    
    ;; Update member verification status
    (map-set community-members member (merge member-data {
      verified: true,
      reputation-score: (+ (get reputation-score member-data) u25) ;; Boost reputation
    }))
    
    ;; Record verification
    (map-set verification-requests member {
      verifier: verifier,
      verification-time: current-time,
      notes: notes
    })
    
    (print {action: "member-verified", member: member, verifier: verifier})
    (ok true)
  )
)

;; Emergency aid disbursement (fast-track)
(define-public (emergency-aid-disburse (request-id uint))
  (let
    (
      (request (unwrap! (map-get? aid-requests request-id) ERR_REQUEST_NOT_FOUND))
      (amount (get amount request))
    )
    ;; Check if it's marked as emergency and within threshold
    (asserts! (is-eq (get urgency request) "emergency") (err u112))
    (asserts! (<= amount EMERGENCY_AID_THRESHOLD) ERR_INVALID_AMOUNT)
    (asserts! (>= (var-get emergency-reserve) amount) ERR_INSUFFICIENT_FUNDS)
    
    ;; Use emergency reserve
    (var-set emergency-reserve (- (var-get emergency-reserve) amount))
    
    ;; Call regular disbursement
    (try! (disburse-aid request-id))
    
    (print {action: "emergency-aid-disbursed", request-id: request-id, amount: amount})
    (ok true)
  )
)

;; Read-only functions
(define-read-only (get-fund-balance)
  (var-get total-fund-balance)
)

(define-read-only (get-member-info (member principal))
  (map-get? community-members member)
)

(define-read-only (get-aid-request (request-id uint))
  (map-get? aid-requests request-id)
)

(define-read-only (get-total-members)
  (var-get total-members)
)

(define-read-only (get-fund-statistics)
  (ok {
    total-balance: (var-get total-fund-balance),
    total-contributions: (var-get total-contributions),
    total-distributed: (var-get total-aid-distributed),
    emergency-reserve: (var-get emergency-reserve),
    total-members: (var-get total-members),
    next-request-id: (var-get next-request-id)
  })
)

(define-read-only (get-contribution-history (contributor principal) (timestamp uint))
  (map-get? contribution-history { contributor: contributor, timestamp: timestamp })
)

(define-read-only (get-verification-status (member principal))
  (map-get? verification-requests member)
)

(define-read-only (get-fund-allocation (request-id uint))
  (map-get? fund-allocations request-id)
)

;; Private helper functions
(define-private (calculate-member-voting-power (member principal))
  (let
    (
      (member-data (default-to {
        name: "",
        address: "",
        registration-time: u0,
        total-contributed: u0,
        total-received: u0,
        request-count: u0,
        last-request-time: u0,
        verified: false,
        reputation-score: u0
      } (map-get? community-members member)))
    )
    ;; Voting power based on contributions and reputation
    (+ (/ (get total-contributed member-data) u100000) ;; 1 vote per 0.1 STX contributed
       (/ (get reputation-score member-data) u10)) ;; Plus reputation bonus
  )
)
