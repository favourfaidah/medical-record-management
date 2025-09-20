;; Access Control Contract
;; Role-based access control for medical professionals
;; Comprehensive healthcare provider authentication and authorization system

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_OWNER_ONLY (err u400))
(define-constant ERR_UNAUTHORIZED (err u401))
(define-constant ERR_PROVIDER_NOT_FOUND (err u402))
(define-constant ERR_INVALID_CREDENTIALS (err u403))
(define-constant ERR_PROVIDER_EXISTS (err u404))
(define-constant ERR_INVALID_ROLE (err u405))
(define-constant ERR_ACCESS_DENIED (err u406))
(define-constant ERR_PAUSED (err u407))
(define-constant ERR_INVALID_INSTITUTION (err u408))
(define-constant ERR_LICENSE_EXPIRED (err u409))
(define-constant ERR_INSUFFICIENT_PRIVILEGES (err u410))

;; Role Constants
(define-constant ROLE_NONE u0)
(define-constant ROLE_NURSE u1)
(define-constant ROLE_PHYSICIAN u2)
(define-constant ROLE_SPECIALIST u3)
(define-constant ROLE_SURGEON u4)
(define-constant ROLE_PSYCHIATRIST u5)
(define-constant ROLE_ADMINISTRATOR u6)
(define-constant ROLE_RESEARCHER u7)
(define-constant ROLE_EMERGENCY u8)

;; Institution Type Constants
(define-constant INSTITUTION_HOSPITAL u1)
(define-constant INSTITUTION_CLINIC u2)
(define-constant INSTITUTION_RESEARCH u3)
(define-constant INSTITUTION_PHARMACY u4)
(define-constant INSTITUTION_LABORATORY u5)
(define-constant INSTITUTION_EMERGENCY u6)

;; Access Permission Constants
(define-constant PERMISSION_READ u1)
(define-constant PERMISSION_WRITE u2)
(define-constant PERMISSION_DELETE u4)
(define-constant PERMISSION_ADMIN u8)
(define-constant PERMISSION_EMERGENCY u16)

;; Data Variables
(define-data-var contract-paused bool false)
(define-data-var total-providers uint u0)
(define-data-var total-institutions uint u0)
(define-data-var total-access-requests uint u0)
(define-data-var emergency-override-enabled bool true)

;; Data Maps
(define-map healthcare-providers principal {
    medical-license: (string-ascii 64),
    specialization: (string-ascii 64),
    institution: principal,
    role: uint,
    verification-status: uint,
    license-expiry: uint,
    created-at: uint,
    last-verified: uint,
    is-active: bool,
    permissions: uint,
    emergency-certified: bool
})

(define-map medical-institutions principal {
    institution-name: (string-ascii 128),
    institution-type: uint,
    license-number: (string-ascii 64),
    address: (string-ascii 256),
    contact-info: (string-ascii 128),
    verification-status: uint,
    created-at: uint,
    is-active: bool,
    emergency-services: bool
})

(define-map access-requests uint {
    provider: principal,
    patient: principal,
    requested-at: uint,
    access-level: uint,
    purpose: uint,
    duration: uint,
    justification: (string-ascii 256),
    status: uint,
    approved-by: (optional principal),
    approved-at: (optional uint),
    expires-at: uint
})

(define-map provider-certifications {provider: principal, cert-id: uint} {
    certification-type: (string-ascii 64),
    issuing-authority: (string-ascii 64),
    issue-date: uint,
    expiry-date: uint,
    verification-code: (string-ascii 32),
    is-valid: bool
})

(define-map audit-logs uint {
    provider: principal,
    patient: (optional principal),
    action: (string-ascii 32),
    resource: (string-ascii 64),
    timestamp: uint,
    ip-address: (optional (string-ascii 15)),
    session-id: (string-ascii 32),
    result: (string-ascii 16)
})

(define-map emergency-overrides {override-id: uint} {
    provider: principal,
    patient: principal,
    emergency-type: (string-ascii 32),
    justification: (string-ascii 256),
    timestamp: uint,
    duration: uint,
    approved-by: (optional principal),
    audit-required: bool
})

(define-map role-permissions uint {
    role-name: (string-ascii 32),
    default-permissions: uint,
    max-access-level: uint,
    emergency-access: bool,
    research-access: bool
})

;; Private Functions
(define-private (is-contract-owner)
    (is-eq tx-sender CONTRACT_OWNER))

(define-private (is-valid-role (role uint))
    (<= role ROLE_EMERGENCY))

(define-private (is-valid-institution-type (inst-type uint))
    (and (>= inst-type INSTITUTION_HOSPITAL) (<= inst-type INSTITUTION_EMERGENCY)))

(define-private (has-permission (provider-permissions uint) (required-permission uint))
    (> (bit-and provider-permissions required-permission) u0))

(define-private (is-license-valid (expiry uint))
    (<= block-height expiry))

(define-private (log-audit-event (provider principal) (patient (optional principal)) (action (string-ascii 32)) 
                                (resource (string-ascii 64)) (session-id (string-ascii 32)) (result (string-ascii 16)))
    (let ((log-id (+ (var-get total-access-requests) u1)))
        (map-set audit-logs log-id {
            provider: provider,
            patient: patient,
            action: action,
            resource: resource,
            timestamp: block-height,
            ip-address: none,
            session-id: session-id,
            result: result
        })))

(define-private (calculate-access-permissions (role uint))
    (if (is-eq role ROLE_PHYSICIAN)
        (+ PERMISSION_READ PERMISSION_WRITE)
        (if (is-eq role ROLE_NURSE)
            PERMISSION_READ
            (if (is-eq role ROLE_ADMINISTRATOR)
                (+ PERMISSION_READ PERMISSION_WRITE PERMISSION_ADMIN)
                (if (is-eq role ROLE_EMERGENCY)
                    (+ PERMISSION_READ PERMISSION_WRITE PERMISSION_EMERGENCY)
                    PERMISSION_READ)))))

;; Read-Only Functions
(define-read-only (get-provider-info (provider principal))
    (map-get? healthcare-providers provider))

(define-read-only (get-institution-info (institution principal))
    (map-get? medical-institutions institution))

(define-read-only (get-access-request (request-id uint))
    (map-get? access-requests request-id))

(define-read-only (get-provider-certifications (provider principal) (cert-id uint))
    (map-get? provider-certifications {provider: provider, cert-id: cert-id}))

(define-read-only (is-provider-verified (provider principal))
    (match (map-get? healthcare-providers provider)
        provider-info (ok (and (is-eq (get verification-status provider-info) u1)
                              (get is-active provider-info)
                              (is-license-valid (get license-expiry provider-info))))
        (ok false)))

(define-read-only (get-provider-permissions (provider principal))
    (match (map-get? healthcare-providers provider)
        provider-info (ok (get permissions provider-info))
        (ok u0)))

(define-read-only (can-access-patient-data (provider principal) (required-permission uint))
    (match (map-get? healthcare-providers provider)
        provider-info (ok (and (get is-active provider-info)
                              (is-eq (get verification-status provider-info) u1)
                              (is-license-valid (get license-expiry provider-info))
                              (has-permission (get permissions provider-info) required-permission)))
        (ok false)))

(define-read-only (get-total-providers)
    (ok (var-get total-providers)))

(define-read-only (get-total-institutions)
    (ok (var-get total-institutions)))

(define-read-only (is-paused)
    (ok (var-get contract-paused)))

(define-read-only (is-emergency-override-enabled)
    (ok (var-get emergency-override-enabled)))

;; Public Functions - Administrative
(define-public (set-contract-paused (paused bool))
    (begin
        (asserts! (is-contract-owner) ERR_OWNER_ONLY)
        (var-set contract-paused paused)
        (ok paused)))

(define-public (set-emergency-override (enabled bool))
    (begin
        (asserts! (is-contract-owner) ERR_OWNER_ONLY)
        (var-set emergency-override-enabled enabled)
        (ok enabled)))

(define-public (set-role-permissions (role uint) (role-name (string-ascii 32)) (permissions uint) 
                                    (max-access-level uint) (emergency-access bool) (research-access bool))
    (begin
        (asserts! (is-contract-owner) ERR_OWNER_ONLY)
        (asserts! (is-valid-role role) ERR_INVALID_ROLE)
        
        (map-set role-permissions role {
            role-name: role-name,
            default-permissions: permissions,
            max-access-level: max-access-level,
            emergency-access: emergency-access,
            research-access: research-access
        })
        
        (ok true)))

;; Public Functions - Institution Management
(define-public (register-institution (institution-name (string-ascii 128)) (institution-type uint) 
                                    (license-number (string-ascii 64)) (address (string-ascii 256)) 
                                    (contact-info (string-ascii 128)) (emergency-services bool))
    (begin
        (asserts! (not (var-get contract-paused)) ERR_PAUSED)
        (asserts! (is-contract-owner) ERR_OWNER_ONLY)
        (asserts! (is-none (map-get? medical-institutions tx-sender)) ERR_PROVIDER_EXISTS)
        (asserts! (is-valid-institution-type institution-type) ERR_INVALID_INSTITUTION)
        
        ;; Register institution
        (map-set medical-institutions tx-sender {
            institution-name: institution-name,
            institution-type: institution-type,
            license-number: license-number,
            address: address,
            contact-info: contact-info,
            verification-status: u0, ;; Pending verification
            created-at: block-height,
            is-active: false,
            emergency-services: emergency-services
        })
        
        ;; Update statistics
        (var-set total-institutions (+ (var-get total-institutions) u1))
        
        (ok true)))

(define-public (verify-institution (institution principal))
    (let ((inst-info (unwrap! (map-get? medical-institutions institution) ERR_INVALID_INSTITUTION)))
        (asserts! (is-contract-owner) ERR_OWNER_ONLY)
        (asserts! (not (var-get contract-paused)) ERR_PAUSED)
        
        ;; Verify and activate institution
        (map-set medical-institutions institution 
            (merge inst-info {
                verification-status: u1,
                is-active: true
            }))
        
        (ok true)))

;; Public Functions - Provider Management
(define-public (register-provider (medical-license (string-ascii 64)) (specialization (string-ascii 64)) 
                                 (institution principal) (role uint) (license-expiry uint) (emergency-certified bool))
    (begin
        (asserts! (not (var-get contract-paused)) ERR_PAUSED)
        (asserts! (is-none (map-get? healthcare-providers tx-sender)) ERR_PROVIDER_EXISTS)
        (asserts! (is-valid-role role) ERR_INVALID_ROLE)
        (asserts! (> license-expiry block-height) ERR_LICENSE_EXPIRED)
        (asserts! (is-some (map-get? medical-institutions institution)) ERR_INVALID_INSTITUTION)
        
        ;; Calculate permissions based on role
        (let ((permissions (calculate-access-permissions role)))
            ;; Register provider
            (map-set healthcare-providers tx-sender {
                medical-license: medical-license,
                specialization: specialization,
                institution: institution,
                role: role,
                verification-status: u0, ;; Pending verification
                license-expiry: license-expiry,
                created-at: block-height,
                last-verified: u0,
                is-active: false,
                permissions: permissions,
                emergency-certified: emergency-certified
            }))
        
        ;; Update statistics
        (var-set total-providers (+ (var-get total-providers) u1))
        
        ;; Log audit event
        (log-audit-event tx-sender none "REGISTER" "PROVIDER_PROFILE" "SYSTEM" "SUCCESS")
        
        (ok true)))

(define-public (verify-provider (provider principal))
    (let ((provider-info (unwrap! (map-get? healthcare-providers provider) ERR_PROVIDER_NOT_FOUND))
          (institution-info (unwrap! (map-get? medical-institutions (get institution provider-info)) ERR_INVALID_INSTITUTION)))
        (asserts! (is-contract-owner) ERR_OWNER_ONLY)
        (asserts! (not (var-get contract-paused)) ERR_PAUSED)
        (asserts! (get is-active institution-info) ERR_INVALID_INSTITUTION)
        
        ;; Verify and activate provider
        (map-set healthcare-providers provider 
            (merge provider-info {
                verification-status: u1,
                last-verified: block-height,
                is-active: true
            }))
        
        ;; Log audit event
        (log-audit-event provider none "VERIFY" "PROVIDER_PROFILE" "ADMIN" "SUCCESS")
        
        (ok true)))

(define-public (update-provider-permissions (provider principal) (new-permissions uint))
    (let ((provider-info (unwrap! (map-get? healthcare-providers provider) ERR_PROVIDER_NOT_FOUND)))
        (asserts! (is-contract-owner) ERR_OWNER_ONLY)
        (asserts! (not (var-get contract-paused)) ERR_PAUSED)
        
        ;; Update permissions
        (map-set healthcare-providers provider 
            (merge provider-info {permissions: new-permissions}))
        
        ;; Log audit event
        (log-audit-event provider none "UPDATE" "PERMISSIONS" "ADMIN" "SUCCESS")
        
        (ok true)))

(define-public (deactivate-provider (provider principal) (reason (string-ascii 128)))
    (let ((provider-info (unwrap! (map-get? healthcare-providers provider) ERR_PROVIDER_NOT_FOUND)))
        (asserts! (is-contract-owner) ERR_OWNER_ONLY)
        (asserts! (not (var-get contract-paused)) ERR_PAUSED)
        
        ;; Deactivate provider
        (map-set healthcare-providers provider 
            (merge provider-info {is-active: false}))
        
        ;; Log audit event
        (log-audit-event provider none "DEACTIVATE" "PROVIDER_PROFILE" "ADMIN" "SUCCESS")
        
        (ok true)))

;; Public Functions - Access Control
(define-public (request-patient-access (patient principal) (access-level uint) (purpose uint) 
                                       (duration uint) (justification (string-ascii 256)))
    (let ((request-id (+ (var-get total-access-requests) u1))
          (provider-info (unwrap! (map-get? healthcare-providers tx-sender) ERR_PROVIDER_NOT_FOUND))
          (expires-at (+ block-height duration)))
        (asserts! (not (var-get contract-paused)) ERR_PAUSED)
        (asserts! (get is-active provider-info) ERR_UNAUTHORIZED)
        (asserts! (is-eq (get verification-status provider-info) u1) ERR_INVALID_CREDENTIALS)
        (asserts! (> duration u0) ERR_INVALID_CREDENTIALS)
        
        ;; Create access request
        (map-set access-requests request-id {
            provider: tx-sender,
            patient: patient,
            requested-at: block-height,
            access-level: access-level,
            purpose: purpose,
            duration: duration,
            justification: justification,
            status: u0, ;; Pending
            approved-by: none,
            approved-at: none,
            expires-at: expires-at
        })
        
        ;; Update statistics
        (var-set total-access-requests (+ (var-get total-access-requests) u1))
        
        ;; Log audit event
        (log-audit-event tx-sender (some patient) "REQUEST" "PATIENT_DATA" "SESSION" "PENDING")
        
        (ok request-id)))

(define-public (approve-access-request (request-id uint))
    (let ((request (unwrap! (map-get? access-requests request-id) ERR_UNAUTHORIZED))
          (provider-info (unwrap! (map-get? healthcare-providers tx-sender) ERR_PROVIDER_NOT_FOUND)))
        (asserts! (not (var-get contract-paused)) ERR_PAUSED)
        (asserts! (is-contract-owner) ERR_OWNER_ONLY)
        (asserts! (is-eq (get status request) u0) ERR_UNAUTHORIZED)
        
        ;; Approve request
        (map-set access-requests request-id 
            (merge request {
                status: u1, ;; Approved
                approved-by: (some tx-sender),
                approved-at: (some block-height)
            }))
        
        ;; Log audit event
        (log-audit-event (get provider request) (some (get patient request)) "APPROVE" "ACCESS_REQUEST" "ADMIN" "SUCCESS")
        
        (ok true)))

;; Public Functions - Emergency Access
(define-public (emergency-override (patient principal) (emergency-type (string-ascii 32)) 
                                 (justification (string-ascii 256)) (duration uint))
    (let ((provider-info (unwrap! (map-get? healthcare-providers tx-sender) ERR_PROVIDER_NOT_FOUND))
          (override-id (+ (var-get total-access-requests) u1)))
        (asserts! (not (var-get contract-paused)) ERR_PAUSED)
        (asserts! (var-get emergency-override-enabled) ERR_ACCESS_DENIED)
        (asserts! (get emergency-certified provider-info) ERR_INSUFFICIENT_PRIVILEGES)
        (asserts! (get is-active provider-info) ERR_UNAUTHORIZED)
        
        ;; Create emergency override
        (map-set emergency-overrides {override-id: override-id} {
            provider: tx-sender,
            patient: patient,
            emergency-type: emergency-type,
            justification: justification,
            timestamp: block-height,
            duration: duration,
            approved-by: none,
            audit-required: true
        })
        
        ;; Update statistics
        (var-set total-access-requests (+ (var-get total-access-requests) u1))
        
        ;; Log audit event
        (log-audit-event tx-sender (some patient) "EMERGENCY" "OVERRIDE_ACCESS" "EMERGENCY" "SUCCESS")
        
        (ok override-id)))

(define-public (log-data-access (patient principal) (data-type (string-ascii 32)) 
                               (access-purpose (string-ascii 64)) (session-id (string-ascii 32)))
    (let ((provider-info (unwrap! (map-get? healthcare-providers tx-sender) ERR_PROVIDER_NOT_FOUND)))
        (asserts! (not (var-get contract-paused)) ERR_PAUSED)
        (asserts! (get is-active provider-info) ERR_UNAUTHORIZED)
        (asserts! (is-eq (get verification-status provider-info) u1) ERR_INVALID_CREDENTIALS)
        
        ;; Log the data access
        (log-audit-event tx-sender (some patient) "ACCESS" 
                        (unwrap-panic (as-max-len? (concat "DATA:" data-type) u64)) session-id "SUCCESS")
        
        (ok true)))

;; Public Functions - Certification Management
(define-public (add-certification (provider principal) (cert-id uint) (certification-type (string-ascii 64)) 
                                 (issuing-authority (string-ascii 64)) (issue-date uint) (expiry-date uint) 
                                 (verification-code (string-ascii 32)))
    (begin
        (asserts! (is-contract-owner) ERR_OWNER_ONLY)
        (asserts! (not (var-get contract-paused)) ERR_PAUSED)
        (asserts! (is-some (map-get? healthcare-providers provider)) ERR_PROVIDER_NOT_FOUND)
        
        ;; Add certification
        (map-set provider-certifications {provider: provider, cert-id: cert-id} {
            certification-type: certification-type,
            issuing-authority: issuing-authority,
            issue-date: issue-date,
            expiry-date: expiry-date,
            verification-code: verification-code,
            is-valid: true
        })
        
        ;; Log audit event
        (log-audit-event provider none "ADD" "CERTIFICATION" "ADMIN" "SUCCESS")
        
        (ok true)))

;; Initialize contract with default role permissions
(begin
    (map-set role-permissions ROLE_PHYSICIAN {
        role-name: "PHYSICIAN",
        default-permissions: (+ PERMISSION_READ PERMISSION_WRITE),
        max-access-level: u3,
        emergency-access: true,
        research-access: false
    })
    (map-set role-permissions ROLE_NURSE {
        role-name: "NURSE",
        default-permissions: PERMISSION_READ,
        max-access-level: u2,
        emergency-access: true,
        research-access: false
    })
    (map-set role-permissions ROLE_EMERGENCY {
        role-name: "EMERGENCY",
        default-permissions: (+ PERMISSION_READ PERMISSION_WRITE PERMISSION_EMERGENCY),
        max-access-level: u4,
        emergency-access: true,
        research-access: false
    })
    (ok true))
