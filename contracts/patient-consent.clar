;; Patient Consent Management Contract
;; Patient consent management for data sharing
;; Comprehensive consent control system for healthcare data access

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_OWNER_ONLY (err u300))
(define-constant ERR_UNAUTHORIZED (err u301))
(define-constant ERR_CONSENT_NOT_FOUND (err u302))
(define-constant ERR_CONSENT_EXPIRED (err u303))
(define-constant ERR_INVALID_ACCESS_LEVEL (err u304))
(define-constant ERR_CONSENT_ALREADY_EXISTS (err u305))
(define-constant ERR_INVALID_DURATION (err u306))
(define-constant ERR_PAUSED (err u307))
(define-constant ERR_INVALID_PURPOSE (err u308))
(define-constant ERR_PATIENT_NOT_FOUND (err u309))

;; Access Level Constants
(define-constant ACCESS_LEVEL_NONE u0)
(define-constant ACCESS_LEVEL_BASIC u1)
(define-constant ACCESS_LEVEL_STANDARD u2)
(define-constant ACCESS_LEVEL_COMPREHENSIVE u3)
(define-constant ACCESS_LEVEL_EMERGENCY u4)
(define-constant ACCESS_LEVEL_RESEARCH u5)

;; Purpose Constants
(define-constant PURPOSE_TREATMENT u1)
(define-constant PURPOSE_EMERGENCY u2)
(define-constant PURPOSE_CONSULTATION u3)
(define-constant PURPOSE_RESEARCH u4)
(define-constant PURPOSE_FOLLOW_UP u5)
(define-constant PURPOSE_SPECIALIST_REFERRAL u6)

;; Data Variables
(define-data-var contract-paused bool false)
(define-data-var total-consents uint u0)
(define-data-var total-patients uint u0)
(define-data-var total-revocations uint u0)
(define-data-var emergency-access-enabled bool true)

;; Data Maps
(define-map patient-consents {patient: principal, provider: principal} {
    access-level: uint,
    granted-at: uint,
    expires-at: uint,
    purpose: uint,
    conditions: (string-ascii 256),
    is-active: bool,
    emergency-override: bool,
    last-accessed: (optional uint),
    access-count: uint
})

(define-map consent-history {patient: principal, consent-id: uint} {
    provider: principal,
    action: (string-ascii 32),
    timestamp: uint,
    access-level: uint,
    purpose: uint,
    reason: (string-ascii 128),
    performed-by: principal
})

(define-map patient-profiles principal {
    created-at: uint,
    total-consents: uint,
    total-revocations: uint,
    emergency-contacts: (list 3 principal),
    privacy-level: uint,
    research-consent: bool,
    data-retention-days: uint
})

(define-map provider-access-requests {provider: principal, patient: principal, request-id: uint} {
    requested-at: uint,
    access-level: uint,
    purpose: uint,
    duration: uint,
    justification: (string-ascii 256),
    status: uint,
    reviewed-by: (optional principal),
    reviewed-at: (optional uint)
})

(define-map emergency-access-log {patient: principal, log-id: uint} {
    provider: principal,
    accessed-at: uint,
    emergency-code: (string-ascii 32),
    access-reason: (string-ascii 128),
    patient-notified: bool,
    override-justified: bool
})

(define-map consent-templates uint {
    template-name: (string-ascii 64),
    access-level: uint,
    purpose: uint,
    default-duration: uint,
    conditions: (string-ascii 256),
    created-by: principal,
    is-active: bool
})

;; Private Functions
(define-private (is-contract-owner)
    (is-eq tx-sender CONTRACT_OWNER))

(define-private (is-valid-access-level (level uint))
    (<= level ACCESS_LEVEL_RESEARCH))

(define-private (is-valid-purpose (purpose uint))
    (and (>= purpose PURPOSE_TREATMENT) (<= purpose PURPOSE_SPECIALIST_REFERRAL)))

(define-private (is-consent-expired (expires-at uint))
    (> block-height expires-at))

(define-private (can-access-emergency (patient principal) (provider principal))
    (and (var-get emergency-access-enabled)
         (is-some (map-get? patient-profiles patient))))

(define-private (log-consent-action (patient principal) (provider principal) (action (string-ascii 32)) 
                                   (access-level uint) (purpose uint) (reason (string-ascii 128)))
    (let ((patient-profile (default-to {created-at: u0, total-consents: u0, total-revocations: u0, 
                                       emergency-contacts: (list), privacy-level: u1, research-consent: false,
                                       data-retention-days: u365} 
                                      (map-get? patient-profiles patient)))
          (consent-count (get total-consents patient-profile))
          (consent-id (+ consent-count u1)))
        
        (map-set consent-history {patient: patient, consent-id: consent-id} {
            provider: provider,
            action: action,
            timestamp: block-height,
            access-level: access-level,
            purpose: purpose,
            reason: reason,
            performed-by: tx-sender
        })))

;; Read-Only Functions
(define-read-only (get-consent-status (patient principal) (provider principal))
    (map-get? patient-consents {patient: patient, provider: provider}))

(define-read-only (get-patient-profile (patient principal))
    (map-get? patient-profiles patient))

(define-read-only (get-consent-history (patient principal) (consent-id uint))
    (map-get? consent-history {patient: patient, consent-id: consent-id}))

(define-read-only (is-consent-valid (patient principal) (provider principal))
    (match (map-get? patient-consents {patient: patient, provider: provider})
        consent (ok (and (get is-active consent)
                        (not (is-consent-expired (get expires-at consent)))))
        (ok false)))

(define-read-only (get-access-level (patient principal) (provider principal))
    (match (map-get? patient-consents {patient: patient, provider: provider})
        consent (if (and (get is-active consent)
                        (not (is-consent-expired (get expires-at consent))))
                   (ok (get access-level consent))
                   (ok ACCESS_LEVEL_NONE))
        (ok ACCESS_LEVEL_NONE)))

(define-read-only (get-total-consents)
    (ok (var-get total-consents)))

(define-read-only (get-total-patients)
    (ok (var-get total-patients)))

(define-read-only (is-emergency-access-enabled)
    (ok (var-get emergency-access-enabled)))

(define-read-only (is-paused)
    (ok (var-get contract-paused)))

(define-read-only (can-provider-access (patient principal) (provider principal) (requested-level uint))
    (match (map-get? patient-consents {patient: patient, provider: provider})
        consent (ok (and (get is-active consent)
                        (not (is-consent-expired (get expires-at consent)))
                        (>= (get access-level consent) requested-level)))
        (ok false)))

;; Public Functions - Administrative
(define-public (set-contract-paused (paused bool))
    (begin
        (asserts! (is-contract-owner) ERR_OWNER_ONLY)
        (var-set contract-paused paused)
        (ok paused)))

(define-public (set-emergency-access (enabled bool))
    (begin
        (asserts! (is-contract-owner) ERR_OWNER_ONLY)
        (var-set emergency-access-enabled enabled)
        (ok enabled)))

;; Public Functions - Patient Management
(define-public (create-patient-profile (emergency-contacts (list 3 principal)) (privacy-level uint) 
                                       (research-consent bool) (data-retention-days uint))
    (begin
        (asserts! (not (var-get contract-paused)) ERR_PAUSED)
        (asserts! (is-none (map-get? patient-profiles tx-sender)) ERR_CONSENT_ALREADY_EXISTS)
        (asserts! (and (>= privacy-level u1) (<= privacy-level u3)) ERR_INVALID_ACCESS_LEVEL)
        
        ;; Create patient profile
        (map-set patient-profiles tx-sender {
            created-at: block-height,
            total-consents: u0,
            total-revocations: u0,
            emergency-contacts: emergency-contacts,
            privacy-level: privacy-level,
            research-consent: research-consent,
            data-retention-days: data-retention-days
        })
        
        ;; Update statistics
        (var-set total-patients (+ (var-get total-patients) u1))
        
        (ok true)))

(define-public (update-patient-profile (emergency-contacts (list 3 principal)) (privacy-level uint) 
                                      (research-consent bool) (data-retention-days uint))
    (let ((current-profile (unwrap! (map-get? patient-profiles tx-sender) ERR_PATIENT_NOT_FOUND)))
        (asserts! (not (var-get contract-paused)) ERR_PAUSED)
        (asserts! (and (>= privacy-level u1) (<= privacy-level u3)) ERR_INVALID_ACCESS_LEVEL)
        
        ;; Update patient profile
        (map-set patient-profiles tx-sender 
            (merge current-profile {
                emergency-contacts: emergency-contacts,
                privacy-level: privacy-level,
                research-consent: research-consent,
                data-retention-days: data-retention-days
            }))
        
        (ok true)))

;; Public Functions - Consent Management
(define-public (grant-consent (provider principal) (access-level uint) (expires-at uint) 
                             (purpose uint) (conditions (string-ascii 256)) (emergency-override bool))
    (let ((patient-profile (unwrap! (map-get? patient-profiles tx-sender) ERR_PATIENT_NOT_FOUND)))
        (asserts! (not (var-get contract-paused)) ERR_PAUSED)
        (asserts! (is-valid-access-level access-level) ERR_INVALID_ACCESS_LEVEL)
        (asserts! (is-valid-purpose purpose) ERR_INVALID_PURPOSE)
        (asserts! (> expires-at block-height) ERR_INVALID_DURATION)
        (asserts! (not (is-eq tx-sender provider)) ERR_UNAUTHORIZED)
        
        ;; Create or update consent
        (map-set patient-consents {patient: tx-sender, provider: provider} {
            access-level: access-level,
            granted-at: block-height,
            expires-at: expires-at,
            purpose: purpose,
            conditions: conditions,
            is-active: true,
            emergency-override: emergency-override,
            last-accessed: none,
            access-count: u0
        })
        
        ;; Log the action
        (log-consent-action tx-sender provider "GRANTED" access-level purpose "Consent granted")
        
        ;; Update statistics
        (let ((updated-profile (merge patient-profile {total-consents: (+ (get total-consents patient-profile) u1)})))
            (map-set patient-profiles tx-sender updated-profile))
        
        (var-set total-consents (+ (var-get total-consents) u1))
        
        (ok true)))

(define-public (revoke-consent (provider principal) (reason (string-ascii 128)))
    (let ((consent (unwrap! (map-get? patient-consents {patient: tx-sender, provider: provider}) ERR_CONSENT_NOT_FOUND))
          (patient-profile (unwrap! (map-get? patient-profiles tx-sender) ERR_PATIENT_NOT_FOUND)))
        (asserts! (not (var-get contract-paused)) ERR_PAUSED)
        (asserts! (get is-active consent) ERR_CONSENT_NOT_FOUND)
        
        ;; Revoke consent
        (map-set patient-consents {patient: tx-sender, provider: provider}
            (merge consent {is-active: false}))
        
        ;; Log the action
        (log-consent-action tx-sender provider "REVOKED" (get access-level consent) (get purpose consent) reason)
        
        ;; Update statistics
        (let ((updated-profile (merge patient-profile {total-revocations: (+ (get total-revocations patient-profile) u1)})))
            (map-set patient-profiles tx-sender updated-profile))
        
        (var-set total-revocations (+ (var-get total-revocations) u1))
        
        (ok true)))

(define-public (modify-consent (provider principal) (access-level uint) (expires-at uint) 
                              (purpose uint) (conditions (string-ascii 256)))
    (let ((consent (unwrap! (map-get? patient-consents {patient: tx-sender, provider: provider}) ERR_CONSENT_NOT_FOUND)))
        (asserts! (not (var-get contract-paused)) ERR_PAUSED)
        (asserts! (get is-active consent) ERR_CONSENT_NOT_FOUND)
        (asserts! (is-valid-access-level access-level) ERR_INVALID_ACCESS_LEVEL)
        (asserts! (is-valid-purpose purpose) ERR_INVALID_PURPOSE)
        (asserts! (> expires-at block-height) ERR_INVALID_DURATION)
        
        ;; Update consent
        (map-set patient-consents {patient: tx-sender, provider: provider}
            (merge consent {
                access-level: access-level,
                expires-at: expires-at,
                purpose: purpose,
                conditions: conditions
            }))
        
        ;; Log the action
        (log-consent-action tx-sender provider "MODIFIED" access-level purpose "Consent modified")
        
        (ok true)))

(define-public (extend-consent (provider principal) (new-expires-at uint))
    (let ((consent (unwrap! (map-get? patient-consents {patient: tx-sender, provider: provider}) ERR_CONSENT_NOT_FOUND)))
        (asserts! (not (var-get contract-paused)) ERR_PAUSED)
        (asserts! (get is-active consent) ERR_CONSENT_NOT_FOUND)
        (asserts! (> new-expires-at (get expires-at consent)) ERR_INVALID_DURATION)
        
        ;; Extend consent
        (map-set patient-consents {patient: tx-sender, provider: provider}
            (merge consent {expires-at: new-expires-at}))
        
        ;; Log the action
        (log-consent-action tx-sender provider "EXTENDED" (get access-level consent) (get purpose consent) "Consent extended")
        
        (ok true)))

;; Public Functions - Emergency Access
(define-public (emergency-access (patient principal) (emergency-code (string-ascii 32)) 
                                (access-reason (string-ascii 128)))
    (let ((patient-profile (unwrap! (map-get? patient-profiles patient) ERR_PATIENT_NOT_FOUND))
          (consent (map-get? patient-consents {patient: patient, provider: tx-sender})))
        (asserts! (not (var-get contract-paused)) ERR_PAUSED)
        (asserts! (var-get emergency-access-enabled) ERR_UNAUTHORIZED)
        (asserts! (can-access-emergency patient tx-sender) ERR_UNAUTHORIZED)
        
        ;; Grant temporary emergency consent if none exists
        (if (is-none consent)
            (map-set patient-consents {patient: patient, provider: tx-sender} {
                access-level: ACCESS_LEVEL_EMERGENCY,
                granted-at: block-height,
                expires-at: (+ block-height u144), ;; 24 hours in blocks
                purpose: PURPOSE_EMERGENCY,
                conditions: "Emergency access - patient notification required",
                is-active: true,
                emergency-override: true,
                last-accessed: (some block-height),
                access-count: u1
            })
            ;; Update existing consent for emergency access
            (let ((existing-consent (unwrap-panic consent)))
                (map-set patient-consents {patient: patient, provider: tx-sender}
                    (merge existing-consent {
                        emergency-override: true,
                        last-accessed: (some block-height),
                        access-count: (+ (get access-count existing-consent) u1)
                    }))))
        
        ;; Log emergency access
        (let ((log-count (+ (get total-consents patient-profile) u1)))
            (map-set emergency-access-log {patient: patient, log-id: log-count} {
                provider: tx-sender,
                accessed-at: block-height,
                emergency-code: emergency-code,
                access-reason: access-reason,
                patient-notified: false,
                override-justified: false
            }))
        
        ;; Log the action
        (log-consent-action patient tx-sender "EMERGENCY" ACCESS_LEVEL_EMERGENCY PURPOSE_EMERGENCY access-reason)
        
        (ok true)))

;; Public Functions - Provider Functions
(define-public (log-data-access (patient principal) (data-type (string-ascii 32)) (access-purpose (string-ascii 128)))
    (let ((consent (unwrap! (map-get? patient-consents {patient: patient, provider: tx-sender}) ERR_CONSENT_NOT_FOUND)))
        (asserts! (not (var-get contract-paused)) ERR_PAUSED)
        (asserts! (get is-active consent) ERR_CONSENT_EXPIRED)
        (asserts! (not (is-consent-expired (get expires-at consent))) ERR_CONSENT_EXPIRED)
        
        ;; Update access tracking
        (map-set patient-consents {patient: patient, provider: tx-sender}
            (merge consent {
                last-accessed: (some block-height),
                access-count: (+ (get access-count consent) u1)
            }))
        
        ;; Log the access
        (log-consent-action patient tx-sender "ACCESSED" (get access-level consent) (get purpose consent) 
                           (unwrap-panic (as-max-len? (concat "Data access: " data-type) u128)))
        
        (ok true)))

;; Initialize contract
(begin
    (ok true))
