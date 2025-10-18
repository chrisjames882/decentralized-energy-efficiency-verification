;; Efficiency Measurement System Contract
;; Measures energy efficiency improvements and savings verification, tracks consumption patterns,
;; calculates savings amounts, verifies performance guarantees, and ensures project success

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-unauthorized (err u101))
(define-constant err-invalid-input (err u102))
(define-constant err-property-not-found (err u103))
(define-constant err-baseline-not-set (err u104))
(define-constant err-insufficient-data (err u105))
(define-constant min-data-points u30) ;; Minimum 30 days of data for valid baseline
(define-constant savings-threshold u5) ;; Minimum 5% savings required

;; Data Variables
(define-data-var contract-admin principal contract-owner)
(define-data-var verification-fee uint u1000000) ;; 1 STX in microSTX
(define-data-var total-properties uint u0)
(define-data-var total-verified-savings uint u0)

;; Data Maps
(define-map property-info
  { property-id: uint }
  {
    owner: principal,
    property-type: (string-ascii 50),
    square-footage: uint,
    baseline-consumption: uint,
    baseline-period-start: uint,
    baseline-period-end: uint,
    baseline-data-points: uint,
    verification-status: (string-ascii 20),
    created-at: uint
  }
)

(define-map daily-consumption
  { property-id: uint, date: uint }
  {
    energy-usage: uint, ;; kWh consumption
    temperature-high: uint,
    temperature-low: uint,
    occupancy-rate: uint,
    recorded-by: principal,
    verified: bool
  }
)

(define-map monthly-performance
  { property-id: uint, year: uint, month: uint }
  {
    total-consumption: uint,
    baseline-adjusted: uint,
    actual-savings: uint,
    savings-percentage: uint,
    performance-guarantee-met: bool,
    verification-date: uint
  }
)

(define-map authorized-meters
  { meter-id: (string-ascii 50) }
  {
    property-id: uint,
    meter-type: (string-ascii 30),
    authorized-by: principal,
    installation-date: uint,
    active: bool
  }
)

(define-map savings-verification
  { verification-id: uint }
  {
    property-id: uint,
    verification-period-start: uint,
    verification-period-end: uint,
    baseline-consumption: uint,
    actual-consumption: uint,
    verified-savings: uint,
    savings-percentage: uint,
    verifier: principal,
    verification-date: uint,
    certification-hash: (buff 32)
  }
)

;; Private Functions
(define-private (is-contract-admin (user principal))
  (is-eq user (var-get contract-admin))
)

(define-private (calculate-percentage (numerator uint) (denominator uint))
  (if (> denominator u0)
    (/ (* numerator u100) denominator)
    u0
  )
)

(define-private (weather-normalize (consumption uint) (baseline-temp uint) (actual-temp uint))
  ;; Simple weather normalization formula
  (let ((temp-diff (if (> actual-temp baseline-temp)
                     (- actual-temp baseline-temp)
                     (- baseline-temp actual-temp))))
    (if (> temp-diff u5)
      (+ consumption (/ (* consumption temp-diff) u100))
      consumption
    )
  )
)

(define-private (validate-consumption-data (property-id uint) (energy-usage uint))
  (and
    (> energy-usage u0)
    (< energy-usage u100000) ;; Reasonable upper limit
    (is-some (map-get? property-info { property-id: property-id }))
  )
)

;; Public Functions

;; Register a new property for energy efficiency monitoring
(define-public (register-property 
  (property-type (string-ascii 50))
  (square-footage uint)
)
  (let ((new-property-id (+ (var-get total-properties) u1)))
    (asserts! (> square-footage u0) err-invalid-input)
    (asserts! (< (len property-type) u51) err-invalid-input)
    
    (map-set property-info
      { property-id: new-property-id }
      {
        owner: tx-sender,
        property-type: property-type,
        square-footage: square-footage,
        baseline-consumption: u0,
        baseline-period-start: u0,
        baseline-period-end: u0,
        baseline-data-points: u0,
        verification-status: "registered",
        created-at: stacks-block-height
      }
    )
    
    (var-set total-properties new-property-id)
    (ok new-property-id)
  )
)

;; Authorize a smart meter for data collection
(define-public (authorize-meter 
  (meter-id (string-ascii 50))
  (property-id uint)
  (meter-type (string-ascii 30))
)
  (let ((property (unwrap! (map-get? property-info { property-id: property-id }) err-property-not-found)))
    (asserts! (is-eq tx-sender (get owner property)) err-unauthorized)
    
    (map-set authorized-meters
      { meter-id: meter-id }
      {
        property-id: property-id,
        meter-type: meter-type,
        authorized-by: tx-sender,
        installation-date: stacks-block-height,
        active: true
      }
    )
    (ok true)
  )
)

;; Record daily energy consumption data
(define-public (record-daily-consumption 
  (property-id uint)
  (date uint)
  (energy-usage uint)
  (temperature-high uint)
  (temperature-low uint)
  (occupancy-rate uint)
)
  (let ((property (unwrap! (map-get? property-info { property-id: property-id }) err-property-not-found)))
    (asserts! (validate-consumption-data property-id energy-usage) err-invalid-input)
    (asserts! (<= occupancy-rate u100) err-invalid-input)
    
    (map-set daily-consumption
      { property-id: property-id, date: date }
      {
        energy-usage: energy-usage,
        temperature-high: temperature-high,
        temperature-low: temperature-low,
        occupancy-rate: occupancy-rate,
        recorded-by: tx-sender,
        verified: false
      }
    )
    (ok true)
  )
)

;; Establish energy consumption baseline
(define-public (establish-baseline 
  (property-id uint)
  (baseline-consumption uint)
  (period-start uint)
  (period-end uint)
  (data-points uint)
)
  (let ((property (unwrap! (map-get? property-info { property-id: property-id }) err-property-not-found)))
    (asserts! (is-eq tx-sender (get owner property)) err-unauthorized)
    (asserts! (>= data-points min-data-points) err-insufficient-data)
    (asserts! (> baseline-consumption u0) err-invalid-input)
    
    (map-set property-info
      { property-id: property-id }
      (merge property {
        baseline-consumption: baseline-consumption,
        baseline-period-start: period-start,
        baseline-period-end: period-end,
        baseline-data-points: data-points,
        verification-status: "baseline-set"
      })
    )
    (ok true)
  )
)

;; Calculate and verify monthly performance
(define-public (verify-monthly-performance 
  (property-id uint)
  (year uint)
  (month uint)
  (total-consumption uint)
  (baseline-temp uint)
  (actual-temp uint)
)
  (let (
    (property (unwrap! (map-get? property-info { property-id: property-id }) err-property-not-found))
    (baseline (get baseline-consumption property))
    (normalized-consumption (weather-normalize total-consumption baseline-temp actual-temp))
    (raw-savings (if (> baseline normalized-consumption) (- baseline normalized-consumption) u0))
    (savings-pct (calculate-percentage raw-savings baseline))
    (guarantee-met (>= savings-pct savings-threshold))
  )
    (asserts! (> (get baseline-consumption property) u0) err-baseline-not-set)
    (asserts! (> total-consumption u0) err-invalid-input)
    
    (map-set monthly-performance
      { property-id: property-id, year: year, month: month }
      {
        total-consumption: total-consumption,
        baseline-adjusted: normalized-consumption,
        actual-savings: raw-savings,
        savings-percentage: savings-pct,
        performance-guarantee-met: guarantee-met,
        verification-date: stacks-block-height
      }
    )
    
    (if guarantee-met
      (var-set total-verified-savings (+ (var-get total-verified-savings) raw-savings))
      false
    )
    
    (ok {
      savings: raw-savings,
      percentage: savings-pct,
      guarantee-met: guarantee-met
    })
  )
)

;; Create official savings verification certificate
(define-public (create-savings-verification 
  (verification-id uint)
  (property-id uint)
  (period-start uint)
  (period-end uint)
  (baseline-consumption uint)
  (actual-consumption uint)
  (certification-hash (buff 32))
)
  (let (
    (verified-savings (if (> baseline-consumption actual-consumption)
                       (- baseline-consumption actual-consumption) u0))
    (savings-pct (calculate-percentage verified-savings baseline-consumption))
  )
    (asserts! (is-contract-admin tx-sender) err-owner-only)
    (asserts! (>= savings-pct savings-threshold) err-invalid-input)
    
    (map-set savings-verification
      { verification-id: verification-id }
      {
        property-id: property-id,
        verification-period-start: period-start,
        verification-period-end: period-end,
        baseline-consumption: baseline-consumption,
        actual-consumption: actual-consumption,
        verified-savings: verified-savings,
        savings-percentage: savings-pct,
        verifier: tx-sender,
        verification-date: stacks-block-height,
        certification-hash: certification-hash
      }
    )
    (ok verification-id)
  )
)

;; Read-only functions
(define-read-only (get-property-info (property-id uint))
  (map-get? property-info { property-id: property-id })
)

(define-read-only (get-daily-consumption (property-id uint) (date uint))
  (map-get? daily-consumption { property-id: property-id, date: date })
)

(define-read-only (get-monthly-performance (property-id uint) (year uint) (month uint))
  (map-get? monthly-performance { property-id: property-id, year: year, month: month })
)

(define-read-only (get-verification (verification-id uint))
  (map-get? savings-verification { verification-id: verification-id })
)

(define-read-only (get-total-verified-savings)
  (var-get total-verified-savings)
)

(define-read-only (is-meter-authorized (meter-id (string-ascii 50)))
  (map-get? authorized-meters { meter-id: meter-id })
)
