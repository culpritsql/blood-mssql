; MS-TDS 2.2.5.3.1. UTF-16 counts exclude a terminator. Text validity,
; statement binding and the actual server timer are outside this model.
(set-logic QF_BV)
(define-sort U16 () (_ BitVec 16))
(define-sort U32 () (_ BitVec 32))
(define-sort U64 () (_ BitVec 64))
(define-fun limit () U64 (_ bv16777216 64))
(define-fun twice ((x U64)) U64 (bvshl x (_ bv1 64)))
(define-fun field ((x U64)) U64 ((_ zero_extend 48) ((_ extract 15 0) (twice x))))
(define-fun minimum ((a U64) (b U64)) U64 (ite (bvult a b) a b))

; A valid scalar contributes 1..3 UTF-8 bytes per UTF-16 unit on average.
; Use 66-bit arithmetic for the assumption even when the input is too long.
(declare-const octets U64)
(declare-const units U64)
(declare-const bound U16)
(define-fun unit-cap () U64 ((_ zero_extend 48) (bvlshr bound #x0001)))
(define-fun scan () Bool (bvule octets (bvmul unit-cap (_ bv3 64))))
(push 1)
(assert (and (or (= bound (_ bv4000 16)) (= bound #xffff))
             (bvule units octets)
             (bvule ((_ zero_extend 2) octets)
                    (bvmul ((_ zero_extend 2) units) (_ bv3 66)))))
(echo "notifications.scan")
(check-sat)
(push 1)
(assert (not (and (=> (bvule units unit-cap) scan)
                  (=> scan (and (bvule units (_ bv98301 64))
                                (= ((_ zero_extend 1) (twice units)) (concat units #b0)))))))
(check-sat)
(pop 1)
(push 1)
; A strict inequality at the scan gate rejects a valid all-BMP user ID.
(assert (and (= bound (_ bv4000 16)) (= units (_ bv2000 64))
             (= octets (_ bv6000 64)) scan (not (bvult octets (bvmul unit-cap (_ bv3 64))))))
(check-sat)
(pop 1)
(pop 1)

; Every legal header fits one of these byte-count domains. Each handoff
; below proves the predicate before the next stage assumes it.
(define-fun envelope ((h U64) (c U64)) Bool
    (and (bvule (_ bv36 64) h) (bvule h c) (bvule (_ bv504 64) c) (bvule c (_ bv32759 64))))
; At least 34 bytes are fixed overhead and the nonempty correlation.
(define-fun planned ((h U32) (d U64)) Bool
    (and (bvule (_ bv36 32) h) (bvule h (_ bv69570 32)) (= ((_ extract 0 0) h) #b0)
         (bvule d ((_ zero_extend 32) (bvlshr (bvsub h (_ bv34 32)) (_ bv1 32))))))
(push 1)

; Independent exact byte lengths have a 65th bit. Check before narrowing.
(declare-const user U64)
(declare-const deployment U64)
(define-fun fields-ok () Bool
    (and (bvuge user (_ bv1 64)) (bvule user (_ bv2000 64))
         (bvuge deployment (_ bv1 64)) (bvule deployment (_ bv32767 64))))
(define-fun fits-field ((units U64) (max-bytes (_ BitVec 65))) Bool
    (and (distinct units (_ bv0 64)) (bvule (concat units #b0) max-bytes)))
(echo "notifications.fields")
(check-sat)
(push 1)
(assert (not (and (= fields-ok (and (fits-field user (_ bv4000 65))
                                     (fits-field deployment (_ bv65535 65))))
                  (=> fields-ok (and (= (field user) (twice user))
                                     (= (field deployment) (twice deployment)))))))
(check-sat)
(pop 1)
(push 1)
; A premature u16 cast aliases an overlong deployment to one code unit.
(assert (and (= user (_ bv1 64)) (= deployment (_ bv32769 64))
             (not fields-ok) (= (field deployment) (_ bv2 64))))
(check-sat)
(pop 1)
(assert fields-ok)

; Omitting the timeout consumes no bytes regardless of inactive storage.
(declare-const timed Bool)
(declare-const seconds U32)
(define-fun timeout-ok () Bool
    (or (not timed) (and (distinct seconds #x00000000) (bvule seconds #x7fffffff))))
(define-fun timeout-bytes () U32 (ite timed (_ bv4 32) (_ bv0 32)))
(echo "notifications.timeout")
(check-sat)
(push 1)
(assert (not (= timeout-ok (or (not timed) (bvsgt seconds #x00000000)))))
(check-sat)
(pop 1)
(push 1)
; An unsigned nonzero check alone admits a negative signed interval.
(assert (and timed (= seconds #x80000000) (bvugt seconds #x00000000) (not timeout-ok)))
(check-sat)
(pop 1)
(assert timeout-ok)

; ALL_HEADERS starts with its four-byte total and exactly one 18-byte
; descriptor. The notification starts at 22 and its first string at 30.
; Compare the plan with a cursor advanced by the actual narrowing stores.
(define-fun notification () U32
    (bvadd (_ bv10 32)
           (bvadd ((_ extract 31 0) (field user))
                  (bvadd ((_ extract 31 0) (field deployment)) (ite timed #x00000004 #x00000000)))))
(define-fun headers () U32 (bvadd (_ bv22 32) notification))
(define-fun transaction-end () U32 (bvadd (_ bv4 32) (_ bv18 32)))
(define-fun user-end () U32 (bvadd (_ bv30 32) ((_ extract 31 0) (field user))))
(define-fun options-start () U32 (bvadd user-end (_ bv2 32)))
(define-fun options-end () U32 (bvadd options-start ((_ extract 31 0) (field deployment))))
(define-fun cursor () U32 (bvadd options-end timeout-bytes))
(echo "notifications.layout")
(check-sat)
(push 1)
(assert (not (and (= transaction-end (bvsub headers notification))
                  (= (bvadd transaction-end (_ bv8 32)) (_ bv30 32))
                  (bvult (_ bv30 32) user-end) (bvult user-end options-start)
                  (bvult options-start options-end) (bvule options-end cursor)
                  (= (bvult options-end cursor) timed)
                  (= (bvsub cursor (_ bv22 32)) notification) (= cursor headers)
                  (planned headers deployment))))
(check-sat)
(pop 1)
(push 1)
; Reading a two-unit surrogate pair's length as units starts the next
; USHORT inside its low surrogate.
(assert (and (= user (_ bv2 64)) (bvult (bvadd (_ bv30 32) ((_ extract 31 0) user)) user-end)))
(check-sat)
(pop 1)
(pop 1)

; Quantify every planned length independently of the field contents.
(push 1)
(declare-const headers U32)
(declare-const deployment U64)
(assert (planned headers deployment))
; Packet size includes the eight-byte big-endian TDS envelope. Check a
; subtraction on the negotiated size against addition in a wide register.
(declare-const packet U16)
(define-fun packet-ok () Bool (and (bvuge packet #x0200) (bvule packet #x7fff)))
(define-fun capacity () U64 ((_ zero_extend 48) (bvsub packet #x0008)))
(define-fun fits-first () Bool
    (and packet-ok (bvule (bvadd ((_ zero_extend 32) headers) (_ bv8 64)) ((_ zero_extend 48) packet))))
(echo "notifications.packet")
(check-sat)
(push 1)
(assert (not (and (= fits-first (and packet-ok (bvule ((_ zero_extend 32) headers) capacity)))
                  (=> fits-first (and (envelope ((_ zero_extend 32) headers) capacity)
                                      (bvule ((_ zero_extend 32) headers) (_ bv32758 64))
                                      (bvule deployment (_ bv16362 64)))))))
(check-sat)
(pop 1)
(push 1)
; Using the full packet as the payload budget spills one header byte.
(assert (and (= headers (_ bv506 32)) (= deployment (_ bv235 64))
             (= packet (_ bv513 16)) (= ((_ zero_extend 32) headers) (bvadd capacity (_ bv1 64)))
             (bvule ((_ zero_extend 32) headers) ((_ zero_extend 48) packet)) (not fits-first)))
(check-sat)
(pop 1)
(pop 1)

; Every admitted packet can be written as headers plus room. The envelope
; also allows odd header lengths the implementation cannot produce.
(declare-const headers U64)
(declare-const room U64)
(assert (and (bvule (_ bv36 64) headers) (bvule headers (_ bv32759 64))
             (bvule room (_ bv32759 64))))
(define-fun capacity () U64 (bvadd headers room))
(assert (envelope headers capacity))
(define-fun notification () U64 (bvsub headers (_ bv22 64)))

; Up to three input UTF-8 bytes per unit inside the batch length gate.
; An ordinary RPC plan already charges 22 bytes.
(push 1)
(declare-const sql-units U64)
(assert (bvule sql-units (_ bv25165824 64)))
(define-fun batch () U64 (bvadd headers (twice sql-units)))
(declare-const body U64)
(assert (bvule body (_ bv16777194 64)))
(define-fun ordinary () U64 (bvadd body (_ bv22 64)))
(define-fun rpc () U64 (bvadd ordinary notification))
(define-fun admit () Bool (bvule rpc limit))
(define-fun total () U64 (bvadd headers body))
(define-fun first-end () U64 (minimum total capacity))
(echo "notifications.message")
(check-sat)
(push 1)
(assert (not (and (= (bvule batch limit) (bvule (twice sql-units) (bvsub limit headers)))
                  (bvule headers batch) (= admit (bvule total limit))
                  (= admit (bvule notification (bvsub limit ordinary))) (= total rpc)
                  (bvule headers total) (bvule body total))))
(check-sat)
(pop 1)
(push 1)
; Forgetting the timeout when allocating admits a four-byte overrun.
(assert (and (= headers (_ bv40 64)) (= (bvsub notification (_ bv4 64)) (bvsub limit ordinary))
             (not admit) (= total (bvadd limit (_ bv4 64)))))
(check-sat)
(pop 1)

; The suffix begins after all headers. Even one free byte is usable
; by a spanning body, including a split UTF-16 code unit.
(assert admit)
(echo "notifications.fragment")
(check-sat)
(push 1)
(assert (not (and (bvule headers first-end) (bvule first-end total)
                  (= (bvsub first-end headers) (minimum body room)))))
(check-sat)
(pop 1)
(push 1)
; Rounding a nonfinal packet to whole UTF-16 units loses one free byte.
(assert (and (= headers (_ bv506 64)) (= room (_ bv1 64)) (= body (_ bv2 64))
             (distinct (bvsub first-end headers) (bvand room #xfffffffffffffffe))))
(check-sat)
(pop 1)
(pop 1)

; A continuation divides the suffix into source bytes already sent, a
; positive amount and an unsent tail. Check every such split up to the
; full limit for each component. The chosen chunk is positive, fits the
; remaining input and is bounded, so the actual split is included.
(declare-const source U64)
(declare-const amount U64)
(declare-const tail U64)
(assert (and (bvule source limit) (bvule tail limit) (bvule amount limit) (bvugt amount (_ bv0 64))))
(define-fun remaining () U64 (bvadd amount tail))
(define-fun sent () U64 (bvadd source headers))
(define-fun body () U64 (bvadd source remaining))
(define-fun total () U64 (bvadd sent remaining))
(define-fun chunk () U64 (minimum capacity remaining))
(define-fun after () U64 (bvadd sent amount))
(echo "notifications.continuation")
(check-sat)
(push 1)
(assert (not (and (bvugt chunk (_ bv0 64)) (bvule chunk remaining) (bvule chunk limit)
                  (bvule headers sent) (bvult source body)
                  (bvult sent after) (bvule after total)
                  (= (bvsub after headers) (bvadd source amount))
                  (= (bvsub total after) (bvsub body (bvadd source amount)))
                  (= (= after total) (= (bvadd source amount) body)))))
(check-sat)
(pop 1)
(push 1)
; Repeating ALL_HEADERS on the second packet exceeds both the packet
; and message when the header fills packet one and one SQL unit follows.
(assert (and (= headers (_ bv506 64)) (= capacity headers) (= sent capacity) (= body (_ bv2 64))
             (= amount chunk)
             (bvugt (bvadd headers amount) capacity) (bvugt (bvadd after headers) total)))
(check-sat)
(pop 1)
