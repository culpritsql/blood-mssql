; MS-TDS 2.2.5.2.3. Compose tds/codec/data.blood's allocating reader
; with the reservations in tds/response/stream/plp.blood. Integers count
; bytes. The LLVM contracts separately check finite-width operations.
(set-logic QF_AUFLIA)
(define-fun limit () Int 16777216)
(define-fun null-mark () Int 18446744073709551615)
(define-fun unknown-mark () Int 18446744073709551614)
(declare-const base Int)
(declare-const capacity Int)
(declare-const total Int)
(declare-const used Int)
(declare-const chunks Int)
(declare-const cursor Int)
(declare-const amount Int)
(declare-const available Int)
(assert (and (<= 0 base limit) (<= 0 capacity limit) (<= 0 total null-mark)))
(define-fun unknown () Bool (= total unknown-mark))
(define-fun absent () Bool (= total null-mark))
(define-fun admitted () Bool (or unknown (<= total capacity)))
(define-fun prefix ((off Int) (n Int) (bytes Int)) Bool
    (and admitted (<= 0 n bytes capacity) (<= bytes total)
         (= (= n 0) (= bytes 0))
         (= off (+ base 8 (* 4 n) bytes))
         (<= (+ off 4) limit)))

; A complete header at the scanner's minimum wire budget. Narrow UDT
; declarations impose a separate capacity check in read_plp.
(define-fun start () Int (+ base 8))
(define-fun minimum () Int (ite unknown 0 total))
(define-fun overhead () Int (ite (= minimum 0) 4 8))
(push 1)
(assert (<= (ite absent start (+ start minimum overhead)) limit))
(assert (or absent unknown (<= total capacity)))
(echo "plp.open")
(check-sat)
(push 1)
(assert (not (and (<= start limit) (= (not absent) (prefix start 0 0))
                  (=> (not absent) (or unknown (<= total limit))))))
(check-sat)
(pop 1)
(push 1)
; Requiring a terminator after NULL consumes bytes from the next field.
(assert (and absent (> (+ start 4) limit)))
(check-sat)
(pop 1)
(pop 1)

; Each nonempty step reserves a count and exactly one payload, leaving
; enough room for eventual termination. The model's absolute offset and
; chunk count survive arbitrary repetition of this step.
(define-fun body () Int (+ cursor 4))
(define-fun end () Int (+ body amount))
(define-fun charge () Int (+ used amount))
(define-fun reserved () Bool
    (and (<= (+ end 4) limit) (<= charge total)))
(define-fun commit () Bool
    (and (<= amount (- limit used)) (<= charge total) (<= charge capacity)
         (<= end available)))
(push 1)
(assert (prefix cursor chunks used))
(push 1)
(assert (and (<= 1 amount 4294967295) (<= body available limit)))
(assert (and reserved (<= charge capacity)))
(echo "plp.commit")
(check-sat)
(push 1)
(assert (not (and (prefix end (+ chunks 1) charge)
                  (< (- limit end) (- limit cursor)) (< used charge)
                  (= commit (<= end available))
                  (=> commit (<= 0 (- available end))))))
(check-sat)
(pop 1)
(push 1)
; Charging only the latest chunk forgets the earlier payload.
(assert (and commit (> used 0) (not (prefix end (+ chunks 1) amount))))
(check-sat)
(pop 1)

; When the count but not all its data has arrived, scan_plp_chunk
; advances past the outstanding body. Subsequent incomplete resumes
; cannot count it a second time. read_plp_piece consumes only the count.
(declare-const resumed Int)
(push 1)
(assert (and (<= available resumed) (< resumed end)))
(echo "plp.pending")
(check-sat)
(push 1)
(assert (not (and (not commit) (<= body available)
                  (< resumed (+ end 4)) (<= (+ end 4) limit)
                  (prefix end (+ chunks 1) charge)
                  (= (- end available) (- amount (- available body))))))
(check-sat)
(pop 1)
(push 1)
; Scanning for a count inside the incomplete body reads arbitrary payload.
(assert (<= (+ body 4) resumed))
(check-sat)
(pop 1)
(pop 1)

; Extensional content invariant at any index i. The prior prefix agrees
; with the logical byte stream and the complete next chunk supplies its
; following bytes. Spare capacity has arbitrary initial contents.
(declare-const wire (Array Int Int))
(declare-const logical (Array Int Int))
(declare-const prior (Array Int Int))
(declare-const room Int)
(declare-const i Int)
(define-fun payload-byte () Int (+ body (- i used)))
(define-fun here () Bool (and (<= used i) (< i charge)))
(define-fun stored () Int
    (ite here (select wire payload-byte) (select prior i)))
(assert (and commit (<= charge room) (<= 0 i) (< i room)))
(assert (=> (< i used) (= (select prior i) (select logical i))))
(assert (=> here (= (select wire payload-byte) (select logical i))))
(echo "plp.append")
(check-sat)
(push 1)
(assert (not (and (= here (and (<= body payload-byte) (< payload-byte end)))
                  (= stored (ite (< i charge) (select logical i) (select prior i))))))
(check-sat)
(pop 1)
(push 1)
; A one-byte zero payload follows a low count byte of 1. Copying at
; the count instead of the body stores the length as user data.
(assert (and here (= amount 1) (= (select wire cursor) 1) (= (select logical i) 0)
             (distinct (select wire (- payload-byte 4)) (select logical i))))
(check-sat)
(pop 1)
(pop 1)

; Completion measures the entire form including every count, not just
; payload size. A nonempty body uses at least one count of its own.
(assert (or unknown (= used total)))
(echo "plp.finish")
(check-sat)
(push 1)
(assert (not (and (= body (+ base 12 (* 4 chunks) used))
                  (<= body limit) (<= chunks 3355440)
                  (=> (> used 0) (<= used (- limit base 16)))
                  (=> (= used 0) (= body (+ base 12))))))
(check-sat)
(pop 1)
(push 1)
; A one-chunk length formula undercounts any second count.
(assert (and (> chunks 1) (< (+ base 16 used) body)))
(check-sat)
(pop 1)
(pop 1)

; A character window spans one through four bytes. Its bytes may lie on
; either side of an arbitrary split, including an odd UTF-16 boundary.
; Map payload index to wire offset, skip the intervening length word, then
; require the inverse to select the same logical byte. No scalar validity
; or particular character encoding is assumed.
(declare-const width Int)
(declare-const n Int)
(declare-const split Int)
(declare-const character Int)
(declare-const k Int)
(define-fun index () Int (+ character k))
(define-fun first () Int (+ base 12))
(define-fun gap () Int (+ first split))
(define-fun location () Int
    (ite (< index split) (+ first index) (+ gap 4 (- index split))))
(define-fun ungap ((at Int)) Int
    (ite (< at gap) (- at first) (- at (+ first 4))))
(push 1)
(assert (and (<= 1 width 4) (<= 0 character) (<= (+ character width) n)
             (<= 0 k) (< k width) (< 0 split n) (<= (+ base 20 n) limit)))
(echo "plp.split")
(check-sat)
(push 1)
(assert (not (and (<= first location) (< location (+ first 4 n))
                  (or (< location gap) (<= (+ gap 4) location))
                  (= (ungap location) index))))
(check-sat)
(pop 1)
(push 1)
; Treating an odd split as a whole UTF-16 unit loses one byte.
(assert (and (= width 2) (= character 0) (= split 1) (= k 1)
             (distinct (+ first index) location)))
(check-sat)
(pop 1)
(pop 1)

; Single-chunk emission. A typed NULL has no length word. An empty value
; has exactly one zero count. Known and unknown totals share the same size.
(declare-const is-null Bool)
(declare-const unmeasured Bool)
(define-fun hint () Int
    (ite is-null null-mark (ite unmeasured unknown-mark n)))
(define-fun header () Int (ite (> n 0) 12 8))
(define-fun frame-size () Int (+ header n (ite is-null 0 4)))
(define-fun planned () Int (ite is-null 8 (ite (= n 0) 12 (+ 16 n))))
(assert (and (<= 0 n limit) (=> is-null (= n 0))
             (<= (+ base planned) limit)))
(echo "plp.writer")
(check-sat)
(push 1)
(assert (not (and (= planned frame-size)
                  (= is-null (= hint null-mark))
                  (= (and (not is-null) unmeasured) (= hint unknown-mark))
                  (=> (not is-null) (or (= hint n) (= hint unknown-mark)))
                  (<= n 4294967295) (<= (+ base frame-size) limit))))
(check-sat)
(pop 1)
(push 1)
; An extra zero count on empty data consumes the following field.
(assert (and (not is-null) (= n 0) (< planned (+ 12 n 4))))
(check-sat)
(pop 1)

; A prefix may cut any total, count, body or terminator. Compare the
; composed reader to the greatest complete boundary of the emitted form.
(declare-const cut Int)
(define-fun have-total () Bool (>= cut 8))
(define-fun have-count () Bool (and (distinct hint null-mark) (>= cut 12)))
(define-fun have-body () Bool (and have-count (> n 0) (>= cut (+ 12 n))))
(define-fun have-stop () Bool
    (or (and have-count (= n 0)) (and have-body (>= cut (+ 16 n)))))
(define-fun complete () Bool
    (or (and have-total (= hint null-mark))
        (and have-stop (or (= hint unknown-mark) (= hint n)))))
(define-fun consumed () Int
    (+ (ite have-total 8 0) (ite have-count 4 0) (ite have-body n 0)
       (ite (and have-stop (> n 0)) 4 0)))
(define-fun boundary ((x Int)) Bool
    (or (= x 0) (= x 8) (= x planned) (and (not is-null) (= x 12))
        (and (> n 0) (= x (+ 12 n)))))
(declare-const previous Int)
(assert (and (<= 0 cut (- limit base)) (boundary previous) (<= previous cut)))
(echo "plp.cuts")
(check-sat)
(push 1)
(assert (not (and (= complete (>= cut planned)) (boundary consumed)
                  (<= previous consumed cut)
                  (=> complete (= consumed planned)))))
(check-sat)
(pop 1)
(push 1)
; Consuming a partial body violates atomicity even when its count fits.
(assert (and (> n 1) (< 12 cut (+ 12 n)) (distinct consumed cut)))
(check-sat)
(pop 1)
(exit)
