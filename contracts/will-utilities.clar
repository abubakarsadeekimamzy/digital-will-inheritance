;; Digital Will Utilities Contract
;; Helper functions for will validation, percentage calculations,
;; and estate value assessments

;; ===== CONSTANTS =====
(define-constant ERR_INVALID_INPUT (err u200))
(define-constant ERR_DIVISION_BY_ZERO (err u201))
(define-constant ERR_PERCENTAGE_OVERFLOW (err u202))

(define-constant TOTAL_PERCENTAGE u10000) ;; 100.00%
(define-constant MAX_BENEFICIARIES u50)

;; ===== DATA STRUCTURES =====

;; Will templates for common inheritance patterns
(define-map will-templates
  { template-id: uint }
  {
    name: (string-ascii 50),
    description: (string-ascii 200),
    default-inactivity-period: uint,
    requires-oracle: bool,
    beneficiary-slots: uint
  }
)

;; Estate valuation history
(define-map estate-valuations
  { owner: principal, valuation-id: uint }
  {
    total-value: uint,
    valuation-block: uint,
    asset-count: uint,
    last-updated: uint
  }
)

;; ===== DATA VARIABLES =====
(define-data-var next-template-id uint u1)
(define-data-var next-valuation-id uint u1)

;; ===== PRIVATE FUNCTIONS =====

;; Validate percentage is within bounds
(define-private (is-valid-percentage (percentage uint))
  (and (> percentage u0) (<= percentage TOTAL_PERCENTAGE))
)

;; Calculate inheritance amount based on percentage
(define-private (calculate-inheritance-share (total-amount uint) (percentage uint))
  (/ (* total-amount percentage) TOTAL_PERCENTAGE)
)

;; ===== PUBLIC FUNCTIONS =====

;; Create a will template
(define-public (create-will-template (name (string-ascii 50)) (description (string-ascii 200)) 
                                     (inactivity-period uint) (requires-oracle bool) (beneficiary-slots uint))
  (let (
    (template-id (var-get next-template-id))
  )
    (asserts! (> beneficiary-slots u0) ERR_INVALID_INPUT)
    (asserts! (<= beneficiary-slots MAX_BENEFICIARIES) ERR_INVALID_INPUT)
    
    (map-set will-templates
      { template-id: template-id }
      {
        name: name,
        description: description,
        default-inactivity-period: inactivity-period,
        requires-oracle: requires-oracle,
        beneficiary-slots: beneficiary-slots
      }
    )
    
    (var-set next-template-id (+ template-id u1))
    (ok template-id)
  )
)

;; Validate beneficiary percentages sum to 100%
(define-public (validate-beneficiary-allocation (percentages (list 50 uint)))
  (let (
    (total (fold + percentages u0))
  )
    (if (is-eq total TOTAL_PERCENTAGE)
      (ok true)
      (err ERR_PERCENTAGE_OVERFLOW)
    )
  )
)

;; Calculate multiple inheritance shares
(define-public (calculate-inheritance-distribution (total-amount uint) (percentages (list 50 uint)))
  (let (
    (shares (map calculate-inheritance-share-helper percentages))
  )
    (ok shares)
  )
)

;; Helper function for mapping
(define-private (calculate-inheritance-share-helper (percentage uint))
  (calculate-inheritance-share u1000000 percentage) ;; Using fixed amount for demo
)

;; Record estate valuation
(define-public (record-estate-valuation (owner principal) (total-value uint) (asset-count uint))
  (let (
    (valuation-id (var-get next-valuation-id))
  )
    (map-set estate-valuations
      { owner: owner, valuation-id: valuation-id }
      {
        total-value: total-value,
        valuation-block: stacks-block-height,
        asset-count: asset-count,
        last-updated: stacks-block-height
      }
    )
    
    (var-set next-valuation-id (+ valuation-id u1))
    (ok valuation-id)
  )
)

;; Estimate time until will execution
(define-public (estimate-execution-time (owner principal) (last-activity uint) (inactivity-period uint))
  (let (
    (blocks-since-activity (- stacks-block-height last-activity))
    (remaining-blocks (if (>= blocks-since-activity inactivity-period)
                       u0
                       (- inactivity-period blocks-since-activity)))
  )
    (ok remaining-blocks)
  )
)

;; Generate inheritance report
(define-public (generate-inheritance-report (total-assets uint) (beneficiary-count uint))
  (ok {
    total-estate-value: total-assets,
    beneficiary-count: beneficiary-count,
    average-inheritance: (if (> beneficiary-count u0) 
                          (/ total-assets beneficiary-count) 
                          u0),
    report-block: stacks-block-height
  })
)

;; ===== READ-ONLY FUNCTIONS =====

;; Get will template
(define-read-only (get-will-template (template-id uint))
  (map-get? will-templates { template-id: template-id })
)

;; Get estate valuation
(define-read-only (get-estate-valuation (owner principal) (valuation-id uint))
  (map-get? estate-valuations { owner: owner, valuation-id: valuation-id })
)

;; Check if percentage is valid
(define-read-only (is-percentage-valid (percentage uint))
  (is-valid-percentage percentage)
)

;; Calculate single inheritance share
(define-read-only (calculate-share (total uint) (percentage uint))
  (if (is-valid-percentage percentage)
    (ok (calculate-inheritance-share total percentage))
    ERR_INVALID_INPUT
  )
)

;; Get utility statistics
(define-read-only (get-utility-stats)
  (ok {
    total-templates: (var-get next-template-id),
    total-valuations: (var-get next-valuation-id),
    max-beneficiaries: MAX_BENEFICIARIES
  })
)

;; title: will-utilities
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

