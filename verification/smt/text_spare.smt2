; One pending set either owns its buffered rows (including a reservation)
; or one cleared allocation belonging to an ordinal. A zero capacity denotes
; absence of storage, independently of any empty vector's pointer bits.
(set-logic QF_LIA)
(define-fun limit () Int 8000)
(declare-const width Int)
(declare-const column Int)
(declare-const rows Int)
(declare-const room Int)
(declare-const owner Int)
(declare-const held Int)
(declare-const used Int)
(declare-const capacity Int)
; Visible means replacing a retained, present field. Compatible means
; the same short text projection with UTF-16, UTF-8 or Windows-1252.
; A prior of a different type contributes zero bytes. Local marks the
; short conversion path. Its actual output can still expand beyond 23.
(declare-const visible Bool)
(declare-const compatible Bool)
(declare-const local Bool)
(declare-const result-size Int)
(assert (>= result-size 0))
(declare-const explicit-null Bool)
(assert (<= 1 width 4096))
(assert (<= 0 column (- width 1)))
(assert (<= 0 used capacity))
(define-fun state ((n Int) (reserved Int) (index Int) (size Int)) Bool
    (and (<= 0 n reserved) (<= 0 size limit)
         (=> (> size 0) (and (= reserved 0) (<= 0 index (- width 1))))))
(assert (state rows room owner held))

; The short-text decoder lends only an eligible old string. Inline
; strings and allocations over the short-field limit do not enter the cache.
(define-fun have-donor () Bool
    (and visible compatible (> used 23) (<= capacity limit)))
(define-fun offer () Int
    (ite (and have-donor (or (and local (<= result-size 23)) explicit-null)) capacity 0))
(define-fun store () Bool (and (= room 0) (> offer held)))
(define-fun saved () Int (ite store offer held))
(define-fun ordinal () Int (ite store column owner))
(define-fun dropped () Int (ite store held offer))

(echo "text_spare.offer")
(check-sat)
(push 1)
(assert (not (and
    (state rows room ordinal saved)
    (= (+ held offer) (+ saved dropped))
    (=> (or (> room 0) (not visible) (> capacity limit))
        (and (= ordinal owner) (= saved held)))
    (=> (and (= room 0) (> offer 0)) (and (>= saved offer) (>= saved held)))
    (=> (<= offer held) (and (= ordinal owner) (= saved held)))
    (=> (> saved held) (= ordinal column)))))
(check-sat)
(pop 1)
(push 1)
; Replacing the room guard with a length guard loses a reserved vector.
(assert (and (= rows 0) (> room 0) (> offer held)))
(assert (not (state rows room column offer)))
(check-sat)
(pop 1)

; Recovery is a move. An already allocated prior field is used first.
(define-fun needs-room () Bool
    (and visible compatible (not local) (not explicit-null) (not have-donor)))
(define-fun take () Bool (and needs-room (> held 0) (= owner column)))
(define-fun moved () Int (ite take held 0))
(define-fun remaining () Int (ite take 0 saved))

(echo "text_spare.recover")
(check-sat)
(push 1)
(assert (not (and
    (state rows room ordinal remaining)
    (= (+ held offer) (+ moved remaining dropped))
    (=> (> moved 0) (and (= remaining 0) (= owner column) (= room 0)
                         (= moved held) visible (not have-donor)))
    (=> (and needs-room (= column owner)) (= moved held))
    (=> (or (not visible) (and local (> result-size 23) (not explicit-null)))
        (and (= moved 0) (= remaining held) (= ordinal owner)))
    (=> (and needs-room (distinct column owner)) (= remaining held)))))
(check-sat)
(pop 1)
(push 1)
; A recovery that skipped the ordinal check would steal another column's spare.
(assert (and needs-room (> held 0) (distinct owner column) (= moved 0)))
(check-sat)
(pop 1)

; Mode changes and DONE transfer the old descriptor through stored_rows.
; A collector appends one decoded row. DONE publishes the existing rows
; and starts the next set empty. This is a logical ownership transition,
; independent of allocator growth and physical deallocation.
(declare-const done Bool)
(define-fun buffered () Bool (= held 0))
(define-fun prior () Int (ite buffered rows 0))
(define-fun retained () Int (ite buffered room 0))
(define-fun published () Int (ite done prior 0))
(define-fun collected () Int (ite done 0 (+ prior 1)))
(define-fun minimum-room () Int (ite done 0 (ite (> retained prior) retained (+ prior 1))))
(define-fun retired () Int (ite buffered 0 held))

(echo "text_spare.transfer")
(check-sat)
(push 1)
(assert (not (and
    (state collected minimum-room 0 0)
    (= retired held) (= prior rows) (= retained room)
    (= (+ published collected) (+ rows (ite done 0 1)))
    (=> done (and (= published rows) (= minimum-room 0)))
    (=> (not done) (and (> collected 0) (>= minimum-room room))))))
(check-sat)
(pop 1)
(push 1)
; Discarding a previously collected vector when switching into collection
; again would silently lose its earlier rows.
(assert (and (not done) (> rows 0) (distinct collected 1)))
(check-sat)
(pop 1)
