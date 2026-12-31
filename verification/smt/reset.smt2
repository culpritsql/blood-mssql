; mssql/connection/reset.blood, mssql/session/reset.blood,
; tds/framing/reset.blood and tds/response/reset.blood.
; Model checked decisions, one token and one owner at a time. Assume
; observed transport outcomes, valid ordinary frame headers and a
; decoder that has validated every token before the current one.
(set-logic QF_BV)

; Admission uses ordinary statement permission before checking the pin.
(declare-const phase (_ BitVec 3))
(declare-const pin (_ BitVec 2))
(declare-const cancelled Bool)
(declare-const present Bool)
(assert (and (bvule phase #b110) (bvule pin #b10)))
(define-fun ready () Bool (= phase #b001))
(define-fun statement () Bool (and ready (not (= pin #b10))))
(define-fun admitted () Bool (and statement (= pin #b00) (not cancelled) present))

(echo "reset.admission")
(check-sat)
(push 1)
(assert (xor admitted (and (= phase #b001) (not (or cancelled (= pin #b01) (= pin #b10))) present)))
(check-sat)
(pop 1)
(push 1)
; Reusing ordinary statement admission alone would clear a live transaction.
(assert (and statement present (not cancelled) (not admitted)))
(check-sat)
(pop 1)

; Packet number is one-based and wraps to zero every 256 packets.
; The first byte of status follows the message type. All other octets
; of each ordinary header represent arbitrary but unchanged fields.
(declare-const index (_ BitVec 32))
(declare-const count (_ BitVec 32))
(assert (bvult index count))
(define-fun first () Bool (= index #x00000000))
(define-fun last () Bool (= (bvadd index #x00000001) count))
(define-fun packet-id () (_ BitVec 8) ((_ extract 7 0) (bvadd index #x00000001)))
(define-fun old-status () (_ BitVec 8) (ite last #x01 #x00))
(define-fun status () (_ BitVec 8) (ite first (bvor old-status #x08) old-status))

(echo "reset.packet")
(check-sat)
(push 1)
(assert (not (and (= (bvand status #xF7) old-status)
                  (= (not (= (bvand status #x08) #x00)) first)
                  (= (bvand status #x10) #x00)
                  (= (= status #x09) (= count #x00000001)))))
(check-sat)
(pop 1)
(push 1)
; A reset keyed to packet-id would repeat after wraparound.
(assert (and (not first) (= packet-id #x01) (= (bvand status #x08) #x00)))
(check-sat)
(pop 1)

; A bounded ENVCHANGE payload contains two length octets after the kind.
(declare-const length (_ BitVec 16))
(declare-const kind (_ BitVec 8))
(declare-const new-size (_ BitVec 8))
(declare-const old-size (_ BitVec 8))
(define-fun ack () Bool
    (and (= length #x0003) (= kind #x12) (= new-size #x00) (= old-size #x00)))
(define-fun image () (_ BitVec 40)
    (concat ((_ extract 7 0) length) ((_ extract 15 8) length) kind new-size old-size))

(echo "reset.envelope")
(check-sat)
(push 1)
(assert (xor ack (= image #x0300120000)))
(check-sat)
(pop 1)
(push 1)
; Ignoring the old length would accept a malformed acknowledgement.
(assert (and (= length #x0003) (= kind #x12) (= new-size #x00) (not ack)))
(check-sat)
(pop 1)

; Induction over valid database/language/collation or acknowledgement
; events. The initial (stored, seen) pair is (0, false). At most 256
; environment slots exist. An acknowledgement never enters the vector.
(declare-const stored (_ BitVec 16))
(declare-const seen Bool)
(define-fun occupied ((n (_ BitVec 16)) (a Bool)) (_ BitVec 16)
    (bvadd n (ite a #x0001 #x0000)))
(assert (bvule stored #x0100))
(assert (bvule (occupied stored seen) #x0100))
(define-fun room () Bool (bvult stored (ite seen #x00ff #x0100)))
(define-fun permit () Bool (and room (not (and seen ack))))
(define-fun after-stored () (_ BitVec 16) (ite ack stored (bvadd stored #x0001)))
(define-fun after-seen () Bool (or seen ack))
(define-fun after-slots () (_ BitVec 16) (occupied after-stored after-seen))

(echo "reset.changes")
(check-sat)
(push 1)
(assert (not (and
    (= permit (and (bvult (occupied stored seen) #x0100) (not (and seen ack))))
    (=> permit (and (= after-slots (bvadd (occupied stored seen) #x0001))
                    (bvule after-slots #x0100)
                    (= (= after-stored stored) ack)
                    (= (xor seen after-seen) ack))))))
(check-sat)
(pop 1)
(push 1)
; Charging only stored changes permits a 257th event.
(assert (and seen (not ack) (bvult stored #x0100) (not permit) (= after-slots #x0101)))
(check-sat)
(pop 1)

; Status words for a terminal, uncounted statement with no active
; transaction. Both server-error bits are meaningful independently.
(declare-const flags (_ BitVec 16))
(declare-const earlier-error Bool)
(define-fun recognized () Bool (= (bvand flags #x0137) flags))
(define-fun completed () Bool (and recognized (= (bvand flags #x0035) #x0000)))
(define-fun failed () Bool (or earlier-error (not (= (bvand flags #x0102) #x0000))))
(define-fun accepted () Bool (and completed (or seen failed)))
(define-fun success () Bool (and accepted (not failed)))

(echo "reset.completion")
(check-sat)
(push 1)
(assert (not (and
    (= completed (or (= flags #x0000) (= flags #x0002) (= flags #x0100) (= flags #x0102)))
    (= success (and seen (= flags #x0000) (not earlier-error)))
    (=> (and completed failed) accepted))))
(check-sat)
(pop 1)
(push 1)
; A bare successful DONE cannot substitute for acknowledgement.
(assert (and completed (not failed) (not accepted)))
(check-sat)
(pop 1)

; A field is either untouched, assigned, or replaced again. Use opaque
; identifiers for values. From the restored environment, induction gives
; the last reported update or the login field, never an old borrower.
(declare-const login (_ BitVec 64))
(declare-const stale (_ BitVec 64))
(declare-const updated Bool)
(declare-const previous (_ BitVec 64))
(declare-const changes-this-field Bool)
(declare-const incoming (_ BitVec 64))
(define-fun current () (_ BitVec 64) (ite updated previous login))
(define-fun next () (_ BitVec 64) (ite changes-this-field incoming current))
(define-fun last-value () (_ BitVec 64) (ite changes-this-field incoming previous))

(echo "reset.environment")
(check-sat)
(push 1)
(assert (not (= next (ite (or updated changes-this-field) last-value login))))
(check-sat)
(pop 1)
(push 1)
(assert (and (not changes-this-field) (not updated) (not (= stale next))))
(check-sat)
(pop 1)

; After admission, releases before a write distinguish a known bad
; boundary from cancellation. After entering Sending, a failed operation
; must retire, even if ordinary completion would have restored Ready.
(declare-const boundary-clean Bool)
(declare-const began Bool)
(declare-const flushed Bool)
(declare-const message-valid Bool)
(declare-const wire-open Bool)
(declare-const deadline-met Bool)
(assert (=> began (and admitted boundary-clean)))
(assert (=> flushed began))
(assert (=> message-valid flushed))
(define-fun got-done () Bool (and message-valid accepted))
(define-fun ordinary-ready () Bool (and got-done wire-open))
(define-fun reset-ok () Bool (and ordinary-ready (not failed) deadline-met))
; The public owner enters Sending and then Reading. A private candidate
; can become Ready even for a rejected response. Install it only after
; a clean, timely, successful completion. The outer owner cannot leave
; Reading via an error path.
(define-fun sending () (_ BitVec 3) #b010)
(define-fun reading () (_ BitVec 3) #b011)
(define-fun retired () (_ BitVec 3) #b110)
(define-fun owner-phase () (_ BitVec 3)
    (ite (not boundary-clean) retired
    (ite (not began) phase (ite flushed reading sending))))
(define-fun candidate-phase () (_ BitVec 3)
    (ite (not got-done) reading (ite wire-open #b001 retired)))
(define-fun publish () Bool (and got-done (not failed) deadline-met (= candidate-phase #b001)))
(define-fun final-phase () (_ BitVec 3) (ite publish candidate-phase owner-phase))
(define-fun visible () (_ BitVec 64) (ite publish next stale))
(define-fun parked () Bool (and admitted (= final-phase #b001)))
(define-fun discarded () Bool (and admitted (distinct final-phase #b001)))

(echo "reset.ownership")
(check-sat)
(push 1)
(assert (not (and
    (= admitted (xor parked discarded)) (not (and parked discarded))
    (=> (and admitted (not boundary-clean)) discarded)
    (=> began (= parked reset-ok))
    (= reset-ok (and message-valid seen (= flags #x0000) (not earlier-error)
                     wire-open deadline-met))
    (= publish reset-ok)
    (=> (not reset-ok) (= visible stale))
    (=> reset-ok (= visible next))
    (=> (and began (not reset-ok)) discarded))))
(check-sat)
(pop 1)
(push 1)
; Ordinary release after a late deadline would reuse this channel.
(assert (and ordinary-ready success (not deadline-met) discarded (distinct next visible)))
(check-sat)
(pop 1)
(exit)
