; tds/codec/time.blood and scalar.blood. A modern tick is 100 ns.
(set-logic QF_NIA)
(define-fun day () Int 864000000000)
(define-fun last-day () Int 3652058)
(define-fun u64-max () Int 18446744073709551615)
(define-fun factor ((s Int)) Int
    (ite (= s 0) 10000000 (ite (= s 1) 1000000
    (ite (= s 2) 100000 (ite (= s 3) 10000 (ite (= s 4) 1000
    (ite (= s 5) 100 (ite (= s 6) 10 (ite (= s 7) 1 0)))))))))
(define-fun width ((s Int)) Int (ite (<= s 2) 3 (ite (<= s 4) 4 5)))
(define-fun capacity ((w Int)) Int
    (ite (= w 2) 65536 (ite (= w 3) 16777216 (ite (= w 4) 4294967296 1099511627776))))
(declare-const scale Int)
(declare-const ticks Int)
(declare-const units Int)
(push 1)
(assert (<= 0 scale 7))
(define-fun step () Int (factor scale))
(define-fun per-day () Int (div day step))
(define-fun space () Int (capacity (width scale)))

; The table is a decimal progression and the selected byte count is
; necessary and sufficient for all values at the declared scale.
(echo "time.scale")
(check-sat)
(push 1)
(assert (not (and (= day (* 24 60 60 10000000))
                  (<= 1 step 10000000)
                  (ite (= scale 0) (= step 10000000) (= (* step 10) (factor (- scale 1))))
                  (= (mod day step) 0)
                  (< (capacity (- (width scale) 1)) per-day)
                  (<= per-day space)
                  (<= 3 (width scale) (+ (width scale) 3) (+ (width scale) 5) 10))))
(check-sat)
(pop 1)
(push 1)
; Mutant extends the three-byte bucket to scale 3.
(assert (and (= scale 3) (> per-day (capacity 3))))
(check-sat)
(pop 1)

; Every admitted payload fits even before the day check. Bound it by
; a full five-byte integer times the largest factor at any legal scale.
(define-fun decoded () Int (* units step))
(push 1)
(assert (and (>= units 0) (< units space)))
(echo "time.read")
(check-sat)
(push 1)
(assert (not (and (= (< units per-day) (< decoded day))
                  (<= 0 decoded (* (- (capacity 5) 1) 10000000) u64-max)
                  (= (mod decoded step) 0)
                  (= (div decoded step) units))))
(check-sat)
(pop 1)
(push 1)
; Mutant accepts exactly 24:00:00.
(assert (and (<= decoded day) (>= units per-day)))
(check-sat)
(pop 1)
(pop 1)

; valid_time and push_time. The divisibility check rejects fractional loss.
(define-fun encoded () Int (div ticks step))
(define-fun valid () Bool (and (< ticks day) (= (mod ticks step) 0)))
(push 1)
(assert (<= 0 ticks u64-max))
(echo "time.write")
(check-sat)
(push 1)
(assert (not (= valid (and (>= encoded 0) (< encoded per-day) (< encoded space)
                           (= ticks (* encoded step))))))
(check-sat)
(pop 1)
(push 1)
; Mutant truncates a fractional tick instead of rejecting it.
(assert (and (< ticks day) (distinct ticks (* encoded step))))
(check-sat)
(pop 1)
(pop 1)
(pop 1)

; valid_offset_time. Dropping scale divisibility here strengthens the
; calendar claim to every instant in the UTC day.
(declare-const days Int)
(declare-const offset Int)
(define-fun delta () Int (* offset 600000000))
(define-fun local () Int (+ ticks delta))
(define-fun absolute () Int (+ (* days day) local))
(define-fun i64 ((x Int)) Bool (<= (- 9223372036854775808) x 9223372036854775807))
(define-fun local-ok () Bool
    (and (or (distinct days 0) (>= local 0)) (or (distinct days last-day) (< local day))))
(push 1)
(assert (and (<= 0 days last-day) (>= ticks 0) (< ticks day) (<= (- 840) offset 840)))
(echo "time.offset")
(check-sat)
(push 1)
(assert (not (and (i64 ticks) (i64 delta) (i64 local)
                  (< (- day) local (* 2 day))
                  (= local-ok (and (>= absolute 0) (< absolute (* (+ last-day 1) day)))))))
(check-sat)
(pop 1)
(push 1)
; Mutant allows local midnight after the last day.
(assert (and (= days last-day) (<= local day) (not local-ok)))
(check-sat)
(pop 1)
(pop 1)

; The exhaustive TIME fixtures reuse the low octet at the same slot of
; each 2048-element block. The two higher octets are recomputed. The
; largest fractional position of a second fits in the first three bytes.
(declare-const block Int)
(declare-const slot Int)
(define-fun ordinal () Int (+ (* block 2048) slot))
(define-fun fraction-bytes ((low Int)) Int
    (+ low (* 256 (mod (div ordinal 256) 256)) (* 65536 (div ordinal 65536))))
(push 1)
(assert (and (>= block 0) (<= 0 slot 2047) (< ordinal 10000000)))
(echo "time.fraction_block")
(check-sat)
(push 1)
(assert (not (and (= (mod slot 256) (mod ordinal 256))
                  (<= 0 (div ordinal 65536) 255)
                  (= (fraction-bytes (mod slot 256)) ordinal))))
(check-sat)
(pop 1)
(push 1)
; Reusing the low octet of the next slot changes the represented time.
(assert (distinct (fraction-bytes (mod (+ slot 1) 256)) ordinal))
(check-sat)
(pop 1)
(pop 1)

; Proleptic Gregorian day counts before January 1, with no year zero.
; DATETIME measures days from 1900 and uses 300 ticks per second.
(define-fun prior-days ((y Int)) Int
    (let ((n (- y 1))) (+ (* n 365) (div n 4) (- (div n 100)) (div n 400))))
(define-fun epoch () Int (prior-days 1900))
(declare-const minutes Int)
(assert (and (<= (- 53690) days 2958463)
             (<= 0 ticks 25919999) (<= 0 minutes 1439)))
(echo "time.calendar")
(check-sat)
(push 1)
(assert (not (and (= last-day (- (prior-days 10000) 1))
                  (= (- 53690) (- (prior-days 1753) epoch)) (= 2958463 (- last-day epoch))
                  (<= 0 (+ epoch days) last-day 16777215)
                  (<= (- 2147483648) days 2147483647)
                  (< ticks (* 24 60 60 300) 4294967296)
                  (< minutes (* 24 60) 65536))))
(check-sat)
(pop 1)
