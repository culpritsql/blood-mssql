; Procedure argument names. A Name is the result of ASCII case folding.
; Only key equality matters. A conforming Set implements membership and
; unique insertion and honors reserve(additional) on an empty set.
(set-logic QF_AUFLIA)
(declare-sort Name 0)
(define-sort Names () (Array Name Bool))
(define-fun empty () Names ((as const Names) false))
(declare-const n Int)
(assert (<= 0 n 2100))

; i accepted arguments contain k distinct, named arguments at the end.
; history is the specification's complete set. While i < n, the real
; registry implements it exactly. At completion a singleton can be
; forgotten because there is no later call to the duplicate checker.
; grant is the requested number of slots, excluding allocator slack.
(define-fun prefix ((i Int) (k Int) (history Names) (size Int) (keys Names) (grant Int)) Bool
    (and (<= 0 k i n)
         (= (= k 0) (= history empty))
         (= (= size 0) (= keys empty))
         (= grant (ite (= size 0) 0 (+ size (- n i))))
         (or (and (= k size) (= history keys))
             (and (= i n) (= k 1) (= size 0)))))

(echo "bindings.seed")
(check-sat)
(push 1)
(assert (not (prefix 0 0 empty 0 empty 0)))
(check-sat)
(pop 1)

(declare-const i Int)
(declare-const k Int)
(declare-const history Names)
(declare-const size Int)
(declare-const keys Names)
(declare-const grant Int)
(assert (prefix i k history size keys grant))
(assert (< i n))

; A blank label denotes a positional input or table. An output always
; needs a label. For a nonempty label, valid summarizes column_name_units,
; a leading '@' and the minimum length. These checks precede insertion.
(declare-const blank Bool)
(declare-const output Bool)
(declare-const valid Bool)
(declare-const key Name)
(define-fun accepted () Int 0)
(define-fun missing () Int 1)
(define-fun misplaced () Int 2)
(define-fun malformed () Int 3)
(define-fun duplicate () Int 4)
(define-fun reference () Int
    (ite (and output blank) missing
    (ite (and blank (> k 0)) misplaced
    (ite blank accepted
    (ite (not valid) malformed
    (ite (select history key) duplicate accepted))))))
(define-fun remaining () Int (- n i))
(define-fun terminal () Bool (and (= size 0) (= remaining 1)))
(define-fun decision ((omit Bool)) Int
    (ite blank
         (ite output missing (ite (= size 0) accepted misplaced))
         (ite (not valid) malformed
              (ite (or omit (not (select keys key))) accepted duplicate))))

(echo "bindings.decision")
(check-sat)
(push 1)
(assert (distinct reference (decision terminal)))
(check-sat)
(pop 1)
; Skipping every last name would accept a collision with an earlier one.
(push 1)
(assert (and (= n 2) (= i 1) (= k 1) (= history (store empty key true))
             (= reference duplicate) (= (decision (= remaining 1)) accepted)))
(check-sat)
(pop 1)

(define-fun success () Bool (= (decision terminal) accepted))
(define-fun remember () Bool (and (not blank) (= reference accepted)))
(define-fun insert () Bool (and (not blank) success (not terminal)))
(define-fun reserve () Bool (and insert (= size 0)))
(define-fun next-i () Int (ite success (+ i 1) i))
(define-fun next-k () Int (ite remember (+ k 1) k))
(define-fun next-history () Names (ite remember (store history key true) history))
(define-fun next-size () Int (ite insert (+ size 1) size))
(define-fun next-keys () Names (ite insert (store keys key true) keys))
(define-fun next-grant () Int (ite reserve remaining grant))

(echo "bindings.step")
(check-sat)
(push 1)
(assert (or (not (prefix next-i next-k next-history next-size next-keys next-grant))
            (and remember (not insert) (or (< next-i n) (> k 0)))
            (and (not success) (or (distinct next-size size) (distinct next-keys keys)))
            (and success (not (< (- n next-i) remaining)))))
(check-sat)
(pop 1)
; Premature omission with two positions left loses a live key. Reusing
; it immediately would no longer be diagnosed as a duplicate.
(push 1)
(assert (and (= n 2) (= i 0) insert
             (not (prefix next-i next-k next-history 0 empty 0))
             (select next-history key) (not (select empty key))))
(check-sat)
(pop 1)

; For any successful, nonterminal first name the entire suffix is named
; or the procedure fails. A single reservation suffices for that suffix.
(define-fun required () Int (+ next-size (- n next-i)))
(echo "bindings.reserve")
(check-sat)
(push 1)
(assert (or (not (<= 1 remaining 2100))
            (not (<= 0 next-size next-grant n))
            (and reserve (or (< remaining 2) (> grant 0)))
            (and (> next-size 0) (distinct next-grant required))
            (and (> size 0) (or reserve (distinct grant next-grant)))
            (and (> size 0) success (not insert))))
(check-sat)
(pop 1)
; Forgetting the current insertion when reserving for the tail
; underestimates the required slots, even at maximum legal arity.
(push 1)
(assert (and reserve (= n 2100) (= i 0)
             (not (prefix next-i next-k next-history next-size next-keys (- remaining 1)))
             (< (- remaining 1) required) (= required 2100)))
(check-sat)
(pop 1)
