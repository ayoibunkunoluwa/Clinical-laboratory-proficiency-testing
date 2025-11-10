;; Clinical Laboratory Proficiency Testing Coordinator
;; Quality assurance platform distributing test samples, evaluating lab accuracy, and ensuring CLIA compliance

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-unauthorized (err u103))
(define-constant err-invalid-status (err u104))
(define-constant err-test-not-assigned (err u105))
(define-constant err-already-submitted (err u106))
(define-constant err-invalid-score (err u107))

;; Data Variables
(define-data-var test-id-nonce uint u0)
(define-data-var result-id-nonce uint u0)

;; Laboratory Status
(define-constant status-pending u0)
(define-constant status-active u1)
(define-constant status-suspended u2)
(define-constant status-revoked u3)

;; Test Status
(define-constant test-distributed u0)
(define-constant test-submitted u1)
(define-constant test-evaluated u2)

;; Data Maps

;; Laboratory Registration
(define-map laboratories
    { lab-id: principal }
    {
        name: (string-ascii 100),
        clia-number: (string-ascii 20),
        accreditation-status: uint,
        accreditation-expiry: uint,
        registered-at: uint,
        total-tests: uint,
        passed-tests: uint,
        failed-tests: uint
    }
)

;; Proficiency Tests
(define-map proficiency-tests
    { test-id: uint }
    {
        test-name: (string-ascii 100),
        test-type: (string-ascii 50),
        sample-id: (string-ascii 50),
        distributed-at: uint,
        deadline: uint,
        expected-value: (string-ascii 100),
        acceptable-range: uint,
        created-by: principal
    }
)

;; Test Assignments
(define-map test-assignments
    { test-id: uint, lab-id: principal }
    {
        assigned-at: uint,
        status: uint,
        submitted-at: uint,
        evaluated-at: uint
    }
)

;; Test Results
(define-map test-results
    { result-id: uint }
    {
        test-id: uint,
        lab-id: principal,
        submitted-value: (string-ascii 100),
        submitted-at: uint,
        score: uint,
        passed: bool,
        evaluator: principal,
        notes: (string-ascii 200)
    }
)

;; Performance History
(define-map performance-records
    { lab-id: principal, test-id: uint }
    {
        result-id: uint,
        score: uint,
        passed: bool,
        recorded-at: uint
    }
)

;; Read-only functions

;; Get laboratory information
(define-read-only (get-laboratory (lab-id principal))
    (ok (map-get? laboratories { lab-id: lab-id }))
)

;; Get proficiency test details
(define-read-only (get-proficiency-test (test-id uint))
    (ok (map-get? proficiency-tests { test-id: test-id }))
)

;; Get test assignment
(define-read-only (get-test-assignment (test-id uint) (lab-id principal))
    (ok (map-get? test-assignments { test-id: test-id, lab-id: lab-id }))
)

;; Get test result
(define-read-only (get-test-result (result-id uint))
    (ok (map-get? test-results { result-id: result-id }))
)

;; Get performance record
(define-read-only (get-performance-record (lab-id principal) (test-id uint))
    (ok (map-get? performance-records { lab-id: lab-id, test-id: test-id }))
)

;; Check if laboratory is accredited
(define-read-only (is-laboratory-accredited (lab-id principal))
    (match (map-get? laboratories { lab-id: lab-id })
        lab-data (ok (and 
            (is-eq (get accreditation-status lab-data) status-active)
            (> (get accreditation-expiry lab-data) block-height)
        ))
        (ok false)
    )
)

;; Get laboratory success rate
(define-read-only (get-laboratory-success-rate (lab-id principal))
    (match (map-get? laboratories { lab-id: lab-id })
        lab-data 
            (if (is-eq (get total-tests lab-data) u0)
                (ok u0)
                (ok (/ (* (get passed-tests lab-data) u100) (get total-tests lab-data)))
            )
        (err err-not-found)
    )
)

;; Public functions

;; Register a new laboratory
(define-public (register-laboratory 
    (lab-id principal)
    (name (string-ascii 100))
    (clia-number (string-ascii 20))
    (accreditation-expiry uint))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (is-none (map-get? laboratories { lab-id: lab-id })) err-already-exists)
        (ok (map-set laboratories
            { lab-id: lab-id }
            {
                name: name,
                clia-number: clia-number,
                accreditation-status: status-active,
                accreditation-expiry: accreditation-expiry,
                registered-at: block-height,
                total-tests: u0,
                passed-tests: u0,
                failed-tests: u0
            }
        ))
    )
)

;; Update laboratory accreditation status
(define-public (update-accreditation-status 
    (lab-id principal)
    (new-status uint)
    (new-expiry uint))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (match (map-get? laboratories { lab-id: lab-id })
            lab-data (ok (map-set laboratories
                { lab-id: lab-id }
                (merge lab-data {
                    accreditation-status: new-status,
                    accreditation-expiry: new-expiry
                })
            ))
            err-not-found
        )
    )
)

;; Distribute a proficiency test sample
(define-public (distribute-proficiency-sample
    (test-name (string-ascii 100))
    (test-type (string-ascii 50))
    (sample-id (string-ascii 50))
    (deadline uint)
    (expected-value (string-ascii 100))
    (acceptable-range uint))
    (let
        (
            (new-test-id (+ (var-get test-id-nonce) u1))
        )
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (map-set proficiency-tests
            { test-id: new-test-id }
            {
                test-name: test-name,
                test-type: test-type,
                sample-id: sample-id,
                distributed-at: block-height,
                deadline: deadline,
                expected-value: expected-value,
                acceptable-range: acceptable-range,
                created-by: tx-sender
            }
        )
        (var-set test-id-nonce new-test-id)
        (ok new-test-id)
    )
)

;; Assign test to laboratory
(define-public (assign-test-to-laboratory (test-id uint) (lab-id principal))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (is-some (map-get? proficiency-tests { test-id: test-id })) err-not-found)
        (asserts! (is-some (map-get? laboratories { lab-id: lab-id })) err-not-found)
        (asserts! (is-none (map-get? test-assignments { test-id: test-id, lab-id: lab-id })) err-already-exists)
        (ok (map-set test-assignments
            { test-id: test-id, lab-id: lab-id }
            {
                assigned-at: block-height,
                status: test-distributed,
                submitted-at: u0,
                evaluated-at: u0
            }
        ))
    )
)

;; Submit test result
(define-public (submit-test-result 
    (test-id uint)
    (submitted-value (string-ascii 100)))
    (let
        (
            (assignment (unwrap! (map-get? test-assignments { test-id: test-id, lab-id: tx-sender }) err-test-not-assigned))
            (test-data (unwrap! (map-get? proficiency-tests { test-id: test-id }) err-not-found))
            (new-result-id (+ (var-get result-id-nonce) u1))
        )
        (asserts! (is-eq (get status assignment) test-distributed) err-already-submitted)
        (asserts! (<= block-height (get deadline test-data)) err-invalid-status)
        
        ;; Update assignment status
        (map-set test-assignments
            { test-id: test-id, lab-id: tx-sender }
            (merge assignment {
                status: test-submitted,
                submitted-at: block-height
            })
        )
        
        ;; Store result
        (map-set test-results
            { result-id: new-result-id }
            {
                test-id: test-id,
                lab-id: tx-sender,
                submitted-value: submitted-value,
                submitted-at: block-height,
                score: u0,
                passed: false,
                evaluator: contract-owner,
                notes: ""
            }
        )
        
        (var-set result-id-nonce new-result-id)
        (ok new-result-id)
    )
)

;; Evaluate test result
(define-public (evaluate-test-result
    (result-id uint)
    (score uint)
    (passed bool)
    (notes (string-ascii 200)))
    (let
        (
            (result-data (unwrap! (map-get? test-results { result-id: result-id }) err-not-found))
            (test-id (get test-id result-data))
            (lab-id (get lab-id result-data))
            (assignment (unwrap! (map-get? test-assignments { test-id: test-id, lab-id: lab-id }) err-not-found))
            (lab-data (unwrap! (map-get? laboratories { lab-id: lab-id }) err-not-found))
        )
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (<= score u100) err-invalid-score)
        (asserts! (is-eq (get status assignment) test-submitted) err-invalid-status)
        
        ;; Update result
        (map-set test-results
            { result-id: result-id }
            (merge result-data {
                score: score,
                passed: passed,
                evaluator: tx-sender,
                notes: notes
            })
        )
        
        ;; Update assignment
        (map-set test-assignments
            { test-id: test-id, lab-id: lab-id }
            (merge assignment {
                status: test-evaluated,
                evaluated-at: block-height
            })
        )
        
        ;; Update laboratory statistics
        (map-set laboratories
            { lab-id: lab-id }
            (merge lab-data {
                total-tests: (+ (get total-tests lab-data) u1),
                passed-tests: (if passed (+ (get passed-tests lab-data) u1) (get passed-tests lab-data)),
                failed-tests: (if passed (get failed-tests lab-data) (+ (get failed-tests lab-data) u1))
            })
        )
        
        ;; Record performance
        (map-set performance-records
            { lab-id: lab-id, test-id: test-id }
            {
                result-id: result-id,
                score: score,
                passed: passed,
                recorded-at: block-height
            }
        )
        
        (ok true)
    )
)

;; Suspend laboratory accreditation
(define-public (suspend-laboratory (lab-id principal))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (match (map-get? laboratories { lab-id: lab-id })
            lab-data (ok (map-set laboratories
                { lab-id: lab-id }
                (merge lab-data { accreditation-status: status-suspended })
            ))
            err-not-found
        )
    )
)

;; Revoke laboratory accreditation
(define-public (revoke-laboratory (lab-id principal))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (match (map-get? laboratories { lab-id: lab-id })
            lab-data (ok (map-set laboratories
                { lab-id: lab-id }
                (merge lab-data { accreditation-status: status-revoked })
            ))
            err-not-found
        )
    )
)

