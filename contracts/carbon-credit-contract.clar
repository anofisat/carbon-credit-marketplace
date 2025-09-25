;; Carbon Credit Contract
;; Manage carbon credit issuance, verification, trading, and retirement with environmental impact tracking

;; Constants
(define-constant ERR-NOT-AUTHORIZED (err u2001))
(define-constant ERR-PROJECT-NOT-FOUND (err u2002))
(define-constant ERR-INSUFFICIENT-CREDITS (err u2003))
(define-constant ERR-INVALID-AMOUNT (err u2004))
(define-constant ERR-PROJECT-NOT-VERIFIED (err u2005))
(define-constant ERR-CREDIT-NOT-FOUND (err u2006))
(define-constant ERR-CREDIT-ALREADY-RETIRED (err u2007))
(define-constant ERR-INSUFFICIENT-BALANCE (err u2008))
(define-constant ERR-INVALID-TRADE-AMOUNT (err u2009))
(define-constant ERR-CANNOT-TRADE-WITH-SELF (err u2010))

;; Project Types
(define-constant PROJECT-TYPE-RENEWABLE u1)
(define-constant PROJECT-TYPE-REFORESTATION u2)
(define-constant PROJECT-TYPE-METHANE-CAPTURE u3)
(define-constant PROJECT-TYPE-ENERGY-EFFICIENCY u4)
(define-constant PROJECT-TYPE-CARBON-SEQUESTRATION u5)
(define-constant PROJECT-TYPE-SUSTAINABLE-AGRICULTURE u6)

;; Verification Standards
(define-constant STANDARD-VCS u1)
(define-constant STANDARD-GOLD u2)
(define-constant STANDARD-CAR u3)
(define-constant STANDARD-ACR u4)
(define-constant STANDARD-PLAN-VIVO u5)

;; Data Variables
(define-data-var next-project-id uint u1)
(define-data-var next-credit-id uint u1)
(define-data-var platform-fee-rate uint u200) ;; 2% platform fee (200 basis points)
(define-data-var contract-owner principal tx-sender)
(define-data-var total-co2-offset uint u0)

;; Project Information Structure
(define-map projects
    { project-id: uint }
    {
        owner: principal,
        project-name: (string-ascii 256),
        project-type: uint,
        location: (string-ascii 256),
        verification-standard: uint,
        annual-co2-reduction: uint,
        is-verified: bool,
        credits-issued: uint,
        created-at: uint
    }
)

;; Carbon Credit Information
(define-map carbon-credits
    { credit-id: uint }
    {
        project-id: uint,
        owner: principal,
        co2-amount: uint,
        issue-date: uint,
        is-retired: bool,
        retired-by: (optional principal),
        retirement-date: (optional uint)
    }
)

;; User credit balances per project
(define-map credit-balances
    { holder: principal, project-id: uint }
    { balance: uint }
)

;; Trading orders
(define-map trade-orders
    { order-id: uint }
    {
        seller: principal,
        project-id: uint,
        credit-amount: uint,
        price-per-credit: uint,
        is-active: bool,
        created-at: uint
    }
)

;; Trade history
(define-map trade-history
    { trade-id: uint }
    {
        seller: principal,
        buyer: principal,
        project-id: uint,
        credit-amount: uint,
        price-per-credit: uint,
        total-price: uint,
        trade-date: uint
    }
)

;; Project statistics
(define-map project-stats
    { project-id: uint }
    {
        total-credits-issued: uint,
        total-credits-retired: uint,
        total-co2-offset: uint,
        total-revenue-generated: uint
    }
)

;; Global marketplace statistics
(define-map marketplace-stats
    { stat-key: (string-ascii 32) }
    { value: uint }
)

;; Data variables for counters
(define-data-var next-order-id uint u1)
(define-data-var next-trade-id uint u1)

;; Public Functions

;; Register a new environmental project
(define-public (register-project (project-name (string-ascii 256)) (project-type uint) (location (string-ascii 256)) (verification-standard uint) (annual-co2-reduction uint))
    (let 
        (
            (project-id (var-get next-project-id))
        )
        (asserts! (> annual-co2-reduction u0) ERR-INVALID-AMOUNT)
        (asserts! (<= project-type u6) ERR-INVALID-AMOUNT)
        (asserts! (<= verification-standard u5) ERR-INVALID-AMOUNT)
        
        ;; Create project record
        (map-set projects
            { project-id: project-id }
            {
                owner: tx-sender,
                project-name: project-name,
                project-type: project-type,
                location: location,
                verification-standard: verification-standard,
                annual-co2-reduction: annual-co2-reduction,
                is-verified: false,
                credits-issued: u0,
                created-at: block-height
            }
        )
        
        ;; Initialize project stats
        (map-set project-stats
            { project-id: project-id }
            {
                total-credits-issued: u0,
                total-credits-retired: u0,
                total-co2-offset: u0,
                total-revenue-generated: u0
            }
        )
        
        ;; Increment project counter
        (var-set next-project-id (+ project-id u1))
        
        (ok project-id)
    )
)

;; Verify a project (only contract owner can verify)
(define-public (verify-project (project-id uint))
    (let
        (
            (project-data (unwrap! (map-get? projects { project-id: project-id }) ERR-PROJECT-NOT-FOUND))
        )
        (asserts! (is-eq tx-sender (var-get contract-owner)) ERR-NOT-AUTHORIZED)
        
        ;; Update project verification status
        (map-set projects
            { project-id: project-id }
            (merge project-data { is-verified: true })
        )
        
        (ok true)
    )
)

;; Issue carbon credits for a verified project
(define-public (issue-credits (project-id uint) (co2-amount uint))
    (let
        (
            (project-data (unwrap! (map-get? projects { project-id: project-id }) ERR-PROJECT-NOT-FOUND))
            (current-balance (default-to u0 (get balance (map-get? credit-balances { holder: tx-sender, project-id: project-id }))))
            (stats (default-to 
                { total-credits-issued: u0, total-credits-retired: u0, total-co2-offset: u0, total-revenue-generated: u0 } 
                (map-get? project-stats { project-id: project-id })))
            (credit-id (var-get next-credit-id))
        )
        (asserts! (is-eq tx-sender (get owner project-data)) ERR-NOT-AUTHORIZED)
        (asserts! (get is-verified project-data) ERR-PROJECT-NOT-VERIFIED)
        (asserts! (> co2-amount u0) ERR-INVALID-AMOUNT)
        
        ;; Create carbon credit record
        (map-set carbon-credits
            { credit-id: credit-id }
            {
                project-id: project-id,
                owner: tx-sender,
                co2-amount: co2-amount,
                issue-date: block-height,
                is-retired: false,
                retired-by: none,
                retirement-date: none
            }
        )
        
        ;; Update user balance
        (map-set credit-balances
            { holder: tx-sender, project-id: project-id }
            { balance: (+ current-balance co2-amount) }
        )
        
        ;; Update project data
        (map-set projects
            { project-id: project-id }
            (merge project-data { credits-issued: (+ (get credits-issued project-data) co2-amount) })
        )
        
        ;; Update project stats
        (map-set project-stats
            { project-id: project-id }
            (merge stats { total-credits-issued: (+ (get total-credits-issued stats) co2-amount) })
        )
        
        ;; Increment credit counter
        (var-set next-credit-id (+ credit-id u1))
        
        (ok credit-id)
    )
)

;; Create a trade order to sell credits
(define-public (create-trade-order (project-id uint) (credit-amount uint) (price-per-credit uint))
    (let
        (
            (user-balance (default-to u0 (get balance (map-get? credit-balances { holder: tx-sender, project-id: project-id }))))
            (order-id (var-get next-order-id))
            (project-data (unwrap! (map-get? projects { project-id: project-id }) ERR-PROJECT-NOT-FOUND))
        )
        (asserts! (>= user-balance credit-amount) ERR-INSUFFICIENT-CREDITS)
        (asserts! (> credit-amount u0) ERR-INVALID-AMOUNT)
        (asserts! (> price-per-credit u0) ERR-INVALID-AMOUNT)
        (asserts! (get is-verified project-data) ERR-PROJECT-NOT-VERIFIED)
        
        ;; Create trade order
        (map-set trade-orders
            { order-id: order-id }
            {
                seller: tx-sender,
                project-id: project-id,
                credit-amount: credit-amount,
                price-per-credit: price-per-credit,
                is-active: true,
                created-at: block-height
            }
        )
        
        ;; Increment order counter
        (var-set next-order-id (+ order-id u1))
        
        (ok order-id)
    )
)

;; Execute a trade by buying credits from an order
(define-public (execute-trade (order-id uint) (credit-amount uint))
    (let
        (
            (order-data (unwrap! (map-get? trade-orders { order-id: order-id }) ERR-CREDIT-NOT-FOUND))
            (seller-balance (default-to u0 (get balance (map-get? credit-balances { holder: (get seller order-data), project-id: (get project-id order-data) }))))
            (buyer-balance (default-to u0 (get balance (map-get? credit-balances { holder: tx-sender, project-id: (get project-id order-data) }))))
            (total-price (* credit-amount (get price-per-credit order-data)))
            (platform-fee (/ (* total-price (var-get platform-fee-rate)) u10000))
            (seller-proceeds (- total-price platform-fee))
            (trade-id (var-get next-trade-id))
            (stats (default-to 
                { total-credits-issued: u0, total-credits-retired: u0, total-co2-offset: u0, total-revenue-generated: u0 } 
                (map-get? project-stats { project-id: (get project-id order-data) })))
        )
        (asserts! (get is-active order-data) ERR-CREDIT-NOT-FOUND)
        (asserts! (<= credit-amount (get credit-amount order-data)) ERR-INVALID-TRADE-AMOUNT)
        (asserts! (>= seller-balance credit-amount) ERR-INSUFFICIENT-CREDITS)
        (asserts! (not (is-eq tx-sender (get seller order-data))) ERR-CANNOT-TRADE-WITH-SELF)
        (asserts! (> credit-amount u0) ERR-INVALID-AMOUNT)
        
        ;; Update seller balance
        (map-set credit-balances
            { holder: (get seller order-data), project-id: (get project-id order-data) }
            { balance: (- seller-balance credit-amount) }
        )
        
        ;; Update buyer balance
        (map-set credit-balances
            { holder: tx-sender, project-id: (get project-id order-data) }
            { balance: (+ buyer-balance credit-amount) }
        )
        
        ;; Update order (reduce available amount or deactivate)
        (if (is-eq credit-amount (get credit-amount order-data))
            (map-set trade-orders
                { order-id: order-id }
                (merge order-data { is-active: false })
            )
            (map-set trade-orders
                { order-id: order-id }
                (merge order-data { credit-amount: (- (get credit-amount order-data) credit-amount) })
            )
        )
        
        ;; Record trade history
        (map-set trade-history
            { trade-id: trade-id }
            {
                seller: (get seller order-data),
                buyer: tx-sender,
                project-id: (get project-id order-data),
                credit-amount: credit-amount,
                price-per-credit: (get price-per-credit order-data),
                total-price: total-price,
                trade-date: block-height
            }
        )
        
        ;; Update project stats
        (map-set project-stats
            { project-id: (get project-id order-data) }
            (merge stats { total-revenue-generated: (+ (get total-revenue-generated stats) seller-proceeds) })
        )
        
        ;; Increment trade counter
        (var-set next-trade-id (+ trade-id u1))
        
        (ok { trade-id: trade-id, total-price: total-price, platform-fee: platform-fee })
    )
)

;; Retire carbon credits for offsetting
(define-public (retire-credits (project-id uint) (credit-amount uint))
    (let
        (
            (user-balance (default-to u0 (get balance (map-get? credit-balances { holder: tx-sender, project-id: project-id }))))
            (project-data (unwrap! (map-get? projects { project-id: project-id }) ERR-PROJECT-NOT-FOUND))
            (stats (default-to 
                { total-credits-issued: u0, total-credits-retired: u0, total-co2-offset: u0, total-revenue-generated: u0 } 
                (map-get? project-stats { project-id: project-id })))
            (current-total-offset (var-get total-co2-offset))
        )
        (asserts! (>= user-balance credit-amount) ERR-INSUFFICIENT-CREDITS)
        (asserts! (> credit-amount u0) ERR-INVALID-AMOUNT)
        (asserts! (get is-verified project-data) ERR-PROJECT-NOT-VERIFIED)
        
        ;; Update user balance
        (map-set credit-balances
            { holder: tx-sender, project-id: project-id }
            { balance: (- user-balance credit-amount) }
        )
        
        ;; Update project stats
        (map-set project-stats
            { project-id: project-id }
            (merge stats {
                total-credits-retired: (+ (get total-credits-retired stats) credit-amount),
                total-co2-offset: (+ (get total-co2-offset stats) credit-amount)
            })
        )
        
        ;; Update global CO2 offset
        (var-set total-co2-offset (+ current-total-offset credit-amount))
        
        (ok credit-amount)
    )
)

;; Transfer credits between users
(define-public (transfer-credits (project-id uint) (amount uint) (recipient principal))
    (let
        (
            (sender-balance (default-to u0 (get balance (map-get? credit-balances { holder: tx-sender, project-id: project-id }))))
            (recipient-balance (default-to u0 (get balance (map-get? credit-balances { holder: recipient, project-id: project-id }))))
            (project-data (unwrap! (map-get? projects { project-id: project-id }) ERR-PROJECT-NOT-FOUND))
        )
        (asserts! (>= sender-balance amount) ERR-INSUFFICIENT-CREDITS)
        (asserts! (> amount u0) ERR-INVALID-AMOUNT)
        (asserts! (not (is-eq tx-sender recipient)) ERR-CANNOT-TRADE-WITH-SELF)
        (asserts! (get is-verified project-data) ERR-PROJECT-NOT-VERIFIED)
        
        ;; Update sender balance
        (map-set credit-balances
            { holder: tx-sender, project-id: project-id }
            { balance: (- sender-balance amount) }
        )
        
        ;; Update recipient balance
        (map-set credit-balances
            { holder: recipient, project-id: project-id }
            { balance: (+ recipient-balance amount) }
        )
        
        (ok true)
    )
)

;; Read-only functions

;; Get project information
(define-read-only (get-project-info (project-id uint))
    (map-get? projects { project-id: project-id })
)

;; Get user credit balance for a project
(define-read-only (get-credit-balance (holder principal) (project-id uint))
    (default-to u0 (get balance (map-get? credit-balances { holder: holder, project-id: project-id })))
)

;; Get carbon credit information
(define-read-only (get-credit-info (credit-id uint))
    (map-get? carbon-credits { credit-id: credit-id })
)

;; Get trade order information
(define-read-only (get-trade-order (order-id uint))
    (map-get? trade-orders { order-id: order-id })
)

;; Get trade history
(define-read-only (get-trade-history (trade-id uint))
    (map-get? trade-history { trade-id: trade-id })
)

;; Get project statistics
(define-read-only (get-project-stats (project-id uint))
    (map-get? project-stats { project-id: project-id })
)

;; Get total global CO2 offset
(define-read-only (get-total-co2-offset)
    (var-get total-co2-offset)
)

;; Get next project ID
(define-read-only (get-next-project-id)
    (var-get next-project-id)
)

;; Get platform fee rate
(define-read-only (get-platform-fee-rate)
    (var-get platform-fee-rate)
)

;; Get contract owner
(define-read-only (get-contract-owner)
    (var-get contract-owner)
)
