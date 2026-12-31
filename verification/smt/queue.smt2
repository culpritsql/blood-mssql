; Ten partitions in tds.MessageReader.push.saw. Physical buffer indices
; correspond to an abstract sequence of unread bytes.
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
