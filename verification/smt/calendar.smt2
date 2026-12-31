; MS-TDS 2.2.5.5.1.8. The day goes first in each little-endian pair.
; These are the words supplied to push_u32_le and push_u64_le in push_scalar.
; The word proof ranges over every raw field, before SQL range validation.
(set-logic QF_BV)
(define-sort U16 () (_ BitVec 16))
(define-sort U32 () (_ BitVec 32))
(define-sort U64 () (_ BitVec 64))

(define-fun pack-small ((day U16) (minute U16)) U32
    (bvor ((_ zero_extend 16) day)
          (bvshl ((_ zero_extend 16) minute) (_ bv16 32))))
(declare-const small-day U16)
(declare-const minutes U16)
(echo "calendar.small")
(check-sat)
(push 1)
; Concatenation places the day in the low word and the clock in the high word.
(assert (distinct (pack-small small-day minutes) (concat minutes small-day)))
(check-sat)
(pop 1)
(push 1)
; Swapping two 16-bit fields changes a representable SQL timestamp.
(assert (bvult minutes (_ bv1440 16)))
(assert (distinct (pack-small minutes small-day) (concat minutes small-day)))
(check-sat)
(pop 1)

(define-fun pack-datetime ((day U32) (tick U32)) U64
    (bvor ((_ zero_extend 32) day)
          (bvshl ((_ zero_extend 32) tick) (_ bv32 64))))
(declare-const days U32)
(declare-const ticks U32)
(define-fun radix () U64 (_ bv4294967296 64))
(define-fun signed-day () U64 ((_ sign_extend 32) days))
; Independent radix arithmetic maps each pre-1900 day into [0, 2^32).
(define-fun day-code () U64
    (ite (bvslt days #x00000000) (bvadd signed-day radix) signed-day))
(define-fun expected () U64
    (bvadd day-code (bvmul ((_ zero_extend 32) ticks) radix)))
(echo "calendar.datetime")
(check-sat)
(push 1)
(define-fun packed () U64 (pack-datetime days ticks))
(assert (not (and (= packed expected)
                  (= ((_ sign_extend 32) ((_ extract 31 0) packed)) signed-day)
                  (= ((_ extract 63 32) packed) ticks))))
(check-sat)
(pop 1)
(push 1)
; Widening directly from signed i32 contaminates the clock with high ones.
; Restrict this counterexample to valid pre-1900 dates and ticks.
(assert (and (bvsge days (bvneg (_ bv53690 32)))
             (bvslt days #x00000000) (bvult ticks (_ bv25920000 32))))
(assert (distinct (bvor signed-day (bvshl ((_ zero_extend 32) ticks) (_ bv32 64))) expected))
(check-sat)
(pop 1)
