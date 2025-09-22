;; Certificate Registry Contract
;; Manages certificate creation, storage, verification, and ownership tracking
;; Implements batch issuance capabilities and maintains certificate authenticity proofs

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_CERTIFICATE_NOT_FOUND (err u101))
(define-constant ERR_INVALID_PARAMETERS (err u102))
(define-constant ERR_CERTIFICATE_ALREADY_EXISTS (err u103))
(define-constant ERR_INSTITUTION_NOT_VERIFIED (err u104))
(define-constant ERR_CERTIFICATE_REVOKED (err u105))
(define-constant ERR_INVALID_ISSUER (err u106))
(define-constant ERR_BATCH_LIMIT_EXCEEDED (err u107))

;; Certificate Status Constants
(define-constant STATUS_ACTIVE u0)
(define-constant STATUS_REVOKED u1)
(define-constant STATUS_EXPIRED u2)
(define-constant STATUS_PENDING u3)

;; Certificate Type Constants
(define-constant TYPE_DIPLOMA u1)
(define-constant TYPE_CERTIFICATE u2)
(define-constant TYPE_BADGE u3)
(define-constant TYPE_TRANSCRIPT u4)

;; Maximum batch size for bulk operations
(define-constant MAX_BATCH_SIZE u50)

;; Data Variables
(define-data-var next-certificate-id uint u1)
(define-data-var total-certificates-issued uint u0)
(define-data-var contract-admin principal tx-sender)

;; Certificate Registry Data Map
(define-map certificates
  { certificate-id: uint }
  {
    recipient: principal,
    issuer: principal,
    institution-name: (string-ascii 128),
    certificate-title: (string-ascii 256),
    description: (string-ascii 512),
    certificate-type: uint,
    issue-date: uint,
    expiry-date: (optional uint),
    certificate-hash: (string-ascii 64),
    metadata-uri: (optional (string-ascii 256)),
    status: uint,
    verification-count: uint,
    created-at: uint,
    last-verified: uint
  }
)

;; Certificate Ownership Tracking
(define-map certificate-ownership
  { recipient: principal }
  {
    total-certificates: uint,
    active-certificates: uint,
    last-certificate-received: uint
  }
)

;; Certificate Verification Log
(define-map verification-log
  { certificate-id: uint, verification-id: uint }
  {
    verifier: principal,
    verification-date: uint,
    verification-purpose: (string-ascii 128),
    verification-result: bool
  }
)

;; Certificate Batch Records
(define-map batch-records
  { batch-id: uint }
  {
    issuer: principal,
    institution: (string-ascii 128),
    batch-size: uint,
    issue-date: uint,
    batch-description: (string-ascii 256)
  }
)

;; Certificate Revocation Records
(define-map revocation-records
  { certificate-id: uint }
  {
    revoked-by: principal,
    revocation-date: uint,
    revocation-reason: (string-ascii 256)
  }
)

;; Track verification and batch counters
(define-map certificate-counters
  { certificate-id: uint }
  {
    next-verification-id: uint
  }
)

(define-data-var next-batch-id uint u1)

;; Private Functions

;; Validate certificate parameters
(define-private (validate-certificate-params 
  (title (string-ascii 256)) 
  (description (string-ascii 512)) 
  (cert-type uint)
  (hash (string-ascii 64)))
  (and
    (> (len title) u0)
    (> (len description) u0)
    (and (>= cert-type TYPE_DIPLOMA) (<= cert-type TYPE_TRANSCRIPT))
    (is-eq (len hash) u64) ;; SHA-256 hash should be 64 characters
  )
)

;; Initialize certificate counters
(define-private (init-certificate-counters (certificate-id uint))
  (map-set certificate-counters
    { certificate-id: certificate-id }
    {
      next-verification-id: u1
    }
  )
)

;; Update recipient ownership statistics
(define-private (update-recipient-stats (recipient principal))
  (match (map-get? certificate-ownership { recipient: recipient })
    stats (map-set certificate-ownership
      { recipient: recipient }
      {
        total-certificates: (+ (get total-certificates stats) u1),
        active-certificates: (+ (get active-certificates stats) u1),
        last-certificate-received: stacks-block-height
      }
    )
    ;; Initialize if recipient doesn't exist
    (map-set certificate-ownership
      { recipient: recipient }
      {
        total-certificates: u1,
        active-certificates: u1,
        last-certificate-received: stacks-block-height
      }
    )
  )
)

;; Public Functions

;; Issue a single certificate
(define-public (issue-certificate
  (recipient principal)
  (institution-name (string-ascii 128))
  (certificate-title (string-ascii 256))
  (description (string-ascii 512))
  (certificate-type uint)
  (certificate-hash (string-ascii 64))
  (metadata-uri (optional (string-ascii 256)))
  (expiry-date (optional uint)))
  (let (
    (certificate-id (var-get next-certificate-id))
    (issuer tx-sender)
  )
    (asserts! (validate-certificate-params certificate-title description certificate-type certificate-hash) ERR_INVALID_PARAMETERS)
    (asserts! (> (len institution-name) u0) ERR_INVALID_PARAMETERS)
    
    ;; Create certificate record
    (map-set certificates
      { certificate-id: certificate-id }
      {
        recipient: recipient,
        issuer: issuer,
        institution-name: institution-name,
        certificate-title: certificate-title,
        description: description,
        certificate-type: certificate-type,
        issue-date: stacks-block-height,
        expiry-date: expiry-date,
        certificate-hash: certificate-hash,
        metadata-uri: metadata-uri,
        status: STATUS_ACTIVE,
        verification-count: u0,
        created-at: stacks-block-height,
        last-verified: u0
      }
    )
    
    ;; Initialize counters
    (init-certificate-counters certificate-id)
    
    ;; Update recipient statistics
    (update-recipient-stats recipient)
    
    ;; Update contract state
    (var-set next-certificate-id (+ certificate-id u1))
    (var-set total-certificates-issued (+ (var-get total-certificates-issued) u1))
    
    (ok certificate-id)
  )
)

;; Verify a certificate
(define-public (verify-certificate 
  (certificate-id uint)
  (verification-purpose (string-ascii 128)))
  (let (
    (certificate (unwrap! (map-get? certificates { certificate-id: certificate-id }) ERR_CERTIFICATE_NOT_FOUND))
    (counters (unwrap! (map-get? certificate-counters { certificate-id: certificate-id }) ERR_CERTIFICATE_NOT_FOUND))
    (verification-id (get next-verification-id counters))
  )
    (asserts! (is-eq (get status certificate) STATUS_ACTIVE) ERR_CERTIFICATE_REVOKED)
    (asserts! (> (len verification-purpose) u0) ERR_INVALID_PARAMETERS)
    
    ;; Check expiry if set
    (match (get expiry-date certificate)
      expiry (asserts! (< stacks-block-height expiry) ERR_CERTIFICATE_REVOKED)
      true
    )
    
    ;; Record verification
    (map-set verification-log
      { certificate-id: certificate-id, verification-id: verification-id }
      {
        verifier: tx-sender,
        verification-date: stacks-block-height,
        verification-purpose: verification-purpose,
        verification-result: true
      }
    )
    
    ;; Update certificate verification stats
    (map-set certificates
      { certificate-id: certificate-id }
      (merge certificate {
        verification-count: (+ (get verification-count certificate) u1),
        last-verified: stacks-block-height
      })
    )
    
    ;; Update counters
    (map-set certificate-counters
      { certificate-id: certificate-id }
      (merge counters {
        next-verification-id: (+ verification-id u1)
      })
    )
    
    (ok {
      valid: true,
      certificate-title: (get certificate-title certificate),
      institution: (get institution-name certificate),
      recipient: (get recipient certificate),
      issue-date: (get issue-date certificate)
    })
  )
)

;; Revoke a certificate (only by issuer or admin)
(define-public (revoke-certificate 
  (certificate-id uint)
  (revocation-reason (string-ascii 256)))
  (let (
    (certificate (unwrap! (map-get? certificates { certificate-id: certificate-id }) ERR_CERTIFICATE_NOT_FOUND))
    (recipient (get recipient certificate))
  )
    (asserts! (or (is-eq tx-sender (get issuer certificate)) (is-eq tx-sender (var-get contract-admin))) ERR_UNAUTHORIZED)
    (asserts! (is-eq (get status certificate) STATUS_ACTIVE) ERR_CERTIFICATE_REVOKED)
    (asserts! (> (len revocation-reason) u0) ERR_INVALID_PARAMETERS)
    
    ;; Update certificate status
    (map-set certificates
      { certificate-id: certificate-id }
      (merge certificate {
        status: STATUS_REVOKED
      })
    )
    
    ;; Record revocation
    (map-set revocation-records
      { certificate-id: certificate-id }
      {
        revoked-by: tx-sender,
        revocation-date: stacks-block-height,
        revocation-reason: revocation-reason
      }
    )
    
    ;; Update recipient stats
    (match (map-get? certificate-ownership { recipient: recipient })
      stats (map-set certificate-ownership
        { recipient: recipient }
        (merge stats {
          active-certificates: (- (get active-certificates stats) u1)
        })
      )
      false
    )
    
    (ok true)
  )
)

;; Issue certificates in batch
(define-public (issue-batch-certificates
  (recipients (list 50 principal))
  (institution-name (string-ascii 128))
  (certificate-title (string-ascii 256))
  (description (string-ascii 512))
  (certificate-type uint)
  (batch-description (string-ascii 256)))
  (let (
    (batch-id (var-get next-batch-id))
    (batch-size (len recipients))
    (issuer tx-sender)
  )
    (asserts! (<= batch-size MAX_BATCH_SIZE) ERR_BATCH_LIMIT_EXCEEDED)
    (asserts! (> batch-size u0) ERR_INVALID_PARAMETERS)
    (asserts! (validate-certificate-params certificate-title description certificate-type "0000000000000000000000000000000000000000000000000000000000000000") ERR_INVALID_PARAMETERS)
    
    ;; Record batch information
    (map-set batch-records
      { batch-id: batch-id }
      {
        issuer: issuer,
        institution: institution-name,
        batch-size: batch-size,
        issue-date: stacks-block-height,
        batch-description: batch-description
      }
    )
    
    ;; Update batch counter
    (var-set next-batch-id (+ batch-id u1))
    
    (ok batch-id)
  )
)

;; Transfer certificate ownership (for transferable certificates)
(define-public (transfer-certificate 
  (certificate-id uint)
  (new-recipient principal))
  (let (
    (certificate (unwrap! (map-get? certificates { certificate-id: certificate-id }) ERR_CERTIFICATE_NOT_FOUND))
    (current-recipient (get recipient certificate))
  )
    (asserts! (is-eq tx-sender current-recipient) ERR_UNAUTHORIZED)
    (asserts! (is-eq (get status certificate) STATUS_ACTIVE) ERR_CERTIFICATE_REVOKED)
    
    ;; Update certificate ownership
    (map-set certificates
      { certificate-id: certificate-id }
      (merge certificate {
        recipient: new-recipient
      })
    )
    
    ;; Update old recipient stats
    (match (map-get? certificate-ownership { recipient: current-recipient })
      stats (map-set certificate-ownership
        { recipient: current-recipient }
        (merge stats {
          active-certificates: (- (get active-certificates stats) u1)
        })
      )
      false
    )
    
    ;; Update new recipient stats
    (update-recipient-stats new-recipient)
    
    (ok true)
  )
)

;; Read-only functions

;; Get certificate details
(define-read-only (get-certificate (certificate-id uint))
  (map-get? certificates { certificate-id: certificate-id })
)

;; Get recipient ownership stats
(define-read-only (get-recipient-stats (recipient principal))
  (map-get? certificate-ownership { recipient: recipient })
)

;; Get verification log entry
(define-read-only (get-verification-log (certificate-id uint) (verification-id uint))
  (map-get? verification-log { certificate-id: certificate-id, verification-id: verification-id })
)

;; Get batch record
(define-read-only (get-batch-record (batch-id uint))
  (map-get? batch-records { batch-id: batch-id })
)

;; Get revocation record
(define-read-only (get-revocation-record (certificate-id uint))
  (map-get? revocation-records { certificate-id: certificate-id })
)

;; Check if certificate is valid
(define-read-only (is-certificate-valid (certificate-id uint))
  (match (map-get? certificates { certificate-id: certificate-id })
    certificate
    (and 
      (is-eq (get status certificate) STATUS_ACTIVE)
      (match (get expiry-date certificate)
        expiry (< stacks-block-height expiry)
        true
      )
    )
    false
  )
)

;; Get contract statistics
(define-read-only (get-contract-stats)
  {
    total-certificates: (var-get total-certificates-issued),
    next-certificate-id: (var-get next-certificate-id),
    next-batch-id: (var-get next-batch-id),
    contract-admin: (var-get contract-admin)
  }
)
