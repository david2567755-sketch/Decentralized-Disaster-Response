;; title: resource-allocation-optimizer
;; version: 1.0.0
;; summary: Smart contract-based resource distribution to affected areas based on severity and need assessment
;; description: Automated resource allocation system for disaster response with priority-based distribution

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-OWNER-ONLY (err u200))
(define-constant ERR-NOT-FOUND (err u201))
(define-constant ERR-ALREADY-EXISTS (err u202))
(define-constant ERR-INSUFFICIENT-RESOURCES (err u203))
(define-constant ERR-INVALID-PRIORITY (err u204))
(define-constant ERR-UNAUTHORIZED-PROVIDER (err u205))
(define-constant ERR-INVALID-AMOUNT (err u206))
(define-constant ERR-ALLOCATION-CLOSED (err u207))

;; Resource types
(define-constant RESOURCE-FOOD u1)
(define-constant RESOURCE-WATER u2)
(define-constant RESOURCE-MEDICAL u3)
(define-constant RESOURCE-SHELTER u4)
(define-constant RESOURCE-EQUIPMENT u5)

;; Priority levels
(define-constant PRIORITY-CRITICAL u4)
(define-constant PRIORITY-HIGH u3)
(define-constant PRIORITY-MEDIUM u2)
(define-constant PRIORITY-LOW u1)

;; Allocation status
(define-constant STATUS-PENDING u1)
(define-constant STATUS-APPROVED u2)
(define-constant STATUS-DISTRIBUTED u3)
(define-constant STATUS-COMPLETED u4)
(define-constant STATUS-CANCELLED u5)

;; Data Variables
(define-data-var resource-provider-counter uint u0)
(define-data-var resource-request-counter uint u0)
(define-data-var allocation-counter uint u0)
(define-data-var distribution-counter uint u0)

;; Data Maps
(define-map resource-providers
    uint
    {
        name: (string-ascii 64),
        owner: principal,
        authorized: bool,
        reputation-score: uint,
        total-contributions: uint,
        successful-deliveries: uint,
        created-at: uint,
        contact-info: (string-ascii 128)
    }
)

(define-map resource-inventory
    {provider-id: uint, resource-type: uint}
    {
        available-amount: uint,
        reserved-amount: uint,
        unit-cost: uint,
        last-updated: uint,
        location: (string-ascii 64)
    }
)

(define-map resource-requests
    uint
    {
        request-id: uint,
        requester: principal,
        resource-type: uint,
        required-amount: uint,
        priority-level: uint,
        affected-population: uint,
        latitude: int,
        longitude: int,
        description: (string-ascii 256),
        deadline: uint,
        status: uint,
        created-at: uint
    }
)

(define-map resource-allocations
    uint
    {
        allocation-id: uint,
        request-id: uint,
        provider-id: uint,
        resource-type: uint,
        allocated-amount: uint,
        cost-per-unit: uint,
        total-cost: uint,
        priority-score: uint,
        status: uint,
        allocated-at: uint,
        deadline: uint
    }
)

(define-map distribution-tracking
    uint
    {
        distribution-id: uint,
        allocation-id: uint,
        transporter: principal,
        pickup-time: uint,
        delivery-time: uint,
        status: uint,
        verification-hash: (string-ascii 64),
        recipient-confirmation: bool
    }
)

(define-map disaster-zones
    {lat-min: int, lat-max: int, lon-min: int, lon-max: int}
    {
        zone-name: (string-ascii 64),
        severity-level: uint,
        affected-population: uint,
        active-requests: uint,
        resource-priority: uint
    }
)

;; Private Functions
(define-private (min (a uint) (b uint))
    (if (<= a b) a b)
)

(define-private (is-valid-priority (priority uint))
    (and (>= priority PRIORITY-LOW) (<= priority PRIORITY-CRITICAL))
)

(define-private (is-valid-resource-type (resource-type uint))
    (and (>= resource-type RESOURCE-FOOD) (<= resource-type RESOURCE-EQUIPMENT))
)

(define-private (calculate-priority-score (priority-level uint) (affected-population uint) (time-urgency uint))
    (+ (* priority-level u25) 
       (* (min affected-population u1000) u1)
       (* time-urgency u10))
)

(define-private (calculate-distance-score (req-lat int) (req-lon int) (prov-lat int) (prov-lon int))
    ;; Simplified distance calculation (Manhattan distance approximation)
    (+ (if (> req-lat prov-lat) (- req-lat prov-lat) (- prov-lat req-lat))
       (if (> req-lon prov-lon) (- req-lon prov-lon) (- prov-lon req-lon)))
)

(define-private (update-provider-stats (provider-id uint) (successful bool))
    (match (map-get? resource-providers provider-id)
        provider-data
        (let ((new-contributions (+ (get total-contributions provider-data) u1))
              (new-deliveries (if successful 
                                (+ (get successful-deliveries provider-data) u1)
                                (get successful-deliveries provider-data))))
            (map-set resource-providers provider-id
                (merge provider-data {
                    total-contributions: new-contributions,
                    successful-deliveries: new-deliveries,
                    reputation-score: (/ (* new-deliveries u100) new-contributions)
                })
            )
            true
        )
        false
    )
)

(define-private (reserve-resources (provider-id uint) (resource-type uint) (amount uint))
    (match (map-get? resource-inventory {provider-id: provider-id, resource-type: resource-type})
        inventory-data
        (let ((available (get available-amount inventory-data))
              (reserved (get reserved-amount inventory-data)))
            (if (>= available amount)
                (begin
                    (map-set resource-inventory 
                        {provider-id: provider-id, resource-type: resource-type}
                        (merge inventory-data {
                            available-amount: (- available amount),
                            reserved-amount: (+ reserved amount),
                            last-updated: stacks-block-height
                        })
                    )
                    (ok true)
                )
                ERR-INSUFFICIENT-RESOURCES
            )
        )
        ERR-NOT-FOUND
    )
)

;; Public Functions

;; Register as resource provider
(define-public (register-resource-provider (name (string-ascii 64)) (contact-info (string-ascii 128)))
    (let ((provider-id (+ (var-get resource-provider-counter) u1)))
        (asserts! (> (len name) u0) ERR-INVALID-AMOUNT)
        (var-set resource-provider-counter provider-id)
        (map-set resource-providers provider-id {
            name: name,
            owner: tx-sender,
            authorized: false,
            reputation-score: u50,
            total-contributions: u0,
            successful-deliveries: u0,
            created-at: stacks-block-height,
            contact-info: contact-info
        })
        (ok provider-id)
    )
)

;; Authorize resource provider (only contract owner)
(define-public (authorize-resource-provider (provider-id uint))
    (begin
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-OWNER-ONLY)
        (match (map-get? resource-providers provider-id)
            provider-data
            (begin
                (map-set resource-providers provider-id
                    (merge provider-data { authorized: true })
                )
                (ok true)
            )
            ERR-NOT-FOUND
        )
    )
)

;; Add resources to inventory
(define-public (add-resource-inventory 
    (provider-id uint) 
    (resource-type uint) 
    (amount uint) 
    (unit-cost uint) 
    (location (string-ascii 64)))
    (begin
        (asserts! (is-valid-resource-type resource-type) ERR-INVALID-PRIORITY)
        (asserts! (> amount u0) ERR-INVALID-AMOUNT)
        
        ;; Check if sender owns the provider
        (match (map-get? resource-providers provider-id)
            provider-data
            (begin
                (asserts! (is-eq (get owner provider-data) tx-sender) ERR-UNAUTHORIZED-PROVIDER)
                (asserts! (get authorized provider-data) ERR-UNAUTHORIZED-PROVIDER)
                
                ;; Add to existing inventory or create new
                (match (map-get? resource-inventory {provider-id: provider-id, resource-type: resource-type})
                    existing-inventory
                    (map-set resource-inventory 
                        {provider-id: provider-id, resource-type: resource-type}
                        (merge existing-inventory {
                            available-amount: (+ (get available-amount existing-inventory) amount),
                            unit-cost: unit-cost,
                            last-updated: stacks-block-height,
                            location: location
                        })
                    )
                    (map-set resource-inventory 
                        {provider-id: provider-id, resource-type: resource-type}
                        {
                            available-amount: amount,
                            reserved-amount: u0,
                            unit-cost: unit-cost,
                            last-updated: stacks-block-height,
                            location: location
                        }
                    )
                )
                (ok true)
            )
            ERR-NOT-FOUND
        )
    )
)

;; Submit resource request
(define-public (submit-resource-request
    (resource-type uint)
    (required-amount uint)
    (priority-level uint)
    (affected-population uint)
    (latitude int)
    (longitude int)
    (description (string-ascii 256))
    (deadline-blocks uint))
    (let ((request-id (+ (var-get resource-request-counter) u1)))
        ;; Validate inputs
        (asserts! (is-valid-resource-type resource-type) ERR-INVALID-PRIORITY)
        (asserts! (is-valid-priority priority-level) ERR-INVALID-PRIORITY)
        (asserts! (> required-amount u0) ERR-INVALID-AMOUNT)
        (asserts! (> deadline-blocks u0) ERR-INVALID-AMOUNT)
        
        (var-set resource-request-counter request-id)
        (map-set resource-requests request-id {
            request-id: request-id,
            requester: tx-sender,
            resource-type: resource-type,
            required-amount: required-amount,
            priority-level: priority-level,
            affected-population: affected-population,
            latitude: latitude,
            longitude: longitude,
            description: description,
            deadline: (+ stacks-block-height deadline-blocks),
            status: STATUS-PENDING,
            created-at: stacks-block-height
        })
        (ok request-id)
    )
)

;; Allocate resources automatically based on priority and availability
(define-public (allocate-resources (request-id uint) (provider-id uint))
    (let ((allocation-id (+ (var-get allocation-counter) u1)))
        ;; Get request details
        (match (map-get? resource-requests request-id)
            request-data
            (begin
                (asserts! (is-eq (get status request-data) STATUS-PENDING) ERR-ALLOCATION-CLOSED)
                
                ;; Get provider and inventory details
                (match (map-get? resource-providers provider-id)
                    provider-data
                    (begin
                        (asserts! (get authorized provider-data) ERR-UNAUTHORIZED-PROVIDER)
                        
                        ;; Check resource availability
                        (match (map-get? resource-inventory 
                            {provider-id: provider-id, resource-type: (get resource-type request-data)})
                            inventory-data
                            (begin
                                (asserts! (>= (get available-amount inventory-data) 
                                            (get required-amount request-data)) 
                                        ERR-INSUFFICIENT-RESOURCES)
                                
                                ;; Reserve resources
                                (unwrap! (reserve-resources provider-id 
                                                          (get resource-type request-data) 
                                                          (get required-amount request-data)) 
                                        ERR-INSUFFICIENT-RESOURCES)
                                
                                ;; Create allocation
                                (var-set allocation-counter allocation-id)
                                (map-set resource-allocations allocation-id {
                                    allocation-id: allocation-id,
                                    request-id: request-id,
                                    provider-id: provider-id,
                                    resource-type: (get resource-type request-data),
                                    allocated-amount: (get required-amount request-data),
                                    cost-per-unit: (get unit-cost inventory-data),
                                    total-cost: (* (get required-amount request-data) 
                                                  (get unit-cost inventory-data)),
                                    priority-score: (calculate-priority-score 
                                                    (get priority-level request-data) 
                                                    (get affected-population request-data) 
                                                    u5),
                                    status: STATUS-APPROVED,
                                    allocated-at: stacks-block-height,
                                    deadline: (get deadline request-data)
                                })
                                
                                ;; Update request status
                                (map-set resource-requests request-id
                                    (merge request-data { status: STATUS-APPROVED })
                                )
                                
                                (ok allocation-id)
                            )
                            ERR-NOT-FOUND
                        )
                    )
                    ERR-NOT-FOUND
                )
            )
            ERR-NOT-FOUND
        )
    )
)

;; Track resource distribution
(define-public (track-distribution 
    (allocation-id uint) 
    (transporter principal) 
    (verification-hash (string-ascii 64)))
    (let ((distribution-id (+ (var-get distribution-counter) u1)))
        (match (map-get? resource-allocations allocation-id)
            allocation-data
            (begin
                (asserts! (is-eq (get status allocation-data) STATUS-APPROVED) ERR-ALLOCATION-CLOSED)
                
                (var-set distribution-counter distribution-id)
                (map-set distribution-tracking distribution-id {
                    distribution-id: distribution-id,
                    allocation-id: allocation-id,
                    transporter: transporter,
                    pickup-time: stacks-block-height,
                    delivery-time: u0,
                    status: STATUS-DISTRIBUTED,
                    verification-hash: verification-hash,
                    recipient-confirmation: false
                })
                
                ;; Update allocation status
                (map-set resource-allocations allocation-id
                    (merge allocation-data { status: STATUS-DISTRIBUTED })
                )
                
                (ok distribution-id)
            )
            ERR-NOT-FOUND
        )
    )
)

;; Confirm delivery completion
(define-public (confirm-delivery (distribution-id uint))
    (match (map-get? distribution-tracking distribution-id)
        distribution-data
        (begin
            ;; Update distribution record
            (map-set distribution-tracking distribution-id
                (merge distribution-data {
                    delivery-time: stacks-block-height,
                    status: STATUS-COMPLETED,
                    recipient-confirmation: true
                })
            )
            
            ;; Update allocation status
            (match (map-get? resource-allocations (get allocation-id distribution-data))
                allocation-data
                (begin
                    (map-set resource-allocations (get allocation-id distribution-data)
                        (merge allocation-data { status: STATUS-COMPLETED })
                    )
                    
                    ;; Update provider statistics
                    (update-provider-stats (get provider-id allocation-data) true)
                    (ok true)
                )
                ERR-NOT-FOUND
            )
        )
        ERR-NOT-FOUND
    )
)

;; Read-only functions

;; Get resource provider details
(define-read-only (get-resource-provider (provider-id uint))
    (map-get? resource-providers provider-id)
)

;; Get resource inventory
(define-read-only (get-resource-inventory (provider-id uint) (resource-type uint))
    (map-get? resource-inventory {provider-id: provider-id, resource-type: resource-type})
)

;; Get resource request details
(define-read-only (get-resource-request (request-id uint))
    (map-get? resource-requests request-id)
)

;; Get allocation details
(define-read-only (get-resource-allocation (allocation-id uint))
    (map-get? resource-allocations allocation-id)
)

;; Get distribution tracking info
(define-read-only (get-distribution-tracking (distribution-id uint))
    (map-get? distribution-tracking distribution-id)
)

;; Get counters for monitoring
(define-read-only (get-system-counters)
    {
        providers: (var-get resource-provider-counter),
        requests: (var-get resource-request-counter),
        allocations: (var-get allocation-counter),
        distributions: (var-get distribution-counter)
    }
)
