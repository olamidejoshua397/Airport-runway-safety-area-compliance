;; title: runway-safety-monitor
;; version: 1.0.0
;; summary: Runway safety area compliance monitoring for FAA standards
;; description: Monitors runway safety zones, tracks object penetrations, coordinates removal, and ensures FAA compliance

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-invalid-status (err u103))
(define-constant err-unauthorized (err u104))
(define-constant err-invalid-data (err u105))

;; Status constants for work orders
(define-constant status-pending u1)
(define-constant status-in-progress u2)
(define-constant status-completed u3)
(define-constant status-verified u4)

;; Severity levels for penetrations
(define-constant severity-low u1)
(define-constant severity-medium u2)
(define-constant severity-high u3)
(define-constant severity-critical u4)

;; Object type constants
(define-constant object-equipment u1)
(define-constant object-debris u2)
(define-constant object-wildlife u3)
(define-constant object-vegetation u4)
(define-constant object-structure u5)

;; Data Variables
(define-data-var next-safety-area-id uint u1)
(define-data-var next-penetration-id uint u1)
(define-data-var next-work-order-id uint u1)
(define-data-var next-certification-id uint u1)
(define-data-var total-safety-areas uint u0)
(define-data-var total-penetrations uint u0)
(define-data-var total-work-orders uint u0)
(define-data-var active-violations uint u0)

;; Data Maps

;; Runway safety area definitions
(define-map safety-areas
  { area-id: uint }
  {
    runway-id: (string-ascii 20),
    length-meters: uint,
    width-meters: uint,
    faa-standard: (string-ascii 50),
    airport-code: (string-ascii 10),
    created-at: uint,
    active: bool,
    operator: principal
  }
)

;; Object penetration records
(define-map penetrations
  { penetration-id: uint }
  {
    area-id: uint,
    object-type: uint,
    severity: uint,
    location-x: uint,
    location-y: uint,
    detected-at: uint,
    resolved: bool,
    resolved-at: (optional uint),
    reporter: principal,
    description: (string-ascii 200)
  }
)

;; Removal work orders
(define-map work-orders
  { work-order-id: uint }
  {
    penetration-id: uint,
    priority: uint,
    status: uint,
    assigned-crew: principal,
    created-at: uint,
    started-at: (optional uint),
    completed-at: (optional uint),
    deadline: uint,
    notes: (string-ascii 200)
  }
)

;; Compliance certifications
(define-map certifications
  { certification-id: uint }
  {
    area-id: uint,
    inspector: principal,
    certification-date: uint,
    expiry-date: uint,
    compliant: bool,
    violations-found: uint,
    notes: (string-ascii 200)
  }
)

;; Clearance standards
(define-map clearance-standards
  { area-id: uint, standard-id: uint }
  {
    parameter: (string-ascii 50),
    required-value: uint,
    current-value: uint,
    compliant: bool,
    last-checked: uint
  }
)

;; Area penetration index
(define-map area-penetrations
  { area-id: uint, index: uint }
  { penetration-id: uint }
)

(define-map area-penetration-count
  { area-id: uint }
  { count: uint }
)

;; Authorization for inspectors
(define-map authorized-inspectors
  { inspector: principal }
  { authorized: bool, certification-number: (string-ascii 50) }
)

;; Public Functions

;; Register a new runway safety area
(define-public (register-safety-area
  (runway-id (string-ascii 20))
  (length-meters uint)
  (width-meters uint)
  (faa-standard (string-ascii 50))
  (airport-code (string-ascii 10)))
  (let
    (
      (area-id (var-get next-safety-area-id))
    )
    (asserts! (> length-meters u0) err-invalid-data)
    (asserts! (> width-meters u0) err-invalid-data)
    (map-set safety-areas
      { area-id: area-id }
      {
        runway-id: runway-id,
        length-meters: length-meters,
        width-meters: width-meters,
        faa-standard: faa-standard,
        airport-code: airport-code,
        created-at: stacks-block-height,
        active: true,
        operator: tx-sender
      }
    )
    (var-set next-safety-area-id (+ area-id u1))
    (var-set total-safety-areas (+ (var-get total-safety-areas) u1))
    (map-set area-penetration-count
      { area-id: area-id }
      { count: u0 }
    )
    (ok area-id)
  )
)

;; Report an object penetration
(define-public (report-penetration
  (area-id uint)
  (object-type uint)
  (severity uint)
  (location-x uint)
  (location-y uint)
  (description (string-ascii 200)))
  (let
    (
      (penetration-id (var-get next-penetration-id))
      (area (unwrap! (map-get? safety-areas { area-id: area-id }) err-not-found))
      (pen-count-data (unwrap! (map-get? area-penetration-count { area-id: area-id }) err-not-found))
      (current-count (get count pen-count-data))
    )
    (asserts! (get active area) err-invalid-status)
    (asserts! (<= severity severity-critical) err-invalid-data)
    (asserts! (<= object-type object-structure) err-invalid-data)
    (map-set penetrations
      { penetration-id: penetration-id }
      {
        area-id: area-id,
        object-type: object-type,
        severity: severity,
        location-x: location-x,
        location-y: location-y,
        detected-at: stacks-block-height,
        resolved: false,
        resolved-at: none,
        reporter: tx-sender,
        description: description
      }
    )
    (map-set area-penetrations
      { area-id: area-id, index: current-count }
      { penetration-id: penetration-id }
    )
    (map-set area-penetration-count
      { area-id: area-id }
      { count: (+ current-count u1) }
    )
    (var-set next-penetration-id (+ penetration-id u1))
    (var-set total-penetrations (+ (var-get total-penetrations) u1))
    (var-set active-violations (+ (var-get active-violations) u1))
    (ok penetration-id)
  )
)

;; Create removal work order
(define-public (create-work-order
  (penetration-id uint)
  (priority uint)
  (assigned-crew principal)
  (deadline uint)
  (notes (string-ascii 200)))
  (let
    (
      (work-order-id (var-get next-work-order-id))
      (penetration (unwrap! (map-get? penetrations { penetration-id: penetration-id }) err-not-found))
      (area (unwrap! (map-get? safety-areas { area-id: (get area-id penetration) }) err-not-found))
    )
    (asserts! (or (is-eq tx-sender contract-owner) (is-eq tx-sender (get operator area))) err-unauthorized)
    (asserts! (not (get resolved penetration)) err-invalid-status)
    (asserts! (> deadline stacks-block-height) err-invalid-data)
    (map-set work-orders
      { work-order-id: work-order-id }
      {
        penetration-id: penetration-id,
        priority: priority,
        status: status-pending,
        assigned-crew: assigned-crew,
        created-at: stacks-block-height,
        started-at: none,
        completed-at: none,
        deadline: deadline,
        notes: notes
      }
    )
    (var-set next-work-order-id (+ work-order-id u1))
    (var-set total-work-orders (+ (var-get total-work-orders) u1))
    (ok work-order-id)
  )
)

;; Update work order status
(define-public (update-work-order-status
  (work-order-id uint)
  (new-status uint))
  (let
    (
      (work-order (unwrap! (map-get? work-orders { work-order-id: work-order-id }) err-not-found))
    )
    (asserts! (or 
      (is-eq tx-sender contract-owner)
      (is-eq tx-sender (get assigned-crew work-order))) err-unauthorized)
    (asserts! (<= new-status status-verified) err-invalid-status)
    (map-set work-orders
      { work-order-id: work-order-id }
      (merge work-order {
        status: new-status,
        started-at: (if (is-eq new-status status-in-progress)
          (some stacks-block-height)
          (get started-at work-order)),
        completed-at: (if (is-eq new-status status-completed)
          (some stacks-block-height)
          (get completed-at work-order))
      })
    )
    (ok true)
  )
)

;; Mark penetration as resolved
(define-public (resolve-penetration
  (penetration-id uint))
  (let
    (
      (penetration (unwrap! (map-get? penetrations { penetration-id: penetration-id }) err-not-found))
      (area (unwrap! (map-get? safety-areas { area-id: (get area-id penetration) }) err-not-found))
    )
    (asserts! (or (is-eq tx-sender contract-owner) (is-eq tx-sender (get operator area))) err-unauthorized)
    (asserts! (not (get resolved penetration)) err-invalid-status)
    (map-set penetrations
      { penetration-id: penetration-id }
      (merge penetration {
        resolved: true,
        resolved-at: (some stacks-block-height)
      })
    )
    (var-set active-violations (- (var-get active-violations) u1))
    (ok true)
  )
)

;; Record compliance certification (inspector only)
(define-public (certify-compliance
  (area-id uint)
  (expiry-blocks uint)
  (compliant bool)
  (violations-found uint)
  (notes (string-ascii 200)))
  (let
    (
      (certification-id (var-get next-certification-id))
      (area (unwrap! (map-get? safety-areas { area-id: area-id }) err-not-found))
      (is-authorized (default-to false (get authorized (map-get? authorized-inspectors { inspector: tx-sender }))))
    )
    (asserts! (or (is-eq tx-sender contract-owner) is-authorized) err-unauthorized)
    (map-set certifications
      { certification-id: certification-id }
      {
        area-id: area-id,
        inspector: tx-sender,
        certification-date: stacks-block-height,
        expiry-date: (+ stacks-block-height expiry-blocks),
        compliant: compliant,
        violations-found: violations-found,
        notes: notes
      }
    )
    (var-set next-certification-id (+ certification-id u1))
    (ok certification-id)
  )
)

;; Set clearance standard for an area
(define-public (set-clearance-standard
  (area-id uint)
  (standard-id uint)
  (parameter (string-ascii 50))
  (required-value uint)
  (current-value uint))
  (let
    (
      (area (unwrap! (map-get? safety-areas { area-id: area-id }) err-not-found))
    )
    (asserts! (or (is-eq tx-sender contract-owner) (is-eq tx-sender (get operator area))) err-unauthorized)
    (map-set clearance-standards
      { area-id: area-id, standard-id: standard-id }
      {
        parameter: parameter,
        required-value: required-value,
        current-value: current-value,
        compliant: (>= current-value required-value),
        last-checked: stacks-block-height
      }
    )
    (ok true)
  )
)

;; Authorize inspector
(define-public (authorize-inspector
  (inspector principal)
  (certification-number (string-ascii 50)))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set authorized-inspectors
      { inspector: inspector }
      { authorized: true, certification-number: certification-number }
    )
    (ok true)
  )
)

;; Revoke inspector authorization
(define-public (revoke-inspector (inspector principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set authorized-inspectors
      { inspector: inspector }
      { authorized: false, certification-number: "" }
    )
    (ok true)
  )
)

;; Read-Only Functions

;; Get safety area information
(define-read-only (get-safety-area (area-id uint))
  (map-get? safety-areas { area-id: area-id })
)

;; Get penetration information
(define-read-only (get-penetration (penetration-id uint))
  (map-get? penetrations { penetration-id: penetration-id })
)

;; Get work order information
(define-read-only (get-work-order (work-order-id uint))
  (map-get? work-orders { work-order-id: work-order-id })
)

;; Get certification information
(define-read-only (get-certification (certification-id uint))
  (map-get? certifications { certification-id: certification-id })
)

;; Get clearance standard
(define-read-only (get-clearance-standard (area-id uint) (standard-id uint))
  (map-get? clearance-standards { area-id: area-id, standard-id: standard-id })
)

;; Get area penetration by index
(define-read-only (get-area-penetration (area-id uint) (index uint))
  (map-get? area-penetrations { area-id: area-id, index: index })
)

;; Get area penetration count
(define-read-only (get-area-penetration-count (area-id uint))
  (map-get? area-penetration-count { area-id: area-id })
)

;; Check if inspector is authorized
(define-read-only (is-authorized-inspector (inspector principal))
  (default-to false (get authorized (map-get? authorized-inspectors { inspector: inspector })))
)

;; Get system statistics
(define-read-only (get-statistics)
  {
    total-safety-areas: (var-get total-safety-areas),
    total-penetrations: (var-get total-penetrations),
    total-work-orders: (var-get total-work-orders),
    active-violations: (var-get active-violations)
  }
)

;; Get contract owner
(define-read-only (get-contract-owner)
  contract-owner
)

