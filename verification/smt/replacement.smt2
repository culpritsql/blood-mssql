; tds/codec/character.blood and double_byte.blood. A byte is read only
; when its position is present. The two tables describe one encoding.
; Zero is the missing high-byte/word sentinel, with ASCII handled first.
(set-logic QF_AUFLIA)
(define-fun limit () Int 16777216)
(define-fun replacement () Int 65533)
(declare-const data (Array Int Int))
(declare-const singles (Array Int Int))
(declare-const pairs (Array Int Int))
(declare-const n Int)
(declare-const i Int)
(declare-const prior Int)
(declare-const repair Bool)
(assert (and (<= 0 i) (< i n) (<= n limit)))
(define-fun first () Int (select data i))
(define-fun next () Int (+ i 1))
(define-fun present () Bool (< next n))
(define-fun trail () Int (select data next))
(define-fun single () Int (select singles first))
(define-fun pair () Int (select pairs (+ (* 256 first) trail)))
(define-fun ascii ((x Int)) Bool (< x 128))
(define-fun bmp ((x Int)) Bool (or (<= 0 x 55295) (<= 57344 x 65535)))
(assert (and (<= 0 first 255) (=> present (<= 0 trail 255))))
(assert (and (bmp single) (=> present (bmp pair))))
(define-fun lead () Bool (and (not (ascii first)) (= single 0)))
(define-fun mapped () Bool (and present (distinct pair 0)))
(define-fun bad () Bool (and lead (not mapped)))
(define-fun accepted () Bool (or repair (not bad)))
(define-fun skip () Bool
    (and lead present (or mapped (and repair (not (ascii trail))))))
(define-fun end () Int (+ next (ite skip 1 0)))
(define-fun scalar () Int
    (ite (ascii first) first (ite (not lead) single (ite mapped pair replacement))))
(define-fun width ((x Int)) Int (ite (< x 128) 1 (ite (< x 2048) 2 3)))

; A successful step consumes exactly one single or lead, followed by
; either a defined trail or a malformed non-ASCII trail. Missing and
; rejected sequences never read past n.
(echo "replacement.advance")
(check-sat)
(push 1)
(assert (not (and (< i end) (<= end n) (< (- n end) (- n i))
                  (= (= end next)
                     (or (not lead) (not present)
                         (and bad (or (not repair) (ascii trail)))))
                  (=> (not accepted) (= end next))
                  (=> accepted (bmp scalar)))))
(check-sat)
(pop 1)
(push 1)
; Retrying a non-ASCII malformed trail can merge it with a valid suffix.
(assert (and bad repair present (not (ascii trail)) (distinct end next)))
(check-sat)
(pop 1)

; On a missing two-byte mapping the next iteration must still see an
; ASCII trail. Its value, even zero, always represents itself.
(push 1)
(assert (and repair bad present (ascii trail)))
(echo "replacement.retry")
(check-sat)
(push 1)
(assert (not (and accepted (= scalar replacement) (< end n)
                  (= (select data end) trail) (= (width trail) 1)
                  (= (+ end 1) (+ i 2)))))
(check-sat)
(pop 1)
(push 1)
; Consuming DEL as a high byte drops a visible seven-bit value.
(assert (and (= trail 127) (distinct (+ i 2) end)))
(check-sat)
(pop 1)
(pop 1)

; Content agreement on any prefix accepted in strict mode is inductive.
; Switching on repair cannot change the cursor or the scalar there.
(push 1)
(assert (not bad))
(define-fun strict-width () Int (ite lead 2 1))
(define-fun strict-value () Int (ite lead pair (ite (ascii first) first single)))
(echo "replacement.preserve")
(check-sat)
(push 1)
(assert (not (and accepted (= (- end i) strict-width) (= scalar strict-value))))
(check-sat)
(pop 1)
(push 1)
; Treating a defined private-use single as an invalid lead changes data.
(assert (and repair (not (ascii first)) (<= 57344 single 63743)
             (distinct scalar replacement)))
(check-sat)
(pop 1)
(pop 1)

; Preflight and emission start at zero. One successful step increases the
; count by at most three bytes and preserves the reservation invariant.
(define-fun charged () Int (+ prior (width scalar)))
(assert (<= 0 prior (* 3 i)))
(push 1)
(assert accepted)
(echo "replacement.reserve")
(check-sat)
(push 1)
(assert (not (and (< prior charged) (<= 1 charged (* 3 end) (* 3 limit))
                  (<= (+ charged (* 3 (- n end))) 50331648))))
(check-sat)
(pop 1)
(push 1)
; Budgeting one byte for U+FFFD underestimates the actual UTF-8 output.
(assert (and bad (distinct charged (+ prior 1))))
(check-sat)
(pop 1)
(pop 1)

; The single-byte decoder reserves n initially and adds only excess
; bytes. Defined non-ASCII cells are above 127 in these pages.
(push 1)
(assert (<= i prior))
(assert (or (ascii first) (= single 0) (>= single 128)))
(assert (or repair (not lead)))
(define-fun value () Int
    (ite (ascii first) first (ite (= single 0) replacement single)))
(define-fun estimate () Int (+ prior (- n i)))
(define-fun excess () Int (ite (ascii first) 0 (ite (< value 2048) 1 2)))
(echo "replacement.single")
(check-sat)
(push 1)
(assert (not (and (= (+ estimate excess) (+ prior (width value) (- n next)))
                  (<= n (+ estimate excess) (* 3 n) 50331648))))
(check-sat)
(pop 1)
(push 1)
; Confusing NUL with a missing high byte changes both text and size.
(assert (and (= first 0) repair (distinct (width value) (width replacement))))
(check-sat)
(pop 1)
(pop 1)
(exit)
