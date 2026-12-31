; The compiled scalar contracts check the day fraction before applying
; the DATETIMEOFFSET zone guard. Represent each wire word by its unsigned
; value. Make the 16-bit signed interpretation and wrap explicit.
(set-logic QF_LIA)
(declare-const day Int)
(declare-const ticks Int)
(declare-const word Int)
(define-fun minute () Int 600000000)
(define-fun full-day () Int 864000000000)
(define-fun signed-minutes () Int (ite (< word 32768) word (- word 65536)))
(define-fun shifted () Int (mod (+ word 840) 65536))
(define-fun displacement () Int (* signed-minutes minute))
(define-fun local () Int (+ ticks displacement))
(define-fun biased-clock () Int (+ ticks (* shifted minute)))
(define-fun signed-clock ((minutes Int)) Int
    (let ((bits (mod (+ ticks (mod (* minutes minute) 18446744073709551616)) 18446744073709551616)))
        (ite (< bits 9223372036854775808) bits (- bits 18446744073709551616))))
(define-fun fits-i64 ((v Int)) Bool (and (<= (- 9223372036854775808) v) (< v 9223372036854775808)))
(define-fun fits-u64 ((v Int)) Bool (and (<= 0 v) (< v 18446744073709551616)))
(assert (and (<= 0 day) (< day 4294967296)
             (<= 0 ticks) (< ticks full-day)
             (<= 0 word) (< word 65536)))

; The two products and additions do not wrap even on a rejected offset.
; Substituting zero extension for sign extension must change a result.
(echo "clock_offset.displacement")
(check-sat)
(push 1)
(assert (not (and (fits-i64 displacement) (fits-i64 local)
                  (fits-u64 (* shifted minute)) (fits-u64 biased-clock)
                  (= local (signed-clock signed-minutes)))))
(check-sat)
(pop 1)
(push 1)
(assert (distinct local (signed-clock word)))
(check-sat)
(pop 1)

; Compare the old biased clock and the signed clock over every 16-bit
; word, even on the first and final day. Rejecting -840 is observable.
(define-fun biased-valid () Bool
    (and (<= shifted 1680)
         (or (> day 0) (>= biased-clock 504000000000))
         (or (< day 3652058) (< biased-clock 1368000000000))))
(define-fun signed-valid () Bool
    (and (<= (- 840) signed-minutes) (<= signed-minutes 840)
         (or (> day 0) (>= local 0))
         (or (< day 3652058) (< local full-day))))
(echo "clock_offset.boundaries")
(check-sat)
(push 1)
(assert (xor biased-valid signed-valid))
(check-sat)
(pop 1)
(push 1)
(assert (xor biased-valid (and signed-valid (> signed-minutes (- 840)))))
(check-sat)
(pop 1)
