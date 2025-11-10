;; Forex Remittance Processor Smart Contract
;; Process international transfers, optimize exchange rates, verify identity, track transfer status, and minimize fees

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-unauthorized (err u103))
(define-constant err-insufficient-balance (err u104))
(define-constant err-invalid-amount (err u105))
(define-constant err-not-verified (err u106))
(define-constant err-transfer-failed (err u107))
(define-constant err-invalid-status (err u108))
(define-constant err-invalid-rate (err u109))

;; Data Variables
(define-data-var total-users uint u0)
(define-data-var total-transfers uint u0)
(define-data-var total-volume uint u0)
(define-data-var minimum-transfer uint u10)
(define-data-var base-fee-rate uint u2)

;; Data Maps
(define-map users
    principal
    {
        registered-at: uint,
        full-name: (string-ascii 50),
        is-verified: bool,
        verification-date: (optional uint),
        total-sent: uint,
        total-received: uint,
        transfer-count: uint
    }
)

(define-map transfers
    {sender: principal, transfer-id: uint}
    {
        recipient: principal,
        amount: uint,
        source-currency: (string-ascii 10),
        target-currency: (string-ascii 10),
        exchange-rate: uint,
        converted-amount: uint,
        fee: uint,
        status: (string-ascii 20),
        initiated-at: uint,
        completed-at: (optional uint)
    }
)

(define-map user-transfer-count principal uint)

(define-map exchange-rates
    {from-currency: (string-ascii 10), to-currency: (string-ascii 10)}
    {
        rate: uint,
        last-updated: uint,
        is-active: bool
    }
)

(define-map identity-verifications
    principal
    {
        verified-by: principal,
        verification-type: (string-ascii 20),
        verified-at: uint,
        document-hash: (string-ascii 64),
        expiration-date: uint
    }
)

(define-map transfer-tracking
    {sender: principal, transfer-id: uint}
    {
        current-status: (string-ascii 20),
        last-update: uint,
        estimated-completion: uint,
        tracking-events: uint
    }
)

(define-map compliance-records
    principal
    {
        kyc-completed: bool,
        aml-checked: bool,
        risk-level: (string-ascii 10),
        last-review: uint
    }
)

;; Read-only functions
(define-read-only (get-user (user principal))
    (ok (map-get? users user))
)

(define-read-only (get-transfer (sender principal) (transfer-id uint))
    (ok (map-get? transfers {sender: sender, transfer-id: transfer-id}))
)

(define-read-only (get-exchange-rate (from-currency (string-ascii 10)) (to-currency (string-ascii 10)))
    (ok (map-get? exchange-rates {from-currency: from-currency, to-currency: to-currency}))
)

(define-read-only (get-verification-status (user principal))
    (ok (map-get? identity-verifications user))
)

(define-read-only (get-transfer-status (sender principal) (transfer-id uint))
    (ok (map-get? transfer-tracking {sender: sender, transfer-id: transfer-id}))
)

(define-read-only (is-user-verified (user principal))
    (let
        (
            (user-data (map-get? users user))
        )
        (ok (and (is-some user-data) (get is-verified (unwrap-panic user-data))))
    )
)

(define-read-only (calculate-fee (amount uint))
    (ok (/ (* amount (var-get base-fee-rate)) u100))
)

(define-read-only (get-total-transfers)
    (ok (var-get total-transfers))
)

(define-read-only (get-total-volume)
    (ok (var-get total-volume))
)

(define-read-only (get-compliance-status (user principal))
    (ok (map-get? compliance-records user))
)

;; Public functions
(define-public (register-user (full-name (string-ascii 50)))
    (let
        (
            (user tx-sender)
        )
        (asserts! (is-none (map-get? users user)) err-already-exists)
        (map-set users user
            {
                registered-at: stacks-block-height,
                full-name: full-name,
                is-verified: false,
                verification-date: none,
                total-sent: u0,
                total-received: u0,
                transfer-count: u0
            }
        )
        (map-set user-transfer-count user u0)
        (map-set compliance-records user
            {
                kyc-completed: false,
                aml-checked: false,
                risk-level: "medium",
                last-review: stacks-block-height
            }
        )
        (var-set total-users (+ (var-get total-users) u1))
        (ok true)
    )
)

(define-public (verify-identity
    (user principal)
    (verification-type (string-ascii 20))
    (document-hash (string-ascii 64))
    (expiration-date uint)
    )
    (let
        (
            (user-data (unwrap! (map-get? users user) err-not-found))
        )
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        
        (map-set identity-verifications user
            {
                verified-by: tx-sender,
                verification-type: verification-type,
                verified-at: stacks-block-height,
                document-hash: document-hash,
                expiration-date: expiration-date
            }
        )
        
        (map-set users user
            (merge user-data {
                is-verified: true,
                verification-date: (some stacks-block-height)
            })
        )
        
        (map-set compliance-records user
            {
                kyc-completed: true,
                aml-checked: true,
                risk-level: "low",
                last-review: stacks-block-height
            }
        )
        (ok true)
    )
)

(define-public (set-exchange-rate
    (from-currency (string-ascii 10))
    (to-currency (string-ascii 10))
    (rate uint)
    )
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (> rate u0) err-invalid-rate)
        
        (map-set exchange-rates
            {from-currency: from-currency, to-currency: to-currency}
            {
                rate: rate,
                last-updated: stacks-block-height,
                is-active: true
            }
        )
        (ok true)
    )
)

(define-public (initiate-transfer
    (recipient principal)
    (amount uint)
    (source-currency (string-ascii 10))
    (target-currency (string-ascii 10))
    )
    (let
        (
            (sender tx-sender)
            (sender-data (unwrap! (map-get? users sender) err-not-found))
            (recipient-data (unwrap! (map-get? users recipient) err-not-found))
            (rate-data (unwrap! (map-get? exchange-rates {from-currency: source-currency, to-currency: target-currency}) err-not-found))
            (transfer-count (default-to u0 (map-get? user-transfer-count sender)))
            (exchange-rate (get rate rate-data))
            (converted-amount (/ (* amount exchange-rate) u100))
            (fee (/ (* amount (var-get base-fee-rate)) u100))
        )
        (asserts! (get is-verified sender-data) err-not-verified)
        (asserts! (get is-verified recipient-data) err-not-verified)
        (asserts! (>= amount (var-get minimum-transfer)) err-invalid-amount)
        (asserts! (get is-active rate-data) err-invalid-rate)
        
        (map-set transfers
            {sender: sender, transfer-id: transfer-count}
            {
                recipient: recipient,
                amount: amount,
                source-currency: source-currency,
                target-currency: target-currency,
                exchange-rate: exchange-rate,
                converted-amount: converted-amount,
                fee: fee,
                status: "initiated",
                initiated-at: stacks-block-height,
                completed-at: none
            }
        )
        
        (map-set transfer-tracking
            {sender: sender, transfer-id: transfer-count}
            {
                current-status: "processing",
                last-update: stacks-block-height,
                estimated-completion: (+ stacks-block-height u10),
                tracking-events: u1
            }
        )
        
        (map-set users sender
            (merge sender-data {
                total-sent: (+ (get total-sent sender-data) amount),
                transfer-count: (+ (get transfer-count sender-data) u1)
            })
        )
        
        (map-set user-transfer-count sender (+ transfer-count u1))
        (var-set total-transfers (+ (var-get total-transfers) u1))
        (var-set total-volume (+ (var-get total-volume) amount))
        (ok transfer-count)
    )
)

(define-public (update-transfer-status
    (sender principal)
    (transfer-id uint)
    (new-status (string-ascii 20))
    )
    (let
        (
            (transfer-data (unwrap! (map-get? transfers {sender: sender, transfer-id: transfer-id}) err-not-found))
            (tracking-data (unwrap! (map-get? transfer-tracking {sender: sender, transfer-id: transfer-id}) err-not-found))
        )
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        
        (map-set transfers
            {sender: sender, transfer-id: transfer-id}
            (merge transfer-data {status: new-status})
        )
        
        (map-set transfer-tracking
            {sender: sender, transfer-id: transfer-id}
            (merge tracking-data {
                current-status: new-status,
                last-update: stacks-block-height,
                tracking-events: (+ (get tracking-events tracking-data) u1)
            })
        )
        (ok true)
    )
)

(define-public (complete-transfer (sender principal) (transfer-id uint))
    (let
        (
            (transfer-data (unwrap! (map-get? transfers {sender: sender, transfer-id: transfer-id}) err-not-found))
            (recipient (get recipient transfer-data))
            (recipient-data (unwrap! (map-get? users recipient) err-not-found))
            (converted-amount (get converted-amount transfer-data))
        )
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        
        (map-set transfers
            {sender: sender, transfer-id: transfer-id}
            (merge transfer-data {
                status: "completed",
                completed-at: (some stacks-block-height)
            })
        )
        
        (map-set transfer-tracking
            {sender: sender, transfer-id: transfer-id}
            {
                current-status: "completed",
                last-update: stacks-block-height,
                estimated-completion: stacks-block-height,
                tracking-events: u99
            }
        )
        
        (map-set users recipient
            (merge recipient-data {
                total-received: (+ (get total-received recipient-data) converted-amount)
            })
        )
        (ok true)
    )
)

(define-public (set-minimum-transfer (amount uint))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (var-set minimum-transfer amount)
        (ok true)
    )
)

(define-public (set-base-fee-rate (rate uint))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (<= rate u10) err-invalid-amount)
        (var-set base-fee-rate rate)
        (ok true)
    )
)

(define-public (update-compliance-status
    (user principal)
    (kyc-completed bool)
    (aml-checked bool)
    (risk-level (string-ascii 10))
    )
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        
        (map-set compliance-records user
            {
                kyc-completed: kyc-completed,
                aml-checked: aml-checked,
                risk-level: risk-level,
                last-review: stacks-block-height
            }
        )
        (ok true)
    )
)

