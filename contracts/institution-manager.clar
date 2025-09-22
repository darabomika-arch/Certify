;; Institution Manager Contract
;; Manages educational institution registration, verification, permissions, and statistics
;; Handles institution access control and reputation systems

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u200))
(define-constant ERR_INSTITUTION_NOT_FOUND (err u201))
(define-constant ERR_INVALID_PARAMETERS (err u202))
(define-constant ERR_INSTITUTION_ALREADY_EXISTS (err u203))
(define-constant ERR_INSTITUTION_NOT_VERIFIED (err u204))
(define-constant ERR_INSUFFICIENT_REPUTATION (err u205))
(define-constant ERR_INVALID_PERMISSION (err u206))
(define-constant ERR_PERMISSION_DENIED (err u207))

;; Institution Status Constants
(define-constant STATUS_PENDING u0)
(define-constant STATUS_VERIFIED u1)
(define-constant STATUS_SUSPENDED u2)
(define-constant STATUS_REVOKED u3)

;; Institution Type Constants
(define-constant TYPE_UNIVERSITY u1)
(define-constant TYPE_COLLEGE u2)
(define-constant TYPE_CERTIFICATION_BODY u3)
(define-constant TYPE_TRAINING_CENTER u4)
(define-constant TYPE_GOVERNMENT_AGENCY u5)

;; Permission Level Constants
(define-constant PERMISSION_BASIC u1)
(define-constant PERMISSION_STANDARD u2)
(define-constant PERMISSION_PREMIUM u3)
(define-constant PERMISSION_ADMIN u4)

;; Reputation Thresholds
(define-constant MIN_REPUTATION_SCORE u70)
(define-constant MAX_REPUTATION_SCORE u100)

;; Data Variables
(define-data-var total-institutions uint u0)
(define-data-var verified-institutions uint u0)
(define-data-var contract-admin principal tx-sender)
(define-data-var next-institution-id uint u1)

;; Institution Registry
(define-map institutions
  { institution-id: uint }
  {
    admin: principal,
    name: (string-ascii 128),
    description: (string-ascii 512),
    institution-type: uint,
    country: (string-ascii 64),
    website: (optional (string-ascii 256)),
    contact-email: (string-ascii 128),
    accreditation-info: (string-ascii 256),
    status: uint,
    permission-level: uint,
    reputation-score: uint,
    certificates-issued: uint,
    verification-date: (optional uint),
    verified-by: (optional principal),
    registration-date: uint,
    last-activity: uint
  }
)

;; Institution Administrators (multiple admins per institution)
(define-map institution-admins
  { institution-id: uint, admin: principal }
  {
    role: (string-ascii 64),
    permissions: uint,
    added-date: uint,
    added-by: principal,
    is-active: bool
  }
)

;; Institution Statistics
(define-map institution-stats
  { institution-id: uint }
  {
    total-certificates: uint,
    active-certificates: uint,
    revoked-certificates: uint,
    total-verifications: uint,
    last-issuance: uint,
    average-verification-time: uint
  }
)

;; Institution Verification Records
(define-map verification-records
  { institution-id: uint }
  {
    verifier: principal,
    verification-documents: (string-ascii 512),
    verification-notes: (string-ascii 256),
    verification-date: uint,
    next-review-date: uint
  }
)

;; Institution Reputation History
(define-map reputation-history
  { institution-id: uint, record-id: uint }
  {
    previous-score: uint,
    new-score: uint,
    change-reason: (string-ascii 256),
    changed-by: principal,
    change-date: uint
  }
)

;; Track reputation record counters
(define-map institution-counters
  { institution-id: uint }
  {
    next-reputation-record: uint,
    next-admin-id: uint
  }
)

;; Private Functions

;; Validate institution parameters
(define-private (validate-institution-params 
  (name (string-ascii 128))
  (description (string-ascii 512))
  (inst-type uint)
  (country (string-ascii 64))
  (email (string-ascii 128)))
  (and
    (> (len name) u0)
    (> (len description) u0)
    (and (>= inst-type TYPE_UNIVERSITY) (<= inst-type TYPE_GOVERNMENT_AGENCY))
    (> (len country) u0)
    (> (len email) u0)
  )
)

;; Initialize institution counters
(define-private (init-institution-counters (institution-id uint))
  (map-set institution-counters
    { institution-id: institution-id }
    {
      next-reputation-record: u1,
      next-admin-id: u1
    }
  )
)

;; Calculate reputation score based on performance
(define-private (calculate-reputation-score 
  (certificates-issued uint)
  (revoked-certificates uint)
  (total-verifications uint))
  (let (
    (base-score u80)
    (revocation-penalty (if (> revoked-certificates u0) 
                          (* (/ (* revoked-certificates u100) (+ certificates-issued u1)) u20) 
                          u0))
    (verification-bonus (if (> total-verifications u10) u10 (/ total-verifications u1)))
  )
    (let ((calculated-score (+ base-score verification-bonus)))
      (if (> revocation-penalty calculated-score)
        u0
        (- calculated-score revocation-penalty)
      )
    )
  )
)

;; Public Functions

;; Register a new institution
(define-public (register-institution
  (name (string-ascii 128))
  (description (string-ascii 512))
  (institution-type uint)
  (country (string-ascii 64))
  (website (optional (string-ascii 256)))
  (contact-email (string-ascii 128))
  (accreditation-info (string-ascii 256)))
  (let (
    (institution-id (var-get next-institution-id))
    (admin tx-sender)
  )
    (asserts! (validate-institution-params name description institution-type country contact-email) ERR_INVALID_PARAMETERS)
    (asserts! (> (len accreditation-info) u0) ERR_INVALID_PARAMETERS)
    
    ;; Create institution record
    (map-set institutions
      { institution-id: institution-id }
      {
        admin: admin,
        name: name,
        description: description,
        institution-type: institution-type,
        country: country,
        website: website,
        contact-email: contact-email,
        accreditation-info: accreditation-info,
        status: STATUS_PENDING,
        permission-level: PERMISSION_BASIC,
        reputation-score: u80, ;; Default starting reputation
        certificates-issued: u0,
        verification-date: none,
        verified-by: none,
        registration-date: stacks-block-height,
        last-activity: stacks-block-height
      }
    )
    
    ;; Initialize institution statistics
    (map-set institution-stats
      { institution-id: institution-id }
      {
        total-certificates: u0,
        active-certificates: u0,
        revoked-certificates: u0,
        total-verifications: u0,
        last-issuance: u0,
        average-verification-time: u0
      }
    )
    
    ;; Add primary admin
    (map-set institution-admins
      { institution-id: institution-id, admin: admin }
      {
        role: "Primary Administrator",
        permissions: PERMISSION_ADMIN,
        added-date: stacks-block-height,
        added-by: admin,
        is-active: true
      }
    )
    
    ;; Initialize counters
    (init-institution-counters institution-id)
    
    ;; Update contract state
    (var-set next-institution-id (+ institution-id u1))
    (var-set total-institutions (+ (var-get total-institutions) u1))
    
    (ok institution-id)
  )
)

;; Verify an institution (admin only)
(define-public (verify-institution
  (institution-id uint)
  (verification-documents (string-ascii 512))
  (verification-notes (string-ascii 256))
  (permission-level uint))
  (let (
    (institution (unwrap! (map-get? institutions { institution-id: institution-id }) ERR_INSTITUTION_NOT_FOUND))
  )
    (asserts! (is-eq tx-sender (var-get contract-admin)) ERR_UNAUTHORIZED)
    (asserts! (is-eq (get status institution) STATUS_PENDING) ERR_INVALID_PARAMETERS)
    (asserts! (and (>= permission-level PERMISSION_BASIC) (<= permission-level PERMISSION_ADMIN)) ERR_INVALID_PERMISSION)
    
    ;; Update institution status
    (map-set institutions
      { institution-id: institution-id }
      (merge institution {
        status: STATUS_VERIFIED,
        permission-level: permission-level,
        verification-date: (some stacks-block-height),
        verified-by: (some tx-sender)
      })
    )
    
    ;; Record verification details
    (map-set verification-records
      { institution-id: institution-id }
      {
        verifier: tx-sender,
        verification-documents: verification-documents,
        verification-notes: verification-notes,
        verification-date: stacks-block-height,
        next-review-date: (+ stacks-block-height u52560) ;; ~1 year
      }
    )
    
    ;; Update verified institutions count
    (var-set verified-institutions (+ (var-get verified-institutions) u1))
    
    (ok true)
  )
)

;; Update institution reputation
(define-public (update-reputation
  (institution-id uint)
  (new-score uint)
  (change-reason (string-ascii 256)))
  (let (
    (institution (unwrap! (map-get? institutions { institution-id: institution-id }) ERR_INSTITUTION_NOT_FOUND))
    (counters (unwrap! (map-get? institution-counters { institution-id: institution-id }) ERR_INSTITUTION_NOT_FOUND))
    (current-score (get reputation-score institution))
    (record-id (get next-reputation-record counters))
  )
    (asserts! (is-eq tx-sender (var-get contract-admin)) ERR_UNAUTHORIZED)
    (asserts! (<= new-score MAX_REPUTATION_SCORE) ERR_INVALID_PARAMETERS)
    (asserts! (> (len change-reason) u0) ERR_INVALID_PARAMETERS)
    
    ;; Record reputation change
    (map-set reputation-history
      { institution-id: institution-id, record-id: record-id }
      {
        previous-score: current-score,
        new-score: new-score,
        change-reason: change-reason,
        changed-by: tx-sender,
        change-date: stacks-block-height
      }
    )
    
    ;; Update institution reputation
    (map-set institutions
      { institution-id: institution-id }
      (merge institution {
        reputation-score: new-score
      })
    )
    
    ;; Update counters
    (map-set institution-counters
      { institution-id: institution-id }
      (merge counters {
        next-reputation-record: (+ record-id u1)
      })
    )
    
    (ok true)
  )
)

;; Add institution administrator
(define-public (add-institution-admin
  (institution-id uint)
  (new-admin principal)
  (role (string-ascii 64))
  (permissions uint))
  (let (
    (institution (unwrap! (map-get? institutions { institution-id: institution-id }) ERR_INSTITUTION_NOT_FOUND))
    (existing-admin (map-get? institution-admins { institution-id: institution-id, admin: tx-sender }))
  )
    (asserts! (is-some existing-admin) ERR_UNAUTHORIZED)
    (asserts! (>= (get permissions (unwrap-panic existing-admin)) PERMISSION_STANDARD) ERR_PERMISSION_DENIED)
    (asserts! (and (>= permissions PERMISSION_BASIC) (<= permissions PERMISSION_PREMIUM)) ERR_INVALID_PERMISSION)
    (asserts! (> (len role) u0) ERR_INVALID_PARAMETERS)
    
    ;; Add new admin
    (map-set institution-admins
      { institution-id: institution-id, admin: new-admin }
      {
        role: role,
        permissions: permissions,
        added-date: stacks-block-height,
        added-by: tx-sender,
        is-active: true
      }
    )
    
    (ok true)
  )
)

;; Update institution statistics (called by certificate registry)
(define-public (update-institution-stats
  (institution-id uint)
  (certificates-issued uint)
  (active-certificates uint)
  (revoked-certificates uint)
  (total-verifications uint))
  (let (
    (institution (unwrap! (map-get? institutions { institution-id: institution-id }) ERR_INSTITUTION_NOT_FOUND))
  )
    ;; Update statistics
    (map-set institution-stats
      { institution-id: institution-id }
      {
        total-certificates: certificates-issued,
        active-certificates: active-certificates,
        revoked-certificates: revoked-certificates,
        total-verifications: total-verifications,
        last-issuance: stacks-block-height,
        average-verification-time: u0 ;; Could be calculated based on verification history
      }
    )
    
    ;; Auto-update reputation based on performance
    (let (
      (new-reputation (calculate-reputation-score certificates-issued revoked-certificates total-verifications))
    )
      (map-set institutions
        { institution-id: institution-id }
        (merge institution {
          reputation-score: new-reputation,
          certificates-issued: certificates-issued,
          last-activity: stacks-block-height
        })
      )
    )
    
    (ok true)
  )
)

;; Suspend institution (admin only)
(define-public (suspend-institution
  (institution-id uint)
  (suspension-reason (string-ascii 256)))
  (let (
    (institution (unwrap! (map-get? institutions { institution-id: institution-id }) ERR_INSTITUTION_NOT_FOUND))
  )
    (asserts! (is-eq tx-sender (var-get contract-admin)) ERR_UNAUTHORIZED)
    (asserts! (is-eq (get status institution) STATUS_VERIFIED) ERR_INVALID_PARAMETERS)
    (asserts! (> (len suspension-reason) u0) ERR_INVALID_PARAMETERS)
    
    ;; Update status to suspended
    (map-set institutions
      { institution-id: institution-id }
      (merge institution {
        status: STATUS_SUSPENDED
      })
    )
    
    (ok true)
  )
)

;; Read-only functions

;; Get institution details
(define-read-only (get-institution (institution-id uint))
  (map-get? institutions { institution-id: institution-id })
)

;; Get institution statistics
(define-read-only (get-institution-stats (institution-id uint))
  (map-get? institution-stats { institution-id: institution-id })
)

;; Get institution admin info
(define-read-only (get-institution-admin (institution-id uint) (admin principal))
  (map-get? institution-admins { institution-id: institution-id, admin: admin })
)

;; Get verification record
(define-read-only (get-verification-record (institution-id uint))
  (map-get? verification-records { institution-id: institution-id })
)

;; Get reputation history
(define-read-only (get-reputation-history (institution-id uint) (record-id uint))
  (map-get? reputation-history { institution-id: institution-id, record-id: record-id })
)

;; Check if institution is verified and in good standing
(define-read-only (is-institution-verified (institution-id uint))
  (match (map-get? institutions { institution-id: institution-id })
    institution
    (and
      (is-eq (get status institution) STATUS_VERIFIED)
      (>= (get reputation-score institution) MIN_REPUTATION_SCORE)
    )
    false
  )
)

;; Check admin permissions
(define-read-only (has-permission (institution-id uint) (admin principal) (required-permission uint))
  (match (map-get? institution-admins { institution-id: institution-id, admin: admin })
    admin-info
    (and
      (get is-active admin-info)
      (>= (get permissions admin-info) required-permission)
    )
    false
  )
)

;; Get contract statistics
(define-read-only (get-contract-stats)
  {
    total-institutions: (var-get total-institutions),
    verified-institutions: (var-get verified-institutions),
    next-institution-id: (var-get next-institution-id),
    contract-admin: (var-get contract-admin)
  }
)
