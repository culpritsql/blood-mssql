; tds/requests/prepared.blood, mssql/connection/{prepared,tx_scope}.blood.
; Handwritten arithmetic and ownership refinement, not a translation of
; the runtime. One successful checkout is paired with exactly one return.
; No lock is modeled across I/O or a user callback.
(set-logic QF_LIA)
(define-fun tick ((p Bool)) Int (ite p 1 0))
(define-fun limit () Int 16777216)
(define-fun max-word () Int 18446744073709551615)
(define-fun header () Int (+ 22 2 2 2))
(define-fun handle () Int (+ 1 1 1 1 1 4))

; Each argument must be accepted by both the unnamed header guard and
; parameter_end. A statement and its ASCII declarations each get a
; Unicode TYPE_INFO. Short data uses a u16 count. Long data uses the
; PLP length, one nonempty chunk and the zero terminator.
(define-fun charge ((offset Int) (body Int)) Bool
    (and (<= offset (- limit 2)) (<= body limit) (<= (+ offset 2) (- limit body))))
(define-fun text-body ((units Int)) Int
    (+ 8 (* 2 units) (ite (> (* 2 units) 8000) 16 2)))
(define-fun emitted-text ((units Int)) Int
    (+ 1 1 1 2 5 (* 2 units) (ite (<= units 4000) 2 (+ 8 4 4))))
(declare-const sql Int)
(declare-const declarations Int)
(declare-const count Int)
(assert (<= 0 count 2098))
(push 1)
; request.smt2 supplies the bound for generated ordinal declarations.
(assert (and (<= 0 declarations (* 25 count)) (<= 0 sql 8388608)))
(define-fun after-out () Int (+ header 2 3))
(define-fun after-types () Int (+ after-out 2 (text-body declarations)))
(define-fun budget () Int (+ after-types 2 (text-body sql)))
(define-fun admitted () Bool
    (and (charge header 3) (charge after-out (text-body declarations))
         (charge after-types (text-body sql))))
(define-fun emitted () Int
    (+ header 1 1 1 1 1 (emitted-text declarations) (emitted-text sql)))
(echo "prepared.compile")
(check-sat)
(push 1)
(assert (not (and (= emitted budget) (<= after-types limit) (<= emitted max-word)
                  (= admitted (<= emitted limit)))))
(check-sat)
(pop 1)
; Omitting the NULL length octet can admit an oversized request.
(assert (and (not admitted) (<= (- emitted 1) limit)))
(check-sat)
(pop 1)

; Execution prefix induction. The type-and-value writer emits exactly
; the per-cell plan size on success. A failure publishes no output.
(define-fun cursor ((i Int) (bodies Int)) Int (+ 37 (* 2 i) bodies))
(define-fun bounded ((i Int) (bodies Int) (offset Int)) Bool
    (and (<= 0 i count) (<= 0 bodies) (= offset (cursor i bodies)) (<= offset limit)))
(declare-const i Int)
(declare-const offset Int)
(declare-const bodies Int)
(declare-const next-body Int)
(push 1)
(assert (bounded i bodies offset))
(assert (and (< i count) (<= 0 next-body max-word)))
(define-fun next-offset () Int (+ offset 2 next-body))
(echo "prepared.execute")
(check-sat)
(push 1)
(assert (not (and (bounded 0 0 (+ header handle))
                  (= (charge offset next-body) (<= next-offset limit))
                  (=> (charge offset next-body)
                      (and (bounded (+ i 1) (+ bodies next-body) next-offset)
                           (< offset next-offset) (< (- count (+ i 1)) (- count i)))))))
(check-sat)
(pop 1)
; Charging a cell without its two unnamed argument octets.
(assert (and (<= (+ offset next-body) limit) (not (charge offset next-body))))
(check-sat)
(pop 1)

; The exchange API distinguishes NotSent (no server-side allocation)
; from Unknown and Completed. A peer can close after its final DONE.
; Even a lost or malformed reply might conceal an allocated handle.
(declare-const sent Bool)
(declare-const delivered Bool)
(declare-const peer-closed Bool)
(declare-const accepted Bool)
(declare-const allocated Bool)
(assert (=> delivered sent))
(assert (=> allocated sent))
(define-fun entered () Bool (and delivered (not peer-closed) accepted))
(define-fun abandoned () Bool
    (ite delivered (and (not peer-closed) (not accepted)) sent))
(define-fun dead-on-entry () Bool (or peer-closed abandoned))
(echo "prepared.acquire")
(check-sat)
(push 1)
(assert (not (and (= entered (and delivered accepted (not dead-on-entry)))
                  (=> (and allocated (not entered)) dead-on-entry)
                  (=> (and (not sent) (not peer-closed)) (not abandoned)))))
(check-sat)
(pop 1)
; Synchronized ATTENTION can leave an apparently idle connection but no ID.
(push 1)
(assert (and sent allocated (not delivered) (not peer-closed) (not entered)))
(check-sat)
(pop 1)

; The accepted handle is scoped to one original connection. A slot, a
; running command and the caller are the only possible locations of its
; owner. Zero means vacant. A retired owner remains a real object.
(declare-const origin Int)
(declare-const identifier Int)
(declare-const initial-pin Int)
(declare-const nested Bool)
(assert (and (> origin 0) (<= 1 identifier 2147483647)
             (<= 0 initial-pin max-word) (=> nested (> initial-pin 0))))
(define-fun available () Int 0)
(define-fun running () Int 1)
(define-fun reclaiming () Int 2)
(define-fun done () Int 3)
(define-fun invariant
    ((pc Int) (slot Int) (temporary Int) (parent Int) (token Int)
     (tx Int) (poison Bool) (retired Bool) (sent-call Bool)
     (starts Int) (ends Int) (releases Int) (ack Bool)
     (primary Int) (result Int)) Bool
    (and (<= available pc done)
         (= slot (ite (= pc available) origin 0))
         (= temporary (ite (= pc running) origin 0))
         (= parent (ite (>= pc reclaiming) origin 0))
         (= token (ite (= pc done) 0 identifier))
         (= tx (ite retired 0 initial-pin))
         (=> poison (and (not retired) (> tx 0)))
         (=> sent-call (and (= pc running) (not poison) (not retired)))
         (<= 0 ends starts) (= (- starts ends) (tick (= pc running)))
         (<= 0 releases (tick (= pc done)))
         (=> ack (= releases 1))
         (=> (= pc done) (or retired ack))
         (<= 0 primary) (<= 0 result)
         (=> (< pc reclaiming) (= primary 0))
         (=> (< pc done) (= result 0))
         (=> (and (= pc done) (distinct primary 0)) (= result primary))))
(define-fun initial () Bool
    (invariant available origin 0 0 identifier initial-pin false false false 0 0 0 false 0 0))
(echo "prepared.pin")
(check-sat)
(push 1)
(assert (not initial))
(check-sat)
(pop 1)
; Filling the slot without removing the owner's other copy.
(push 1)
(assert (not (invariant available origin 0 origin identifier initial-pin false false false 0 0 0 false 0 0)))
(check-sat)
(pop 1)

(declare-const pc Int)
(declare-const slot Int)
(declare-const temporary Int)
(declare-const parent Int)
(declare-const token Int)
(declare-const tx Int)
(declare-const poison Bool)
(declare-const retired Bool)
(declare-const sent-call Bool)
(declare-const starts Int)
(declare-const ends Int)
(declare-const releases Int)
(declare-const ack Bool)
(declare-const primary Int)
(declare-const result Int)
(assert (invariant pc slot temporary parent token tx poison retired sent-call
                   starts ends releases ack primary result))

; Events are a call, its deferred return, exiting the lexical callback,
; finishing cleanup, or a call through the borrowed outer Tx. STOPPED
; states stutter. A reentrant statement sees a vacant slot, so a failed
; checkout installs no return action. The outer Tx slot remains empty
; for this entire subtrace, including its cleanup.
(declare-const event Int)
(assert (<= 0 event 4))
(define-fun call () Bool (and (= event 0) (< pc reclaiming)))
(define-fun take () Bool (and call (distinct slot 0)))
(define-fun give () Bool (and (= event 1) (= pc running)))
(define-fun leave () Bool (and (= event 2) (= pc available)))
(define-fun finish () Bool (and (= event 3) (= pc reclaiming)))
(define-fun outer () Bool (and (= event 4) nested (< pc done)))
(define-fun busy () Bool (or outer (and call (= slot 0))))

; A successful bind includes the deadline and ready-session guards.
; The session contracts make a settled statement preserve its pin, or
; narrow an active pin to rollback-only. Lost synchronization retires it.
(declare-const bound Bool)
(declare-const connection-lost Bool)
(declare-const failed-call Bool)
(define-fun dispatch () Bool (and take (not retired) (not poison) bound))
(define-fun lost () Bool (and give connection-lost))
(define-fun mark () Bool (and give sent-call failed-call (> tx 0)))

; The user error and cleanup error are opaque identities, not sanitized
; categories. An error is positive. Only zero indicates success.
(declare-const body-error Int)
(declare-const cleanup-error Int)
(assert (and (<= 0 body-error) (> cleanup-error 0)))
(declare-const allowed Bool)
(declare-const response Bool)
(declare-const status-zero Bool)
(declare-const no-sets Bool)
(declare-const cleanup-closed Bool)
(define-fun needs-release () Bool (and finish (not retired)))
(define-fun attempt () Bool (and needs-release (not poison) allowed))
(define-fun confirmed () Bool (and attempt response status-zero no-sets))
(define-fun failed-release () Bool (and needs-release (not confirmed)))
(define-fun close () Bool (or retired lost failed-release (and confirmed cleanup-closed)))

; One actual transfer of the identity held by the previous location.
(define-fun next-pc () Int
    (ite take running (ite give available (ite leave reclaiming (ite finish done pc)))))
(define-fun next-slot () Int (ite (or take leave) 0 (ite give temporary slot)))
(define-fun next-temporary () Int (ite take slot (ite give 0 temporary)))
(define-fun next-parent () Int (ite leave slot parent))
(define-fun next-token () Int (ite finish 0 token))
(define-fun next-tx () Int (ite close 0 tx))
(define-fun next-poison () Bool (and (not close) (or poison mark)))
(define-fun next-sent () Bool (ite take dispatch (and sent-call (not give))))
(define-fun next-primary () Int (ite leave body-error primary))
(define-fun next-result () Int
    (ite finish (ite (distinct primary 0) primary (ite failed-release cleanup-error 0)) result))
(define-fun inductive () Bool
    (invariant next-pc next-slot next-temporary next-parent next-token next-tx
               next-poison close next-sent (+ starts (tick take)) (+ ends (tick give))
               (+ releases (tick attempt)) (or ack confirmed) next-primary next-result))
(echo "prepared.step")
(check-sat)
(push 1)
(assert (not (and inductive
                  (= (+ next-slot next-temporary next-parent) origin)
                  (=> (or dispatch attempt)
                      (and (= token identifier) (= tx initial-pin)
                           (= (ite dispatch slot parent) origin))))))
(check-sat)
(pop 1)
; Omitting the deferred return loses the only owner.
(push 1)
(assert (and give (distinct (+ slot next-temporary next-parent) origin)))
(check-sat)
(pop 1)

(push 1)
(assert busy)
(echo "prepared.reentry")
(check-sat)
(push 1)
(assert (not (and (not dispatch) (not take) (not give) (not attempt)
                  (= next-slot slot) (= next-temporary temporary)
                  (= next-parent parent) (= next-token token) (= next-pc pc))))
(check-sat)
(pop 1)
; An unsuccessful recursive checkout must not give the occupied owner
; back to the slot while its first caller is still running.
(assert (and call (= pc running) (distinct temporary next-slot)))
(check-sat)
(pop 1)

(push 1)
(assert (and (= pc available) (or poison retired) call))
(echo "prepared.blocked")
(check-sat)
(push 1)
(assert (not (and take (not dispatch) (not next-sent)
                  (= next-temporary origin) (= next-tx tx) (= next-poison poison))))
(check-sat)
(pop 1)
; Relying on readiness alone would let an ordinary statement run on
; the rollback-only transaction.
(assert (and poison (not retired) bound take))
(check-sat)
(pop 1)

(push 1)
(assert finish)
(echo "prepared.cleanup")
(check-sat)
(push 1)
(assert (not (and (= next-pc done) (= next-token 0) (= next-parent origin)
                  (=> (not close) (and confirmed (= next-tx initial-pin)))
                  (=> (or poison retired) (and close (not attempt)))
                  (=> (and (not retired) (or (not response) (not status-zero) (not no-sets))) close)
                  (= (+ releases (tick attempt)) (tick attempt)))))
(check-sat)
(pop 1)
; A normal end-of-message with a bad RETURNSTATUS is not a release.
(push 1)
(assert (and attempt response no-sets (not status-zero) (not cleanup-closed) close))
(check-sat)
(pop 1)
(echo "prepared.precedence")
(check-sat)
(push 1)
(assert (not (and (= (= next-result 0) (and (= primary 0) (not failed-release)))
                  (=> (distinct primary 0) (= next-result primary))
                  (=> (and (= primary 0) failed-release) (= next-result cleanup-error)))))
(check-sat)
(pop 1)
; Returning a secondary cleanup failure would overwrite the user's cause.
(assert (and failed-release (> primary 0) (distinct next-result cleanup-error)))
(check-sat)
(pop 1)
