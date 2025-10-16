;; HeritageNet Verification System Contract
;; Handles authenticity verification, curator management, and evidence submission

;; =============================================================================
;; CONSTANTS
;; =============================================================================

(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u200))
(define-constant ERR-CURATOR-NOT-FOUND (err u201))
(define-constant ERR-ALREADY-CURATOR (err u202))
(define-constant ERR-VERIFICATION-NOT-FOUND (err u203))
(define-constant ERR-INVALID-STATUS (err u204))
(define-constant ERR-INSUFFICIENT-CREDENTIALS (err u205))
(define-constant ERR-INVALID-EVIDENCE (err u206))
(define-constant ERR-VERIFICATION-CLOSED (err u207))
(define-constant ERR-DUPLICATE-VERIFICATION (err u208))
(define-constant ERR-INVALID-INSTITUTION (err u209))
(define-constant ERR-CONSENSUS-NOT-REACHED (err u210))
(define-constant ERR-INVALID-CHALLENGE (err u211))
(define-constant ERR-CHALLENGE-EXPIRED (err u212))

;; Verification status levels
(define-constant STATUS-PENDING u1)
(define-constant STATUS-UNDER-REVIEW u2)
(define-constant STATUS-VERIFIED u3)
(define-constant STATUS-EXPERT-CERTIFIED u4)
(define-constant STATUS-DISPUTED u5)
(define-constant STATUS-REJECTED u6)

;; Curator levels
(define-constant CURATOR-LEVEL-BASIC u1)
(define-constant CURATOR-LEVEL-EXPERT u2)
(define-constant CURATOR-LEVEL-MASTER u3)
(define-constant CURATOR-LEVEL-INSTITUTION u4)

;; Evidence types
(define-constant EVIDENCE-PHOTOGRAPHIC u1)
(define-constant EVIDENCE-DOCUMENTARY u2)
(define-constant EVIDENCE-SCIENTIFIC u3)
(define-constant EVIDENCE-COMPARATIVE u4)
(define-constant EVIDENCE-PROVENANCE u5)

;; Challenge types
(define-constant CHALLENGE-AUTHENTICITY u1)
(define-constant CHALLENGE-ATTRIBUTION u2)
(define-constant CHALLENGE-DATING u3)
(define-constant CHALLENGE-PROVENANCE u4)

(define-constant MIN-VERIFICATION-PERIOD u1440)  ;; ~1 day in blocks
(define-constant MAX-VERIFICATION-PERIOD u20160) ;; ~2 weeks in blocks
(define-constant CHALLENGE-PERIOD u10080)        ;; ~1 week in blocks
(define-constant MIN-CONSENSUS-VOTES u3)
(define-constant MAX-EVIDENCE-ITEMS u20)

;; =============================================================================
;; DATA MAPS AND VARIABLES
;; =============================================================================

;; Contract state
(define-data-var system-initialized bool false)
(define-data-var next-verification-id uint u1)
(define-data-var next-challenge-id uint u1)
(define-data-var total-curators uint u0)
(define-data-var total-verifications uint u0)

;; Curator registry
(define-map curators
    { curator: principal }
    {
        name: (string-ascii 100),
        institution: (string-ascii 100),
        specialization: (list 5 (string-ascii 50)),
        credentials: (string-ascii 500),
        level: uint,
        reputation-score: uint,
        verifications-completed: uint,
        challenges-won: uint,
        challenges-lost: uint,
        verified: bool,
        active: bool,
        joined-at: uint,
        last-activity: uint
    }
)

;; Institution registry
(define-map institutions
    { institution-id: uint }
    {
        name: (string-ascii 100),
        type: (string-ascii 50), ;; Museum, University, Archive, etc.
        location: (string-ascii 100),
        website: (string-ascii 200),
        verified: bool,
        authorized-curators: (list 20 principal),
        registered-at: uint,
        registered-by: principal
    }
)

;; Verification requests
(define-map verification-requests
    { verification-id: uint }
    {
        item-id: uint,
        requester: principal,
        assigned-curators: (list 5 principal),
        verification-type: uint,
        priority-level: uint,
        status: uint,
        created-at: uint,
        deadline: uint,
        completion-date: (optional uint),
        final-decision: (optional bool),
        consensus-required: uint
    }
)

;; Curator verification responses
(define-map curator-verifications
    { verification-id: uint, curator: principal }
    {
        decision: bool,
        confidence-level: uint, ;; 1-100
        reasoning: (string-ascii 500),
        evidence-refs: (list 10 uint),
        submitted-at: uint,
        time-spent: uint ;; minutes
    }
)

;; Evidence submissions
(define-map evidence-records
    { evidence-id: uint }
    {
        verification-id: uint,
        submitter: principal,
        evidence-type: uint,
        title: (string-ascii 100),
        description: (string-ascii 500),
        external-link: (string-ascii 200),
        metadata: (string-ascii 300),
        credibility-score: uint,
        submitted-at: uint,
        reviewed: bool
    }
)

;; Challenge system
(define-map verification-challenges
    { challenge-id: uint }
    {
        verification-id: uint,
        challenger: principal,
        challenge-type: uint,
        reasoning: (string-ascii 500),
        supporting-evidence: (list 5 uint),
        status: uint,
        resolution: (optional bool),
        reviewed-by: (list 3 principal),
        created-at: uint,
        deadline: uint
    }
)

;; Curator specialization index
(define-map specialization-index
    { specialization: (string-ascii 50) }
    { curators: (list 50 principal) }
)

;; Verification statistics
(define-map verification-stats
    { period: uint } ;; Block height period
    {
        total-submissions: uint,
        verified-items: uint,
        rejected-items: uint,
        average-processing-time: uint,
        active-curators: uint
    }
)

;; Curator workload tracking
(define-map curator-workload
    { curator: principal }
    {
        active-verifications: (list 10 uint),
        completed-this-period: uint,
        average-completion-time: uint,
        current-workload-score: uint
    }
)

;; Quality assurance tracking
(define-map qa-reviews
    { verification-id: uint }
    {
        reviewer: principal,
        quality-score: uint,
        feedback: (string-ascii 300),
        reviewed-at: uint,
        improvements-suggested: (list 5 (string-ascii 100))
    }
)

;; =============================================================================
;; PRIVATE FUNCTIONS
;; =============================================================================

;; Check if principal is a verified curator
(define-private (is-verified-curator (curator principal))
    (match (map-get? curators { curator: curator })
        curator-data (and (get verified curator-data) (get active curator-data))
        false
    )
)

;; Check if curator has required level
(define-private (has-curator-level (curator principal) (required-level uint))
    (match (map-get? curators { curator: curator })
        curator-data (and 
            (is-verified-curator curator)
            (>= (get level curator-data) required-level)
        )
        false
    )
)

;; Validate verification status
(define-private (is-valid-status (status uint))
    (and (>= status u1) (<= status u6))
)

;; Validate evidence type
(define-private (is-valid-evidence-type (evidence-type uint))
    (and (>= evidence-type u1) (<= evidence-type u5))
)

;; Calculate curator workload score
(define-private (calculate-workload-score (active-count uint) (avg-time uint))
    (+ (* active-count u10) (/ avg-time u60))
)

;; Find optimal curator for assignment
(define-private (find-available-curator (specialization (string-ascii 50)))
    (match (map-get? specialization-index { specialization: specialization })
        specialist-list
            ;; Return first available curator (simplified logic)
            (get-first-available (get curators specialist-list))
        none
    )
)

;; Get first available curator from list
(define-private (get-first-available (curator-list (list 50 principal)))
    (fold check-curator-availability curator-list none)
)

;; Check individual curator availability
(define-private (check-curator-availability (curator principal) (current-best (optional principal)))
    (if (is-some current-best)
        current-best
        (if (and (is-verified-curator curator) (< (get-curator-workload curator) u50))
            (some curator)
            none
        )
    )
)

;; Get curator's current workload
(define-private (get-curator-workload (curator principal))
    (match (map-get? curator-workload { curator: curator })
        workload-data (get current-workload-score workload-data)
        u0
    )
)

;; =============================================================================
;; READ-ONLY FUNCTIONS
;; =============================================================================

;; Get system status
(define-read-only (get-system-status)
    {
        initialized: (var-get system-initialized),
        total-curators: (var-get total-curators),
        total-verifications: (var-get total-verifications),
        next-verification-id: (var-get next-verification-id)
    }
)

;; Get curator information
(define-read-only (get-curator-info (curator principal))
    (map-get? curators { curator: curator })
)

;; Get verification request details
(define-read-only (get-verification-request (verification-id uint))
    (map-get? verification-requests { verification-id: verification-id })
)

;; Get curator's verification response
(define-read-only (get-curator-verification (verification-id uint) (curator principal))
    (map-get? curator-verifications { verification-id: verification-id, curator: curator })
)

;; Get evidence record
(define-read-only (get-evidence-record (evidence-id uint))
    (map-get? evidence-records { evidence-id: evidence-id })
)

;; Get verification challenge
(define-read-only (get-verification-challenge (challenge-id uint))
    (map-get? verification-challenges { challenge-id: challenge-id })
)

;; Get institution information
(define-read-only (get-institution-info (institution-id uint))
    (map-get? institutions { institution-id: institution-id })
)

;; Check if curator is verified
(define-read-only (is-curator-verified (curator principal))
    (is-verified-curator curator)
)

;; Get curators by specialization
(define-read-only (get-curators-by-specialization (specialization (string-ascii 50)))
    (map-get? specialization-index { specialization: specialization })
)

;; =============================================================================
;; PUBLIC FUNCTIONS
;; =============================================================================

;; Initialize the verification system
(define-public (initialize-system)
    (begin
        (asserts! (not (var-get system-initialized)) ERR-NOT-AUTHORIZED)
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
        
        ;; Register system administrator as master curator
        (map-set curators
            { curator: tx-sender }
            {
                name: "System Administrator",
                institution: "HeritageNet",
                specialization: (list "Administration" "Quality Assurance"),
                credentials: "System Administrator with full verification authority",
                level: CURATOR-LEVEL-MASTER,
                reputation-score: u1000,
                verifications-completed: u0,
                challenges-won: u0,
                challenges-lost: u0,
                verified: true,
                active: true,
                joined-at: stacks-block-height,
                last-activity: stacks-block-height
            }
        )
        
        (var-set total-curators u1)
        (var-set system-initialized true)
        (ok true)
    )
)

;; Register as a curator
(define-public (register-curator
    (name (string-ascii 100))
    (institution (string-ascii 100))
    (specialization (list 5 (string-ascii 50)))
    (credentials (string-ascii 500))
)
    (begin
        (asserts! (var-get system-initialized) ERR-NOT-AUTHORIZED)
        (asserts! (is-none (map-get? curators { curator: tx-sender })) ERR-ALREADY-CURATOR)
        (asserts! (> (len name) u0) ERR-INSUFFICIENT-CREDENTIALS)
        (asserts! (> (len credentials) u50) ERR-INSUFFICIENT-CREDENTIALS)
        
        ;; Create curator profile
        (map-set curators
            { curator: tx-sender }
            {
                name: name,
                institution: institution,
                specialization: specialization,
                credentials: credentials,
                level: CURATOR-LEVEL-BASIC,
                reputation-score: u100,
                verifications-completed: u0,
                challenges-won: u0,
                challenges-lost: u0,
                verified: false, ;; Requires admin approval
                active: true,
                joined-at: stacks-block-height,
                last-activity: stacks-block-height
            }
        )
        
        ;; Add to specialization indices
        (map add-to-specialization-index specialization)
        
        (var-set total-curators (+ (var-get total-curators) u1))
        (ok true)
    )
)

;; Add curator to specialization index
(define-private (add-to-specialization-index (spec (string-ascii 50)))
    (let ((current-curators (default-to (list) (get curators (map-get? specialization-index { specialization: spec })))))
        (map-set specialization-index
            { specialization: spec }
            { curators: (unwrap! (as-max-len? (append current-curators tx-sender) u50) (ok true)) }
        )
        (ok true)
    )
)

;; Verify/approve a curator (admin only)
(define-public (verify-curator (curator principal) (approved bool) (new-level uint))
    (begin
        (asserts! (has-curator-level tx-sender CURATOR-LEVEL-MASTER) ERR-NOT-AUTHORIZED)
        (asserts! (is-some (map-get? curators { curator: curator })) ERR-CURATOR-NOT-FOUND)
        (asserts! (and (>= new-level u1) (<= new-level u4)) ERR-INVALID-STATUS)
        
        (match (map-get? curators { curator: curator })
            curator-data
                (begin
                    (map-set curators
                        { curator: curator }
                        (merge curator-data {
                            verified: approved,
                            level: new-level,
                            last-activity: stacks-block-height
                        })
                    )
                    (ok true)
                )
            ERR-CURATOR-NOT-FOUND
        )
    )
)

;; Submit item for verification
(define-public (submit-for-verification 
    (item-id uint)
    (verification-type uint)
    (priority-level uint)
    (preferred-curators (list 5 principal))
)
    (let ((verification-id (var-get next-verification-id)))
        (begin
            (asserts! (var-get system-initialized) ERR-NOT-AUTHORIZED)
            (asserts! (and (>= verification-type u1) (<= verification-type u4)) ERR-INVALID-STATUS)
            (asserts! (and (>= priority-level u1) (<= priority-level u5)) ERR-INVALID-STATUS)
            
            ;; Create verification request
            (map-set verification-requests
                { verification-id: verification-id }
                {
                    item-id: item-id,
                    requester: tx-sender,
                    assigned-curators: preferred-curators,
                    verification-type: verification-type,
                    priority-level: priority-level,
                    status: STATUS-PENDING,
                    created-at: stacks-block-height,
                    deadline: (+ stacks-block-height MIN-VERIFICATION-PERIOD),
                    completion-date: none,
                    final-decision: none,
                    consensus-required: MIN-CONSENSUS-VOTES
                }
            )
            
            (var-set next-verification-id (+ verification-id u1))
            (var-set total-verifications (+ (var-get total-verifications) u1))
            (ok verification-id)
        )
    )
)

;; Submit curator verification decision
(define-public (submit-verification-decision
    (verification-id uint)
    (decision bool)
    (confidence-level uint)
    (reasoning (string-ascii 500))
    (evidence-refs (list 10 uint))
    (time-spent uint)
)
    (begin
        (asserts! (is-verified-curator tx-sender) ERR-NOT-AUTHORIZED)
        (asserts! (is-some (map-get? verification-requests { verification-id: verification-id })) ERR-VERIFICATION-NOT-FOUND)
        (asserts! (and (>= confidence-level u1) (<= confidence-level u100)) ERR-INVALID-STATUS)
        (asserts! (is-none (map-get? curator-verifications { verification-id: verification-id, curator: tx-sender })) ERR-DUPLICATE-VERIFICATION)
        
        ;; Record curator decision
        (map-set curator-verifications
            { verification-id: verification-id, curator: tx-sender }
            {
                decision: decision,
                confidence-level: confidence-level,
                reasoning: reasoning,
                evidence-refs: evidence-refs,
                submitted-at: stacks-block-height,
                time-spent: time-spent
            }
        )
        
        ;; Update curator stats
        (match (map-get? curators { curator: tx-sender })
            curator-data
                (map-set curators
                    { curator: tx-sender }
                    (merge curator-data {
                        verifications-completed: (+ (get verifications-completed curator-data) u1),
                        last-activity: stacks-block-height
                    })
                )
            false
        )
        
        (ok true)
    )
)

;; Submit evidence for verification
(define-public (submit-evidence
    (verification-id uint)
    (evidence-type uint)
    (title (string-ascii 100))
    (description (string-ascii 500))
    (external-link (string-ascii 200))
    (metadata (string-ascii 300))
)
    (let ((evidence-id (var-get next-verification-id))) ;; Reuse counter for simplicity
        (begin
            (asserts! (is-verified-curator tx-sender) ERR-NOT-AUTHORIZED)
            (asserts! (is-some (map-get? verification-requests { verification-id: verification-id })) ERR-VERIFICATION-NOT-FOUND)
            (asserts! (is-valid-evidence-type evidence-type) ERR-INVALID-EVIDENCE)
            
            ;; Create evidence record
            (map-set evidence-records
                { evidence-id: evidence-id }
                {
                    verification-id: verification-id,
                    submitter: tx-sender,
                    evidence-type: evidence-type,
                    title: title,
                    description: description,
                    external-link: external-link,
                    metadata: metadata,
                    credibility-score: u50, ;; Default score
                    submitted-at: stacks-block-height,
                    reviewed: false
                }
            )
            
            (var-set next-verification-id (+ evidence-id u1))
            (ok evidence-id)
        )
    )
)

;; Challenge a verification decision
(define-public (challenge-verification
    (verification-id uint)
    (challenge-type uint)
    (reasoning (string-ascii 500))
    (supporting-evidence (list 5 uint))
)
    (let ((challenge-id (var-get next-challenge-id)))
        (begin
            (asserts! (is-verified-curator tx-sender) ERR-NOT-AUTHORIZED)
            (asserts! (is-some (map-get? verification-requests { verification-id: verification-id })) ERR-VERIFICATION-NOT-FOUND)
            (asserts! (and (>= challenge-type u1) (<= challenge-type u4)) ERR-INVALID-CHALLENGE)
            
            ;; Create challenge record
            (map-set verification-challenges
                { challenge-id: challenge-id }
                {
                    verification-id: verification-id,
                    challenger: tx-sender,
                    challenge-type: challenge-type,
                    reasoning: reasoning,
                    supporting-evidence: supporting-evidence,
                    status: STATUS-PENDING,
                    resolution: none,
                    reviewed-by: (list),
                    created-at: stacks-block-height,
                    deadline: (+ stacks-block-height CHALLENGE-PERIOD)
                }
            )
            
            (var-set next-challenge-id (+ challenge-id u1))
            (ok challenge-id)
        )
    )
)

;; Update curator reputation based on performance
(define-public (update-curator-reputation (curator principal) (score-adjustment int))
    (begin
        (asserts! (has-curator-level tx-sender CURATOR-LEVEL-EXPERT) ERR-NOT-AUTHORIZED)
        
        (match (map-get? curators { curator: curator })
            curator-data
                (let ((current-score (get reputation-score curator-data)))
                    (let ((new-score 
                        (if (> score-adjustment 0)
                            (+ current-score (to-uint score-adjustment))
                            (if (> current-score (to-uint (- 0 score-adjustment)))
                                (- current-score (to-uint (- 0 score-adjustment)))
                                u0
                            )
                        )
                    ))
                        (map-set curators
                            { curator: curator }
                            (merge curator-data { reputation-score: new-score })
                        )
                        (ok new-score)
                    )
                )
            ERR-CURATOR-NOT-FOUND
        )
    )
)
