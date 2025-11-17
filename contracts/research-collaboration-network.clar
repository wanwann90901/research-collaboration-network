;; Research Collaboration Network Smart Contract
;; A decentralized platform for researchers to earn tokens by contributing open datasets

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-already-exists (err u103))
(define-constant err-invalid-params (err u104))
(define-constant err-insufficient-balance (err u105))
(define-constant err-already-validated (err u106))
(define-constant err-cannot-validate-own (err u107))
(define-constant err-invalid-category (err u108))
(define-constant err-reward-pool-empty (err u109))
(define-constant err-claim-too-soon (err u110))

;; Data Variables
(define-data-var dataset-id-nonce uint u0)
(define-data-var total-datasets uint u0)
(define-data-var reward-pool uint u1000000)
(define-data-var base-reward uint u100)
(define-data-var validation-threshold uint u3)
(define-data-var min-claim-interval uint u144) ;; blocks between claims

;; Research Categories
(define-constant category-biology u1)
(define-constant category-chemistry u2)
(define-constant category-physics u3)
(define-constant category-computer-science u4)
(define-constant category-medicine u5)
(define-constant category-social-science u6)

;; Data Maps

;; Dataset storage with comprehensive metadata
(define-map datasets
  { dataset-id: uint }
  {
    contributor: principal,
    title: (string-ascii 100),
    description: (string-utf8 500),
    category: uint,
    access-uri: (string-ascii 200),
    registration-block: uint,
    validation-score: uint,
    validation-count: uint,
    access-count: uint,
    total-rewards: uint,
    is-public: bool,
    is-active: bool
  }
)

;; Researcher profiles and token balances
(define-map researcher-profiles
  { researcher: principal }
  {
    token-balance: uint,
    total-contributions: uint,
    total-validations: uint,
    reputation-score: uint,
    last-claim-block: uint,
    joined-block: uint
  }
)

;; Track validation participation to prevent duplicate validations
(define-map dataset-validations
  { dataset-id: uint, validator: principal }
  { validated: bool, validation-block: uint, rating: uint }
)

;; Dataset access log for tracking usage
(define-map dataset-access-log
  { dataset-id: uint, accessor: principal }
  { access-count: uint, last-access-block: uint }
)

;; Category statistics
(define-map category-stats
  { category: uint }
  { dataset-count: uint, total-validations: uint }
)

;; Pending rewards for researchers
(define-map pending-rewards
  { researcher: principal }
  { amount: uint, last-updated: uint }
)

;; Helper Functions

;; Check if category is valid
(define-private (is-valid-category (category uint))
  (and (>= category u1) (<= category u6))
)

;; Calculate reward based on validation score
(define-private (calculate-reward (validation-score uint))
  (let
    (
      (base (var-get base-reward))
      (multiplier (if (>= validation-score u10) u3
                   (if (>= validation-score u5) u2 u1)))
    )
    (* base multiplier)
  )
)


;; Update category statistics
(define-private (increment-category-count (category uint))
  (let
    (
      (current-stats (default-to 
        { dataset-count: u0, total-validations: u0 }
        (map-get? category-stats { category: category })
      ))
    )
    (map-set category-stats
      { category: category }
      {
        dataset-count: (+ (get dataset-count current-stats) u1),
        total-validations: (get total-validations current-stats)
      }
    )
  )
)

;; Public Functions

;; Register a new dataset
(define-public (register-dataset 
  (title (string-ascii 100))
  (description (string-utf8 500))
  (category uint)
  (access-uri (string-ascii 200))
  (is-public bool)
)
  (let
    (
      (new-dataset-id (+ (var-get dataset-id-nonce) u1))
      (contributor tx-sender)
    )
    ;; Validate category
    (asserts! (is-valid-category category) err-invalid-category)
    
    ;; Initialize researcher profile if not exists
    (if (is-none (map-get? researcher-profiles { researcher: contributor }))
      (map-set researcher-profiles
        { researcher: contributor }
        {
          token-balance: u0,
          total-contributions: u0,
          total-validations: u0,
          reputation-score: u0,
          last-claim-block: u0,
          joined-block: u0
        }
      )
      true
    )
    
    ;; Create dataset record
    (map-set datasets
      { dataset-id: new-dataset-id }
      {
        contributor: contributor,
        title: title,
        description: description,
        category: category,
        access-uri: access-uri,
        registration-block: u1,
        validation-score: u0,
        validation-count: u0,
        access-count: u0,
        total-rewards: u0,
        is-public: is-public,
        is-active: true
      }
    )
    
    ;; Update researcher profile
    (match (map-get? researcher-profiles { researcher: contributor })
      profile
        (map-set researcher-profiles
          { researcher: contributor }
          (merge profile { total-contributions: (+ (get total-contributions profile) u1) })
        )
      false
    )
    
    ;; Update global counters
    (var-set dataset-id-nonce new-dataset-id)
    (var-set total-datasets (+ (var-get total-datasets) u1))
    (increment-category-count category)
    
    (ok new-dataset-id)
  )
)

;; Validate a dataset (peer review)
(define-public (validate-dataset (dataset-id uint) (rating uint))
  (begin
    (let
      (
        (validator tx-sender)
        (dataset (unwrap! (map-get? datasets { dataset-id: dataset-id }) err-not-found))
        (contributor (get contributor dataset))
      )
      ;; Cannot validate own dataset
      (asserts! (not (is-eq validator contributor)) err-cannot-validate-own)
      
      ;; Check if already validated
      (asserts! (is-none (map-get? dataset-validations { dataset-id: dataset-id, validator: validator }))
        err-already-validated)
      
      ;; Rating must be between 1 and 5
      (asserts! (and (>= rating u1) (<= rating u5)) err-invalid-params)
      
      ;; Initialize validator profile if not exists
      (if (is-none (map-get? researcher-profiles { researcher: validator }))
        (map-set researcher-profiles
          { researcher: validator }
          {
            token-balance: u0,
            total-contributions: u0,
            total-validations: u0,
            reputation-score: u0,
            last-claim-block: u0,
            joined-block: u0
          }
        )
        true
      )
      
      ;; Record validation
      (map-set dataset-validations
        { dataset-id: dataset-id, validator: validator }
      { validated: true, validation-block: u1, rating: rating }
      )
      
      ;; Update dataset validation metrics
      (let
        (
          (new-validation-count (+ (get validation-count dataset) u1))
          (new-validation-score (+ (get validation-score dataset) rating))
        )
        (map-set datasets
          { dataset-id: dataset-id }
          (merge dataset {
            validation-count: new-validation-count,
            validation-score: new-validation-score
          })
        )
        
        ;; Update validator profile
        (match (map-get? researcher-profiles { researcher: validator })
          profile
            (map-set researcher-profiles
              { researcher: validator }
              (merge profile {
                total-validations: (+ (get total-validations profile) u1),
                reputation-score: (+ (get reputation-score profile) u1)
              })
            )
          false
        )
        
        ;; Add pending rewards to contributor if validation threshold reached
        (if (>= new-validation-count (var-get validation-threshold))
          (let
            (
              (reward-amount (calculate-reward new-validation-score))
              (current-pending (default-to { amount: u0, last-updated: u0 }
                (map-get? pending-rewards { researcher: contributor })))
            )
            (map-set pending-rewards
              { researcher: contributor }
              {
              amount: (+ (get amount current-pending) reward-amount),
              last-updated: u1
              }
            )
          )
          true
        )
      )
      
      (ok true)
    )
  )
)

;; Claim accumulated rewards
(define-public (claim-rewards)
  (begin
    (let
      (
        (researcher tx-sender)
        (pending (unwrap! (map-get? pending-rewards { researcher: researcher }) err-not-found))
        (reward-amount (get amount pending))
        (profile (unwrap! (map-get? researcher-profiles { researcher: researcher }) err-not-found))
        (last-claim (get last-claim-block profile))
      )
      ;; Check minimum claim interval
      (asserts! (>= (- u1000 last-claim) (var-get min-claim-interval)) err-claim-too-soon)
      
      ;; Check reward pool has sufficient balance
      (asserts! (>= (var-get reward-pool) reward-amount) err-reward-pool-empty)
      
      ;; Transfer rewards to researcher balance
      (map-set researcher-profiles
        { researcher: researcher }
        (merge profile {
          token-balance: (+ (get token-balance profile) reward-amount),
          last-claim-block: u1
        })
      )
      
      ;; Clear pending rewards
      (map-delete pending-rewards { researcher: researcher })
      
      ;; Deduct from reward pool
      (var-set reward-pool (- (var-get reward-pool) reward-amount))
      
      (ok reward-amount)
    )
  )
)

;; Transfer tokens between researchers
(define-public (transfer-tokens (amount uint) (recipient principal))
  (begin
    (let
      (
        (sender tx-sender)
        (sender-profile (unwrap! (map-get? researcher-profiles { researcher: sender }) err-not-found))
        (sender-balance (get token-balance sender-profile))
      )
      ;; Check sufficient balance
      (asserts! (>= sender-balance amount) err-insufficient-balance)
      
      ;; Initialize recipient profile if not exists
      (if (is-none (map-get? researcher-profiles { researcher: recipient }))
        (map-set researcher-profiles
          { researcher: recipient }
          {
            token-balance: u0,
            total-contributions: u0,
            total-validations: u0,
            reputation-score: u0,
            last-claim-block: u0,
            joined-block: u0
          }
        )
        true
      )
      
      ;; Update sender balance
      (map-set researcher-profiles
        { researcher: sender }
        (merge sender-profile { token-balance: (- sender-balance amount) })
      )
      
      ;; Update recipient balance
      (match (map-get? researcher-profiles { researcher: recipient })
        recipient-profile
          (map-set researcher-profiles
            { researcher: recipient }
            (merge recipient-profile { token-balance: (+ (get token-balance recipient-profile) amount) })
          )
        false
      )
      
      (ok true)
    )
  )
)

;; Update dataset access settings
(define-public (update-dataset-access (dataset-id uint) (is-public bool))
  (let
    (
      (dataset (unwrap! (map-get? datasets { dataset-id: dataset-id }) err-not-found))
    )
    ;; Only contributor can update
    (asserts! (is-eq tx-sender (get contributor dataset)) err-unauthorized)
    
    (map-set datasets
      { dataset-id: dataset-id }
      (merge dataset { is-public: is-public })
    )
    
    (ok true)
  )
)

;; Record dataset access
(define-public (access-dataset (dataset-id uint))
  (begin
    (let
      (
        (accessor tx-sender)
        (dataset (unwrap! (map-get? datasets { dataset-id: dataset-id }) err-not-found))
        (current-access (default-to { access-count: u0, last-access-block: u0 }
          (map-get? dataset-access-log { dataset-id: dataset-id, accessor: accessor })))
      )
      ;; Check if dataset is public or accessor is contributor
      (asserts! (or (get is-public dataset) (is-eq accessor (get contributor dataset))) err-unauthorized)
      
      ;; Update access log
      (map-set dataset-access-log
        { dataset-id: dataset-id, accessor: accessor }
        {
          access-count: (+ (get access-count current-access) u1),
          last-access-block: u1
        }
      )
      
      ;; Update dataset access count
      (map-set datasets
        { dataset-id: dataset-id }
        (merge dataset { access-count: (+ (get access-count dataset) u1) })
      )
      
      (ok (get access-uri dataset))
    )
  )
)

;; Admin function to replenish reward pool
(define-public (add-to-reward-pool (amount uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set reward-pool (+ (var-get reward-pool) amount))
    (ok true)
  )
)

;; Admin function to update base reward
(define-public (set-base-reward (new-reward uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set base-reward new-reward)
    (ok true)
  )
)

;; Admin function to update validation threshold
(define-public (set-validation-threshold (new-threshold uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set validation-threshold new-threshold)
    (ok true)
  )
)

;; Read-Only Functions

;; Get dataset information
(define-read-only (get-dataset-info (dataset-id uint))
  (map-get? datasets { dataset-id: dataset-id })
)

;; Get researcher profile
(define-read-only (get-researcher-profile (researcher principal))
  (map-get? researcher-profiles { researcher: researcher })
)

;; Get researcher token balance
(define-read-only (get-researcher-balance (researcher principal))
  (match (map-get? researcher-profiles { researcher: researcher })
    profile (ok (get token-balance profile))
    err-not-found
  )
)

;; Get validation score for dataset
(define-read-only (get-validation-score (dataset-id uint))
  (match (map-get? datasets { dataset-id: dataset-id })
    dataset (ok (get validation-score dataset))
    err-not-found
  )
)

;; Check if validator has validated dataset
(define-read-only (has-validated (dataset-id uint) (validator principal))
  (is-some (map-get? dataset-validations { dataset-id: dataset-id, validator: validator }))
)

;; Get total number of datasets
(define-read-only (get-total-datasets)
  (ok (var-get total-datasets))
)

;; Get category statistics
(define-read-only (get-category-stats (category uint))
  (map-get? category-stats { category: category })
)

;; Get pending rewards for researcher
(define-read-only (get-pending-rewards (researcher principal))
  (match (map-get? pending-rewards { researcher: researcher })
    pending (ok (get amount pending))
    (ok u0)
  )
)

;; Get reward pool balance
(define-read-only (get-reward-pool)
  (ok (var-get reward-pool))
)

;; Get base reward amount
(define-read-only (get-base-reward)
  (ok (var-get base-reward))
)

;; Get validation threshold
(define-read-only (get-validation-threshold)
  (ok (var-get validation-threshold))
)

;; Get dataset access count for user
(define-read-only (get-access-log (dataset-id uint) (accessor principal))
  (map-get? dataset-access-log { dataset-id: dataset-id, accessor: accessor })
)

;; Check if dataset is active
(define-read-only (is-dataset-active (dataset-id uint))
  (match (map-get? datasets { dataset-id: dataset-id })
    dataset (ok (get is-active dataset))
    err-not-found
  )
)

;; Get contract owner
(define-read-only (get-contract-owner)
  (ok contract-owner)
)

;; title: research-collaboration-network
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

