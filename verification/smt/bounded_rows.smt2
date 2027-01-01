; Relate the three metadata modes to an ordinary field walk. The
; mathematical prefix tracks the sum before it is truncated at 16 MiB.
; Modes are Dynamic (0), Exact (1) and Bounded (2).
(set-logic QF_LIA)
(define-fun limit () Int 16777216)
(define-fun mode ((known Bool) (fixed Bool) (total Int)) Int
    (ite (or (not known) (> total limit)) 0 (ite fixed 1 2)))
(define-fun state ((layout Int) (extent Int) (known Bool) (fixed Bool) (total Int)) Bool
    (and (<= 1 extent limit) (<= 1 total)
         (= layout (mode known fixed total))
         (=> (distinct layout 0) (= extent total))))
(declare-const layout Int)
(declare-const extent Int)
(declare-const total Int)
(declare-const known Bool)
(declare-const fixed Bool)
(declare-const supported Bool)
; A field can have zero, one or two prefix bytes. For an unsupported
; descriptor no demand is added and support can never return.
(declare-const header Int)
(declare-const capacity Int)
(assert (<= 0 header 2))
(assert (<= 0 capacity 8000))
(define-fun demand () Int
    (ite (= header 1) 256 (+ header capacity)))
(define-fun cost () Int (ite supported demand 0))
(define-fun keep () Bool
    (and (distinct layout 0) supported (<= demand (- limit extent))))
(define-fun next-mode () Int
    (ite keep (ite (= header 0) layout 2) 0))
(define-fun next-end () Int (ite keep (+ extent demand) extent))

(push 1)
(assert (state layout extent known fixed total))
(echo "bounded_rows.metadata")
(check-sat)
(push 1)
(assert (not (and (state 1 1 true true 1)
                  (state next-mode next-end (and known supported)
                         (and fixed (= header 0)) (+ total cost))
                  (=> (= layout 0) (= next-mode 0))
                  (=> (= layout 2) (distinct next-mode 1))
                  (=> (= next-mode 1) (= next-end (+ total capacity))))))
(check-sat)
(pop 1)
(push 1)
; A late fixed column must never reactivate a disabled projection.
(assert (and (= layout 0) (= header 0) supported
             (<= demand (- limit extent)) (distinct next-mode 1)))
(check-sat)
(pop 1)
(pop 1)

; Each prefix value encodes a known demand or a framing fault. An
; omitted column has no transmitted bytes. Scalar payload validity is
; checked separately even for a prefix that fits in this bound.
(declare-const omitted Bool)
(declare-const length Int)
(assert (<= 0 length 65535))
(assert (=> (= header 1) (<= length 255)))
(define-fun invalid () Bool
    (and (not omitted) (= header 2) (distinct length 65535) (> length capacity)))
(define-fun cell () Int
    (ite omitted 0
         (ite (= header 0) capacity
              (ite (= header 1) (+ 1 length) (ite (= length 65535) 2 (+ 2 length))))))
(push 1)
(assert supported)
(echo "bounded_rows.field")
(check-sat)
(push 1)
(assert (not (and (<= 0 demand 8002)
                  (=> (not invalid) (<= 0 cell demand))
                  (=> invalid (and (<= 2 demand) (> cell demand)))
                  (=> (and (= header 0) (not omitted)) (= cell demand)))))
(check-sat)
(pop 1)
(push 1)
; Bounding a one-byte field by its advertised scalar width can hide
; a framing fault later in the row.
(assert (and (= header 1) (not omitted) (<= 1 capacity 8)
             (> cell (+ 1 capacity)) (<= cell demand)))
(check-sat)
(pop 1)
(pop 1)

; The row scan starts after the tag and any NBC bitmap. Offsets include
; both. The upper bound covers all unread columns, even when they are
; omitted and therefore do not advance the actual cursor.
(declare-const width Int)
(declare-const column Int)
(declare-const nbc Bool)
(declare-const off Int)
(declare-const rest Int)
(declare-const available Int)
(assert (<= 1 width 4096))
(assert (<= 1 available (+ limit 32767)))
(define-fun bitmap () Int (ite nbc (div (+ width 7) 8) 0))
(define-fun initial () Int (+ 1 bitmap))
(define-fun maximum () Int (+ extent bitmap))
(define-fun full () Bool (and (<= maximum limit) (<= maximum available)))
(push 1)
(assert (and (<= 0 column) (< column width) (<= 0 rest) supported full
             (=> omitted nbc) (<= initial off)
             (<= (+ off demand rest) maximum)))
(echo "bounded_rows.cursor")
(check-sat)
(push 1)
(assert (not (and (<= 1 initial 513)
                  (<= (+ off header) maximum)
                  (=> (not invalid) (and (<= off (+ off cell))
                                         (<= (+ off cell rest) maximum available)
                                         (<= (+ off cell rest) limit)))
                  (=> invalid (<= (+ off 2) available))
                  (<= 0 (- width (+ column 1)))
                  (< (- width (+ column 1)) (- width column)))))
(check-sat)
(pop 1)
(push 1)
; An all-null bitmap can finish with the cursor still at the tag prefix.
(assert (and nbc omitted (= off initial) (= column (- width 1)) (= rest 0)
             (= (+ off cell) off) (< off maximum)))
(check-sat)
(pop 1)
(pop 1)

; The mode is chosen once per row. Only a fresh bounded scan may use
; the entire conservative window. Partial scans retain their own cursor.
(declare-const prior Int)
(assert (and (<= 0 layout 2) (<= 1 extent limit) (<= 0 prior limit)))
(define-fun exact () Bool (and (= layout 1) (not nbc)))
(define-fun bounded () Bool
    (and (not exact) (= prior 0) (distinct layout 0) full))
(define-fun scan () Bool (not (or exact bounded)))
(echo "bounded_rows.selection")
(check-sat)
(push 1)
(assert (not (and (=> (= layout 0) scan)
                  (=> (and (> prior 0) (not exact)) scan)
                  (=> (and nbc (> maximum limit)) scan)
                  (=> bounded (and (<= initial maximum available)
                                   (<= maximum limit) (= prior 0)))
                  (=> (and exact (> extent available)) (< available limit)))))
(check-sat)
(pop 1)
(push 1)
; Omitting the bitmap admits an incomplete prefix.
(assert (and nbc (= layout 1) (= prior 0) (= available extent)
             (<= maximum limit) scan))
(check-sat)
(pop 1)

; A successfully decoded end is independent of the suffix accumulated
; in the current packet. Procedure rejection and an incorrect length do
; not publish a cursor. Window bounds are measured from the token tag.
(declare-const end Int)
(declare-const window Int)
(declare-const cursor Int)
(declare-const row Bool)
(declare-const boundary Int)
(assert (<= 0 boundary 2))
(define-fun row-limit () Bool (= boundary 1))
(define-fun pending () Bool (= boundary 2))
(declare-const procedure-ok Bool)
(assert (and (<= 0 cursor) (<= 1 end window available)))
(define-fun payload () Int (- end 1))
(define-fun accepted () Bool
    (and (not pending) procedure-ok (or (= end window) (and row row-limit))))
(define-fun next () Int (ite accepted (+ cursor 1 payload) cursor))
(echo "bounded_rows.commit")
(check-sat)
(push 1)
(assert (not (and (=> accepted (and (< cursor next) (<= next (+ cursor available))
                                    (= (- (+ cursor available) next) (- available end))))
                  (=> (not accepted) (= next cursor))
                  (=> (and (< end window) accepted) (and row row-limit))
                  (=> (or pending (not procedure-ok)) (= next cursor)))))
(check-sat)
(pop 1)
(push 1)
; Consuming the conservative end discards part of the following token.
(assert (and accepted (< end window) (distinct next (+ cursor window))))
(check-sat)
(pop 1)
