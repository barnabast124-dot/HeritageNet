;; HeritageNet Heritage Archive Contract
;; Handles cultural heritage item registration, metadata storage, and immutable history

;; =============================================================================
;; CONSTANTS
;; =============================================================================

(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-ITEM-NOT-FOUND (err u101))
(define-constant ERR-INVALID-METADATA (err u102))
(define-constant ERR-ITEM-EXISTS (err u103))
(define-constant ERR-INVALID-CATEGORY (err u104))
(define-constant ERR-ACCESS-DENIED (err u105))
(define-constant ERR-INVALID-PROVENANCE (err u106))
(define-constant ERR-IMMUTABLE-FIELD (err u107))
(define-constant ERR-INVALID-COORDINATES (err u108))
(define-constant ERR-INVALID-DATE (err u109))
(define-constant ERR-INSUFFICIENT-DATA (err u110))

;; Heritage categories
(define-constant CATEGORY-ARTIFACT u1)
(define-constant CATEGORY-ARTWORK u2)
(define-constant CATEGORY-DOCUMENT u3)
(define-constant CATEGORY-ARCHAEOLOGICAL u4)
(define-constant CATEGORY-ARCHITECTURAL u5)
(define-constant CATEGORY-INTANGIBLE u6)

;; Access levels
(define-constant ACCESS-PUBLIC u1)
(define-constant ACCESS-RESTRICTED u2)
(define-constant ACCESS-PRIVATE u3)

;; Item status
(define-constant STATUS-DRAFT u1)
(define-constant STATUS-SUBMITTED u2)
(define-constant STATUS-PUBLISHED u3)
(define-constant STATUS-ARCHIVED u4)

(define-constant MAX-METADATA-LENGTH u500)
(define-constant MAX-PROVENANCE-ENTRIES u50)
(define-constant MAX-TAGS u20)

;; =============================================================================
;; DATA MAPS AND VARIABLES
;; =============================================================================

;; Contract state
(define-data-var contract-initialized bool false)
(define-data-var next-item-id uint u1)
(define-data-var total-items uint u0)
(define-data-var next-provenance-id uint u1)

;; Heritage items registry
(define-map heritage-items
    { item-id: uint }
    {
        creator: principal,
        title: (string-ascii 100),
        description: (string-ascii 500),
        category: uint,
        origin-location: (string-ascii 100),
        coordinates: { latitude: int, longitude: int },
        estimated-date: uint, ;; Block height or epoch timestamp
        materials: (string-ascii 200),
        dimensions: (string-ascii 100),
        condition: (string-ascii 100),
        cultural-significance: (string-ascii 300),
        access-level: uint,
        status: uint,
        created-at: uint,
        updated-at: uint,
        verification-status: uint,
        public-viewable: bool
    }
)

;; Extended metadata for heritage items
(define-map item-metadata
    { item-id: uint }
    {
        tags: (list 20 (string-ascii 50)),
        external-links: (list 10 (string-ascii 200)),
        research-notes: (string-ascii 1000),
        conservation-history: (string-ascii 500),
        exhibition-history: (string-ascii 500),
        related-items: (list 10 uint),
        language: (string-ascii 20),
        rights-holder: (optional principal),
        copyright-info: (string-ascii 200)
    }
)

;; Provenance tracking
(define-map provenance-records
    { provenance-id: uint }
    {
        item-id: uint,
        previous-owner: (optional principal),
        current-owner: principal,
        transfer-date: uint,
        transfer-method: (string-ascii 100),
        acquisition-details: (string-ascii 300),
        documentation: (string-ascii 200),
        recorded-by: principal,
        recorded-at: uint
    }
)

;; Item provenance chain
(define-map item-provenance
    { item-id: uint }
    { provenance-ids: (list 50 uint) }
)

;; Geographic indexing
(define-map location-index
    { location: (string-ascii 100) }
    { item-ids: (list 100 uint) }
)

;; Category indexing
(define-map category-index
    { category: uint }
    { item-ids: (list 1000 uint) }
)

;; Creator's item registry
(define-map creator-items
    { creator: principal }
    { item-ids: (list 100 uint) }
)

;; Item discovery tags
(define-map tag-index
    { tag: (string-ascii 50) }
    { item-ids: (list 500 uint) }
)

;; Access permissions
(define-map access-permissions
    { item-id: uint, user: principal }
    {
        can-view: bool,
        can-edit-metadata: bool,
        granted-at: uint,
        granted-by: principal
    }
)

;; Contributor registry
(define-map contributors
    { contributor: principal }
    {
        name: (string-ascii 100),
        institution: (string-ascii 100),
        specialization: (string-ascii 100),
        verified: bool,
        items-contributed: uint,
        joined-at: uint
    }
)

;; =============================================================================
;; PRIVATE FUNCTIONS
;; =============================================================================

;; Validate heritage category
(define-private (is-valid-category (category uint))
    (and (>= category u1) (<= category u6))
)

;; Validate access level
(define-private (is-valid-access-level (access-level uint))
    (and (>= access-level u1) (<= access-level u3))
)

;; Validate coordinates
(define-private (is-valid-coordinates (lat int) (lon int))
    (and
        (and (>= lat -90000000) (<= lat 90000000))   ;; Latitude * 1000000
        (and (>= lon -180000000) (<= lon 180000000)) ;; Longitude * 1000000
    )
)

;; Check if user has view access to item
(define-private (has-view-access (item-id uint) (user principal))
    (match (map-get? heritage-items { item-id: item-id })
        item-data
            (or
                (is-eq (get access-level item-data) ACCESS-PUBLIC)
                (is-eq (get creator item-data) user)
                (default-to false (get can-view (map-get? access-permissions { item-id: item-id, user: user })))
            )
        false
    )
)

;; Check if user can edit item metadata
(define-private (can-edit-item (item-id uint) (user principal))
    (match (map-get? heritage-items { item-id: item-id })
        item-data
            (or
                (is-eq (get creator item-data) user)
                (default-to false (get can-edit-metadata (map-get? access-permissions { item-id: item-id, user: user })))
            )
        false
    )
)

;; Add item to category index
(define-private (add-to-category-index (category uint) (item-id uint))
    (let ((current-items (default-to (list) (get item-ids (map-get? category-index { category: category })))))
        (begin
            (map-set category-index
                { category: category }
                { item-ids: (unwrap! (as-max-len? (append current-items item-id) u1000) (err u999)) }
            )
            (ok true)
        )
    )
)

;; Add item to location index
(define-private (add-to-location-index (location (string-ascii 100)) (item-id uint))
    (let ((current-items (default-to (list) (get item-ids (map-get? location-index { location: location })))))
        (begin
            (map-set location-index
                { location: location }
                { item-ids: (unwrap! (as-max-len? (append current-items item-id) u100) (err u999)) }
            )
            (ok true)
        )
    )
)

;; Add item to creator registry
(define-private (add-to-creator-items (creator principal) (item-id uint))
    (let ((current-items (default-to (list) (get item-ids (map-get? creator-items { creator: creator })))))
        (begin
            (map-set creator-items
                { creator: creator }
                { item-ids: (unwrap! (as-max-len? (append current-items item-id) u100) (err u999)) }
            )
            (ok true)
        )
    )
)

;; =============================================================================
;; READ-ONLY FUNCTIONS
;; =============================================================================

;; Get contract status
(define-read-only (get-contract-status)
    {
        initialized: (var-get contract-initialized),
        total-items: (var-get total-items),
        next-item-id: (var-get next-item-id)
    }
)

;; Get heritage item details
(define-read-only (get-heritage-item (item-id uint))
    (map-get? heritage-items { item-id: item-id })
)

;; Get item metadata
(define-read-only (get-item-metadata (item-id uint))
    (map-get? item-metadata { item-id: item-id })
)

;; Get provenance record
(define-read-only (get-provenance-record (provenance-id uint))
    (map-get? provenance-records { provenance-id: provenance-id })
)

;; Get item provenance chain
(define-read-only (get-item-provenance-chain (item-id uint))
    (map-get? item-provenance { item-id: item-id })
)

;; Get items by category
(define-read-only (get-items-by-category (category uint))
    (map-get? category-index { category: category })
)

;; Get items by location
(define-read-only (get-items-by-location (location (string-ascii 100)))
    (map-get? location-index { location: location })
)

;; Get creator's items
(define-read-only (get-creator-items (creator principal))
    (map-get? creator-items { creator: creator })
)

;; Get contributor info
(define-read-only (get-contributor-info (contributor principal))
    (map-get? contributors { contributor: contributor })
)

;; Check if user has access to item
(define-read-only (check-access (item-id uint) (user principal))
    (has-view-access item-id user)
)

;; =============================================================================
;; PUBLIC FUNCTIONS
;; =============================================================================

;; Initialize the contract
(define-public (initialize-contract)
    (begin
        (asserts! (not (var-get contract-initialized)) ERR-NOT-AUTHORIZED)
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
        
        ;; Register contract owner as verified contributor
        (map-set contributors
            { contributor: tx-sender }
            {
                name: "Contract Administrator",
                institution: "HeritageNet",
                specialization: "System Administration",
                verified: true,
                items-contributed: u0,
                joined-at: stacks-block-height
            }
        )
        
        (var-set contract-initialized true)
        (ok true)
    )
)

;; Register as a contributor
(define-public (register-contributor 
    (name (string-ascii 100)) 
    (institution (string-ascii 100)) 
    (specialization (string-ascii 100))
)
    (begin
        (asserts! (var-get contract-initialized) ERR-NOT-AUTHORIZED)
        
        (map-set contributors
            { contributor: tx-sender }
            {
                name: name,
                institution: institution,
                specialization: specialization,
                verified: false,
                items-contributed: u0,
                joined-at: stacks-block-height
            }
        )
        
        (ok true)
    )
)

;; Register a new heritage item
(define-public (register-heritage-item
    (title (string-ascii 100))
    (description (string-ascii 500))
    (category uint)
    (origin-location (string-ascii 100))
    (latitude int)
    (longitude int)
    (estimated-date uint)
    (materials (string-ascii 200))
    (dimensions (string-ascii 100))
    (condition (string-ascii 100))
    (cultural-significance (string-ascii 300))
    (access-level uint)
)
    (let ((item-id (var-get next-item-id)))
        (begin
            (asserts! (var-get contract-initialized) ERR-NOT-AUTHORIZED)
            (asserts! (is-valid-category category) ERR-INVALID-CATEGORY)
            (asserts! (is-valid-access-level access-level) ERR-INVALID-METADATA)
            (asserts! (is-valid-coordinates latitude longitude) ERR-INVALID-COORDINATES)
            (asserts! (> (len title) u0) ERR-INSUFFICIENT-DATA)
            (asserts! (> (len description) u0) ERR-INSUFFICIENT-DATA)
            
            ;; Create the heritage item
            (map-set heritage-items
                { item-id: item-id }
                {
                    creator: tx-sender,
                    title: title,
                    description: description,
                    category: category,
                    origin-location: origin-location,
                    coordinates: { latitude: latitude, longitude: longitude },
                    estimated-date: estimated-date,
                    materials: materials,
                    dimensions: dimensions,
                    condition: condition,
                    cultural-significance: cultural-significance,
                    access-level: access-level,
                    status: STATUS-SUBMITTED,
                    created-at: stacks-block-height,
                    updated-at: stacks-block-height,
                    verification-status: u0,
                    public-viewable: (is-eq access-level ACCESS-PUBLIC)
                }
            )
            
            ;; Update indexes
            (try! (add-to-category-index category item-id))
            (try! (add-to-location-index origin-location item-id))
            (try! (add-to-creator-items tx-sender item-id))
            
            ;; Update contributor stats
            (match (map-get? contributors { contributor: tx-sender })
                contributor-data
                    (map-set contributors
                        { contributor: tx-sender }
                        (merge contributor-data { items-contributed: (+ (get items-contributed contributor-data) u1) })
                    )
                ;; Auto-register if not already registered
                (map-set contributors
                    { contributor: tx-sender }
                    {
                        name: "Anonymous Contributor",
                        institution: "Independent",
                        specialization: "General",
                        verified: false,
                        items-contributed: u1,
                        joined-at: stacks-block-height
                    }
                )
            )
            
            ;; Update counters
            (var-set next-item-id (+ item-id u1))
            (var-set total-items (+ (var-get total-items) u1))
            
            (ok item-id)
        )
    )
)

;; Add extended metadata to heritage item
(define-public (add-item-metadata
    (item-id uint)
    (tags (list 20 (string-ascii 50)))
    (external-links (list 10 (string-ascii 200)))
    (research-notes (string-ascii 1000))
    (conservation-history (string-ascii 500))
    (language (string-ascii 20))
    (copyright-info (string-ascii 200))
)
    (begin
        (asserts! (is-some (map-get? heritage-items { item-id: item-id })) ERR-ITEM-NOT-FOUND)
        (asserts! (can-edit-item item-id tx-sender) ERR-ACCESS-DENIED)
        
        ;; Set extended metadata
        (map-set item-metadata
            { item-id: item-id }
            {
                tags: tags,
                external-links: external-links,
                research-notes: research-notes,
                conservation-history: conservation-history,
                exhibition-history: "",
                related-items: (list),
                language: language,
                rights-holder: (some tx-sender),
                copyright-info: copyright-info
            }
        )
        
        ;; Add tags to search index
        (map add-tag-to-index tags)
        
        (ok true)
    )
)

;; Add tag to search index
(define-private (add-tag-to-index (tag (string-ascii 50)))
    (let ((item-id (var-get next-item-id)))
        (let ((current-items (default-to (list) (get item-ids (map-get? tag-index { tag: tag })))))
            (map-set tag-index
                { tag: tag }
                { item-ids: (unwrap! (as-max-len? (append current-items (- item-id u1)) u500) (ok true)) }
            )
        )
        (ok true)
    )
)

;; Add provenance record
(define-public (add-provenance-record
    (item-id uint)
    (previous-owner (optional principal))
    (current-owner principal)
    (transfer-method (string-ascii 100))
    (acquisition-details (string-ascii 300))
    (documentation (string-ascii 200))
)
    (let ((provenance-id (var-get next-provenance-id)))
        (begin
            (asserts! (is-some (map-get? heritage-items { item-id: item-id })) ERR-ITEM-NOT-FOUND)
            (asserts! (can-edit-item item-id tx-sender) ERR-ACCESS-DENIED)
            
            ;; Create provenance record
            (map-set provenance-records
                { provenance-id: provenance-id }
                {
                    item-id: item-id,
                    previous-owner: previous-owner,
                    current-owner: current-owner,
                    transfer-date: stacks-block-height,
                    transfer-method: transfer-method,
                    acquisition-details: acquisition-details,
                    documentation: documentation,
                    recorded-by: tx-sender,
                    recorded-at: stacks-block-height
                }
            )
            
            ;; Update item provenance chain
            (let ((current-chain (default-to (list) (get provenance-ids (map-get? item-provenance { item-id: item-id })))))
                (map-set item-provenance
                    { item-id: item-id }
                    { provenance-ids: (unwrap! (as-max-len? (append current-chain provenance-id) u50) ERR-INVALID-PROVENANCE) }
                )
            )
            
            (var-set next-provenance-id (+ provenance-id u1))
            (ok provenance-id)
        )
    )
)

;; Update item status
(define-public (update-item-status (item-id uint) (new-status uint))
    (begin
        (asserts! (is-some (map-get? heritage-items { item-id: item-id })) ERR-ITEM-NOT-FOUND)
        (asserts! (can-edit-item item-id tx-sender) ERR-ACCESS-DENIED)
        (asserts! (and (>= new-status u1) (<= new-status u4)) ERR-INVALID-METADATA)
        
        (match (map-get? heritage-items { item-id: item-id })
            item-data
                (begin
                    (map-set heritage-items
                        { item-id: item-id }
                        (merge item-data { 
                            status: new-status, 
                            updated-at: stacks-block-height,
                            public-viewable: (and (is-eq (get access-level item-data) ACCESS-PUBLIC) (>= new-status STATUS-PUBLISHED))
                        })
                    )
                    (ok true)
                )
            ERR-ITEM-NOT-FOUND
        )
    )
)

;; Grant access permissions
(define-public (grant-access (item-id uint) (user principal) (can-view bool) (can-edit bool))
    (begin
        (asserts! (is-some (map-get? heritage-items { item-id: item-id })) ERR-ITEM-NOT-FOUND)
        (asserts! (can-edit-item item-id tx-sender) ERR-ACCESS-DENIED)
        
        (map-set access-permissions
            { item-id: item-id, user: user }
            {
                can-view: can-view,
                can-edit-metadata: can-edit,
                granted-at: stacks-block-height,
                granted-by: tx-sender
            }
        )
        
        (ok true)
    )
)
