;; title: SubStack
;; version: 1.0.0
;; summary: A subscription invoice management protocol with auto-renewal, proration calculations, and usage-based billing
;; description: SubStack enables merchants to create subscription plans, manage customer subscriptions,
;;              handle auto-renewals, calculate prorated charges, and process usage-based billing

;; traits
;;

;; token definitions
;;

;; constants
;;
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-unauthorized (err u103))
(define-constant err-invalid-amount (err u104))
(define-constant err-invalid-period (err u105))
(define-constant err-subscription-inactive (err u106))
(define-constant err-subscription-active (err u107))
(define-constant err-insufficient-payment (err u108))
(define-constant err-invalid-usage (err u109))

;; Billing periods in blocks (assuming ~10 min blocks)
(define-constant blocks-per-day u144)
(define-constant blocks-per-week u1008)
(define-constant blocks-per-month u4320)
(define-constant blocks-per-year u51840)

;; data vars
;;
(define-data-var next-plan-id uint u1)
(define-data-var next-subscription-id uint u1)
(define-data-var next-invoice-id uint u1)

;; data maps
;;

;; Subscription Plans
(define-map subscription-plans
    { plan-id: uint }
    {
        merchant: principal,
        name: (string-ascii 50),
        base-price: uint,
        billing-period: uint, ;; in blocks
        usage-rate: uint, ;; price per unit of usage (0 if not usage-based)
        max-usage: uint, ;; max usage units allowed (0 for unlimited)
        is-active: bool,
        created-at: uint
    }
)

;; Customer Subscriptions
(define-map subscriptions
    { subscription-id: uint }
    {
        customer: principal,
        plan-id: uint,
        status: (string-ascii 20), ;; "active", "cancelled", "expired", "suspended"
        start-block: uint,
        next-billing-block: uint,
        auto-renew: bool,
        prorated-credit: uint, ;; credit from plan changes/cancellations
        total-usage: uint, ;; cumulative usage units
        created-at: uint
    }
)

;; Customer subscription lookup
(define-map customer-subscriptions
    { customer: principal, plan-id: uint }
    { subscription-id: uint }
)

;; Invoices
(define-map invoices
    { invoice-id: uint }
    {
        subscription-id: uint,
        customer: principal,
        merchant: principal,
        base-amount: uint,
        usage-amount: uint,
        prorated-amount: uint,
        total-amount: uint,
        usage-units: uint,
        status: (string-ascii 20), ;; "pending", "paid", "failed", "refunded"
        created-at: uint,
        paid-at: uint
    }
)

;; Usage tracking per billing period
(define-map usage-records
    { subscription-id: uint, billing-period: uint }
    { usage-units: uint, last-updated: uint }
)

;; public functions
;;

;; Create a new subscription plan
(define-public (create-plan
    (name (string-ascii 50))
    (base-price uint)
    (billing-period uint)
    (usage-rate uint)
    (max-usage uint))
    (let
        (
            (plan-id (var-get next-plan-id))
        )
        (asserts! (> base-price u0) err-invalid-amount)
        (asserts! (or
            (is-eq billing-period blocks-per-day)
            (is-eq billing-period blocks-per-week)
            (is-eq billing-period blocks-per-month)
            (is-eq billing-period blocks-per-year))
            err-invalid-period)

        (map-set subscription-plans
            { plan-id: plan-id }
            {
                merchant: tx-sender,
                name: name,
                base-price: base-price,
                billing-period: billing-period,
                usage-rate: usage-rate,
                max-usage: max-usage,
                is-active: true,
                created-at: stacks-block-height
            }
        )

        (var-set next-plan-id (+ plan-id u1))
        (ok plan-id)
    )
)

;; Subscribe to a plan
(define-public (subscribe (plan-id uint))
    (let
        (
            (plan (unwrap! (map-get? subscription-plans { plan-id: plan-id }) err-not-found))
            (subscription-id (var-get next-subscription-id))
            (existing-sub (map-get? customer-subscriptions { customer: tx-sender, plan-id: plan-id }))
        )
        (asserts! (get is-active plan) err-not-found)
        (asserts! (is-none existing-sub) err-already-exists)

        ;; Create subscription
        (map-set subscriptions
            { subscription-id: subscription-id }
            {
                customer: tx-sender,
                plan-id: plan-id,
                status: "active",
                start-block: stacks-block-height,
                next-billing-block: (+ stacks-block-height (get billing-period plan)),
                auto-renew: true,
                prorated-credit: u0,
                total-usage: u0,
                created-at: stacks-block-height
            }
        )

        ;; Map customer to subscription
        (map-set customer-subscriptions
            { customer: tx-sender, plan-id: plan-id }
            { subscription-id: subscription-id }
        )

        ;; Create initial invoice
        (try! (create-invoice subscription-id (get base-price plan) u0 u0))

        (var-set next-subscription-id (+ subscription-id u1))
        (ok subscription-id)
    )
)

;; Process payment for an invoice
(define-public (pay-invoice (invoice-id uint))
    (let
        (
            (invoice (unwrap! (map-get? invoices { invoice-id: invoice-id }) err-not-found))
            (subscription (unwrap! (map-get? subscriptions { subscription-id: (get subscription-id invoice) }) err-not-found))
        )
        (asserts! (is-eq tx-sender (get customer invoice)) err-unauthorized)
        (asserts! (is-eq (get status invoice) "pending") err-invalid-amount)

        ;; Transfer payment to merchant
        (try! (stx-transfer? (get total-amount invoice) tx-sender (get merchant invoice)))

        ;; Update invoice status
        (map-set invoices
            { invoice-id: invoice-id }
            (merge invoice { status: "paid", paid-at: stacks-block-height })
        )

        (ok true)
    )
)

;; Record usage for a subscription
(define-public (record-usage (subscription-id uint) (usage-units uint))
    (let
        (
            (subscription (unwrap! (map-get? subscriptions { subscription-id: subscription-id }) err-not-found))
            (plan (unwrap! (map-get? subscription-plans { plan-id: (get plan-id subscription) }) err-not-found))
            (billing-period (get-billing-period subscription-id))
            (current-usage (default-to { usage-units: u0, last-updated: u0 }
                (map-get? usage-records { subscription-id: subscription-id, billing-period: billing-period })))
            (new-usage (+ (get usage-units current-usage) usage-units))
        )
        (asserts! (is-eq tx-sender (get merchant plan)) err-unauthorized)
        (asserts! (is-eq (get status subscription) "active") err-subscription-inactive)
        (asserts! (> usage-units u0) err-invalid-usage)

        ;; Check max usage limit
        (asserts! (or
            (is-eq (get max-usage plan) u0)
            (<= new-usage (get max-usage plan)))
            err-invalid-usage)

        ;; Update usage record
        (map-set usage-records
            { subscription-id: subscription-id, billing-period: billing-period }
            { usage-units: new-usage, last-updated: stacks-block-height }
        )

        ;; Update total usage
        (map-set subscriptions
            { subscription-id: subscription-id }
            (merge subscription { total-usage: (+ (get total-usage subscription) usage-units) })
        )

        (ok new-usage)
    )
)

;; Process auto-renewal for a subscription
(define-public (process-renewal (subscription-id uint))
    (let
        (
            (subscription (unwrap! (map-get? subscriptions { subscription-id: subscription-id }) err-not-found))
            (plan (unwrap! (map-get? subscription-plans { plan-id: (get plan-id subscription) }) err-not-found))
            (billing-period (get-billing-period subscription-id))
            (usage-data (default-to { usage-units: u0, last-updated: u0 }
                (map-get? usage-records { subscription-id: subscription-id, billing-period: billing-period })))
            (usage-charge (* (get usage-units usage-data) (get usage-rate plan)))
        )
        (asserts! (is-eq (get status subscription) "active") err-subscription-inactive)
        (asserts! (get auto-renew subscription) err-subscription-inactive)
        (asserts! (>= stacks-block-height (get next-billing-block subscription)) err-unauthorized)

        ;; Create renewal invoice
        (try! (create-invoice subscription-id (get base-price plan) usage-charge u0))

        ;; Update next billing block
        (map-set subscriptions
            { subscription-id: subscription-id }
            (merge subscription {
                next-billing-block: (+ (get next-billing-block subscription) (get billing-period plan))
            })
        )

        (ok true)
    )
)

;; Cancel subscription with proration
(define-public (cancel-subscription (subscription-id uint))
    (let
        (
            (subscription (unwrap! (map-get? subscriptions { subscription-id: subscription-id }) err-not-found))
            (plan (unwrap! (map-get? subscription-plans { plan-id: (get plan-id subscription) }) err-not-found))
            (prorated-credit (calculate-proration
                (get base-price plan)
                (get billing-period plan)
                (- (get next-billing-block subscription) stacks-block-height)))
        )
        (asserts! (is-eq tx-sender (get customer subscription)) err-unauthorized)
        (asserts! (is-eq (get status subscription) "active") err-subscription-inactive)

        ;; Update subscription status
        (map-set subscriptions
            { subscription-id: subscription-id }
            (merge subscription {
                status: "cancelled",
                auto-renew: false,
                prorated-credit: prorated-credit
            })
        )

        (ok prorated-credit)
    )
)

;; Toggle auto-renewal
(define-public (toggle-auto-renew (subscription-id uint))
    (let
        (
            (subscription (unwrap! (map-get? subscriptions { subscription-id: subscription-id }) err-not-found))
        )
        (asserts! (is-eq tx-sender (get customer subscription)) err-unauthorized)
        (asserts! (is-eq (get status subscription) "active") err-subscription-inactive)

        (map-set subscriptions
            { subscription-id: subscription-id }
            (merge subscription { auto-renew: (not (get auto-renew subscription)) })
        )

        (ok (not (get auto-renew subscription)))
    )
)

;; Deactivate a plan (merchant only)
(define-public (deactivate-plan (plan-id uint))
    (let
        (
            (plan (unwrap! (map-get? subscription-plans { plan-id: plan-id }) err-not-found))
        )
        (asserts! (is-eq tx-sender (get merchant plan)) err-unauthorized)

        (map-set subscription-plans
            { plan-id: plan-id }
            (merge plan { is-active: false })
        )

        (ok true)
    )
)

;; read only functions
;;

;; Get plan details
(define-read-only (get-plan (plan-id uint))
    (ok (unwrap! (map-get? subscription-plans { plan-id: plan-id }) err-not-found))
)

;; Get subscription details
(define-read-only (get-subscription (subscription-id uint))
    (ok (unwrap! (map-get? subscriptions { subscription-id: subscription-id }) err-not-found))
)

;; Get customer's subscription for a plan
(define-read-only (get-customer-subscription (customer principal) (plan-id uint))
    (ok (unwrap! (map-get? customer-subscriptions { customer: customer, plan-id: plan-id }) err-not-found))
)

;; Get invoice details
(define-read-only (get-invoice (invoice-id uint))
    (ok (unwrap! (map-get? invoices { invoice-id: invoice-id }) err-not-found))
)

;; Get usage for current billing period
(define-read-only (get-current-usage (subscription-id uint))
    (let
        (
            (billing-period (get-billing-period subscription-id))
        )
        (ok (default-to { usage-units: u0, last-updated: u0 }
            (map-get? usage-records { subscription-id: subscription-id, billing-period: billing-period })))
    )
)

;; Check if subscription needs renewal
(define-read-only (needs-renewal (subscription-id uint))
    (match (map-get? subscriptions { subscription-id: subscription-id })
        subscription (ok (and
            (is-eq (get status subscription) "active")
            (get auto-renew subscription)
            (>= stacks-block-height (get next-billing-block subscription))))
        err-not-found
    )
)

;; Calculate prorated amount
(define-read-only (calculate-proration-amount (plan-id uint) (blocks-remaining uint))
    (match (map-get? subscription-plans { plan-id: plan-id })
        plan (ok (calculate-proration (get base-price plan) (get billing-period plan) blocks-remaining))
        err-not-found
    )
)

;; private functions
;;

;; Create an invoice
(define-private (create-invoice (subscription-id uint) (base-amount uint) (usage-amount uint) (prorated-amount uint))
    (let
        (
            (invoice-id (var-get next-invoice-id))
            (subscription (unwrap! (map-get? subscriptions { subscription-id: subscription-id }) err-not-found))
            (plan (unwrap! (map-get? subscription-plans { plan-id: (get plan-id subscription) }) err-not-found))
            (total (+ base-amount (+ usage-amount prorated-amount)))
        )
        (map-set invoices
            { invoice-id: invoice-id }
            {
                subscription-id: subscription-id,
                customer: (get customer subscription),
                merchant: (get merchant plan),
                base-amount: base-amount,
                usage-amount: usage-amount,
                prorated-amount: prorated-amount,
                total-amount: total,
                usage-units: u0,
                status: "pending",
                created-at: stacks-block-height,
                paid-at: u0
            }
        )

        (var-set next-invoice-id (+ invoice-id u1))
        (ok invoice-id)
    )
)

;; Calculate proration based on blocks remaining
(define-private (calculate-proration (base-price uint) (billing-period uint) (blocks-remaining uint))
    (if (>= blocks-remaining billing-period)
        base-price
        (/ (* base-price blocks-remaining) billing-period)
    )
)

;; Get current billing period number
(define-private (get-billing-period (subscription-id uint))
    (match (map-get? subscriptions { subscription-id: subscription-id })
        subscription (/ (- stacks-block-height (get start-block subscription))
            (match (map-get? subscription-plans { plan-id: (get plan-id subscription) })
                plan (get billing-period plan)
                u1))
        u0
    )
)
