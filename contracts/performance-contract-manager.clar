;; Performance Contract Manager Contract
;; Manages energy service company (ESCO) performance contracts and savings guarantees,
;; coordinates with ESCOs, tracks project performance, manages payments based on savings, and optimizes contract terms

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-unauthorized (err u201))
(define-constant err-invalid-input (err u202))
(define-constant err-contract-not-found (err u203))
(define-constant err-insufficient-funds (err u204))
(define-constant err-contract-expired (err u205))
(define-constant err-guarantee-not-met (err u206))
(define-constant err-payment-failed (err u207))
(define-constant err-already-signed (err u208))
(define-constant min-contract-duration u365) ;; Minimum 1 year contract
(define-constant max-contract-duration u1825) ;; Maximum 5 years contract
(define-constant performance-fee-rate u10) ;; 10% of savings as performance fee

;; Data Variables
(define-data-var contract-admin principal contract-owner)
(define-data-var total-contracts uint u0)
(define-data-var total-savings-guaranteed uint u0)
(define-data-var total-payments-made uint u0)
(define-data-var platform-fee-rate uint u5) ;; 5% platform fee

;; Data Maps
(define-map performance-contracts
  { contract-id: uint }
  {
    property-id: uint,
    esco: principal,
    client: principal,
    contract-type: (string-ascii 30),
    guaranteed-savings-percentage: uint,
    guaranteed-annual-savings: uint,
    contract-value: uint,
    start-date: uint,
    end-date: uint,
    baseline-consumption: uint,
    payment-schedule: (string-ascii 20),
    status: (string-ascii 20),
    esco-signed: bool,
    client-signed: bool,
    created-at: uint
  }
)

(define-map contract-payments
  { contract-id: uint, payment-id: uint }
  {
    payment-type: (string-ascii 30),
    amount: uint,
    due-date: uint,
    paid-date: uint,
    verified-savings: uint,
    performance-met: bool,
    payment-status: (string-ascii 20),
    penalty-applied: uint
  }
)

(define-map esco-profiles
  { esco: principal }
  {
    company-name: (string-ascii 100),
    license-number: (string-ascii 50),
    performance-rating: uint,
    total-contracts: uint,
    successful-contracts: uint,
    total-savings-delivered: uint,
    certification-level: (string-ascii 30),
    created-at: uint
  }
)

(define-map contract-performance
  { contract-id: uint, period: uint }
  {
    actual-consumption: uint,
    baseline-adjusted: uint,
    actual-savings: uint,
    savings-percentage: uint,
    guarantee-met: bool,
    performance-bonus: uint,
    penalty-amount: uint,
    measurement-date: uint
  }
)

(define-map payment-escrow
  { contract-id: uint }
  {
    total-escrowed: uint,
    available-balance: uint,
    reserved-for-penalties: uint,
    last-updated: uint
  }
)

(define-map dispute-resolution
  { dispute-id: uint }
  {
    contract-id: uint,
    initiator: principal,
    dispute-type: (string-ascii 50),
    disputed-amount: uint,
    dispute-details: (string-ascii 500),
    status: (string-ascii 20),
    resolution-date: uint,
    arbitrator: principal
  }
)

;; Private Functions
(define-private (is-contract-admin (user principal))
  (is-eq user (var-get contract-admin))
)

(define-private (calculate-performance-fee (savings-amount uint))
  (/ (* savings-amount performance-fee-rate) u100)
)

(define-private (calculate-platform-fee (amount uint))
  (/ (* amount (var-get platform-fee-rate)) u100)
)

(define-private (is-contract-active (contract-id uint))
  (match (map-get? performance-contracts { contract-id: contract-id })
    contract-info
      (and 
        (is-eq (get status contract-info) "active")
        (<= (get start-date contract-info) stacks-block-height)
        (>= (get end-date contract-info) stacks-block-height)
      )
    false
  )
)

(define-private (validate-contract-duration (start-date uint) (end-date uint))
  (let ((duration (- end-date start-date)))
    (and 
      (>= duration min-contract-duration)
      (<= duration max-contract-duration)
      (> end-date stacks-block-height)
    )
  )
)

(define-private (update-esco-performance (esco principal) (successful bool) (savings uint))
  (match (map-get? esco-profiles { esco: esco })
    profile
      (map-set esco-profiles
        { esco: esco }
        (merge profile {
          total-contracts: (+ (get total-contracts profile) u1),
          successful-contracts: (if successful 
            (+ (get successful-contracts profile) u1) 
            (get successful-contracts profile)),
          total-savings-delivered: (+ (get total-savings-delivered profile) savings)
        })
      )
    false
  )
)

;; Public Functions

;; Register ESCO profile
(define-public (register-esco
  (company-name (string-ascii 100))
  (license-number (string-ascii 50))
  (certification-level (string-ascii 30))
)
  (begin
    (asserts! (< (len company-name) u101) err-invalid-input)
    (asserts! (< (len license-number) u51) err-invalid-input)
    
    (map-set esco-profiles
      { esco: tx-sender }
      {
        company-name: company-name,
        license-number: license-number,
        performance-rating: u100, ;; Start with 100% rating
        total-contracts: u0,
        successful-contracts: u0,
        total-savings-delivered: u0,
        certification-level: certification-level,
        created-at: stacks-block-height
      }
    )
    (ok true)
  )
)

;; Create new performance contract
(define-public (create-performance-contract
  (property-id uint)
  (client principal)
  (contract-type (string-ascii 30))
  (guaranteed-savings-percentage uint)
  (guaranteed-annual-savings uint)
  (contract-value uint)
  (start-date uint)
  (end-date uint)
  (baseline-consumption uint)
  (payment-schedule (string-ascii 20))
)
  (let ((new-contract-id (+ (var-get total-contracts) u1)))
    (asserts! (validate-contract-duration start-date end-date) err-invalid-input)
    (asserts! (> guaranteed-savings-percentage u0) err-invalid-input)
    (asserts! (> contract-value u0) err-invalid-input)
    (asserts! (> baseline-consumption u0) err-invalid-input)
    
    (map-set performance-contracts
      { contract-id: new-contract-id }
      {
        property-id: property-id,
        esco: tx-sender,
        client: client,
        contract-type: contract-type,
        guaranteed-savings-percentage: guaranteed-savings-percentage,
        guaranteed-annual-savings: guaranteed-annual-savings,
        contract-value: contract-value,
        start-date: start-date,
        end-date: end-date,
        baseline-consumption: baseline-consumption,
        payment-schedule: payment-schedule,
        status: "pending",
        esco-signed: true,
        client-signed: false,
        created-at: stacks-block-height
      }
    )
    
    (var-set total-contracts new-contract-id)
    (var-set total-savings-guaranteed (+ (var-get total-savings-guaranteed) guaranteed-annual-savings))
    (ok new-contract-id)
  )
)

;; Client signs performance contract
(define-public (sign-contract (contract-id uint))
  (let ((contract-info (unwrap! (map-get? performance-contracts { contract-id: contract-id }) err-contract-not-found)))
    (asserts! (is-eq tx-sender (get client contract-info)) err-unauthorized)
    (asserts! (not (get client-signed contract-info)) err-already-signed)
    
    (map-set performance-contracts
      { contract-id: contract-id }
      (merge contract-info {
        client-signed: true,
        status: "active"
      })
    )
    (ok true)
  )
)

;; Fund contract escrow
(define-public (fund-contract-escrow (contract-id uint) (amount uint))
  (let (
    (contract-info (unwrap! (map-get? performance-contracts { contract-id: contract-id }) err-contract-not-found))
    (current-escrow (default-to 
      { total-escrowed: u0, available-balance: u0, reserved-for-penalties: u0, last-updated: u0 }
      (map-get? payment-escrow { contract-id: contract-id })))
  )
    (asserts! (is-eq tx-sender (get client contract-info)) err-unauthorized)
    (asserts! (> amount u0) err-invalid-input)
    
    ;; In a real implementation, this would handle STX transfer
    (map-set payment-escrow
      { contract-id: contract-id }
      {
        total-escrowed: (+ (get total-escrowed current-escrow) amount),
        available-balance: (+ (get available-balance current-escrow) amount),
        reserved-for-penalties: (get reserved-for-penalties current-escrow),
        last-updated: stacks-block-height
      }
    )
    (ok true)
  )
)

;; Record performance measurement and calculate payment
(define-public (record-performance-measurement
  (contract-id uint)
  (period uint)
  (actual-consumption uint)
  (baseline-adjusted uint)
)
  (let (
    (contract-info (unwrap! (map-get? performance-contracts { contract-id: contract-id }) err-contract-not-found))
    (actual-savings (if (> baseline-adjusted actual-consumption) 
                      (- baseline-adjusted actual-consumption) u0))
    (savings-percentage (if (> baseline-adjusted u0)
                         (/ (* actual-savings u100) baseline-adjusted) u0))
    (guarantee-met (>= savings-percentage (get guaranteed-savings-percentage contract-info)))
    (performance-bonus (if (> savings-percentage (/ (* (get guaranteed-savings-percentage contract-info) u110) u100))
                        (/ (* actual-savings u5) u100) u0)) ;; 5% bonus for exceeding guarantee by 10%+
    (penalty (if (and (not guarantee-met) (< savings-percentage (/ (* (get guaranteed-savings-percentage contract-info) u90) u100)))
               (/ (* (get contract-value contract-info) u10) u100) u0)) ;; 10% penalty if <90% of guarantee
  )
    (asserts! (is-contract-admin tx-sender) err-owner-only)
    (asserts! (is-contract-active contract-id) err-contract-expired)
    
    (map-set contract-performance
      { contract-id: contract-id, period: period }
      {
        actual-consumption: actual-consumption,
        baseline-adjusted: baseline-adjusted,
        actual-savings: actual-savings,
        savings-percentage: savings-percentage,
        guarantee-met: guarantee-met,
        performance-bonus: performance-bonus,
        penalty-amount: penalty,
        measurement-date: stacks-block-height
      }
    )
    
    ;; Update ESCO performance profile
    (update-esco-performance (get esco contract-info) guarantee-met actual-savings)
    
    (ok {
      savings: actual-savings,
      percentage: savings-percentage,
      guarantee-met: guarantee-met,
      bonus: performance-bonus,
      penalty: penalty
    })
  )
)

;; Process performance-based payment
(define-public (process-performance-payment
  (contract-id uint)
  (payment-id uint)
  (verified-savings uint)
)
  (let (
    (contract-info (unwrap! (map-get? performance-contracts { contract-id: contract-id }) err-contract-not-found))
    (performance-fee (calculate-performance-fee verified-savings))
    (platform-fee (calculate-platform-fee performance-fee))
    (net-payment (- performance-fee platform-fee))
    (escrow (unwrap! (map-get? payment-escrow { contract-id: contract-id }) err-insufficient-funds))
  )
    (asserts! (is-contract-admin tx-sender) err-owner-only)
    (asserts! (>= (get available-balance escrow) net-payment) err-insufficient-funds)
    
    (map-set contract-payments
      { contract-id: contract-id, payment-id: payment-id }
      {
        payment-type: "performance-based",
        amount: net-payment,
        due-date: stacks-block-height,
        paid-date: stacks-block-height,
        verified-savings: verified-savings,
        performance-met: true,
        payment-status: "completed",
        penalty-applied: u0
      }
    )
    
    (map-set payment-escrow
      { contract-id: contract-id }
      (merge escrow {
        available-balance: (- (get available-balance escrow) net-payment),
        last-updated: stacks-block-height
      })
    )
    
    (var-set total-payments-made (+ (var-get total-payments-made) net-payment))
    (ok net-payment)
  )
)

;; Initiate dispute resolution
(define-public (initiate-dispute
  (dispute-id uint)
  (contract-id uint)
  (dispute-type (string-ascii 50))
  (disputed-amount uint)
  (dispute-details (string-ascii 500))
)
  (let ((contract-info (unwrap! (map-get? performance-contracts { contract-id: contract-id }) err-contract-not-found)))
    (asserts! (or (is-eq tx-sender (get esco contract-info)) 
                 (is-eq tx-sender (get client contract-info))) err-unauthorized)
    
    (map-set dispute-resolution
      { dispute-id: dispute-id }
      {
        contract-id: contract-id,
        initiator: tx-sender,
        dispute-type: dispute-type,
        disputed-amount: disputed-amount,
        dispute-details: dispute-details,
        status: "pending",
        resolution-date: u0,
        arbitrator: contract-owner
      }
    )
    (ok dispute-id)
  )
)

;; Read-only functions
(define-read-only (get-contract (contract-id uint))
  (map-get? performance-contracts { contract-id: contract-id })
)

(define-read-only (get-esco-profile (esco principal))
  (map-get? esco-profiles { esco: esco })
)

(define-read-only (get-contract-performance (contract-id uint) (period uint))
  (map-get? contract-performance { contract-id: contract-id, period: period })
)

(define-read-only (get-payment-info (contract-id uint) (payment-id uint))
  (map-get? contract-payments { contract-id: contract-id, payment-id: payment-id })
)

(define-read-only (get-escrow-balance (contract-id uint))
  (map-get? payment-escrow { contract-id: contract-id })
)

(define-read-only (get-dispute (dispute-id uint))
  (map-get? dispute-resolution { dispute-id: dispute-id })
)

(define-read-only (get-contract-stats)
  {
    total-contracts: (var-get total-contracts),
    total-savings-guaranteed: (var-get total-savings-guaranteed),
    total-payments-made: (var-get total-payments-made)
  }
)
