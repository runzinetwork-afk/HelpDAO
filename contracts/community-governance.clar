;; HelpDAO Community Governance Contract
;; Handles democratic decision-making for aid request approvals and community management

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u200))
(define-constant ERR_PROPOSAL_NOT_FOUND (err u201))
(define-constant ERR_VOTING_PERIOD_ENDED (err u202))
(define-constant ERR_VOTING_PERIOD_ACTIVE (err u203))
(define-constant ERR_ALREADY_VOTED (err u204))
(define-constant ERR_INSUFFICIENT_VOTING_POWER (err u205))
(define-constant ERR_PROPOSAL_NOT_APPROVED (err u206))
(define-constant ERR_PROPOSAL_ALREADY_EXECUTED (err u207))
(define-constant ERR_INVALID_PARAMETERS (err u208))
(define-constant ERR_MEMBER_NOT_VERIFIED (err u209))
(define-constant ERR_QUORUM_NOT_REACHED (err u210))

;; Governance constants
(define-constant EMERGENCY_VOTING_PERIOD u24) ;; 24 blocks for emergency aid (~4 hours)
(define-constant STANDARD_VOTING_PERIOD u432) ;; 432 blocks for standard aid (~72 hours)
(define-constant EXTENDED_VOTING_PERIOD u1008) ;; 1008 blocks for community decisions (~7 days)
(define-constant MIN_VOTING_POWER u1) ;; Minimum voting power required
(define-constant QUORUM_THRESHOLD u30) ;; 30% of total voting power needed
(define-constant APPROVAL_THRESHOLD u60) ;; 60% approval needed for aid
(define-constant MIN_EMERGENCY_VOTERS u3) ;; Minimum 3 voters for emergency aid

;; Data variables
(define-data-var next-proposal-id uint u1)
(define-data-var total-proposals uint u0)
(define-data-var total-approved-proposals uint u0)
(define-data-var total-voting-power uint u0)
(define-data-var community-treasury uint u0)

;; Aid proposals for community voting
(define-map aid-proposals
  uint
  {
    aid-request-id: uint,
    proposal-type: (string-ascii 20),
    proposer: principal,
    creation-time: uint,
    voting-end-time: uint,
    yes-votes: uint,
    no-votes: uint,
    total-voters: uint,
    status: (string-ascii 20),
    justification: (string-ascii 500),
    community-impact: (string-ascii 300)
  }
)

;; Vote tracking for each proposal
(define-map proposal-votes
  { proposal-id: uint, voter: principal }
  {
    vote: bool,
    voting-power: uint,
    vote-time: uint,
    rationale: (string-ascii 200)
  }
)

;; Community member voting power (based on contributions and reputation)
(define-map member-voting-power
  principal
  {
    base-power: uint,
    reputation-bonus: uint,
    total-power: uint,
    last-updated: uint
  }
)

;; Community governance decisions (non-aid related)
(define-map governance-proposals
  uint
  {
    title: (string-ascii 100),
    description: (string-ascii 1000),
    proposal-type: (string-ascii 30),
    proposer: principal,
    creation-time: uint,
    voting-end-time: uint,
    yes-votes: uint,
    no-votes: uint,
    executed: bool,
    execution-details: (string-ascii 200)
  }
)

;; Member participation tracking
(define-map member-participation
  principal
  {
    total-votes-cast: uint,
    proposals-created: uint,
    last-activity: uint,
    participation-score: uint
  }
)

;; Emergency aid coordinators (trusted community members)
(define-map emergency-coordinators principal bool)

;; Public Functions

;; Create an aid proposal for community voting
(define-public (create-aid-proposal
    (aid-request-id uint)
    (proposal-type (string-ascii 20))
    (justification (string-ascii 500))
    (community-impact (string-ascii 300))
  )
  (let
    (
      (proposal-id (var-get next-proposal-id))
      (proposer tx-sender)
      (current-time u1)
      (voting-period (get-voting-period proposal-type))
      (voting-end-time (+ current-time voting-period))
    )
    ;; Validation checks
    (asserts! (> (len justification) u0) ERR_INVALID_PARAMETERS)
    (asserts! (has-voting-power proposer) ERR_INSUFFICIENT_VOTING_POWER)
    
    ;; Check proposer is verified community member
    (asserts! (is-verified-member proposer) ERR_MEMBER_NOT_VERIFIED)
    
    ;; Create proposal
    (map-set aid-proposals proposal-id {
      aid-request-id: aid-request-id,
      proposal-type: proposal-type,
      proposer: proposer,
      creation-time: current-time,
      voting-end-time: voting-end-time,
      yes-votes: u0,
      no-votes: u0,
      total-voters: u0,
      status: "active",
      justification: justification,
      community-impact: community-impact
    })
    
    ;; Update counters and proposer participation
    (var-set next-proposal-id (+ proposal-id u1))
    (var-set total-proposals (+ (var-get total-proposals) u1))
    (update-member-participation proposer "proposal")
    
    (print {action: "aid-proposal-created", proposal-id: proposal-id, proposer: proposer, aid-request: aid-request-id})
    (ok proposal-id)
  )
)

;; Cast vote on aid proposal
(define-public (cast-vote
    (proposal-id uint)
    (vote bool)
    (rationale (string-ascii 200))
  )
  (let
    (
      (voter tx-sender)
      (current-time u1)
      (proposal (unwrap! (map-get? aid-proposals proposal-id) ERR_PROPOSAL_NOT_FOUND))
      (voter-power (get-member-voting-power voter))
    )
    ;; Validation checks
    (asserts! (< current-time (get voting-end-time proposal)) ERR_VOTING_PERIOD_ENDED)
    (asserts! (is-none (map-get? proposal-votes { proposal-id: proposal-id, voter: voter })) ERR_ALREADY_VOTED)
    (asserts! (> voter-power u0) ERR_INSUFFICIENT_VOTING_POWER)
    (asserts! (is-eq (get status proposal) "active") (err u211))
    
    ;; Record vote
    (map-set proposal-votes 
      { proposal-id: proposal-id, voter: voter }
      {
        vote: vote,
        voting-power: voter-power,
        vote-time: current-time,
        rationale: rationale
      }
    )
    
    ;; Update proposal vote counts
    (if vote
      (map-set aid-proposals proposal-id (merge proposal {
        yes-votes: (+ (get yes-votes proposal) voter-power),
        total-voters: (+ (get total-voters proposal) u1)
      }))
      (map-set aid-proposals proposal-id (merge proposal {
        no-votes: (+ (get no-votes proposal) voter-power),
        total-voters: (+ (get total-voters proposal) u1)
      }))
    )
    
    ;; Update member participation
    (update-member-participation voter "vote")
    
    (print {action: "vote-cast", proposal-id: proposal-id, voter: voter, vote: vote, power: voter-power})
    (ok true)
  )
)

;; Execute approved aid proposal
(define-public (execute-aid-proposal (proposal-id uint))
  (let
    (
      (proposal (unwrap! (map-get? aid-proposals proposal-id) ERR_PROPOSAL_NOT_FOUND))
      (current-time u1)
      (total-votes (+ (get yes-votes proposal) (get no-votes proposal)))
      (approval-rate (if (> total-votes u0) (/ (* (get yes-votes proposal) u100) total-votes) u0))
      (quorum-needed (/ (* (var-get total-voting-power) QUORUM_THRESHOLD) u100))
    )
    ;; Validation checks
    (asserts! (>= current-time (get voting-end-time proposal)) ERR_VOTING_PERIOD_ACTIVE)
    (asserts! (is-eq (get status proposal) "active") ERR_PROPOSAL_ALREADY_EXECUTED)
    
    ;; Check quorum and approval
    (asserts! (>= total-votes quorum-needed) ERR_QUORUM_NOT_REACHED)
    (asserts! (>= approval-rate APPROVAL_THRESHOLD) ERR_PROPOSAL_NOT_APPROVED)
    
    ;; Special handling for emergency aid
    (if (is-eq (get proposal-type proposal) "emergency")
      (asserts! (>= (get total-voters proposal) MIN_EMERGENCY_VOTERS) (err u212))
      true
    )
    
    ;; Update proposal status
    (map-set aid-proposals proposal-id (merge proposal {
      status: "approved"
    }))
    
    ;; Update counters
    (var-set total-approved-proposals (+ (var-get total-approved-proposals) u1))
    
    (print {action: "aid-proposal-approved", proposal-id: proposal-id, aid-request: (get aid-request-id proposal)})
    (ok (get aid-request-id proposal))
  )
)

;; Reject proposal (for failed votes or admin intervention)
(define-public (reject-proposal (proposal-id uint) (reason (string-ascii 200)))
  (let
    (
      (proposal (unwrap! (map-get? aid-proposals proposal-id) ERR_PROPOSAL_NOT_FOUND))
      (current-time u1)
    )
    ;; Authorization: contract owner or voting period ended with insufficient approval
    (asserts! (or 
      (is-eq tx-sender CONTRACT_OWNER)
      (>= current-time (get voting-end-time proposal))
    ) ERR_UNAUTHORIZED)
    
    ;; Update proposal status
    (map-set aid-proposals proposal-id (merge proposal {
      status: "rejected"
    }))
    
    (print {action: "aid-proposal-rejected", proposal-id: proposal-id, reason: reason})
    (ok true)
  )
)

;; Update member voting power based on contributions and reputation
(define-public (update-voting-power (member principal) (base-power uint) (reputation-bonus uint))
  (let
    (
      (total-power (+ base-power reputation-bonus))
      (current-time u1)
    )
    ;; Only contract owner or verified members can update voting power
    (asserts! (or 
      (is-eq tx-sender CONTRACT_OWNER)
      (is-verified-member tx-sender)
    ) ERR_UNAUTHORIZED)
    
    ;; Update member voting power
    (map-set member-voting-power member {
      base-power: base-power,
      reputation-bonus: reputation-bonus,
      total-power: total-power,
      last-updated: current-time
    })
    
    ;; Update total voting power
    (var-set total-voting-power (+ (var-get total-voting-power) total-power))
    
    (print {action: "voting-power-updated", member: member, power: total-power})
    (ok true)
  )
)

;; Designate emergency aid coordinator
(define-public (designate-emergency-coordinator (coordinator principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (asserts! (is-verified-member coordinator) ERR_MEMBER_NOT_VERIFIED)
    
    (map-set emergency-coordinators coordinator true)
    
    (print {action: "emergency-coordinator-designated", coordinator: coordinator})
    (ok true)
  )
)

;; Emergency aid fast-track (for coordinators)
(define-public (emergency-fast-track (proposal-id uint))
  (let
    (
      (coordinator tx-sender)
      (proposal (unwrap! (map-get? aid-proposals proposal-id) ERR_PROPOSAL_NOT_FOUND))
    )
    ;; Check coordinator authorization and emergency type
    (asserts! (default-to false (map-get? emergency-coordinators coordinator)) ERR_UNAUTHORIZED)
    (asserts! (is-eq (get proposal-type proposal) "emergency") (err u213))
    
    ;; Fast-track approval (still requires minimum votes)
    (asserts! (>= (get total-voters proposal) MIN_EMERGENCY_VOTERS) ERR_INSUFFICIENT_VOTING_POWER)
    
    ;; Update proposal status
    (map-set aid-proposals proposal-id (merge proposal {
      status: "fast-tracked"
    }))
    
    (print {action: "emergency-fast-tracked", proposal-id: proposal-id, coordinator: coordinator})
    (ok (get aid-request-id proposal))
  )
)

;; Create governance proposal (non-aid community decisions)
(define-public (create-governance-proposal
    (title (string-ascii 100))
    (description (string-ascii 1000))
    (proposal-type (string-ascii 30))
  )
  (let
    (
      (proposal-id (var-get next-proposal-id))
      (proposer tx-sender)
      (current-time u1)
      (voting-end-time (+ current-time EXTENDED_VOTING_PERIOD))
    )
    (asserts! (is-verified-member proposer) ERR_MEMBER_NOT_VERIFIED)
    (asserts! (> (len title) u0) ERR_INVALID_PARAMETERS)
    
    (map-set governance-proposals proposal-id {
      title: title,
      description: description,
      proposal-type: proposal-type,
      proposer: proposer,
      creation-time: current-time,
      voting-end-time: voting-end-time,
      yes-votes: u0,
      no-votes: u0,
      executed: false,
      execution-details: ""
    })
    
    (print {action: "governance-proposal-created", proposal-id: proposal-id, type: proposal-type})
    (ok proposal-id)
  )
)

;; Read-only functions
(define-read-only (get-proposal-details (proposal-id uint))
  (map-get? aid-proposals proposal-id)
)

(define-read-only (get-vote-details (proposal-id uint) (voter principal))
  (map-get? proposal-votes { proposal-id: proposal-id, voter: voter })
)

(define-read-only (get-member-voting-power (member principal))
  (default-to u0 (get total-power (map-get? member-voting-power member)))
)

(define-read-only (get-proposal-status (proposal-id uint))
  (let
    (
      (proposal (unwrap! (map-get? aid-proposals proposal-id) (err "not-found")))
      (current-time u1)
      (total-votes (+ (get yes-votes proposal) (get no-votes proposal)))
      (approval-rate (if (> total-votes u0) (/ (* (get yes-votes proposal) u100) total-votes) u0))
    )
    (ok {
      proposal-id: proposal-id,
      status: (get status proposal),
      yes-votes: (get yes-votes proposal),
      no-votes: (get no-votes proposal),
      total-voters: (get total-voters proposal),
      approval-rate: approval-rate,
      voting-ends: (get voting-end-time proposal),
      can-execute: (and
        (>= current-time (get voting-end-time proposal))
        (>= approval-rate APPROVAL_THRESHOLD)
        (is-eq (get status proposal) "active")
      )
    })
  )
)

(define-read-only (get-member-participation (member principal))
  (map-get? member-participation member)
)

(define-read-only (get-governance-stats)
  (ok {
    total-proposals: (var-get total-proposals),
    approved-proposals: (var-get total-approved-proposals),
    total-voting-power: (var-get total-voting-power),
    next-proposal-id: (var-get next-proposal-id)
  })
)

(define-read-only (is-emergency-coordinator (member principal))
  (default-to false (map-get? emergency-coordinators member))
)

;; Private helper functions
(define-private (get-voting-period (proposal-type (string-ascii 20)))
  (if (is-eq proposal-type "emergency")
    EMERGENCY_VOTING_PERIOD
    (if (is-eq proposal-type "standard")
      STANDARD_VOTING_PERIOD
      EXTENDED_VOTING_PERIOD
    )
  )
)

(define-private (has-voting-power (member principal))
  (> (get-member-voting-power member) u0)
)

(define-private (is-verified-member (member principal))
  ;; Mock verification check - in real implementation would check aid-fund contract
  true ;; Simplified for standalone contract
)

(define-private (update-member-participation (member principal) (activity-type (string-ascii 20)))
  (let
    (
      (current-participation (default-to {
        total-votes-cast: u0,
        proposals-created: u0,
        last-activity: u0,
        participation-score: u0
      } (map-get? member-participation member)))
      (current-time u1)
    )
    (if (is-eq activity-type "vote")
      (map-set member-participation member (merge current-participation {
        total-votes-cast: (+ (get total-votes-cast current-participation) u1),
        last-activity: current-time,
        participation-score: (+ (get participation-score current-participation) u5)
      }))
      (if (is-eq activity-type "proposal")
        (map-set member-participation member (merge current-participation {
          proposals-created: (+ (get proposals-created current-participation) u1),
          last-activity: current-time,
          participation-score: (+ (get participation-score current-participation) u10)
        }))
        true
      )
    )
  )
)
