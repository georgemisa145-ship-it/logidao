;; LogiDAO - Decentralized Logistics DAO
;; A governance system for shipping cooperatives

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-member (err u101))
(define-constant err-already-member (err u102))
(define-constant err-invalid-proposal (err u103))
(define-constant err-already-voted (err u104))
(define-constant err-proposal-ended (err u105))
(define-constant err-proposal-active (err u106))
(define-constant err-insufficient-votes (err u107))
(define-constant err-shipment-not-found (err u108))
(define-constant err-invalid-status (err u109))
(define-constant err-unauthorized (err u110))
(define-constant err-route-exists (err u111))
(define-constant err-route-not-found (err u112))
(define-constant err-insufficient-funds (err u113))
(define-constant err-paused (err u114))
(define-constant err-invalid-role (err u115))

;; Member roles
(define-constant role-driver u1)
(define-constant role-manager u2)
(define-constant role-coordinator u3)

;; Shipment statuses
(define-constant status-pending u1)
(define-constant status-in-transit u2)
(define-constant status-delivered u3)
(define-constant status-cancelled u4)

;; Data Variables
(define-data-var member-count uint u0)
(define-data-var proposal-count uint u0)
(define-data-var shipment-count uint u0)
(define-data-var route-count uint u0)
(define-data-var contract-paused bool false)
(define-data-var treasury-balance uint u0)
(define-data-var min-voting-threshold uint u50)

;; Member data structure
(define-map members
  principal
  {
    name: (string-ascii 50),
    role: uint,
    reputation-score: uint,
    joined-at: uint,
    total-shipments: uint,
    active: bool
  }
)

;; Proposal data structure
(define-map proposals
  uint
  {
    proposer: principal,
    title: (string-ascii 200),
    description: (string-utf8 500),
    votes-for: uint,
    votes-against: uint,
    start-block: uint,
    end-block: uint,
    executed: bool,
    quorum: uint
  }
)

;; Vote tracking
(define-map votes
  { proposal-id: uint, voter: principal }
  { vote: bool }
)

;; Shipment data structure
(define-map shipments
  uint
  {
    route-id: uint,
    driver: principal,
    status: uint,
    created-at: uint,
    updated-at: uint,
    weight: uint,
    description: (string-utf8 200),
    revenue: uint
  }
)

;; Route data structure
(define-map routes
  uint
  {
    origin: (string-ascii 100),
    destination: (string-ascii 100),
    distance: uint,
    approved: bool,
    created-by: principal,
    active: bool
  }
)

;; Member reputation history
(define-map reputation-changes
  { member: principal, change-id: uint }
  { points: int, reason: (string-ascii 100), block-height: uint }
)

;; Read-only functions

(define-read-only (get-member (member principal))
  (map-get? members member)
)

(define-read-only (get-proposal (proposal-id uint))
  (map-get? proposals proposal-id)
)

(define-read-only (get-vote (proposal-id uint) (voter principal))
  (map-get? votes { proposal-id: proposal-id, voter: voter })
)

(define-read-only (get-shipment (shipment-id uint))
  (map-get? shipments shipment-id)
)

(define-read-only (get-route (route-id uint))
  (map-get? routes route-id)
)

(define-read-only (is-member (address principal))
  (match (map-get? members address)
    member (get active member)
    false
  )
)

(define-read-only (get-member-count)
  (var-get member-count)
)

(define-read-only (get-proposal-count)
  (var-get proposal-count)
)

(define-read-only (get-shipment-count)
  (var-get shipment-count)
)

(define-read-only (get-route-count)
  (var-get route-count)
)

(define-read-only (get-treasury-balance)
  (var-get treasury-balance)
)

(define-read-only (is-paused)
  (var-get contract-paused)
)

(define-read-only (get-voting-threshold)
  (var-get min-voting-threshold)
)

;; Private functions

(define-private (check-paused)
  (if (var-get contract-paused)
    err-paused
    (ok true)
  )
)

(define-private (validate-member (member principal))
  (if (is-member member)
    (ok true)
    err-not-member
  )
)

;; Public functions

;; Member management
(define-public (register-member (name (string-ascii 50)) (role uint))
  (let
    (
      (caller tx-sender)
    )
    (asserts! (not (is-member caller)) err-already-member)
    (asserts! (or (is-eq role role-driver) (or (is-eq role role-manager) (is-eq role role-coordinator))) err-invalid-role)
    (map-set members caller {
      name: name,
      role: role,
      reputation-score: u100,
      joined-at: stacks-block-height,
      total-shipments: u0,
      active: true
    })
    (var-set member-count (+ (var-get member-count) u1))
    (ok true)
  )
)

(define-public (update-member-role (member principal) (new-role uint))
  (let
    (
      (caller tx-sender)
      (member-data (unwrap! (map-get? members member) err-not-member))
    )
    (asserts! (is-eq caller contract-owner) err-owner-only)
    (asserts! (or (is-eq new-role role-driver) (or (is-eq new-role role-manager) (is-eq new-role role-coordinator))) err-invalid-role)
    (map-set members member (merge member-data { role: new-role }))
    (ok true)
  )
)

(define-public (deactivate-member (member principal))
  (let
    (
      (caller tx-sender)
      (member-data (unwrap! (map-get? members member) err-not-member))
    )
    (asserts! (is-eq caller contract-owner) err-owner-only)
    (map-set members member (merge member-data { active: false }))
    (ok true)
  )
)

;; Proposal management
(define-public (create-proposal (title (string-ascii 200)) (duration uint) (quorum uint))
  (let
    (
      (caller tx-sender)
      (proposal-id (+ (var-get proposal-count) u1))
    )
    (try! (check-paused))
    (try! (validate-member caller))
    (map-set proposals proposal-id {
      proposer: caller,
      title: title,
      description: u"",
      votes-for: u0,
      votes-against: u0,
      start-block: stacks-block-height,
      end-block: (+ stacks-block-height duration),
      executed: false,
      quorum: quorum
    })
    (var-set proposal-count proposal-id)
    (ok proposal-id)
  )
)

(define-public (vote-on-proposal (proposal-id uint) (vote-for bool))
  (let
    (
      (caller tx-sender)
      (proposal (unwrap! (map-get? proposals proposal-id) err-invalid-proposal))
    )
    (try! (check-paused))
    (try! (validate-member caller))
    (asserts! (is-none (map-get? votes { proposal-id: proposal-id, voter: caller })) err-already-voted)
    (asserts! (<= stacks-block-height (get end-block proposal)) err-proposal-ended)
    (map-set votes { proposal-id: proposal-id, voter: caller } { vote: vote-for })
    (if vote-for
      (map-set proposals proposal-id (merge proposal { votes-for: (+ (get votes-for proposal) u1) }))
      (map-set proposals proposal-id (merge proposal { votes-against: (+ (get votes-against proposal) u1) }))
    )
    (ok true)
  )
)

(define-public (execute-proposal (proposal-id uint))
  (let
    (
      (caller tx-sender)
      (proposal (unwrap! (map-get? proposals proposal-id) err-invalid-proposal))
      (total-votes (+ (get votes-for proposal) (get votes-against proposal)))
    )
    (asserts! (> stacks-block-height (get end-block proposal)) err-proposal-active)
    (asserts! (not (get executed proposal)) err-invalid-proposal)
    (asserts! (>= total-votes (get quorum proposal)) err-insufficient-votes)
    (asserts! (> (get votes-for proposal) (get votes-against proposal)) err-insufficient-votes)
    (map-set proposals proposal-id (merge proposal { executed: true }))
    (ok true)
  )
)

;; Shipment management
(define-public (create-shipment (route-id uint) (weight uint) (description (string-utf8 200)))
  (let
    (
      (caller tx-sender)
      (shipment-id (+ (var-get shipment-count) u1))
      (route (unwrap! (map-get? routes route-id) err-route-not-found))
      (member-data (unwrap! (map-get? members caller) err-not-member))
    )
    (try! (check-paused))
    (asserts! (get approved route) err-route-not-found)
    (asserts! (get active route) err-route-not-found)
    (map-set shipments shipment-id {
      route-id: route-id,
      driver: caller,
      status: status-pending,
      created-at: stacks-block-height,
      updated-at: stacks-block-height,
      weight: weight,
      description: description,
      revenue: u0
    })
    (map-set members caller (merge member-data { total-shipments: (+ (get total-shipments member-data) u1) }))
    (var-set shipment-count shipment-id)
    (ok shipment-id)
  )
)

(define-public (update-shipment-status (shipment-id uint) (new-status uint))
  (let
    (
      (caller tx-sender)
      (shipment (unwrap! (map-get? shipments shipment-id) err-shipment-not-found))
    )
    (try! (check-paused))
    (asserts! (is-eq caller (get driver shipment)) err-unauthorized)
    (asserts! (or (is-eq new-status status-pending) 
                 (or (is-eq new-status status-in-transit) 
                     (or (is-eq new-status status-delivered) 
                         (is-eq new-status status-cancelled)))) err-invalid-status)
    (map-set shipments shipment-id (merge shipment { 
      status: new-status,
      updated-at: stacks-block-height
    }))
    (ok true)
  )
)

(define-public (complete-shipment (shipment-id uint) (revenue uint))
  (let
    (
      (caller tx-sender)
      (shipment (unwrap! (map-get? shipments shipment-id) err-shipment-not-found))
      (driver (get driver shipment))
      (member-data (unwrap! (map-get? members driver) err-not-member))
    )
    (try! (check-paused))
    (asserts! (is-eq caller driver) err-unauthorized)
    (asserts! (is-eq (get status shipment) status-in-transit) err-invalid-status)
    (map-set shipments shipment-id (merge shipment { 
      status: status-delivered,
      updated-at: stacks-block-height,
      revenue: revenue
    }))
    (map-set members driver (merge member-data { 
      reputation-score: (+ (get reputation-score member-data) u10)
    }))
    (var-set treasury-balance (+ (var-get treasury-balance) revenue))
    (ok true)
  )
)

;; Route management
(define-public (create-route (origin (string-ascii 100)) (destination (string-ascii 100)) (distance uint))
  (let
    (
      (caller tx-sender)
      (route-id (+ (var-get route-count) u1))
    )
    (try! (check-paused))
    (try! (validate-member caller))
    (map-set routes route-id {
      origin: origin,
      destination: destination,
      distance: distance,
      approved: false,
      created-by: caller,
      active: true
    })
    (var-set route-count route-id)
    (ok route-id)
  )
)

(define-public (approve-route (route-id uint))
  (let
    (
      (caller tx-sender)
      (route (unwrap! (map-get? routes route-id) err-route-not-found))
    )
    (asserts! (is-eq caller contract-owner) err-owner-only)
    (map-set routes route-id (merge route { approved: true }))
    (ok true)
  )
)

(define-public (deactivate-route (route-id uint))
  (let
    (
      (caller tx-sender)
      (route (unwrap! (map-get? routes route-id) err-route-not-found))
    )
    (asserts! (is-eq caller contract-owner) err-owner-only)
    (map-set routes route-id (merge route { active: false }))
    (ok true)
  )
)

;; Reputation management
(define-public (adjust-reputation (member principal) (points int) (reason (string-ascii 100)))
  (let
    (
      (caller tx-sender)
      (member-data (unwrap! (map-get? members member) err-not-member))
      (current-score (get reputation-score member-data))
      (new-score (if (< points 0)
                    (if (> (to-uint (- 0 points)) current-score)
                      u0
                      (- current-score (to-uint (- 0 points))))
                    (+ current-score (to-uint points))))
    )
    (asserts! (is-eq caller contract-owner) err-owner-only)
    (map-set members member (merge member-data { reputation-score: new-score }))
    (ok true)
  )
)

;; Treasury management
(define-public (distribute-revenue (member principal) (amount uint))
  (let
    (
      (caller tx-sender)
      (current-balance (var-get treasury-balance))
    )
    (try! (check-paused))
    (asserts! (is-eq caller contract-owner) err-owner-only)
    (asserts! (>= current-balance amount) err-insufficient-funds)
    (try! (validate-member member))
    (var-set treasury-balance (- current-balance amount))
    (ok true)
  )
)

(define-public (add-to-treasury (amount uint))
  (let
    (
      (caller tx-sender)
    )
    (try! (check-paused))
    (try! (validate-member caller))
    (var-set treasury-balance (+ (var-get treasury-balance) amount))
    (ok true)
  )
)

;; Administrative functions
(define-public (pause-contract)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set contract-paused true)
    (ok true)
  )
)

(define-public (resume-contract)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set contract-paused false)
    (ok true)
  )
)

(define-public (update-voting-threshold (new-threshold uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set min-voting-threshold new-threshold)
    (ok true)
  )
)

;; Initialize contract
(begin
  (map-set members contract-owner {
    name: "Contract Admin",
    role: role-manager,
    reputation-score: u100,
    joined-at: stacks-block-height,
    total-shipments: u0,
    active: true
  })
  (var-set member-count u1)
)

;; title: logidao
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;

