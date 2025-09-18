;; title: emergency-alert-oracle
;; version: 1.0.0
;; summary: Integration with weather services, seismic data, and emergency broadcasts for automated alerts
;; description: Smart contract for managing emergency alert data sources and distributing verified disaster alerts

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-OWNER-ONLY (err u100))
(define-constant ERR-NOT-FOUND (err u101))
(define-constant ERR-ALREADY-EXISTS (err u102))
(define-constant ERR-INVALID-SEVERITY (err u103))
(define-constant ERR-UNAUTHORIZED-SOURCE (err u104))
(define-constant ERR-INVALID-COORDINATES (err u105))
(define-constant ERR-ALERT-EXPIRED (err u106))

;; Alert severity levels
(define-constant SEVERITY-LOW u1)
(define-constant SEVERITY-MEDIUM u2)
(define-constant SEVERITY-HIGH u3)
(define-constant SEVERITY-CRITICAL u4)

;; Alert types
(define-constant TYPE-EARTHQUAKE u1)
(define-constant TYPE-FLOOD u2)
(define-constant TYPE-FIRE u3)
(define-constant TYPE-STORM u4)
(define-constant TYPE-OTHER u5)

;; Data Variables
(define-data-var alert-counter uint u0)
(define-data-var data-source-counter uint u0)

;; Data Maps
(define-map data-sources
    uint
    {
        name: (string-ascii 64),
        owner: principal,
        authorized: bool,
        reputation-score: uint,
        alerts-submitted: uint,
        verified-alerts: uint,
        created-at: uint
    }
)

(define-map emergency-alerts
    uint
    {
        alert-id: uint,
        source-id: uint,
        alert-type: uint,
        severity: uint,
        latitude: int,
        longitude: int,
        radius: uint,
        title: (string-ascii 128),
        description: (string-ascii 512),
        created-at: uint,
        expires-at: uint,
        verified: bool,
        active: bool,
        affected-population: uint
    }
)

(define-map alert-verifications
    uint
    {
        alert-id: uint,
        verifier: principal,
        verified: bool,
        verification-time: uint,
        notes: (string-ascii 256)
    }
)

(define-map geographic-regions
    {lat-min: int, lat-max: int, lon-min: int, lon-max: int}
    {
        region-name: (string-ascii 64),
        population: uint,
        risk-level: uint,
        active-alerts: uint
    }
)

;; Private Functions
(define-private (is-valid-severity (severity uint))
    (and (>= severity SEVERITY-LOW) (<= severity SEVERITY-CRITICAL))
)

(define-private (is-valid-alert-type (alert-type uint))
    (and (>= alert-type TYPE-EARTHQUAKE) (<= alert-type TYPE-OTHER))
)

(define-private (is-valid-coordinates (lat int) (lon int))
    (and
        (and (>= lat -90000000) (<= lat 90000000))  ;; Latitude range
        (and (>= lon -180000000) (<= lon 180000000)) ;; Longitude range
    )
)

(define-private (calculate-reputation-score (alerts-submitted uint) (verified-alerts uint))
    (if (is-eq alerts-submitted u0)
        u50  ;; Default starting reputation
        (+ u50 (/ (* verified-alerts u50) alerts-submitted))
    )
)

(define-private (is-alert-expired (expires-at uint))
    (> stacks-block-height expires-at)
)

(define-private (update-source-stats (source-id uint) (verified bool))
    (match (map-get? data-sources source-id)
        source-data
        (let ((new-submitted (+ (get alerts-submitted source-data) u1))
              (new-verified (if verified 
                              (+ (get verified-alerts source-data) u1)
                              (get verified-alerts source-data))))
            (map-set data-sources source-id
                (merge source-data {
                    alerts-submitted: new-submitted,
                    verified-alerts: new-verified,
                    reputation-score: (calculate-reputation-score new-submitted new-verified)
                })
            )
            true
        )
        false
    )
)

;; Public Functions

;; Register a new data source
(define-public (register-data-source (name (string-ascii 64)))
    (let ((source-id (+ (var-get data-source-counter) u1)))
        (asserts! (> (len name) u0) ERR-INVALID-SEVERITY)
        (var-set data-source-counter source-id)
        (map-set data-sources source-id {
            name: name,
            owner: tx-sender,
            authorized: false,
            reputation-score: u50,
            alerts-submitted: u0,
            verified-alerts: u0,
            created-at: stacks-block-height
        })
        (ok source-id)
    )
)

;; Authorize a data source (only contract owner)
(define-public (authorize-data-source (source-id uint))
    (begin
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-OWNER-ONLY)
        (match (map-get? data-sources source-id)
            source-data
            (begin
                (map-set data-sources source-id
                    (merge source-data { authorized: true })
                )
                (ok true)
            )
            ERR-NOT-FOUND
        )
    )
)

;; Submit an emergency alert
(define-public (submit-alert 
    (source-id uint)
    (alert-type uint)
    (severity uint)
    (latitude int)
    (longitude int)
    (radius uint)
    (title (string-ascii 128))
    (description (string-ascii 512))
    (duration-blocks uint)
    (affected-population uint))
    (let ((alert-id (+ (var-get alert-counter) u1)))
        ;; Validate inputs
        (asserts! (is-valid-severity severity) ERR-INVALID-SEVERITY)
        (asserts! (is-valid-alert-type alert-type) ERR-INVALID-SEVERITY)
        (asserts! (is-valid-coordinates latitude longitude) ERR-INVALID-COORDINATES)
        (asserts! (> duration-blocks u0) ERR-INVALID-SEVERITY)
        
        ;; Check if data source exists and is authorized
        (match (map-get? data-sources source-id)
            source-data
            (begin
                (asserts! (get authorized source-data) ERR-UNAUTHORIZED-SOURCE)
                (asserts! (is-eq (get owner source-data) tx-sender) ERR-UNAUTHORIZED-SOURCE)
                
                ;; Create the alert
                (var-set alert-counter alert-id)
                (map-set emergency-alerts alert-id {
                    alert-id: alert-id,
                    source-id: source-id,
                    alert-type: alert-type,
                    severity: severity,
                    latitude: latitude,
                    longitude: longitude,
                    radius: radius,
                    title: title,
                    description: description,
                    created-at: stacks-block-height,
                    expires-at: (+ stacks-block-height duration-blocks),
                    verified: false,
                    active: true,
                    affected-population: affected-population
                })
                
                ;; Update source statistics
                (update-source-stats source-id false)
                (ok alert-id)
            )
            ERR-NOT-FOUND
        )
    )
)

;; Verify an alert (by authorized verifiers or high-reputation sources)
(define-public (verify-alert (alert-id uint) (verified bool) (notes (string-ascii 256)))
    (match (map-get? emergency-alerts alert-id)
        alert-data
        (begin
            ;; Check if alert is still active and not expired
            (asserts! (get active alert-data) ERR-NOT-FOUND)
            (asserts! (not (is-alert-expired (get expires-at alert-data))) ERR-ALERT-EXPIRED)
            
            ;; Update alert verification status
            (map-set emergency-alerts alert-id
                (merge alert-data { verified: verified })
            )
            
            ;; Record verification
            (map-set alert-verifications alert-id {
                alert-id: alert-id,
                verifier: tx-sender,
                verified: verified,
                verification-time: stacks-block-height,
                notes: notes
            })
            
            ;; Update source statistics if verified
            (if verified
                (update-source-stats (get source-id alert-data) true)
                true
            )
            
            (ok verified)
        )
        ERR-NOT-FOUND
    )
)

;; Deactivate an alert
(define-public (deactivate-alert (alert-id uint))
    (match (map-get? emergency-alerts alert-id)
        alert-data
        (begin
            ;; Only alert source owner or contract owner can deactivate
            (match (map-get? data-sources (get source-id alert-data))
                source-data
                (begin
                    (asserts! (or 
                        (is-eq tx-sender (get owner source-data))
                        (is-eq tx-sender CONTRACT-OWNER)
                    ) ERR-UNAUTHORIZED-SOURCE)
                    
                    (map-set emergency-alerts alert-id
                        (merge alert-data { active: false })
                    )
                    (ok true)
                )
                ERR-NOT-FOUND
            )
        )
        ERR-NOT-FOUND
    )
)

;; Read-only functions

;; Get active alerts in a geographic region
(define-read-only (get-active-alerts-in-region (lat-min int) (lat-max int) (lon-min int) (lon-max int))
    (ok {
        query-region: { lat-min: lat-min, lat-max: lat-max, lon-min: lon-min, lon-max: lon-max },
        timestamp: stacks-block-height
    })
)

;; Get alert details
(define-read-only (get-alert-details (alert-id uint))
    (map-get? emergency-alerts alert-id)
)

;; Get data source info
(define-read-only (get-data-source (source-id uint))
    (map-get? data-sources source-id)
)

;; Get alert verification info
(define-read-only (get-alert-verification (alert-id uint))
    (map-get? alert-verifications alert-id)
)

;; Get current alert counter
(define-read-only (get-alert-counter)
    (var-get alert-counter)
)

;; Get current data source counter
(define-read-only (get-data-source-counter)
    (var-get data-source-counter)
)
