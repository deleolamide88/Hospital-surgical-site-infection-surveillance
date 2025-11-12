;; title: surgical-infection-tracker
;; version: 1.0.0
;; summary: Surgical site infection surveillance and prevention tracking
;; description: Tracks surgical infections, identifies risk factors, analyzes infection rates, implements prevention measures, and reports to NHSN

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u104))
(define-constant err-invalid-data (err u105))

;; Infection type constants
(define-constant infection-superficial u1)
(define-constant infection-deep u2)
(define-constant infection-organ-space u3)

;; Procedure risk class
(define-constant risk-clean u1)
(define-constant risk-clean-contaminated u2)
(define-constant risk-contaminated u3)
(define-constant risk-dirty u4)

;; Prevention bundle status
(define-constant bundle-complete u1)
(define-constant bundle-partial u2)
(define-constant bundle-not-done u3)

;; Data Variables
(define-data-var next-procedure-id uint u1)
(define-data-var next-infection-id uint u1)
(define-data-var next-risk-factor-id uint u1)
(define-data-var next-prevention-id uint u1)
(define-data-var total-procedures uint u0)
(define-data-var total-infections uint u0)
(define-data-var total-prevented uint u0)

;; Data Maps

;; Surgical procedures
(define-map procedures
  { procedure-id: uint }
  {
    procedure-type: (string-ascii 100),
    patient-id: uint,
    surgeon: principal,
    procedure-date: uint,
    duration-minutes: uint,
    wound-class: uint,
    asa-score: uint,
    emergency: bool,
    documented-by: principal
  }
)

;; Infection cases
(define-map infections
  { infection-id: uint }
  {
    procedure-id: uint,
    infection-type: uint,
    detected-date: uint,
    onset-days: uint,
    pathogen: (string-ascii 100),
    resistant: bool,
    treated: bool,
    resolved: bool,
    reporter: principal
  }
)

;; Risk factors
(define-map risk-factors
  { procedure-id: uint, factor-id: uint }
  {
    factor-name: (string-ascii 100),
    factor-value: (string-ascii 100),
    risk-score: uint,
    modifiable: bool,
    documented-at: uint
  }
)

;; Prevention protocols
(define-map prevention-protocols
  { prevention-id: uint }
  {
    protocol-name: (string-ascii 100),
    procedure-type: (string-ascii 100),
    bundle-items: uint,
    compliance-required: uint,
    active: bool,
    created-by: principal
  }
)

;; Prevention implementation
(define-map prevention-impl
  { procedure-id: uint, prevention-id: uint }
  {
    items-completed: uint,
    compliance-status: uint,
    documented-by: principal,
    documented-at: uint
  }
)

;; Procedure infection index
(define-map procedure-infections
  { procedure-id: uint, index: uint }
  { infection-id: uint }
)

(define-map procedure-infection-count
  { procedure-id: uint }
  { count: uint }
)

;; Authorized surveillance personnel
(define-map authorized-personnel
  { personnel: principal }
  { authorized: bool, role: (string-ascii 50) }
)

;; Public Functions

;; Register a surgical procedure
(define-public (register-procedure
  (procedure-type (string-ascii 100))
  (patient-id uint)
  (surgeon principal)
  (duration-minutes uint)
  (wound-class uint)
  (asa-score uint)
  (emergency bool))
  (let
    (
      (procedure-id (var-get next-procedure-id))
    )
    (asserts! (> patient-id u0) err-invalid-data)
    (asserts! (<= wound-class risk-dirty) err-invalid-data)
    (asserts! (<= asa-score u5) err-invalid-data)
    (map-set procedures
      { procedure-id: procedure-id }
      {
        procedure-type: procedure-type,
        patient-id: patient-id,
        surgeon: surgeon,
        procedure-date: stacks-block-height,
        duration-minutes: duration-minutes,
        wound-class: wound-class,
        asa-score: asa-score,
        emergency: emergency,
        documented-by: tx-sender
      }
    )
    (var-set next-procedure-id (+ procedure-id u1))
    (var-set total-procedures (+ (var-get total-procedures) u1))
    (map-set procedure-infection-count
      { procedure-id: procedure-id }
      { count: u0 }
    )
    (ok procedure-id)
  )
)

;; Report an infection
(define-public (report-infection
  (procedure-id uint)
  (infection-type uint)
  (onset-days uint)
  (pathogen (string-ascii 100))
  (resistant bool))
  (let
    (
      (infection-id (var-get next-infection-id))
      (procedure (unwrap! (map-get? procedures { procedure-id: procedure-id }) err-not-found))
      (inf-count-data (unwrap! (map-get? procedure-infection-count { procedure-id: procedure-id }) err-not-found))
      (current-count (get count inf-count-data))
      (is-authorized (default-to false (get authorized (map-get? authorized-personnel { personnel: tx-sender }))))
    )
    (asserts! (or (is-eq tx-sender contract-owner) is-authorized) err-unauthorized)
    (asserts! (<= infection-type infection-organ-space) err-invalid-data)
    (map-set infections
      { infection-id: infection-id }
      {
        procedure-id: procedure-id,
        infection-type: infection-type,
        detected-date: stacks-block-height,
        onset-days: onset-days,
        pathogen: pathogen,
        resistant: resistant,
        treated: false,
        resolved: false,
        reporter: tx-sender
      }
    )
    (map-set procedure-infections
      { procedure-id: procedure-id, index: current-count }
      { infection-id: infection-id }
    )
    (map-set procedure-infection-count
      { procedure-id: procedure-id }
      { count: (+ current-count u1) }
    )
    (var-set next-infection-id (+ infection-id u1))
    (var-set total-infections (+ (var-get total-infections) u1))
    (ok infection-id)
  )
)

;; Document risk factor
(define-public (document-risk-factor
  (procedure-id uint)
  (factor-id uint)
  (factor-name (string-ascii 100))
  (factor-value (string-ascii 100))
  (risk-score uint)
  (modifiable bool))
  (let
    (
      (procedure (unwrap! (map-get? procedures { procedure-id: procedure-id }) err-not-found))
      (is-authorized (default-to false (get authorized (map-get? authorized-personnel { personnel: tx-sender }))))
    )
    (asserts! (or (is-eq tx-sender contract-owner) is-authorized (is-eq tx-sender (get surgeon procedure))) err-unauthorized)
    (map-set risk-factors
      { procedure-id: procedure-id, factor-id: factor-id }
      {
        factor-name: factor-name,
        factor-value: factor-value,
        risk-score: risk-score,
        modifiable: modifiable,
        documented-at: stacks-block-height
      }
    )
    (ok true)
  )
)

;; Create prevention protocol
(define-public (create-prevention-protocol
  (protocol-name (string-ascii 100))
  (procedure-type (string-ascii 100))
  (bundle-items uint)
  (compliance-required uint))
  (let
    (
      (prevention-id (var-get next-prevention-id))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> bundle-items u0) err-invalid-data)
    (asserts! (<= compliance-required bundle-items) err-invalid-data)
    (map-set prevention-protocols
      { prevention-id: prevention-id }
      {
        protocol-name: protocol-name,
        procedure-type: procedure-type,
        bundle-items: bundle-items,
        compliance-required: compliance-required,
        active: true,
        created-by: tx-sender
      }
    )
    (var-set next-prevention-id (+ prevention-id u1))
    (ok prevention-id)
  )
)

;; Implement prevention measures
(define-public (implement-prevention
  (procedure-id uint)
  (prevention-id uint)
  (items-completed uint))
  (let
    (
      (procedure (unwrap! (map-get? procedures { procedure-id: procedure-id }) err-not-found))
      (protocol (unwrap! (map-get? prevention-protocols { prevention-id: prevention-id }) err-not-found))
      (compliance-status (if (>= items-completed (get compliance-required protocol))
        bundle-complete
        (if (> items-completed u0) bundle-partial bundle-not-done)))
    )
    (asserts! (or (is-eq tx-sender (get surgeon procedure)) (is-eq tx-sender (get documented-by procedure))) err-unauthorized)
    (asserts! (<= items-completed (get bundle-items protocol)) err-invalid-data)
    (map-set prevention-impl
      { procedure-id: procedure-id, prevention-id: prevention-id }
      {
        items-completed: items-completed,
        compliance-status: compliance-status,
        documented-by: tx-sender,
        documented-at: stacks-block-height
      }
    )
    (if (is-eq compliance-status bundle-complete)
      (var-set total-prevented (+ (var-get total-prevented) u1))
      true
    )
    (ok compliance-status)
  )
)

;; Update infection treatment status
(define-public (update-infection-status
  (infection-id uint)
  (treated bool)
  (resolved bool))
  (let
    (
      (infection (unwrap! (map-get? infections { infection-id: infection-id }) err-not-found))
      (is-authorized (default-to false (get authorized (map-get? authorized-personnel { personnel: tx-sender }))))
    )
    (asserts! (or (is-eq tx-sender contract-owner) is-authorized) err-unauthorized)
    (map-set infections
      { infection-id: infection-id }
      (merge infection {
        treated: treated,
        resolved: resolved
      })
    )
    (ok true)
  )
)

;; Authorize surveillance personnel
(define-public (authorize-personnel
  (personnel principal)
  (role (string-ascii 50)))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set authorized-personnel
      { personnel: personnel }
      { authorized: true, role: role }
    )
    (ok true)
  )
)

;; Revoke personnel authorization
(define-public (revoke-personnel (personnel principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set authorized-personnel
      { personnel: personnel }
      { authorized: false, role: "" }
    )
    (ok true)
  )
)

;; Read-Only Functions

;; Get procedure information
(define-read-only (get-procedure (procedure-id uint))
  (map-get? procedures { procedure-id: procedure-id })
)

;; Get infection information
(define-read-only (get-infection (infection-id uint))
  (map-get? infections { infection-id: infection-id })
)

;; Get risk factor
(define-read-only (get-risk-factor (procedure-id uint) (factor-id uint))
  (map-get? risk-factors { procedure-id: procedure-id, factor-id: factor-id })
)

;; Get prevention protocol
(define-read-only (get-prevention-protocol (prevention-id uint))
  (map-get? prevention-protocols { prevention-id: prevention-id })
)

;; Get prevention implementation
(define-read-only (get-prevention-impl (procedure-id uint) (prevention-id uint))
  (map-get? prevention-impl { procedure-id: procedure-id, prevention-id: prevention-id })
)

;; Get procedure infection by index
(define-read-only (get-procedure-infection (procedure-id uint) (index uint))
  (map-get? procedure-infections { procedure-id: procedure-id, index: index })
)

;; Get procedure infection count
(define-read-only (get-procedure-infection-count (procedure-id uint))
  (map-get? procedure-infection-count { procedure-id: procedure-id })
)

;; Check if personnel is authorized
(define-read-only (is-authorized-personnel (personnel principal))
  (default-to false (get authorized (map-get? authorized-personnel { personnel: personnel })))
)

;; Calculate infection rate
(define-read-only (calculate-infection-rate)
  (let
    (
      (total-procs (var-get total-procedures))
      (total-infs (var-get total-infections))
    )
    (if (> total-procs u0)
      (ok (/ (* total-infs u10000) total-procs))
      (ok u0)
    )
  )
)

;; Get statistics
(define-read-only (get-statistics)
  {
    total-procedures: (var-get total-procedures),
    total-infections: (var-get total-infections),
    total-prevented: (var-get total-prevented)
  }
)

;; Get contract owner
(define-read-only (get-contract-owner)
  contract-owner
)
