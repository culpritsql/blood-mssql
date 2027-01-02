; Ten push partitions and eleven reserved-input partitions. Physical
; buffer indices correspond to an abstract sequence of unread bytes.
(set-logic QF_LIA)
(define-fun limit () Int 17043528)
(define-fun domain ((u Int) (h Int) (n Int)) Bool
    (and (<= 0 h u limit) (<= 0 n 9223372036854775807)))
(define-fun fits ((u Int) (h Int) (n Int)) Bool (<= (+ (- u h) n) limit))
(define-fun compact ((u Int) (h Int) (n Int)) Bool
    (and (fits u h n) (> h 0) (or (>= h (- u h)) (> (+ u n) limit))))
(define-fun partition ((u Int) (h Int) (n Int)) Int
    (ite (not (fits u h n)) 0
    (ite (= h 0) 1
    (ite (not (compact u h n)) 2
    (ite (= h u) 3 (ite (>= h (- u h)) 4 5))))))
(define-fun witness ((u Int) (h Int) (n Int) (p Int)) Bool
    (and (domain u h n) (= (partition u h n) p)))
(declare-const used Int)
(declare-const head Int)
(declare-const incoming Int)
(assert (domain used head incoming))
(define-fun id () Int (partition used head incoming))
(define-fun accepts () Bool (fits used head incoming))
(define-fun moves () Bool (compact used head incoming))
(define-fun unread () Int (- used head))
(define-fun kept () Int (ite moves 0 head))
(define-fun after () Int (ite accepts (+ kept unread incoming) used))

; A concrete inhabitant of every domain. A refusal or overlap needs data.
(echo "queue.cover")
(check-sat)
(push 1)
(assert (not (and
    (witness limit 0 1 0)
    (witness 0 0 0 1) (witness 0 0 1 1)
    (witness 3 1 0 2) (witness 3 1 1 2)
    (witness 1 1 0 3) (witness 1 1 1 3)
    (witness 2 1 0 4) (witness 2 1 1 4)
    (witness limit 1 1 5)
    (<= 0 id 5)
    (=> (or (= id 0) (= id 5)) (> incoming 0)))))
(check-sat)
(pop 1)
(push 1)
; Omitting the overlapping move excludes a reachable case.
(assert (= id 5))
(check-sat)
(pop 1)

(echo "queue.capacity")
(check-sat)
(push 1)
(assert (not (and
    (< (+ used incoming) 18446744073709551616)
    (<= 0 kept after limit)
    (= accepts (<= incoming (- limit unread)))
    (=> accepts (= (- after kept) (+ unread incoming)))
    (=> (not accepts) (and (= kept head) (= after used))))))
(check-sat)
(pop 1)
(push 1)
; Charging consumed bytes falsely rejects a legal append.
(assert (and accepts (> (+ used incoming) limit)))
(check-sat)
(pop 1)

; In a forward move an earlier write cannot corrupt a later source.
(push 1)
(declare-const a Int)
(declare-const b Int)
(assert (and (= id 5) (<= 0 a b) (< b unread)))
(echo "queue.overlap")
(check-sat)
(push 1)
(assert (not (and (< head unread) (< a (+ head b) used))))
(check-sat)
(pop 1)
(push 1)
; Copying in reverse could overwrite a later source.
(assert (= (+ head a) b))
(check-sat)
(pop 1)
(pop 1)

; Every resulting byte has one source in the queue or in the input.
(push 1)
(declare-const j Int)
(assert (and accepts (<= 0 j) (< j (- after kept))))
(define-fun address () Int (+ kept j))
(define-fun insertion () Int (ite (= id 3) 0 (ite (>= id 4) unread used)))
(define-fun in-old () Bool (< address insertion))
(define-fun origin () Int (ite in-old
    (ite (>= id 4) (+ address head) address) (- address insertion)))
(echo "queue.origin")
(check-sat)
(push 1)
(assert (not (and (= insertion (+ kept unread))
    (= in-old (< j unread))
    (=> in-old (and (= origin (+ head j)) (<= head origin) (< origin used)))
    (=> (not in-old) (and (= origin (- j unread)) (<= 0 origin) (< origin incoming))))))
(check-sat)
(pop 1)
(push 1)
; Reusing the previous end after compaction loses a new byte.
(assert (and (not in-old) (< address used)))
(check-sat)
(pop 1)
(pop 1)

; Split the incoming slice anywhere. Both portions fit and select the same
; source and offset as one contiguous push, regardless of physical head.
(push 1)
(declare-const cut Int)
(declare-const pos Int)
(assert (and accepts (<= 0 cut incoming) (<= 0 pos) (< pos (+ unread incoming))))
(define-fun h1 () Int (ite (compact used head cut) 0 head))
(define-fun u1 () Int (+ h1 unread cut))
(define-fun first () Bool (< pos (- u1 h1)))
(define-fun old () Bool (and first (< pos unread)))
(define-fun offset () Int
    (ite first (ite old (+ head pos) (- pos unread)) (+ cut (- pos (- u1 h1)))))
(echo "queue.split")
(check-sat)
(push 1)
(assert (not (and (fits used head cut)
    (domain u1 h1 (- incoming cut)) (fits u1 h1 (- incoming cut))
    (= old (< pos unread)) (= offset (ite old (+ head pos) (- pos unread))))))
(check-sat)
(pop 1)
(push 1)
; Failing to advance the incoming pointer after splitting replays bytes.
(assert (and (not first) (distinct offset (- pos (- u1 h1)))))
(check-sat)
(pop 1)
(pop 1)

; Consume a prefix. Logical head advancement preserves the complete suffix
; even when it begins the next server message.
(push 1)
(declare-const consumed Int)
(declare-const tail Int)
(assert (and (<= 0 consumed unread) (<= 0 tail) (< tail (- unread consumed))))
(echo "queue.consume")
(check-sat)
(push 1)
(assert (not (and (domain used (+ head consumed) incoming)
    (< (+ head consumed tail) used)
    (= (+ (+ head consumed) tail) (+ head (+ consumed tail))))))
(check-sat)
(pop 1)
(push 1)
; An extra byte of head advancement would consume the final unread byte.
(assert (= (+ head consumed tail 1) used))
(check-sat)
(pop 1)
(pop 1)

; The arithmetic result is independent of the emitted Bytes.len load,
; whose metadata further restricts a compiled length to below 2^48.
(push 1)
(declare-const total Int)
(declare-const consumed Int)
(assert (<= 0 consumed total 18446744073709551615))
(define-fun remaining () Int (- total consumed))
(echo "queue.availability")
(check-sat)
(push 1)
(assert (not (and
    (<= 0 remaining total)
    (= (+ remaining consumed) total)
    (= (= remaining 0) (= consumed total))
    (=> (< total 281474976710656) (< remaining 281474976710656)))))
(check-sat)
(pop 1)
(push 1)
; Reporting the total length counts consumed bytes again.
(assert (not (= total remaining)))
(check-sat)
(pop 1)
(pop 1)

; Reserved input supplies an entire second buffer. Its first unread
; bytes are caller-owned scratch until the reader overwrites them.
; As in the slice lemmas above, the mathematical length ranges through
; 2^63 - 1. This includes every Bytes length below 2^48. The length
; includes the reservation. A null buffer has zero capacity and length.
(push 1)
(declare-const reserved Int)
(assert (<= 0 reserved 18446744073709551615))
(define-fun reservation ((u Int) (h Int) (n Int) (r Int)) Int
    (let ((prefix (- u h)) (extra (- n (- u h))))
        (ite (not (= r prefix)) 0
        (ite (< n prefix) 1
        (ite (> n limit) 2
        (ite (< extra prefix)
            (ite (= extra 0) 3
            (ite (not (compact u h extra)) 4 (ite (>= h prefix) 5 6)))
            (ite (= n 0) 7 (ite (= prefix 0) 8 (ite (= extra prefix) 9 10)))))))))
(define-fun inhabit ((u Int) (h Int) (n Int) (r Int) (p Int)) Bool
    (and (domain u h n) (<= 0 r 18446744073709551615) (= (reservation u h n r) p)))
(define-fun action () Int (reservation used head incoming reserved))
(define-fun admitted () Bool (and (= unread reserved) (<= reserved incoming limit)))
(define-fun added () Int (- incoming unread))
(define-fun exchange () Bool (>= action 7))
(define-fun appended () Bool (<= 3 action 6))
(define-fun start () Int (ite (or exchange (compact used head added)) 0 head))

(echo "queue.reservations")
(check-sat)
(push 1)
(assert (not (and
    (inhabit 0 0 0 1 0) (inhabit 1 0 0 1 1)
    (inhabit 0 0 (+ limit 1) 0 2) (inhabit 1 0 1 1 3)
    (inhabit 2 0 3 2 4) (inhabit 4 2 3 2 5)
    (inhabit limit 1 limit (- limit 1) 6)
    (inhabit 0 0 0 0 7) (inhabit 0 0 1 0 8)
    (inhabit 2 1 2 1 9) (inhabit 2 1 3 1 10)
    (<= 0 action 10)
    (=> (= used 0) (or (= action 0) (= action 2) (= action 7) (= action 8)))
    (=> (= incoming 0) (or (= action 0) (= action 1) (= action 7)))
    (=> (and (= used 0) (= incoming 0)) (or (= action 0) (= action 7)))
    (= admitted (or appended exchange))
    (not (and appended exchange)))))
(check-sat)
(pop 1)
(push 1)
; Omitting equal-length handoff loses a nonempty case.
(assert (= action 9))
(check-sat)
(pop 1)

; Each admission obeys the same logical and physical bounds as push.
; Between the two buffers a short arrival copies only the new suffix,
; and an exchange copies only the old prefix. Compaction is separate.
(push 1)
(assert admitted)
(define-fun copied () Int (ite exchange unread added))
(echo "queue.handoff")
(check-sat)
(push 1)
(assert (not (and
    (fits used head added)
    (= exchange (<= unread added))
    (<= 0 copied added)
    (<= copied unread)
    (<= 0 start (+ start incoming) limit)
    (= (- (+ start incoming) start) (+ unread added))
    (=> (and appended (not (= start 0))) (= start head)))))
(check-sat)
(pop 1)
(push 1)
; Always exchanging would copy more prior data than this read added.
(assert (< 0 added unread))
(check-sat)
(pop 1)

; An arbitrary output index selects exactly one source. In the received
; suffix the source offset includes the reservation even on a short read.
(push 1)
(declare-const pos Int)
(assert (<= 0 pos))
(assert (< pos incoming))
(echo "queue.source")
(check-sat)
(push 1)
(assert (not (and
    (< (+ start pos) limit)
    (ite (< pos unread)
        (and (<= head (+ head pos)) (< (+ head pos) used))
        (and (<= reserved pos) (= pos (+ reserved (- pos unread)))
            (< (- pos unread) added))))))
(check-sat)
(pop 1)
(push 1)
; Treating the reserved bytes as data aliases the first output suffix.
(assert (and (> reserved 0) (= pos unread)))
(check-sat)
(pop 1)
(pop 1)
(pop 1)
(pop 1)
