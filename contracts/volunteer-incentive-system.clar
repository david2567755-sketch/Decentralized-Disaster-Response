;; title: volunteer-incentive-system
;; version: 1.0.0
;; summary: Token-based reward system for verified disaster response volunteers and resource providers
;; description: Comprehensive volunteer management and incentivization system using blockchain-based rewards

;; Token definitions
(define-fungible-token disaster-response-token)

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-OWNER-ONLY (err u300))
(define-constant ERR-NOT-FOUND (err u301))
(define-constant ERR-ALREADY-EXISTS (err u302))
(define-constant ERR-INVALID-SKILL (err u303))
(define-constant ERR-UNAUTHORIZED-VERIFIER (err u304))
(define-constant ERR-INSUFFICIENT-BALANCE (err u305))
(define-constant ERR-INVALID-AMOUNT (err u306))
(define-constant ERR-ACTIVITY-EXPIRED (err u307))
(define-constant ERR-ALREADY-VERIFIED (err u308))

;; Skill categories
(define-constant SKILL-MEDICAL u1)
(define-constant SKILL-RESCUE u2)
(define-constant SKILL-LOGISTICS u3)
(define-constant SKILL-COMMUNICATION u4)
(define-constant SKILL-CONSTRUCTION u5)
(define-constant SKILL-GENERAL u6)

;; Activity types
(define-constant ACTIVITY-EMERGENCY-RESPONSE u1)
(define-constant ACTIVITY-RESOURCE-DELIVERY u2)
(define-constant ACTIVITY-MEDICAL-AID u3)
(define-constant ACTIVITY-EVACUATION-SUPPORT u4)
(define-constant ACTIVITY-INFRASTRUCTURE-REPAIR u5)
(define-constant ACTIVITY-COMMUNITY-SUPPORT u6)

;; Verification status
(define-constant VERIFICATION-PENDING u1)
(define-constant VERIFICATION-APPROVED u2)
(define-constant VERIFICATION-REJECTED u3)

;; Reward multipliers for different activities (in basis points)
(define-constant MEDICAL-MULTIPLIER u200)      ;; 2x for medical activities
(define-constant RESCUE-MULTIPLIER u150)       ;; 1.5x for rescue activities
(define-constant LOGISTICS-MULTIPLIER u120)    ;; 1.2x for logistics
(define-constant COMMUNICATION-MULTIPLIER u100) ;; 1x for communication
(define-constant CONSTRUCTION-MULTIPLIER u130) ;; 1.3x for construction
(define-constant GENERAL-MULTIPLIER u100)      ;; 1x for general activities

;; Base reward amounts
(define-constant BASE-REWARD-AMOUNT u1000)
(define-constant BONUS-THRESHOLD u10)          ;; Activities threshold for bonus
(define-constant LOYALTY-BONUS u500)           ;; Additional reward for loyal volunteers

;; Data Variables
(define-data-var volunteer-counter uint u0)
(define-data-var activity-counter uint u0)
(define-data-var verification-counter uint u0)
(define-data-var total-tokens-distributed uint u0)
(define-data-var contract-token-balance uint u1000000) ;; Initial token supply

;; Data Maps
(define-map volunteers
    principal
    {
        volunteer-id: uint,
        name: (string-ascii 64),
        skills: (list 6 uint),
        experience-level: uint,
        total-activities: uint,
        verified-activities: uint,
        reputation-score: uint,
        tokens-earned: uint,
        registration-date: uint,
        contact-info: (string-ascii 128),
        is-active: bool
    }
)

(define-map volunteer-activities
    uint
    {
        activity-id: uint,
        volunteer: principal,
        activity-type: uint,
        skill-category: uint,
        description: (string-ascii 256),
        location: (string-ascii 64),
        duration-hours: uint,
        affected-people: uint,
        impact-score: uint,
        submitted-at: uint,
        verification-deadline: uint,
        verification-status: uint,
        reward-amount: uint,
        reward-distributed: bool
    }
)

(define-map activity-verifications
    uint
    {
        verification-id: uint,
        activity-id: uint,
        verifier: principal,
        verified: bool,
        verification-notes: (string-ascii 256),
        verification-time: uint,
        evidence-hash: (string-ascii 64)
    }
)

(define-map authorized-verifiers
    principal
    {
        verifier-name: (string-ascii 64),
        organization: (string-ascii 64),
        authorized-skills: (list 6 uint),
        verifications-completed: uint,
        reputation-score: uint,
        authorized-at: uint
    }
)

(define-map volunteer-skill-endorsements
    {volunteer: principal, skill: uint}
    {
        endorsements: uint,
        endorsed-by: (list 10 principal),
        skill-level: uint,
        last-updated: uint
    }
)

(define-map monthly-leaderboard
    {month: uint, year: uint}
    {
        top-volunteers: (list 10 principal),
        total-activities: uint,
        total-rewards: uint
    }
)

;; Private Functions
(define-private (min (a uint) (b uint))
    (if (<= a b) a b)
)

(define-private (is-valid-skill (skill uint))
    (and (>= skill SKILL-MEDICAL) (<= skill SKILL-GENERAL))
)

(define-private (is-valid-activity-type (activity-type uint))
    (and (>= activity-type ACTIVITY-EMERGENCY-RESPONSE) (<= activity-type ACTIVITY-COMMUNITY-SUPPORT))
)

(define-private (calculate-reward-multiplier (skill-category uint))
    (if (is-eq skill-category SKILL-MEDICAL) MEDICAL-MULTIPLIER
    (if (is-eq skill-category SKILL-RESCUE) RESCUE-MULTIPLIER
    (if (is-eq skill-category SKILL-LOGISTICS) LOGISTICS-MULTIPLIER
    (if (is-eq skill-category SKILL-COMMUNICATION) COMMUNICATION-MULTIPLIER
    (if (is-eq skill-category SKILL-CONSTRUCTION) CONSTRUCTION-MULTIPLIER
    GENERAL-MULTIPLIER)))))
)

(define-private (calculate-activity-reward 
    (base-amount uint) 
    (skill-category uint) 
    (duration-hours uint) 
    (impact-score uint))
    (let ((multiplier (calculate-reward-multiplier skill-category))
          (duration-factor (min duration-hours u8))  ;; Cap at 8 hours
          (impact-factor (min impact-score u10)))     ;; Cap at 10
        (/ (* base-amount multiplier duration-factor impact-factor) u10000)
    )
)

(define-private (update-volunteer-stats (volunteer principal) (verified bool))
    (match (map-get? volunteers volunteer)
        volunteer-data
        (let ((new-total (+ (get total-activities volunteer-data) u1))
              (new-verified (if verified 
                              (+ (get verified-activities volunteer-data) u1)
                              (get verified-activities volunteer-data))))
            (map-set volunteers volunteer
                (merge volunteer-data {
                    total-activities: new-total,
                    verified-activities: new-verified,
                    reputation-score: (if (> new-total u0) (/ (* new-verified u100) new-total) u0)
                })
            )
            true
        )
        false
    )
)

(define-private (distribute-tokens (recipient principal) (amount uint))
    (if (and (> amount u0) (>= (var-get contract-token-balance) amount))
        (begin
            (try! (ft-mint? disaster-response-token amount recipient))
            (var-set contract-token-balance (- (var-get contract-token-balance) amount))
            (var-set total-tokens-distributed (+ (var-get total-tokens-distributed) amount))
            (ok amount)
        )
        ERR-INSUFFICIENT-BALANCE
    )
)

;; Public Functions

;; Register as volunteer
(define-public (register-volunteer 
    (name (string-ascii 64)) 
    (skills (list 6 uint)) 
    (experience-level uint) 
    (contact-info (string-ascii 128)))
    (let ((volunteer-id (+ (var-get volunteer-counter) u1)))
        ;; Validate skills
        (asserts! (> (len name) u0) ERR-INVALID-SKILL)
        (asserts! (and (> experience-level u0) (<= experience-level u5)) ERR-INVALID-SKILL)
        
        ;; Check if already registered
        (asserts! (is-none (map-get? volunteers tx-sender)) ERR-ALREADY-EXISTS)
        
        (var-set volunteer-counter volunteer-id)
        (map-set volunteers tx-sender {
            volunteer-id: volunteer-id,
            name: name,
            skills: skills,
            experience-level: experience-level,
            total-activities: u0,
            verified-activities: u0,
            reputation-score: u0,
            tokens-earned: u0,
            registration-date: stacks-block-height,
            contact-info: contact-info,
            is-active: true
        })
        
        ;; Initialize skill endorsements (simplified approach)
        ;; Note: In a production environment, skill endorsements would be initialized on-demand
        
        (ok volunteer-id)
    )
)

;; Authorize verifier (only contract owner)
(define-public (authorize-verifier 
    (verifier principal) 
    (verifier-name (string-ascii 64)) 
    (organization (string-ascii 64))
    (authorized-skills (list 6 uint)))
    (begin
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-OWNER-ONLY)
        (map-set authorized-verifiers verifier {
            verifier-name: verifier-name,
            organization: organization,
            authorized-skills: authorized-skills,
            verifications-completed: u0,
            reputation-score: u100,
            authorized-at: stacks-block-height
        })
        (ok true)
    )
)

;; Report volunteer activity
(define-public (report-activity 
    (activity-type uint)
    (skill-category uint)
    (description (string-ascii 256))
    (location (string-ascii 64))
    (duration-hours uint)
    (affected-people uint)
    (impact-score uint))
    (let ((activity-id (+ (var-get activity-counter) u1)))
        ;; Validate inputs
        (asserts! (is-valid-activity-type activity-type) ERR-INVALID-SKILL)
        (asserts! (is-valid-skill skill-category) ERR-INVALID-SKILL)
        (asserts! (> duration-hours u0) ERR-INVALID-AMOUNT)
        (asserts! (and (>= impact-score u1) (<= impact-score u10)) ERR-INVALID-AMOUNT)
        
        ;; Check if volunteer is registered
        (asserts! (is-some (map-get? volunteers tx-sender)) ERR-NOT-FOUND)
        
        ;; Calculate reward amount
        (let ((reward-amount (calculate-activity-reward 
                              BASE-REWARD-AMOUNT 
                              skill-category 
                              duration-hours 
                              impact-score)))
            
            (var-set activity-counter activity-id)
            (map-set volunteer-activities activity-id {
                activity-id: activity-id,
                volunteer: tx-sender,
                activity-type: activity-type,
                skill-category: skill-category,
                description: description,
                location: location,
                duration-hours: duration-hours,
                affected-people: affected-people,
                impact-score: impact-score,
                submitted-at: stacks-block-height,
                verification-deadline: (+ stacks-block-height u1008), ;; ~1 week
                verification-status: VERIFICATION-PENDING,
                reward-amount: reward-amount,
                reward-distributed: false
            })
            
            ;; Update volunteer stats
            (update-volunteer-stats tx-sender false)
            (ok activity-id)
        )
    )
)

;; Verify volunteer activity
(define-public (verify-activity 
    (activity-id uint) 
    (verified bool) 
    (verification-notes (string-ascii 256))
    (evidence-hash (string-ascii 64)))
    (let ((verification-id (+ (var-get verification-counter) u1)))
        ;; Check if verifier is authorized
        (asserts! (is-some (map-get? authorized-verifiers tx-sender)) ERR-UNAUTHORIZED-VERIFIER)
        
        ;; Get activity details
        (match (map-get? volunteer-activities activity-id)
            activity-data
            (begin
                ;; Check if activity is still pending and not expired
                (asserts! (is-eq (get verification-status activity-data) VERIFICATION-PENDING) ERR-ALREADY-VERIFIED)
                (asserts! (<= stacks-block-height (get verification-deadline activity-data)) ERR-ACTIVITY-EXPIRED)
                
                ;; Record verification
                (var-set verification-counter verification-id)
                (map-set activity-verifications verification-id {
                    verification-id: verification-id,
                    activity-id: activity-id,
                    verifier: tx-sender,
                    verified: verified,
                    verification-notes: verification-notes,
                    verification-time: stacks-block-height,
                    evidence-hash: evidence-hash
                })
                
                ;; Update activity status
                (map-set volunteer-activities activity-id
                    (merge activity-data {
                        verification-status: (if verified VERIFICATION-APPROVED VERIFICATION-REJECTED)
                    })
                )
                
                ;; If verified, distribute tokens
                (if verified
                    (begin
                        (try! (distribute-tokens (get volunteer activity-data) (get reward-amount activity-data)))
                        
                        ;; Update volunteer token balance
                        (match (map-get? volunteers (get volunteer activity-data))
                            volunteer-data
                            (map-set volunteers (get volunteer activity-data)
                                (merge volunteer-data {
                                    tokens-earned: (+ (get tokens-earned volunteer-data) (get reward-amount activity-data))
                                })
                            )
                            false
                        )
                        
                        ;; Mark reward as distributed
                        (map-set volunteer-activities activity-id
                            (merge activity-data { reward-distributed: true })
                        )
                        
                        ;; Update volunteer stats
                        (update-volunteer-stats (get volunteer activity-data) true)
                        (ok verification-id)
                    )
                    (begin
                        ;; Update volunteer stats for rejected activity
                        (update-volunteer-stats (get volunteer activity-data) false)
                        (ok verification-id)
                    )
                )
            )
            ERR-NOT-FOUND
        )
    )
)

;; Endorse volunteer skill
(define-public (endorse-volunteer-skill (volunteer principal) (skill uint))
    (begin
        ;; Validate skill
        (asserts! (is-valid-skill skill) ERR-INVALID-SKILL)
        
        ;; Check if volunteer exists
        (asserts! (is-some (map-get? volunteers volunteer)) ERR-NOT-FOUND)
        
        ;; Check if endorser is also a registered volunteer
        (asserts! (is-some (map-get? volunteers tx-sender)) ERR-UNAUTHORIZED-VERIFIER)
        
        ;; Update skill endorsement
        (match (map-get? volunteer-skill-endorsements {volunteer: volunteer, skill: skill})
            endorsement-data
            (let ((current-endorsers (get endorsed-by endorsement-data))
                  (already-endorsed (is-some (index-of? current-endorsers tx-sender))))
                (if (not already-endorsed)
                    (begin
                        (map-set volunteer-skill-endorsements 
                            {volunteer: volunteer, skill: skill}
                            (merge endorsement-data {
                                endorsements: (+ (get endorsements endorsement-data) u1),
                                endorsed-by: (unwrap! (as-max-len? (append current-endorsers tx-sender) u10) ERR-INVALID-AMOUNT),
                                last-updated: stacks-block-height
                            })
                        )
                        (ok true)
                    )
                    ERR-ALREADY-EXISTS
                )
            )
            ;; Initialize if doesn't exist
            (begin
                (map-set volunteer-skill-endorsements 
                    {volunteer: volunteer, skill: skill}
                    {
                        endorsements: u1,
                        endorsed-by: (list tx-sender),
                        skill-level: u1,
                        last-updated: stacks-block-height
                    }
                )
                (ok true)
            )
        )
    )
)

;; Read-only functions

;; Get volunteer profile
(define-read-only (get-volunteer-profile (volunteer principal))
    (map-get? volunteers volunteer)
)

;; Get activity details
(define-read-only (get-activity-details (activity-id uint))
    (map-get? volunteer-activities activity-id)
)

;; Get verification details
(define-read-only (get-verification-details (verification-id uint))
    (map-get? activity-verifications verification-id)
)

;; Get volunteer token balance
(define-read-only (get-token-balance (volunteer principal))
    (ft-get-balance disaster-response-token volunteer)
)

;; Get volunteer skill endorsements
(define-read-only (get-skill-endorsements (volunteer principal) (skill uint))
    (map-get? volunteer-skill-endorsements {volunteer: volunteer, skill: skill})
)

;; Get system statistics
(define-read-only (get-system-stats)
    {
        total-volunteers: (var-get volunteer-counter),
        total-activities: (var-get activity-counter),
        total-verifications: (var-get verification-counter),
        tokens-distributed: (var-get total-tokens-distributed),
        contract-balance: (var-get contract-token-balance)
    }
)

;; Check if user is authorized verifier
(define-read-only (is-authorized-verifier (verifier principal))
    (is-some (map-get? authorized-verifiers verifier))
)

;; Get verifier details
(define-read-only (get-verifier-details (verifier principal))
    (map-get? authorized-verifiers verifier)
)
