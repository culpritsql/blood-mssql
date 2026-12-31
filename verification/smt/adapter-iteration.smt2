; One arbitrary slot and byte represent pointwise agreement for every
; granted record. The two byte sequences describe the original reservation
; and the mathematical outputs of a successful decode at each row.
(set-logic QF_AUFBV)
(define-sort Word () (_ BitVec 64))
(define-sort Byte () (_ BitVec 8))
(define-sort Bytes () (Array Word Byte))
(declare-const original Bytes)
(declare-const decoded Bytes)
(declare-const prior Bytes)
(declare-const count Word)
(declare-const capacity Word)
(declare-const cursor Word)
(declare-const used Word)
(declare-const index Word)
(declare-const field (_ BitVec 5))
(define-fun zero () Word (_ bv0 64))
(define-fun one () Word (_ bv1 64))
(define-fun output ((row Word)) Word (bvshl row (_ bv5 64)))
(define-fun input ((row Word)) Word (bvmul row (_ bv24 64)))
(define-fun offset () Word ((_ zero_extend 59) field))
(define-fun probe () Word (bvadd (output index) offset))
(assert (bvult count #x0001000000000000))
(assert (bvule count capacity))
(assert (bvult capacity #x0400000000000000))

; A live traversal has appended one record for each successful decode.
; A failed decode does not take this edge or publish this prefix.
(define-fun agrees ((position Word) (size Word) (observed Byte)) Bool
    (and (= position size) (bvule position count)
         (=> (bvult index capacity)
             (= observed (select (ite (bvult index size) decoded original) probe)))))

(echo "adapter-iteration.entry")
(push)
(check-sat)
(push)
(assert (not (agrees zero zero (select original probe))))
(check-sat)
(pop)
; A stale record count violates the initial invariant.
(assert (not (agrees zero one (select original probe))))
(check-sat)
(pop)

(assert (agrees cursor used (select prior probe)))
(define-fun next () Word (bvadd cursor one))
(define-fun size () Word (bvadd used one))
(define-fun end () Word (bvadd (output used) (_ bv32 64)))
(define-fun inside () Bool (and (bvule (output used) probe) (bvult probe end)))
(define-fun appended ((source Word)) Byte
    (ite inside (select decoded (bvadd (output source) (bvsub probe (output used))))
        (select prior probe)))

; The 24-byte descriptor selected by the live cursor is fully in range.
(echo "adapter-iteration.selection")
(push)
(assert (bvult cursor count))
(check-sat)
(push)
(assert (not
    (and (= (bvadd (input cursor) (_ bv24 64)) (input next))
         (bvult (input cursor) (input next))
         (bvule (input next) (input count)))))
(check-sat)
(pop)
; Selecting the subsequent descriptor overruns the last row.
(assert (bvugt (bvadd (input next) (_ bv24 64)) (input count)))
(check-sat)
(pop)

; The step selects the 24 bytes at cursor, then fills the 32-byte slot
; at used. Neither traversal can wrap or cross its respective region.
(echo "adapter-iteration.advance")
(push)
(assert (bvult cursor count))
(check-sat)
(push)
(assert (not
    (and (bvult used capacity)
         (bvult next #x0001000000000000)
         (bvult (bvsub count next) (bvsub count cursor))
         (= end (output size))
         (bvult (output used) end)
         (bvule end (output capacity))
         (agrees next size (appended cursor)))))
(check-sat)
(pop)
; Advancing the cursor without increasing the vector length breaks rank
; synchronization even if the previous payload bytes happen to match.
(assert (not (agrees next used (appended cursor))))
(check-sat)
(pop)

; Within granted storage, only the new slot may change. The input to
; this store comes from the current row.
(echo "adapter-iteration.store")
(push)
(assert (bvult cursor count))
(assert (bvult index capacity))
(check-sat)
(push)
(assert (not
    (and (bvult probe (output capacity))
         (= inside (= index cursor))
         (ite inside (= (bvsub probe (output used)) offset)
                     (= (appended cursor) (select prior probe))))))
(check-sat)
(pop)
(assert (bvult next count))
(assert (not (agrees next size (appended next))))
(check-sat)
(pop)

(echo "adapter-iteration.exit")
(push)
(assert (bvuge cursor count))
(check-sat)
(push)
(assert (not (and (= used count)
                  (=> (bvult index count)
                      (= (select prior probe) (select decoded probe))))))
(check-sat)
(pop)
; Truncating a nonempty result changes its cardinality.
(assert (bvugt count zero))
(assert (distinct (bvsub used one) count))
(check-sat)
(pop)
