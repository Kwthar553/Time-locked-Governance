;; Time-locked Governance Contract
;; A governance system with mandatory waiting periods for proposal execution
;; Ensures democratic decision-making with built-in delays for security

;; Define proposal structure
(define-map proposals
  uint
  {
    title: (string-ascii 100),
    description: (string-ascii 500),
    proposer: principal,
    created-at: uint,
    voting-end: uint,
    execution-delay: uint,
    votes-for: uint,
    votes-against: uint,
    executed: bool,
    cancelled: bool
  }
)

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-proposal-not-found (err u101))
(define-constant err-voting-period-active (err u102))
(define-constant err-timelock-not-expired (err u103))
(define-constant err-proposal-already-executed (err u104))
(define-constant err-proposal-failed (err u105))
(define-constant err-invalid-proposal (err u106))

;; Configuration variables
(define-data-var next-proposal-id uint u1)
(define-data-var voting-period uint u1008) ;; ~7 days in blocks (assuming 10min blocks)
(define-data-var timelock-delay uint u4032) ;; ~28 days timelock period
(define-data-var proposal-threshold uint u1000000) ;; Minimum tokens to create proposal

;; Voting tracking
(define-map voter-records {proposal-id: uint, voter: principal} uint)

;; Function 1: Create and submit a new governance proposal
(define-public (create-proposal (title (string-ascii 100)) (description (string-ascii 500)))
  (let
    (
      (proposal-id (var-get next-proposal-id))
      (current-block stacks-block-height)
      (voting-end (+ current-block (var-get voting-period)))
      (execution-delay (+ voting-end (var-get timelock-delay)))
    )
    ;; Validate proposal inputs
    (asserts! (> (len title) u0) err-invalid-proposal)
    (asserts! (> (len description) u0) err-invalid-proposal)
    
    ;; Store the proposal
    (map-set proposals proposal-id
      {
        title: title,
        description: description,
        proposer: tx-sender,
        created-at: current-block,
        voting-end: voting-end,
        execution-delay: execution-delay,
        votes-for: u0,
        votes-against: u0,
        executed: false,
        cancelled: false
      }
    )
    
    ;; Increment proposal counter
    (var-set next-proposal-id (+ proposal-id u1))
    
    (print {
      event: "proposal-created",
      proposal-id: proposal-id,
      proposer: tx-sender,
      title: title,
      voting-end: voting-end,
      execution-delay: execution-delay
    })
    
    (ok proposal-id)
  )
)

;; Function 2: Execute a time-locked proposal after all conditions are met
(define-public (execute-proposal (proposal-id uint))
  (let
    (
      (proposal-data (unwrap! (map-get? proposals proposal-id) err-proposal-not-found))
      (current-block stacks-block-height)
    )
    ;; Check if proposal exists and is valid
    (asserts! (not (get cancelled proposal-data)) err-proposal-failed)
    (asserts! (not (get executed proposal-data)) err-proposal-already-executed)
    
    ;; Check if voting period has ended
    (asserts! (>= current-block (get voting-end proposal-data)) err-voting-period-active)
    
    ;; Check if timelock delay has passed
    (asserts! (>= current-block (get execution-delay proposal-data)) err-timelock-not-expired)
    
    ;; Check if proposal passed (more votes for than against)
    (asserts! (> (get votes-for proposal-data) (get votes-against proposal-data)) err-proposal-failed)
    
    ;; Mark proposal as executed
    (map-set proposals proposal-id
      (merge proposal-data {executed: true})
    )
    
    (print {
      event: "proposal-executed",
      proposal-id: proposal-id,
      executor: tx-sender,
      votes-for: (get votes-for proposal-data),
      votes-against: (get votes-against proposal-data),
      execution-block: current-block
    })
    
    (ok true)
  )
)

;; Read-only functions for querying proposal data
(define-read-only (get-proposal (proposal-id uint))
  (map-get? proposals proposal-id)
)

(define-read-only (get-proposal-count)
  (- (var-get next-proposal-id) u1)
)

(define-read-only (get-governance-config)
  {
    voting-period: (var-get voting-period),
    timelock-delay: (var-get timelock-delay),
    proposal-threshold: (var-get proposal-threshold)
  }
)

;; Check if proposal can be executed
(define-read-only (can-execute (proposal-id uint))
  (match (map-get? proposals proposal-id)
    proposal-data
    (and
      (not (get cancelled proposal-data))
      (not (get executed proposal-data))
      (>= stacks-block-height (get voting-end proposal-data))
      (>= stacks-block-height (get execution-delay proposal-data))
      (> (get votes-for proposal-data) (get votes-against proposal-data))
    )
    false
  )
)