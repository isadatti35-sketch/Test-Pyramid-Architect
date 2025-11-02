;; unit-to-integration-balancer
;; Rebalances test assertions across different layers of the testing pyramid
;; Ensures optimal distribution between unit, integration, and e2e tests

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-invalid-layer (err u101))
(define-constant err-test-not-found (err u102))
(define-constant err-test-exists (err u103))
(define-constant err-invalid-complexity (err u104))
(define-constant err-invalid-count (err u105))

;; Test layer types
(define-constant layer-unit u1)
(define-constant layer-integration u2)
(define-constant layer-e2e u3)

;; Ideal pyramid ratios (percentages)
(define-constant ideal-unit-ratio u70)
(define-constant ideal-integration-ratio u20)
(define-constant ideal-e2e-ratio u10)

;; Data Variables
(define-data-var total-tests uint u0)
(define-data-var total-rebalances uint u0)
(define-data-var next-test-id uint u1)

;; Data Maps
(define-map tests
  { test-id: uint }
  {
    name: (string-ascii 64),
    current-layer: uint,
    complexity-score: uint,
    assertion-count: uint,
    suggested-layer: uint,
    created-by: principal,
    created-at: uint,
    last-modified: uint
  }
)

(define-map layer-counts
  { layer: uint }
  { count: uint }
)

(define-map rebalance-history
  { rebalance-id: uint }
  {
    test-id: uint,
    from-layer: uint,
    to-layer: uint,
    reason: (string-ascii 128),
    executed-by: principal,
    executed-at: uint
  }
)

(define-map user-stats
  { user: principal }
  {
    tests-registered: uint,
    rebalances-performed: uint,
    last-activity: uint
  }
)

;; Initialize layer counts
(map-set layer-counts { layer: layer-unit } { count: u0 })
(map-set layer-counts { layer: layer-integration } { count: u0 })
(map-set layer-counts { layer: layer-e2e } { count: u0 })

;; Read-only functions

(define-read-only (get-test (test-id uint))
  (ok (map-get? tests { test-id: test-id }))
)

(define-read-only (get-layer-count (layer uint))
  (ok (default-to { count: u0 } (map-get? layer-counts { layer: layer })))
)

(define-read-only (get-total-tests)
  (ok (var-get total-tests))
)

(define-read-only (get-pyramid-balance)
  (let
    (
      (total (var-get total-tests))
      (unit-count (get count (default-to { count: u0 } (map-get? layer-counts { layer: layer-unit }))))
      (integration-count (get count (default-to { count: u0 } (map-get? layer-counts { layer: layer-integration }))))
      (e2e-count (get count (default-to { count: u0 } (map-get? layer-counts { layer: layer-e2e }))))
    )
    (if (is-eq total u0)
      (ok { 
        unit-percentage: u0,
        integration-percentage: u0,
        e2e-percentage: u0,
        balance-score: u100,
        is-healthy: true
      })
      (let
        (
          (unit-pct (/ (* unit-count u100) total))
          (integration-pct (/ (* integration-count u100) total))
          (e2e-pct (/ (* e2e-count u100) total))
          (unit-diff (if (> unit-pct ideal-unit-ratio) (- unit-pct ideal-unit-ratio) (- ideal-unit-ratio unit-pct)))
          (integration-diff (if (> integration-pct ideal-integration-ratio) (- integration-pct ideal-integration-ratio) (- ideal-integration-ratio integration-pct)))
          (e2e-diff (if (> e2e-pct ideal-e2e-ratio) (- e2e-pct ideal-e2e-ratio) (- ideal-e2e-ratio e2e-pct)))
          (total-diff (+ (+ unit-diff integration-diff) e2e-diff))
          (balance-score (if (> total-diff u100) u0 (- u100 total-diff)))
        )
        (ok {
          unit-percentage: unit-pct,
          integration-percentage: integration-pct,
          e2e-percentage: e2e-pct,
          balance-score: balance-score,
          is-healthy: (>= balance-score u80)
        })
      )
    )
  )
)

(define-read-only (calculate-suggested-layer (complexity-score uint) (assertion-count uint))
  (if (<= complexity-score u3)
    (ok layer-unit)
    (if (<= complexity-score u6)
      (ok layer-integration)
      (ok layer-e2e)
    )
  )
)

(define-read-only (get-user-stats (user principal))
  (ok (map-get? user-stats { user: user }))
)

(define-read-only (get-rebalance-history (rebalance-id uint))
  (ok (map-get? rebalance-history { rebalance-id: rebalance-id }))
)

;; Public functions

(define-public (register-test (name (string-ascii 64)) (current-layer uint) (complexity-score uint) (assertion-count uint))
  (let
    (
      (test-id (var-get next-test-id))
      (suggested-layer-result (unwrap! (calculate-suggested-layer complexity-score assertion-count) err-invalid-complexity))
    )
    (asserts! (or (or (is-eq current-layer layer-unit) (is-eq current-layer layer-integration)) (is-eq current-layer layer-e2e)) err-invalid-layer)
    (asserts! (> assertion-count u0) err-invalid-count)
    (asserts! (<= complexity-score u10) err-invalid-complexity)
    
    ;; Store test information
    (map-set tests
      { test-id: test-id }
      {
        name: name,
        current-layer: current-layer,
        complexity-score: complexity-score,
        assertion-count: assertion-count,
        suggested-layer: suggested-layer-result,
        created-by: tx-sender,
        created-at: stacks-block-height,
        last-modified: stacks-block-height
      }
    )
    
    ;; Update layer count
    (let
      (
        (current-count (get count (default-to { count: u0 } (map-get? layer-counts { layer: current-layer }))))
      )
      (map-set layer-counts { layer: current-layer } { count: (+ current-count u1) })
    )
    
    ;; Update totals
    (var-set total-tests (+ (var-get total-tests) u1))
    (var-set next-test-id (+ test-id u1))
    
    ;; Update user stats
    (let
      (
        (current-stats (default-to 
          { tests-registered: u0, rebalances-performed: u0, last-activity: u0 }
          (map-get? user-stats { user: tx-sender })
        ))
      )
      (map-set user-stats
        { user: tx-sender }
        {
          tests-registered: (+ (get tests-registered current-stats) u1),
          rebalances-performed: (get rebalances-performed current-stats),
          last-activity: stacks-block-height
        }
      )
    )
    
    (ok test-id)
  )
)

(define-public (rebalance-test (test-id uint) (new-layer uint) (reason (string-ascii 128)))
  (let
    (
      (test-data (unwrap! (map-get? tests { test-id: test-id }) err-test-not-found))
      (old-layer (get current-layer test-data))
      (rebalance-id (var-get total-rebalances))
    )
    (asserts! (or (or (is-eq new-layer layer-unit) (is-eq new-layer layer-integration)) (is-eq new-layer layer-e2e)) err-invalid-layer)
    (asserts! (not (is-eq old-layer new-layer)) err-invalid-layer)
    
    ;; Update test layer
    (map-set tests
      { test-id: test-id }
      (merge test-data { 
        current-layer: new-layer,
        last-modified: stacks-block-height
      })
    )
    
    ;; Update layer counts
    (let
      (
        (old-count (get count (default-to { count: u0 } (map-get? layer-counts { layer: old-layer }))))
        (new-count (get count (default-to { count: u0 } (map-get? layer-counts { layer: new-layer }))))
      )
      (map-set layer-counts { layer: old-layer } { count: (- old-count u1) })
      (map-set layer-counts { layer: new-layer } { count: (+ new-count u1) })
    )
    
    ;; Record rebalance history
    (map-set rebalance-history
      { rebalance-id: rebalance-id }
      {
        test-id: test-id,
        from-layer: old-layer,
        to-layer: new-layer,
        reason: reason,
        executed-by: tx-sender,
        executed-at: stacks-block-height
      }
    )
    
    ;; Update totals and user stats
    (var-set total-rebalances (+ rebalance-id u1))
    
    (let
      (
        (current-stats (default-to 
          { tests-registered: u0, rebalances-performed: u0, last-activity: u0 }
          (map-get? user-stats { user: tx-sender })
        ))
      )
      (map-set user-stats
        { user: tx-sender }
        {
          tests-registered: (get tests-registered current-stats),
          rebalances-performed: (+ (get rebalances-performed current-stats) u1),
          last-activity: stacks-block-height
        }
      )
    )
    
    (ok rebalance-id)
  )
)

(define-public (update-test-metrics (test-id uint) (complexity-score uint) (assertion-count uint))
  (let
    (
      (test-data (unwrap! (map-get? tests { test-id: test-id }) err-test-not-found))
      (suggested-layer (unwrap! (calculate-suggested-layer complexity-score assertion-count) err-invalid-complexity))
    )
    (asserts! (<= complexity-score u10) err-invalid-complexity)
    (asserts! (> assertion-count u0) err-invalid-count)
    
    (map-set tests
      { test-id: test-id }
      (merge test-data {
        complexity-score: complexity-score,
        assertion-count: assertion-count,
        suggested-layer: suggested-layer,
        last-modified: stacks-block-height
      })
    )
    
    (ok true)
  )
)

;; title: unit-to-integration-balancer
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

