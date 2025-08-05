;; GenAudit - Transaction Auditing and Compliance Tracking Contract
;; Provides comprehensive auditing, compliance monitoring, and regulatory reporting
;; for GenPort cross-chain NFT portfolio management system

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-OWNER-ONLY (err u200))
(define-constant ERR-NOT-AUTHORIZED (err u201))
(define-constant ERR-INVALID-PARAMETERS (err u202))
(define-constant ERR-AUDIT-NOT-FOUND (err u203))
(define-constant ERR-COMPLIANCE-VIOLATION (err u204))
(define-constant ERR-INSUFFICIENT-BALANCE (err u205))
(define-constant ERR-DUPLICATE-ENTRY (err u206))
(define-constant ERR-INVALID-STATUS (err u207))

;; Transaction Types
(define-constant TX-TYPE-PORTFOLIO-CREATE u1)
(define-constant TX-TYPE-COLLECTION-ADD u2)
(define-constant TX-TYPE-SYNC-REQUEST u3)
(define-constant TX-TYPE-VALUE-UPDATE u4)
(define-constant TX-TYPE-HOLDINGS-UPDATE u5)
(define-constant TX-TYPE-ANALYTICS-UPDATE u6)
(define-constant TX-TYPE-FEE-PAYMENT u7)
(define-constant TX-TYPE-WITHDRAWAL u8)

;; Alert Severities
(define-constant ALERT-INFO u1)
(define-constant ALERT-WARNING u2)
(define-constant ALERT-CRITICAL u3)
(define-constant ALERT-EMERGENCY u4)

;; Risk Levels
(define-constant RISK-LOW u25)
(define-constant RISK-MEDIUM u50)
(define-constant RISK-HIGH u75)
(define-constant RISK-CRITICAL u100)

;; Service fees (in microSTX)
(define-constant AUDIT-FEE u50000) ;; 0.05 STX
(define-constant REPORT-FEE u200000) ;; 0.2 STX

;; Data Variables
(define-data-var next-audit-id uint u1)
(define-data-var next-violation-id uint u1)
(define-data-var next-alert-id uint u1)
(define-data-var total-audits uint u0)
(define-data-var total-violations uint u0)
(define-data-var treasury-balance uint u0)
(define-data-var audit-enabled bool true)
(define-data-var compliance-threshold uint u80)

;; Core audit entries - using simpler structure
(define-map audit-entries uint {
    tx-hash: (string-ascii 64),
    tx-type: uint,
    initiator: principal,
    amount: uint,
    timestamp: uint,
    compliance-score: uint,
    risk-level: uint,
    status: uint,
    notes: (string-ascii 256)
})

;; Compliance violations
(define-map compliance-violations uint {
    audit-id: uint,
    violation-type: uint,
    severity: uint,
    description: (string-ascii 128),
    detected-at: uint,
    resolved: bool
})

;; User compliance tracking
(define-map user-profiles principal {
    total-transactions: uint,
    violation-count: uint,
    compliance-score: uint,
    risk-rating: uint,
    kyc-verified: bool,
    restricted: bool,
    last-updated: uint
})

;; Compliance alerts
(define-map compliance-alerts uint {
    alert-type: uint,
    severity: uint,
    user: principal,
    description: (string-ascii 256),
    created-at: uint,
    acknowledged: bool
})

;; Authorized auditors
(define-map authorized-auditors principal bool)

;; Watchlist entries
(define-map watchlist-entries principal {
    reason: (string-ascii 128),
    added-by: principal,
    added-at: uint,
    risk-level: uint
})

;; Read-only functions
(define-read-only (get-audit-entry (audit-id uint))
    (map-get? audit-entries audit-id))

(define-read-only (get-violation (violation-id uint))
    (map-get? compliance-violations violation-id))

(define-read-only (get-user-profile (user principal))
    (default-to {
        total-transactions: u0,
        violation-count: u0,
        compliance-score: u100,
        risk-rating: RISK-LOW,
        kyc-verified: false,
        restricted: false,
        last-updated: u0
    } (map-get? user-profiles user)))

(define-read-only (get-alert (alert-id uint))
    (map-get? compliance-alerts alert-id))

(define-read-only (is-compliant (user principal))
    (let ((profile (get-user-profile user)))
        (and 
            (>= (get compliance-score profile) (var-get compliance-threshold))
            (not (get restricted profile)))))

(define-read-only (is-watchlisted (user principal))
    (is-some (map-get? watchlist-entries user)))

(define-read-only (get-audit-stats)
    {
        total-audits: (var-get total-audits),
        total-violations: (var-get total-violations),
        threshold: (var-get compliance-threshold),
        enabled: (var-get audit-enabled)
    })

(define-read-only (get-treasury-balance)
    (var-get treasury-balance))

;; Private helper functions
(define-private (is-authorized (user principal))
    (or 
        (is-eq user CONTRACT-OWNER)
        (default-to false (map-get? authorized-auditors user))))

(define-private (calculate-compliance-score (violations uint) (total-tx uint))
    (if (is-eq total-tx u0)
        u100
        (let ((violation-rate (/ (* violations u100) total-tx)))
            (if (>= violation-rate u20)
                u0
                (- u100 (* violation-rate u5))))))

(define-private (calculate-risk-level (amount uint) (user-violations uint))
    (let ((amount-risk (if (> amount u100000000) u50 u10)) ;; 100 STX threshold
          (violation-risk (* user-violations u10))
          (total-risk (+ amount-risk violation-risk)))
        (if (> total-risk u100) u100 total-risk)))

(define-private (update-user-profile (user principal) (new-tx-count uint) (new-violation-count uint))
    (let ((current-profile (get-user-profile user)))
        (map-set user-profiles user {
            total-transactions: new-tx-count,
            violation-count: new-violation-count,
            compliance-score: (calculate-compliance-score new-violation-count new-tx-count),
            risk-rating: (calculate-risk-level u0 new-violation-count),
            kyc-verified: (get kyc-verified current-profile),
            restricted: (get restricted current-profile),
            last-updated: stacks-block-height
        })))

(define-private (create-alert (alert-type uint) (severity uint) (user principal) (description (string-ascii 256)))
    (let ((alert-id (var-get next-alert-id)))
        (map-set compliance-alerts alert-id {
            alert-type: alert-type,
            severity: severity,
            user: user,
            description: description,
            created-at: stacks-block-height,
            acknowledged: false
        })
        (var-set next-alert-id (+ alert-id u1))
        alert-id))

;; Public functions
(define-public (record-audit (tx-hash (string-ascii 64))
                            (tx-type uint)
                            (amount uint)
                            (notes (string-ascii 256)))
    (let ((audit-id (var-get next-audit-id))
          (user-profile (get-user-profile tx-sender))
          (risk-level (calculate-risk-level amount (get violation-count user-profile))))
        
        ;; Validation
        (asserts! (var-get audit-enabled) ERR-NOT-AUTHORIZED)
        (asserts! (> (len tx-hash) u0) ERR-INVALID-PARAMETERS)
        (asserts! (<= tx-type TX-TYPE-WITHDRAWAL) ERR-INVALID-PARAMETERS)
        (asserts! (not (get restricted user-profile)) ERR-COMPLIANCE-VIOLATION)
        
        ;; Create audit entry
        (map-set audit-entries audit-id {
            tx-hash: tx-hash,
            tx-type: tx-type,
            initiator: tx-sender,
            amount: amount,
            timestamp: stacks-block-height,
            compliance-score: (get compliance-score user-profile),
            risk-level: risk-level,
            status: u1, ;; 1 = recorded
            notes: notes
        })
        
        ;; Update user profile
        (update-user-profile tx-sender 
                           (+ (get total-transactions user-profile) u1)
                           (get violation-count user-profile))
        
        ;; Create high-risk alert if needed
        (if (>= risk-level RISK-HIGH)
            (create-alert u1 ALERT-WARNING tx-sender "High-risk transaction detected")
            u0)
        
        ;; Update counters
        (var-set next-audit-id (+ audit-id u1))
        (var-set total-audits (+ (var-get total-audits) u1))
        
        (ok audit-id)))

(define-public (report-violation (audit-id uint)
                                (violation-type uint)
                                (severity uint)
                                (description (string-ascii 128)))
    (let ((audit-entry (unwrap! (map-get? audit-entries audit-id) ERR-AUDIT-NOT-FOUND))
          (violation-id (var-get next-violation-id)))
        
        ;; Authorization check
        (asserts! (is-authorized tx-sender) ERR-NOT-AUTHORIZED)
        (asserts! (<= severity ALERT-EMERGENCY) ERR-INVALID-PARAMETERS)
        
        ;; Create violation record
        (map-set compliance-violations violation-id {
            audit-id: audit-id,
            violation-type: violation-type,
            severity: severity,
            description: description,
            detected-at: stacks-block-height,
            resolved: false
        })
        
        ;; Update user profile with new violation
        (let ((user (get initiator audit-entry))
              (user-profile (get-user-profile user)))
            (update-user-profile user 
                               (get total-transactions user-profile)
                               (+ (get violation-count user-profile) u1))
            
            ;; Restrict user if critical violation
            (if (>= severity ALERT-CRITICAL)
                (map-set user-profiles user
                    (merge (get-user-profile user) {restricted: true}))
                true))
        
        ;; Update audit status
        (map-set audit-entries audit-id
            (merge audit-entry {status: u2})) ;; 2 = violation flagged
        
        ;; Create alert
        (create-alert violation-type severity (get initiator audit-entry) description)
        
        ;; Update counters
        (var-set next-violation-id (+ violation-id u1))
        (var-set total-violations (+ (var-get total-violations) u1))
        
        (ok violation-id)))

(define-public (resolve-violation (violation-id uint))
    (let ((violation (unwrap! (map-get? compliance-violations violation-id) ERR-AUDIT-NOT-FOUND)))
        (asserts! (is-authorized tx-sender) ERR-NOT-AUTHORIZED)
        (asserts! (not (get resolved violation)) ERR-INVALID-STATUS)
        
        (map-set compliance-violations violation-id
            (merge violation {resolved: true}))
        
        (ok true)))

(define-public (acknowledge-alert (alert-id uint))
    (let ((alert (unwrap! (map-get? compliance-alerts alert-id) ERR-AUDIT-NOT-FOUND)))
        (asserts! (is-authorized tx-sender) ERR-NOT-AUTHORIZED)
        (asserts! (not (get acknowledged alert)) ERR-INVALID-STATUS)
        
        (map-set compliance-alerts alert-id
            (merge alert {acknowledged: true}))
        
        (ok true)))

(define-public (update-kyc-status (user principal) (verified bool))
    (let ((profile (get-user-profile user)))
        (asserts! (is-authorized tx-sender) ERR-NOT-AUTHORIZED)
        
        (map-set user-profiles user
            (merge profile {
                kyc-verified: verified,
                last-updated: stacks-block-height
            }))
        
        (ok true)))

(define-public (add-to-watchlist (user principal) (reason (string-ascii 128)) (risk-level uint))
    (begin
        (asserts! (is-authorized tx-sender) ERR-NOT-AUTHORIZED)
        (asserts! (<= risk-level RISK-CRITICAL) ERR-INVALID-PARAMETERS)
        (asserts! (not (is-watchlisted user)) ERR-DUPLICATE-ENTRY)
        
        (map-set watchlist-entries user {
            reason: reason,
            added-by: tx-sender,
            added-at: stacks-block-height,
            risk-level: risk-level
        })
        
        ;; Create watchlist alert
        (create-alert u2 ALERT-WARNING user reason)
        
        (ok true)))

(define-public (remove-from-watchlist (user principal))
    (begin
        (asserts! (is-authorized tx-sender) ERR-NOT-AUTHORIZED)
        (asserts! (is-watchlisted user) ERR-AUDIT-NOT-FOUND)
        
        (map-delete watchlist-entries user)
        (ok true)))

(define-public (generate-report (period uint))
    (begin
        (asserts! (is-authorized tx-sender) ERR-NOT-AUTHORIZED)
        (asserts! (>= (stx-get-balance tx-sender) REPORT-FEE) ERR-INSUFFICIENT-BALANCE)
        
        ;; Transfer fee
        (try! (stx-transfer? REPORT-FEE tx-sender (as-contract tx-sender)))
        (var-set treasury-balance (+ (var-get treasury-balance) REPORT-FEE))
        
        (ok {
            period: period,
            total-audits: (var-get total-audits),
            total-violations: (var-get total-violations),
            generated-at: stacks-block-height
        })))

;; Administrative functions
(define-public (add-auditor (auditor principal))
    (begin
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-OWNER-ONLY)
        (map-set authorized-auditors auditor true)
        (ok true)))

(define-public (remove-auditor (auditor principal))
    (begin
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-OWNER-ONLY)
        (map-delete authorized-auditors auditor)
        (ok true)))

(define-public (set-compliance-threshold (threshold uint))
    (begin
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-OWNER-ONLY)
        (asserts! (<= threshold u100) ERR-INVALID-PARAMETERS)
        (var-set compliance-threshold threshold)
        (ok true)))

(define-public (toggle-audit-service)
    (begin
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-OWNER-ONLY)
        (var-set audit-enabled (not (var-get audit-enabled)))
        (ok (var-get audit-enabled))))

(define-public (withdraw-treasury (amount uint))
    (begin
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-OWNER-ONLY)
        (asserts! (<= amount (var-get treasury-balance)) ERR-INSUFFICIENT-BALANCE)
        
        (var-set treasury-balance (- (var-get treasury-balance) amount))
        (try! (as-contract (stx-transfer? amount tx-sender CONTRACT-OWNER)))
        
        (ok true)))

(define-public (restrict-user (user principal))
    (let ((profile (get-user-profile user)))
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-OWNER-ONLY)
        
        (map-set user-profiles user
            (merge profile {
                restricted: true,
                last-updated: stacks-block-height
            }))
        
        ;; Create emergency alert
        (create-alert u3 ALERT-EMERGENCY user "User restricted by admin")
        
        (ok true)))

(define-public (unrestrict-user (user principal))
    (let ((profile (get-user-profile user)))
        (asserts! (is-authorized tx-sender) ERR-NOT-AUTHORIZED)
        (asserts! (get restricted profile) ERR-INVALID-STATUS)
        
        (map-set user-profiles user
            (merge profile {
                restricted: false,
                last-updated: stacks-block-height
            }))
        
        (ok true)))