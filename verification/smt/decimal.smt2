; tds/codec/decimal.blood. Each magnitude has two unsigned 64-bit limbs.
; mul_wide is assumed to return the exact 128-bit product split at bit 64.
(set-logic QF_NIA)
(define-fun word () Int 4294967296)
(define-fun base () Int 18446744073709551616)
(define-fun max-power () Int 100000000000000000000000000000000000000)
(define-fun power ((k Int)) Int
    (ite (= k 0) 1
    (ite (= k 1) 10
    (ite (= k 2) 100
    (ite (= k 3) 1000
    (ite (= k 4) 10000
    (ite (= k 5) 100000
    (ite (= k 6) 1000000
    (ite (= k 7) 10000000
    (ite (= k 8) 100000000
    (ite (= k 9) 1000000000
    (ite (= k 10) 10000000000
    (ite (= k 11) 100000000000
    (ite (= k 12) 1000000000000
    (ite (= k 13) 10000000000000
    (ite (= k 14) 100000000000000
    (ite (= k 15) 1000000000000000
    (ite (= k 16) 10000000000000000
    (ite (= k 17) 100000000000000000
    (ite (= k 18) 1000000000000000000
    (ite (= k 19) 10000000000000000000 0)))))))))))))))))))))
(define-fun bound ((p Int)) Int
    (* (power (div p 2)) (power (- p (div p 2)))))
(define-fun width ((p Int)) Int
    (ite (<= p 9) 5 (ite (<= p 19) 9 (ite (<= p 28) 13 17))))
(define-fun capacity ((w Int)) Int
    (ite (= w 5) word (ite (= w 9) base
    (ite (= w 13) (* word base) (ite (= w 17) (* base base) 1)))))

; Check every precision. The base case and recurrence characterize 10^p
; independently of the table, including the split product for odd powers.
(declare-const p Int)
(push 1)
(assert (<= 1 p 38))
(echo "decimal.power")
(check-sat)
(push 1)
(assert (not (and (= (bound 0) 1) (= (bound 38) max-power)
                  (<= 0 (div p 2) (- p (div p 2)) 19)
                  (<= 1 (power (div p 2))) (< (power (div p 2)) base)
                  (<= 1 (power (- p (div p 2)))) (< (power (- p (div p 2))) base)
                  (= (bound p) (* 10 (bound (- p 1))))
                  (<= 1 (bound p) max-power) (< max-power (* base base)))))
(check-sat)
(pop 1)
(push 1)
; Mutant rounds both indices down for an odd precision.
(assert (distinct (* (power (div p 2)) (power (div p 2))) (bound p)))
(check-sat)
(pop 1)

; Decimal widths include one sign byte. Each magnitude bucket accommodates
; every accepted coefficient. Its immediate predecessor is too narrow.
(echo "decimal.width")
(check-sat)
(push 1)
(assert (not (and (< (capacity (- (width p) 4)) (bound p))
                  (<= (bound p) (capacity (width p))))))
(check-sat)
(pop 1)
(push 1)
; Mutant extends the 64-bit bucket to precision 20.
(assert (and (= p 20) (> (bound p) (capacity 9))))
(check-sat)
(pop 1)
(pop 1)

; The comparison also holds for arbitrary thresholds between powers.
(declare-const hi Int)
(declare-const lo Int)
(declare-const negative Bool)
(assert (and (>= hi 0) (< hi base) (>= lo 0) (< lo base)))
(define-fun magnitude () Int (+ (* hi base) lo))
(declare-const limit Int)
(define-fun high () Int (div limit base))
(define-fun low () Int (mod limit base))
(define-fun below () Bool (or (< hi high) (and (= hi high) (< lo low))))
(define-fun valid () Bool (ite (and (= hi 0) (= lo 0)) (not negative) below))
(push 1)
(assert (<= 1 limit max-power))
(echo "decimal.compare")
(check-sat)
(push 1)
(assert (not (and (<= 0 high) (< high base) (<= 0 low) (< low base)
                  (= (+ (* high base) low) limit)
                  (= below (< magnitude limit))
                  (= valid (and (< magnitude limit) (or (> magnitude 0) (not negative)))))))
(check-sat)
(pop 1)
(push 1)
; Mutant admits the exclusive upper bound at precision 38.
(assert (and (= limit max-power) (= hi high) (<= lo low) (not valid)))
(check-sat)
(pop 1)
(pop 1)

; push_decimal and read_decimal. Arbitrary legal widths include shorter
; input representations. Casting to u32 retains the low 32 bits.
(declare-const w Int)
(assert (or (= w 5) (= w 9) (= w 13) (= w 17)))
(define-fun read-lo () Int (ite (= w 5) (mod lo word) lo))
(define-fun read-hi () Int (ite (= w 13) (mod hi word) (ite (= w 17) hi 0)))
(define-fun sign () Int (ite negative 0 1))
(echo "decimal.narrow")
(check-sat)
(push 1)
(assert (not (and (= (< magnitude (capacity w)) (and (= lo read-lo) (= hi read-hi)))
                  (= (= sign 0) negative) (<= 0 sign 1)
                  (= w (+ 1 (ite (= w 5) 4 8) (ite (= w 13) 4 (ite (= w 17) 8 0)))))))
(check-sat)
(pop 1)
(push 1)
; Mutant drops the high limb of a 13-byte coefficient.
(assert (and (= w 13) (< magnitude 10000000000000000000000000000) (distinct hi 0)))
(check-sat)
(pop 1)
