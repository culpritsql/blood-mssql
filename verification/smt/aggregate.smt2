; LLVM insertvalue changes exactly one named member. A Field is opaque,
; so the same reasoning applies to a pointer, a word, or an exceptional
; value. No assumption is made about either seed or the inserted values.
(set-logic QF_AX)
(declare-sort Slot 0)
(declare-sort Field 0)
(define-sort Aggregate () (Array Slot Field))
(declare-const original Aggregate)
(declare-const substitute Aggregate)
(declare-const first Slot)
(declare-const second Slot)
(declare-const third Slot)
(declare-const lane Slot)
(declare-const x Field)
(declare-const y Field)
(declare-const z Field)
(assert (distinct first second third))

(define-fun pair ((seed Aggregate)) Aggregate
    (store (store seed first x) second y))
(define-fun triple ((seed Aggregate)) Aggregate
    (store (pair seed) third z))
(define-fun same ((left Aggregate) (right Aggregate)) Bool
    (= (select left lane) (select right lane)))
(define-fun in-pair () Bool (or (= lane first) (= lane second)))

(echo "aggregate.pair")
(push)
(assert in-pair)
(push)
(assert (not (same original substitute)))
(check-sat)
(pop)
(push)
(assert (not (same (pair original) (pair substitute))))
(check-sat)
(pop)
; A premature use after one insert can distinguish the seeds.
(assert (not (same (store original first x) (store substitute first x))))
(check-sat)
(pop)

(echo "aggregate.triple")
(push)
(assert (or in-pair (= lane third)))
(push)
(assert (not (same original substitute)))
(check-sat)
(pop)
(push)
(assert (not (same (triple original) (triple substitute))))
(check-sat)
(pop)
; Even three assignments are insufficient if the middle lane is skipped.
(define-fun wrong ((seed Aggregate)) Aggregate
    (store (store (store seed first x) first y) third z))
(assert (not (same (wrong original) (wrong substitute))))
(check-sat)
(pop)
