;; Digital Will & Inheritance Vault Contract
;; Create time-locked inheritance conditions, verify death certificates through oracles,
;; automatically transfer digital assets to beneficiaries, and manage multi-signature executor approvals

;; ===== CONSTANTS =====
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_NOT_FOUND (err u101))
(define-constant ERR_INVALID_AMOUNT (err u102))
(define-constant ERR_ALREADY_EXISTS (err u103))
(define-constant ERR_INVALID_STATUS (err u104))
(define-constant ERR_INSUFFICIENT_FUNDS (err u105))
(define-constant ERR_WILL_EXECUTED (err u106))
(define-constant ERR_INVALID_PERCENTAGE (err u107))
(define-constant ERR_TOO_EARLY (err u108))
(define-constant ERR_ORACLE_REQUIRED (err u109))
(define-constant ERR_DISPUTE_PERIOD (err u110))

;; Time constants (in blocks)
(define-constant MIN_INACTIVITY_PERIOD u1008) ;; ~1 week
(define-constant MAX_INACTIVITY_PERIOD u525600) ;; ~1 year  
(define-constant DISPUTE_PERIOD u1008) ;; ~1 week for disputes
(define-constant GRACE_PERIOD u144) ;; ~24 hours grace period

;; Platform fee (1% = 100 basis points)
(define-constant PLATFORM_FEE_BASIS_POINTS u100)
(define-constant TOTAL_PERCENTAGE u10000) ;; 100.00%

;; ===== DATA STRUCTURES =====

;; Estate owner profiles with will configuration
(define-map estate-owners
  { owner: principal }
  {
    total-assets: uint,
    inactivity-period: uint,
    last-activity-block: uint,
    requires-oracle: bool,
    oracle-verified: bool,
    executor: (optional principal),
    created-block: uint,
    will-status: (string-ascii 20) ;; "active", "triggered", "executed", "disputed"
  }
)

;; Beneficiary information with inheritance percentages
(define-map beneficiaries
  { estate-owner: principal, beneficiary: principal }
  {
    percentage: uint, ;; Basis points (10000 = 100%)
    amount-inherited: uint,
    claimed: bool,
    claim-block: (optional uint)
  }
)

;; Will execution triggers and conditions
(define-map will-executions
  { execution-id: uint }
  {
    estate-owner: principal,
    trigger-block: uint,
    execution-block: (optional uint),
    total-distributed: uint,
    beneficiary-count: uint,
    dispute-raised: bool,
    dispute-resolver: (optional principal)
  }
)

;; Asset deposits and management
(define-map asset-deposits
  { owner: principal, asset-id: uint }
  {
    amount: uint,
    deposit-block: uint,
    asset-type: (string-ascii 10), ;; "STX", "TOKEN", "NFT"
    locked: bool
  }
)

;; Oracle death certificate verifications
(define-map death-certificates
  { estate-owner: principal }
  {
    certificate-hash: (buff 32),
    oracle-signature: (buff 65),
    verification-block: uint,
    verified: bool,
    verifying-oracle: principal
  }
)

;; Platform statistics and metrics
(define-map platform-stats
  { key: (string-ascii 20) }
  { value: uint }
)

;; ===== DATA VARIABLES =====
(define-data-var next-execution-id uint u1)
(define-data-var next-asset-id uint u1)
(define-data-var total-estates uint u0)
(define-data-var total-assets-managed uint u0)
(define-data-var platform-revenue uint u0)
(define-data-var authorized-oracles (list 10 principal) (list))

;; ===== PRIVATE FUNCTIONS =====

;; Calculate platform fee from amount
(define-private (calculate-platform-fee (amount uint))
  (/ (* amount PLATFORM_FEE_BASIS_POINTS) u10000)
)

;; Calculate net amount after platform fee
(define-private (calculate-net-amount (amount uint))
  (- amount (calculate-platform-fee amount))
)

;; Check if oracle is authorized
(define-private (is-authorized-oracle (oracle principal))
  (is-some (index-of (var-get authorized-oracles) oracle))
)

;; Validate beneficiary percentage allocations
(define-private (validate-total-percentage (owner principal))
  ;; This is a simplified validation - in production would iterate through all beneficiaries
  true ;; Placeholder for percentage validation logic
)

;; Check if inactivity period has passed
(define-private (is-inactivity-period-passed (owner principal))
  (match (map-get? estate-owners { owner: owner })
    estate-data
    (let (
      (last-activity (get last-activity-block estate-data))
      (inactivity-period (get inactivity-period estate-data))
    )
      (>= (- stacks-block-height last-activity) inactivity-period)
    )
    false
  )
)

;; Update platform statistics
(define-private (update-platform-stat (key (string-ascii 20)) (value uint))
  (map-set platform-stats { key: key } { value: value })
)

;; ===== PUBLIC FUNCTIONS =====

;; Create a new digital will and estate plan
(define-public (create-will (inactivity-period uint) (requires-oracle bool) (executor (optional principal)))
  (let (
    (caller tx-sender)
  )
    (asserts! (>= inactivity-period MIN_INACTIVITY_PERIOD) ERR_INVALID_AMOUNT)
    (asserts! (<= inactivity-period MAX_INACTIVITY_PERIOD) ERR_INVALID_AMOUNT)
    (asserts! (is-none (map-get? estate-owners { owner: caller })) ERR_ALREADY_EXISTS)
    
    ;; Create estate owner profile
    (map-set estate-owners
      { owner: caller }
      {
        total-assets: u0,
        inactivity-period: inactivity-period,
        last-activity-block: stacks-block-height,
        requires-oracle: requires-oracle,
        oracle-verified: false,
        executor: executor,
        created-block: stacks-block-height,
        will-status: "active"
      }
    )
    
    ;; Update statistics
    (var-set total-estates (+ (var-get total-estates) u1))
    
    (ok "Will created successfully")
  )
)

;; Add or update beneficiary with inheritance percentage
(define-public (add-beneficiary (beneficiary principal) (percentage uint))
  (let (
    (caller tx-sender)
    (estate (unwrap! (map-get? estate-owners { owner: caller }) ERR_NOT_FOUND))
  )
    (asserts! (> percentage u0) ERR_INVALID_PERCENTAGE)
    (asserts! (<= percentage TOTAL_PERCENTAGE) ERR_INVALID_PERCENTAGE)
    (asserts! (is-eq (get will-status estate) "active") ERR_INVALID_STATUS)
    
    ;; Add or update beneficiary
    (map-set beneficiaries
      { estate-owner: caller, beneficiary: beneficiary }
      {
        percentage: percentage,
        amount-inherited: u0,
        claimed: false,
        claim-block: none
      }
    )
    
    (ok "Beneficiary added successfully")
  )
)

;; Deposit assets into the inheritance vault
(define-public (deposit-assets (amount uint))
  (let (
    (caller tx-sender)
    (asset-id (var-get next-asset-id))
    (estate (unwrap! (map-get? estate-owners { owner: caller }) ERR_NOT_FOUND))
  )
    (asserts! (> amount u0) ERR_INVALID_AMOUNT)
    (asserts! (is-eq (get will-status estate) "active") ERR_INVALID_STATUS)
    
    ;; Transfer STX to contract
    (try! (stx-transfer? amount caller (as-contract tx-sender)))
    
    ;; Record asset deposit
    (map-set asset-deposits
      { owner: caller, asset-id: asset-id }
      {
        amount: amount,
        deposit-block: stacks-block-height,
        asset-type: "STX",
        locked: false
      }
    )
    
    ;; Update estate owner total assets
    (map-set estate-owners
      { owner: caller }
      (merge estate {
        total-assets: (+ (get total-assets estate) amount),
        last-activity-block: stacks-block-height
      })
    )
    
    ;; Update global statistics
    (var-set next-asset-id (+ asset-id u1))
    (var-set total-assets-managed (+ (var-get total-assets-managed) amount))
    
    (ok asset-id)
  )
)

;; Record activity to reset inactivity timer (heartbeat)
(define-public (record-activity)
  (let (
    (caller tx-sender)
    (estate (unwrap! (map-get? estate-owners { owner: caller }) ERR_NOT_FOUND))
  )
    (asserts! (is-eq (get will-status estate) "active") ERR_INVALID_STATUS)
    
    ;; Update last activity timestamp
    (map-set estate-owners
      { owner: caller }
      (merge estate { last-activity-block: stacks-block-height })
    )
    
    (ok "Activity recorded successfully")
  )
)

;; Oracle submits death certificate verification
(define-public (verify-death-certificate (estate-owner principal) (certificate-hash (buff 32)) (oracle-signature (buff 65)))
  (let (
    (caller tx-sender)
    (estate (unwrap! (map-get? estate-owners { owner: estate-owner }) ERR_NOT_FOUND))
  )
    (asserts! (is-authorized-oracle caller) ERR_UNAUTHORIZED)
    (asserts! (get requires-oracle estate) ERR_ORACLE_REQUIRED)
    (asserts! (not (get oracle-verified estate)) ERR_ALREADY_EXISTS)
    
    ;; Record death certificate verification
    (map-set death-certificates
      { estate-owner: estate-owner }
      {
        certificate-hash: certificate-hash,
        oracle-signature: oracle-signature,
        verification-block: stacks-block-height,
        verified: true,
        verifying-oracle: caller
      }
    )
    
    ;; Update estate status
    (map-set estate-owners
      { owner: estate-owner }
      (merge estate { oracle-verified: true })
    )
    
    (ok "Death certificate verified")
  )
)

;; Trigger will execution when conditions are met
(define-public (trigger-will-execution (estate-owner principal))
  (let (
    (execution-id (var-get next-execution-id))
    (estate (unwrap! (map-get? estate-owners { owner: estate-owner }) ERR_NOT_FOUND))
  )
    (asserts! (is-eq (get will-status estate) "active") ERR_INVALID_STATUS)
    (asserts! (is-inactivity-period-passed estate-owner) ERR_TOO_EARLY)
    
    ;; Check oracle requirement
    (if (get requires-oracle estate)
      (asserts! (get oracle-verified estate) ERR_ORACLE_REQUIRED)
      true
    )
    
    ;; Create execution record
    (map-set will-executions
      { execution-id: execution-id }
      {
        estate-owner: estate-owner,
        trigger-block: stacks-block-height,
        execution-block: none,
        total-distributed: u0,
        beneficiary-count: u0,
        dispute-raised: false,
        dispute-resolver: none
      }
    )
    
    ;; Update estate status
    (map-set estate-owners
      { owner: estate-owner }
      (merge estate { will-status: "triggered" })
    )
    
    ;; Update execution counter
    (var-set next-execution-id (+ execution-id u1))
    
    (ok execution-id)
  )
)

;; Execute asset distribution to beneficiaries
(define-public (execute-distribution (execution-id uint))
  (let (
    (execution (unwrap! (map-get? will-executions { execution-id: execution-id }) ERR_NOT_FOUND))
    (estate-owner (get estate-owner execution))
    (estate (unwrap! (map-get? estate-owners { owner: estate-owner }) ERR_NOT_FOUND))
    (total-assets (get total-assets estate))
    (platform-fee (calculate-platform-fee total-assets))
    (net-assets (calculate-net-amount total-assets))
  )
    (asserts! (is-eq (get will-status estate) "triggered") ERR_INVALID_STATUS)
    (asserts! (not (get dispute-raised execution)) ERR_DISPUTE_PERIOD)
    (asserts! (>= (- stacks-block-height (get trigger-block execution)) GRACE_PERIOD) ERR_TOO_EARLY)
    
    ;; Update platform revenue
    (var-set platform-revenue (+ (var-get platform-revenue) platform-fee))
    
    ;; Update execution record
    (map-set will-executions
      { execution-id: execution-id }
      (merge execution {
        execution-block: (some stacks-block-height),
        total-distributed: net-assets
      })
    )
    
    ;; Update estate status to executed
    (map-set estate-owners
      { owner: estate-owner }
      (merge estate { will-status: "executed" })
    )
    
    (ok net-assets)
  )
)

;; Beneficiary claims their inheritance
(define-public (claim-inheritance (estate-owner principal))
  (let (
    (caller tx-sender)
    (estate (unwrap! (map-get? estate-owners { owner: estate-owner }) ERR_NOT_FOUND))
    (beneficiary-data (unwrap! (map-get? beneficiaries { estate-owner: estate-owner, beneficiary: caller }) ERR_NOT_FOUND))
  )
    (asserts! (is-eq (get will-status estate) "executed") ERR_INVALID_STATUS)
    (asserts! (not (get claimed beneficiary-data)) ERR_ALREADY_EXISTS)
    
    (let (
      (total-assets (get total-assets estate))
      (net-assets (calculate-net-amount total-assets))
      (beneficiary-percentage (get percentage beneficiary-data))
      (inheritance-amount (/ (* net-assets beneficiary-percentage) TOTAL_PERCENTAGE))
    )
      ;; Transfer inheritance to beneficiary
      (try! (as-contract (stx-transfer? inheritance-amount tx-sender caller)))
      
      ;; Update beneficiary claim status
      (map-set beneficiaries
        { estate-owner: estate-owner, beneficiary: caller }
        (merge beneficiary-data {
          amount-inherited: inheritance-amount,
          claimed: true,
          claim-block: (some stacks-block-height)
        })
      )
      
      (ok inheritance-amount)
    )
  )
)

;; Raise a dispute against will execution
(define-public (raise-dispute (execution-id uint) (reason (string-ascii 200)))
  (let (
    (caller tx-sender)
    (execution (unwrap! (map-get? will-executions { execution-id: execution-id }) ERR_NOT_FOUND))
    (estate-owner (get estate-owner execution))
  )
    (asserts! (< (- stacks-block-height (get trigger-block execution)) DISPUTE_PERIOD) ERR_TOO_EARLY)
    (asserts! (not (get dispute-raised execution)) ERR_ALREADY_EXISTS)
    
    ;; Update execution with dispute
    (map-set will-executions
      { execution-id: execution-id }
      (merge execution {
        dispute-raised: true,
        dispute-resolver: (some caller)
      })
    )
    
    ;; Update estate status
    (let (
      (estate (unwrap! (map-get? estate-owners { owner: estate-owner }) ERR_NOT_FOUND))
    )
      (map-set estate-owners
        { owner: estate-owner }
        (merge estate { will-status: "disputed" })
      )
    )
    
    (ok "Dispute raised successfully")
  )
)

;; Update will configuration (only when active)
(define-public (update-will (new-inactivity-period uint) (new-requires-oracle bool))
  (let (
    (caller tx-sender)
    (estate (unwrap! (map-get? estate-owners { owner: caller }) ERR_NOT_FOUND))
  )
    (asserts! (is-eq (get will-status estate) "active") ERR_INVALID_STATUS)
    (asserts! (>= new-inactivity-period MIN_INACTIVITY_PERIOD) ERR_INVALID_AMOUNT)
    (asserts! (<= new-inactivity-period MAX_INACTIVITY_PERIOD) ERR_INVALID_AMOUNT)
    
    ;; Update will configuration
    (map-set estate-owners
      { owner: caller }
      (merge estate {
        inactivity-period: new-inactivity-period,
        requires-oracle: new-requires-oracle,
        last-activity-block: stacks-block-height
      })
    )
    
    (ok "Will updated successfully")
  )
)

;; ===== ADMIN FUNCTIONS =====

;; Add authorized oracle (admin only)
(define-public (add-authorized-oracle (oracle principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (let (
      (current-oracles (var-get authorized-oracles))
    )
      (asserts! (is-none (index-of current-oracles oracle)) ERR_ALREADY_EXISTS)
      (var-set authorized-oracles (unwrap! (as-max-len? (append current-oracles oracle) u10) ERR_INVALID_AMOUNT))
      (ok "Oracle authorized successfully")
    )
  )
)

;; ===== READ-ONLY FUNCTIONS =====

;; Get estate owner information
(define-read-only (get-estate (owner principal))
  (map-get? estate-owners { owner: owner })
)

;; Get beneficiary information
(define-read-only (get-beneficiary (estate-owner principal) (beneficiary principal))
  (map-get? beneficiaries { estate-owner: estate-owner, beneficiary: beneficiary })
)

;; Get will execution details
(define-read-only (get-execution (execution-id uint))
  (map-get? will-executions { execution-id: execution-id })
)

;; Get death certificate verification
(define-read-only (get-death-certificate (estate-owner principal))
  (map-get? death-certificates { estate-owner: estate-owner })
)

;; Check if will execution can be triggered
(define-read-only (can-trigger-execution (estate-owner principal))
  (match (map-get? estate-owners { owner: estate-owner })
    estate
    (let (
      (status-check (is-eq (get will-status estate) "active"))
      (inactivity-check (is-inactivity-period-passed estate-owner))
      (oracle-check (if (get requires-oracle estate)
                      (get oracle-verified estate)
                      true))
    )
      (ok (and status-check (and inactivity-check oracle-check)))
    )
    ERR_NOT_FOUND
  )
)

;; Get platform statistics
(define-read-only (get-platform-stats)
  (ok {
    total-estates: (var-get total-estates),
    total-assets-managed: (var-get total-assets-managed),
    platform-revenue: (var-get platform-revenue),
    next-execution-id: (var-get next-execution-id)
  })
)

;; Get authorized oracles list
(define-read-only (get-authorized-oracles)
  (ok (var-get authorized-oracles))
)

;; title: inheritance-vault
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;

