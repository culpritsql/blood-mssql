; Length and ownership invariant for arbitrary calls to MessageReader.
; This model consumes the outcomes of queue.smt2, response_header and
; the nine packet_step classes in verification/llvm/readers.saw.
; Header validity and EOM are independent booleans. A valid header always
; includes at least one body byte unless it is the final packet.
(set-logic QF_LIA)
(define-fun limit () Int 17043528)
(define-fun message () Int 16777216)
(define-fun allowed ((n Int)) Bool (<= 512 n 32767))

; All counters in the ledger except unread/pending are mathematical ghost
; variables. Delivered counts payload bytes handed to the caller. Every
; consumed header accounts for exactly eight more bytes on the wire.
(define-fun owned ((fed Int) (headers Int) (delivered Int) (unread Int)
                   (pending Int) (pin Int) (stream Bool)) Bool
    (and (>= headers 0) (>= delivered 0)
         (<= 0 unread limit) (<= 0 pending message)
         (= fed (+ unread (* 8 headers) pending delivered))
         (<= (+ pending delivered) (* headers 32759))
         (or (allowed pin) (and (= pin 0) (= pending 0) (not stream)))
         (=> stream (= pending 0))
         (=> (and (> pin 0) (= unread 0)) (> headers 0))))
(declare-const fed Int)
(declare-const headers Int)
(declare-const delivered Int)
(declare-const unread Int)
(declare-const pending Int)
(declare-const pin Int)
(declare-const stream Bool)
(assert (owned fed headers delivered unread pending pin stream))

(echo "receive.seed")
(check-sat)
(push 1)
(assert (not (owned 0 0 0 0 0 0 false)))
(check-sat)
(pop 1)

(declare-const incoming Int)
(assert (<= 0 incoming 9223372036854775807))
(define-fun admitted () Int (ite (<= incoming (- limit unread)) incoming 0))
(echo "receive.enqueue")
(check-sat)
(push 1)
(assert (not (owned (+ fed admitted) headers delivered (+ unread admitted) pending pin stream)))
(check-sat)
(pop 1)
(push 1)
; Counting an overfull chunk before closing would break conservation.
(assert (> incoming (- limit unread)))
(assert (not (owned (+ fed incoming) headers delivered unread pending pin stream)))
(check-sat)
(pop 1)

(declare-const size Int)
(declare-const mode Bool)
(declare-const length Int)
(declare-const valid Bool)
(declare-const final Bool)
(assert (and (<= 0 size 65535) (<= 0 length 65535)))
(assert (=> valid (and (<= 8 length size) (or final (> length 8)))))
(define-fun legal ((p Int) (s Bool)) Bool
    (and (allowed size) (or (= p 0) (and (= p size) (= s mode)))))
(define-fun body () Int (- length 8))
(define-fun excess () Bool (and (not mode) (> (+ pending body) message)))
; Only read validity, length or final when there is a complete header.
(define-fun outcome ((p Int) (s Bool) (n Int)) Int
    (ite (not (legal p s)) 0
    (ite (= n 0) 1
    (ite (< n 8) 2
    (ite (not valid) 3
    (ite excess 4
    (ite (< n length) 5
    (ite (= length 8) 6
    (ite final 7 8)))))))))
(define-fun path () Int (outcome pin stream unread))
(define-fun failure () Bool (or (= path 0) (= path 3) (= path 4)))
(define-fun waiting () Bool (or (= path 1) (= path 2) (= path 5)))
(define-fun pulled () Bool (>= path 6))
(define-fun done () Bool (and pulled final))
(define-fun released () Bool (and pulled (or final mode)))
(define-fun frozen () Bool (and (legal pin stream) (> unread 0)))
(define-fun tail () Int (ite pulled (- unread length) unread))
(define-fun held () Int (ite released 0 (ite pulled (+ pending body) pending)))
(define-fun handed () Int (ite released (+ pending body) 0))
(define-fun newPin () Int (ite done 0 (ite frozen size pin)))
(define-fun newMode () Bool (ite done false (ite frozen mode stream)))

(echo "receive.paths")
(check-sat)
(push 1)
; Independent guards count the exhaustive mutually exclusive alternatives.
(assert (not (and
    (= (+ (ite failure 1 0) (ite waiting 1 0) (ite pulled 1 0)) 1)
    (= failure (or (not (legal pin stream)) (and (>= unread 8) (or (not valid) excess))))
    (= waiting (and (legal pin stream) (or (< unread 8)
                    (and valid (not excess) (< unread length)))))
    (= pulled (and (legal pin stream) (>= unread 8) valid (not excess) (>= unread length)))
    (= done (or (= path 6) (= path 7)))
    (=> mode (distinct path 4))
    (=> (and (>= unread 8) (legal pin stream))
        (and (>= (+ pending length) 0) (< (+ pending length) 18446744073709551616)))) ))
(check-sat)
(pop 1)
(push 1)
; Checking the limit only after the full body arrives changes the outcome.
(assert (and (= path 4) (< unread length)))
(check-sat)
(pop 1)

(echo "receive.step")
(check-sat)
(push 1)
(assert (not (owned fed (+ headers (ite pulled 1 0))
                    (+ delivered handed) tail held newPin newMode)))
(check-sat)
(pop 1)
(push 1)
; Failing to clear the old payload on transfer counts bytes twice.
(assert (and released (> pending 0)))
(assert (not (owned fed (+ headers 1) (+ delivered handed) tail pending newPin newMode)))
(check-sat)
(pop 1)

(echo "receive.transfer")
(check-sat)
(push 1)
(assert (not (and
    (=> (not pulled) (and (= held pending) (= tail unread) (= handed 0)))
    (=> pulled (= (+ held handed) (+ pending body)))
    (=> (and pulled mode) (and (= pending 0) (= held 0) (= handed body)))
    (=> (and pulled (not mode) (not final)) (and (= held (+ pending body)) (= handed 0)))
    (=> done (and (= newPin 0) (not newMode) (= held 0) (= handed (+ pending body))))
    (=> (and frozen (not done)) (and (= newPin size) (= newMode mode)))
    (=> (not (legal pin stream)) (and (= newPin pin) (= newMode stream)))) ))
(check-sat)
(pop 1)
(push 1)
; A final empty packet need not mean an empty message.
(assert (and done (= length 8) (> handed 0)))
(check-sat)
(pop 1)

; Finitely many iterations of next() per drain, even when every packet
; contains just one body byte. A stall always leaves room for 16 KiB.
(echo "receive.progress")
(check-sat)
(push 1)
(assert (not (and
    (=> pulled (and (>= tail 0) (<= (+ tail 8) unread)))
    (=> (= path 8) (and (< tail unread) (<= (+ tail 9) unread)))
    (=> waiting (and (< unread size) (< unread 32767)
                     (<= (+ unread 16384) limit)))
    (=> (= path 5) (and (<= 8 unread) (< unread length)))
    (=> (and (= tail 0) (= newPin 0)) (and (= held 0) (not newMode)))
    (=> (and pulled (not final)) (> newPin 0)))) )
(check-sat)
(pop 1)
(push 1)
; Testing the queue alone at EOF would accept a missing final packet.
(assert (and (= tail 0) (> newPin 0) pulled))
(check-sat)
(pop 1)

; One invocation of MessageReader.next with enough payload storage.
; The three progress tags and the progress region's return values are
; separate. A failed consume goes directly to the other region.
(push 1)
(assert (not mode))
(declare-const capacity Int)
(assert (<= pending capacity 9223372036854775807))
(assert (=> pulled (<= (+ pending body) capacity)))
(define-fun progressTag () Int (ite pulled (ite final 2 1) 0))
(define-fun readExit () Int
    (ite failure (- 1) (ite (= progressTag 0) 0 (ite (= progressTag 2) 1 2))))
(define-fun repeatRead () Bool (= readExit 2))

; Each previous repeat consumed one header and at least one body byte.
; start and prior describe the original call, including an existing
; partial payload. The current header is still part of unread.
(define-fun buffered ((start Int) (prior Int) (steps Int) (rest Int) (partial Int)) Bool
    (and (<= 0 rest start limit) (<= 0 prior partial message)
         (<= 0 steps (- partial prior) (* 32759 steps))
         (= (- start rest) (+ (* 8 steps) (- partial prior)))))
(declare-const start Int)
(declare-const prior Int)
(declare-const steps Int)
(assert (buffered start prior steps unread pending))
(define-fun again () Int (+ steps 1))
(echo "receive.buffered")
(push 1)
; A noninitial repeat can fill the reserved payload exactly.
(assert (and (= path 8) (> steps 0) (= held capacity)))
(check-sat)
(pop 1)
(push 1)
(assert (not (and
    (buffered unread pending 0 unread pending)
    (= (= readExit (- 1)) failure)
    (= (= readExit 0) waiting)
    (= (= readExit 1) done)
    (= repeatRead (= path 8))
    (<= (+ (* 9 steps) unread) start)
    (=> repeatRead (and
        (buffered start prior again tail held)
        (= newPin size) (not newMode) (= handed 0)
        (<= 0 (- capacity held)) (< (- capacity held) (- capacity pending))
        (<= (+ (* 9 again) tail) start)))
    (=> done (and
        (= (+ (* 8 again) (- handed prior) tail) start)
        (<= prior handed capacity)
        (= held 0) (= newPin 0) (not newMode)))) ))
(check-sat)
(pop 1)
(push 1)
; Re-entering with the old cursor would count the packet twice.
(assert (and (= path 8) (not (buffered start prior again unread held))))
(check-sat)
(pop 2)

; Reading a proper prefix of a still-undecidable packet freezes the
; setting. Appending any later suffix, checking the same size and mode,
; then re-evaluating the header produces the same result as one read.
; The header facts in both evaluations refer to the same eight bytes
; when present. Prefixes shorter than eight ignore them.
(echo "receive.split")
(push 1)
(assert (and waiting (<= (+ unread incoming) limit)))
(check-sat)
(push 1)
(define-fun joint () Int (+ unread incoming))
(define-fun freshPin () Int (ite (> joint 0) size pin))
(define-fun freshMode () Bool (ite (> joint 0) mode stream))
(assert (not (and
    (= (outcome newPin newMode joint) (outcome pin stream joint))
    (= (ite (> joint 0) size newPin) freshPin)
    (= (ite (> joint 0) mode newMode) freshMode)
    (= tail unread) (= held pending) (= handed 0)
    (legal newPin newMode)
    (=> (> unread 0) (and (= newPin size) (= newMode mode)))) ))
(check-sat)
(pop 1)
(push 1)
; An early return before pinning allows a mode switch in a partial header.
(assert (and (= path 2) (= pin 0) (not (= newMode stream))))
(check-sat)
(pop 2)

; Once we can decide a packet, an arbitrary suffix can neither change
; the error classification nor make us consume any of the suffix.
(echo "receive.suffix")
(push 1)
(assert (and (not waiting) (<= (+ unread incoming) limit)))
(check-sat)
(push 1)
(assert (not (and
    (= (outcome pin stream (+ unread incoming)) path)
    (= (ite pulled (- (+ unread incoming) length) (+ unread incoming))
       (+ tail incoming))
    (=> done (= newPin 0)))))
(check-sat)
(pop 1)
(push 1)
; Discarding all queued bytes at EOM drops the next message.
(assert (and done (> tail 0) (> incoming 0)))
(check-sat)
(pop 2)

; Projection onto a concatenation of payload bytes. Read position and
; payload position are arbitrary integers in the whole history. The byte
; identities themselves come from packet_step and queue.origin.
(declare-const i Int)
(define-fun oldPayload () Int (+ delivered pending))
(define-fun newPayload () Int (+ delivered handed held))
(define-fun consumed () Int (- fed unread))
(define-fun source () Int (+ consumed 8 (- i oldPayload)))
(echo "receive.origin")
(push 1)
(assert (and pulled (<= 0 i) (< i newPayload)))
(check-sat)
(push 1)
(assert (not (and
    (= newPayload (+ oldPayload body))
    (= (- fed tail) (+ consumed length))
    (= (>= i oldPayload) (and (<= (+ consumed 8) source) (< source (- fed tail))))
    (=> (>= i oldPayload) (and
         (= source (+ (* 8 (+ headers 1)) i))
         (= (- i delivered) (+ pending (- source (+ consumed 8))))
         (< source fed)))
    (= (and (< i (+ delivered handed)) (>= i delivered)) (and released (>= i delivered)))) ))
(check-sat)
(pop 1)
(push 1)
; Starting the copy one byte too early would copy a header octet.
(assert (and (= i oldPayload) (= (- source 1) (+ consumed 7))))
(check-sat)
(pop 2)
