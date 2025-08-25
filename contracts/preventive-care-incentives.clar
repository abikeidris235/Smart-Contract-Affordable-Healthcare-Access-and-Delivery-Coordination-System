;; Preventive Care Incentive Contract
;; Rewards patients for completing recommended health screenings

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u300))
(define-constant ERR-INVALID-INPUT (err u301))
(define-constant ERR-INSUFFICIENT-FUNDS (err u302))
(define-constant ERR-ALREADY-COMPLETED (err u303))
(define-constant ERR-PATIENT-NOT-FOUND (err u304))

;; Data Variables
(define-data-var incentive-fund uint u0)
(define-data-var next-patient-id uint u1)

;; Data Maps
(define-map patient-profiles
  { patient: principal }
  {
    patient-id: uint,
    age: uint,
    risk-category: (string-ascii 20),
    total-screenings: uint,
    total-rewards: uint,
    last-screening: uint
  }
)

(define-map screening-completions
  { patient: principal, screening-type: (string-ascii 50) }
  {
    completed-at: uint,
    provider: (string-ascii 100),
    reward-amount: uint,
    status: (string-ascii 20)
  }
)

(define-map screening-rewards
  { screening-type: (string-ascii 50) }
  {
    base-reward: uint,
    age-multiplier: uint,
    risk-multiplier: uint,
    frequency-months: uint
  }
)

(define-map annual-screening-goals
  { patient: principal, year: uint }
  {
    target-screenings: uint,
    completed-screenings: uint,
    bonus-earned: uint,
    goal-met: bool
  }
)

;; Private Functions
(define-private (is-authorized (sender principal))
  (is-eq sender CONTRACT-OWNER)
)

(define-private (calculate-reward-amount
  (screening-type (string-ascii 50))
  (patient-age uint)
  (risk-category (string-ascii 20)))
  (let ((reward-info (unwrap! (map-get? screening-rewards { screening-type: screening-type }) u0)))
    (let ((base-reward (get base-reward reward-info))
          (age-multiplier (get age-multiplier reward-info))
          (risk-multiplier (get risk-multiplier reward-info)))
      (let ((age-bonus (if (> patient-age u65) age-multiplier u100))
            (risk-bonus (if (is-eq risk-category "high") risk-multiplier u100)))
        (/ (* base-reward age-bonus risk-bonus) u10000)
      )
    )
  )
)

(define-private (is-screening-due
  (patient principal)
  (screening-type (string-ascii 50)))
  (let ((last-completion (map-get? screening-completions { patient: patient, screening-type: screening-type }))
        (reward-info (unwrap! (map-get? screening-rewards { screening-type: screening-type }) false)))
    (match last-completion
      some-completion
        (let ((last-date (get completed-at some-completion))
              (frequency (get frequency-months reward-info)))
          (>= (- block-height last-date) (* frequency u144))) ;; Approximate blocks per month
      true ;; Never completed, so due
    )
  )
)

;; Public Functions

;; Register patient profile
(define-public (register-patient
  (patient principal)
  (age uint)
  (risk-category (string-ascii 20)))
  (let ((patient-id (var-get next-patient-id)))
    (asserts! (is-authorized tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (> age u0) ERR-INVALID-INPUT)
    (asserts! (< age u120) ERR-INVALID-INPUT)

    (map-set patient-profiles
      { patient: patient }
      {
        patient-id: patient-id,
        age: age,
        risk-category: risk-category,
        total-screenings: u0,
        total-rewards: u0,
        last-screening: u0
      }
    )

    (var-set next-patient-id (+ patient-id u1))
    (ok patient-id)
  )
)

;; Record screening completion
(define-public (record-screening-completion
  (patient principal)
  (screening-type (string-ascii 50))
  (provider (string-ascii 100)))
  (let ((patient-profile (unwrap! (map-get? patient-profiles { patient: patient }) ERR-PATIENT-NOT-FOUND))
        (current-fund (var-get incentive-fund)))

    (asserts! (is-authorized tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-screening-due patient screening-type) ERR-ALREADY-COMPLETED)

    (let ((patient-age (get age patient-profile))
          (risk-category (get risk-category patient-profile))
          (reward-amount (calculate-reward-amount screening-type patient-age risk-category)))

      (asserts! (>= current-fund reward-amount) ERR-INSUFFICIENT-FUNDS)

      ;; Record completion
      (map-set screening-completions
        { patient: patient, screening-type: screening-type }
        {
          completed-at: block-height,
          provider: provider,
          reward-amount: reward-amount,
          status: "completed"
        }
      )

      ;; Update patient profile
      (map-set patient-profiles
        { patient: patient }
        {
          patient-id: (get patient-id patient-profile),
          age: patient-age,
          risk-category: risk-category,
          total-screenings: (+ (get total-screenings patient-profile) u1),
          total-rewards: (+ (get total-rewards patient-profile) reward-amount),
          last-screening: block-height
        }
      )

      ;; Update fund
      (var-set incentive-fund (- current-fund reward-amount))
      (ok reward-amount)
    )
  )
)

;; Set screening reward parameters
(define-public (set-screening-reward
  (screening-type (string-ascii 50))
  (base-reward uint)
  (age-multiplier uint)
  (risk-multiplier uint)
  (frequency-months uint))
  (begin
    (asserts! (is-authorized tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (> base-reward u0) ERR-INVALID-INPUT)
    (asserts! (> frequency-months u0) ERR-INVALID-INPUT)

    (map-set screening-rewards
      { screening-type: screening-type }
      {
        base-reward: base-reward,
        age-multiplier: age-multiplier,
        risk-multiplier: risk-multiplier,
        frequency-months: frequency-months
      }
    )
    (ok true)
  )
)

;; Add funds to incentive program
(define-public (add-to-incentive-fund (amount uint))
  (begin
    (asserts! (is-authorized tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (> amount u0) ERR-INVALID-INPUT)

    (var-set incentive-fund (+ (var-get incentive-fund) amount))
    (ok true)
  )
)

;; Set annual screening goals
(define-public (set-annual-goals
  (patient principal)
  (year uint)
  (target-screenings uint))
  (begin
    (asserts! (is-authorized tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (> target-screenings u0) ERR-INVALID-INPUT)

    (map-set annual-screening-goals
      { patient: patient, year: year }
      {
        target-screenings: target-screenings,
        completed-screenings: u0,
        bonus-earned: u0,
        goal-met: false
      }
    )
    (ok true)
  )
)

;; Check and award annual bonus
(define-public (check-annual-bonus (patient principal) (year uint))
  (let ((goals (unwrap! (map-get? annual-screening-goals { patient: patient, year: year }) ERR-INVALID-INPUT))
        (patient-profile (unwrap! (map-get? patient-profiles { patient: patient }) ERR-PATIENT-NOT-FOUND)))

    (asserts! (is-authorized tx-sender) ERR-NOT-AUTHORIZED)

    (let ((target (get target-screenings goals))
          (completed (get completed-screenings goals)))
      (if (and (>= completed target) (not (get goal-met goals)))
        (let ((bonus-amount (* target u1000))) ;; 1000 per screening target met
          (map-set annual-screening-goals
            { patient: patient, year: year }
            (merge goals {
              bonus-earned: bonus-amount,
              goal-met: true
            })
          )
          (ok bonus-amount)
        )
        (ok u0)
      )
    )
  )
)

;; Read-only Functions

;; Get patient profile
(define-read-only (get-patient-profile (patient principal))
  (map-get? patient-profiles { patient: patient })
)

;; Get screening completion
(define-read-only (get-screening-completion (patient principal) (screening-type (string-ascii 50)))
  (map-get? screening-completions { patient: patient, screening-type: screening-type })
)

;; Get screening reward info
(define-read-only (get-screening-reward (screening-type (string-ascii 50)))
  (map-get? screening-rewards { screening-type: screening-type })
)

;; Get annual goals
(define-read-only (get-annual-goals (patient principal) (year uint))
  (map-get? annual-screening-goals { patient: patient, year: year })
)

;; Get incentive fund balance
(define-read-only (get-incentive-fund-balance)
  (var-get incentive-fund)
)

;; Check if screening is due
(define-read-only (check-screening-due (patient principal) (screening-type (string-ascii 50)))
  (is-screening-due patient screening-type)
)
