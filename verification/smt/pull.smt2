; Boundary model for one Conn.query_stream and every finite prefix
; of QueryStream.next calls. The stream and connection are linear values.
; Count handoffs and resources separately. A retired Conn owns no channel.
; Host, decoder and cleanup outcomes below are inputs, not assumed successes.
(set-logic QF_LIA)
(define-fun tick ((p Bool)) Int (ite p 1 0))
(define-fun max-time () Int 18446744073709551615)
(declare-const origin Int)
(declare-const expires Int)
(assert (<= 0 origin expires max-time))

; Opening can issue one linear stream, consumed by finish, cancel or close.
; Every event borrows that same owner. No per-event replacement is needed.
(define-fun ledger ((issued Int) (spent Int) (events Int)
                    (pending Bool) (returned Bool) (abandoned Bool)
                    (in-stream Bool) (in-slot Bool) (released Int)) Bool
    (and (<= 0 spent issued 1) (>= events 0)
         (= (- issued spent) (tick pending))
         (= (+ (tick pending) (tick returned) (tick abandoned)) 1)
         (=> (= issued 0) (= events 0))
         (= (+ (tick in-stream) (tick in-slot) released) 1)
         (<= 0 released 1) (= in-stream pending) (=> in-slot returned)))
(declare-const attached Bool)
(declare-const encoded Bool)
(declare-const decoder Bool)
(declare-const preflight Bool)
(declare-const clean Bool)
(declare-const ready-to-start Bool)
(declare-const flushed Bool)
(define-fun taken () Bool (and attached encoded decoder))
(define-fun transmitted () Bool (and taken preflight clean ready-to-start))
(define-fun started () Bool (and transmitted flushed))
; A local failure precedes the borrow, or returns a ready channel before
; any send. An invalid boundary and an incomplete transfer retire the owner.
; An initially unattached Conn already accounts for a prior release.
(define-fun restored () Bool (and attached (or (not taken) (not preflight)
                                              (and clean (not ready-to-start)))))
(define-fun lost () Bool
    (or (not attached) (and taken preflight (or (not clean) (and ready-to-start (not flushed))))))
(define-fun offered ((pending Bool) (restore Bool)) Bool
    (ledger (tick started) 0 0 pending (not started) false
            pending restore (tick lost)))
(echo "pull.start")
(push 1)
(assert (and transmitted (not flushed)))
(check-sat)
(pop 1)
(push 1)
(assert (not (and (offered started restored)
                  (=> started (and taken clean flushed))
                  (=> (and transmitted (not flushed)) (and lost (not restored)))
                  (=> restored (and (not started) (not transmitted))))))
(check-sat)
(pop 1)
(push 1)
; A failed flush cannot also restore the channel.
(assert (and transmitted (not flushed) (not (offered started true))))
(check-sat)
(pop 1)

; The suspended prefix invariant carries the original absolute deadline.
; Paused time and time spent in the decoder are separate ghost counters.
(define-fun prefix ((built Int) (used Int) (calls Int) (delivered Int) (deadline Int)
                    (at Int) (paused Int) (working Int)) Bool
    (and (= built 1) (<= 0 delivered calls)
         (ledger built used delivered true false false true false 0)
         (= deadline expires) (<= origin at max-time)
         (>= paused 0) (>= working 0) (= (+ paused working) (- at origin))))
(echo "pull.initial")
(push 1)
(assert (and started (< origin expires)))
(check-sat)
(pop 1)
(push 1)
(assert (not (=> started (prefix (tick started) 0 0 0 expires origin 0 0))))
(check-sat)
(pop 1)
(push 1)
; Publishing an event on open would let an unchecked row escape.
(assert (and started (not (prefix 1 0 0 1 expires origin 0 0))))
(check-sat)
(pop 1)

(declare-const issued Int)
(declare-const spent Int)
(declare-const calls Int)
(declare-const delivered Int)
(declare-const deadline Int)
(declare-const then Int)
(declare-const paused Int)
(declare-const working Int)
(declare-const resume Int)
(declare-const after Int)
(assert (prefix issued spent calls delivered deadline then paused working))
(assert (<= then resume after max-time))
(declare-const stopped-before Bool)
(declare-const stopped-after Bool)
(define-fun before-ok () Bool (and (not stopped-before) (< resume deadline)))
(define-fun after-ok () Bool (and (not stopped-after) (< after deadline)))
(define-fun elapsed-pause () Int (- resume then))
(define-fun elapsed-work () Int (- after resume))
(define-fun continued ((owners Int) (given Bool) (end Int)) Bool
    (prefix owners spent (+ calls 1) (+ delivered (tick given)) end after
            (+ paused elapsed-pause) (+ working elapsed-work)))

(echo "pull.step")
(push 1)
(assert (and (> calls 0) (< then resume after deadline) before-ok after-ok))
(check-sat)
(pop 1)
(push 1)
(assert (not (and (= spent 0) (= issued 1)
                  (continued issued true deadline)
                  (continued issued false deadline)
                  (=> (and before-ok after-ok)
                      (< (+ paused working elapsed-pause elapsed-work) (- expires origin))))))
(check-sat)
(pop 1)
(push 1)
; Borrowing must not issue an additional live owner.
(assert (and before-ok after-ok (not (continued (+ issued 1) true deadline))))
(check-sat)
(pop 1)

(echo "pull.resume")
(push 1)
(assert (and before-ok (= after deadline) (< then resume)))
(check-sat)
(pop 1)
(push 1)
(assert (not (and (= (and before-ok after-ok)
                     (and (not (or stopped-before stopped-after)) (< after expires)))
                  (=> (>= resume expires) (not before-ok))
                  (=> (= after expires) (not after-ok)))))
(check-sat)
(pop 1)
(push 1)
; Starting the same timeout again would publish after expiry.
(assert (and (< origin resume) (>= after deadline)
             (< after (+ resume (- expires origin)) max-time)
             (not (continued issued true (+ resume (- expires origin))))))
(check-sat)
(pop 1)

; Delivery is independent of settlement. A failure and exhaustion are
; both sticky. Only finish, cancel or close can consume that state.
(define-fun pull () Int 0)
(define-fun drain () Int 1)
(define-fun cancel () Int 2)
(define-fun close () Int 3)
(declare-const action Int)
(assert (<= pull action close))
(define-fun fault () Int 0)
(define-fun event () Int 1)
(define-fun end () Int 2)
(define-fun interrupted () Int 3)
(declare-const parse Int)
(assert (<= fault parse interrupted))
(declare-const eom Bool)
(declare-const valid Bool)
(declare-const boundary Bool)
(declare-const peer-closed Bool)
(declare-const rejected Bool)
(declare-const publication Int)
(declare-const cancelled-at-publication Bool)
(assert (<= after publication max-time))
(define-fun published-in-time () Bool
    (and (not cancelled-at-publication) (< publication deadline)))
(declare-const pinned Bool)
(define-fun suspended () Bool (= action pull))
(define-fun abandon () Bool (= action close))
(define-fun settling () Bool (or (= action drain) (= action cancel)))

; ready-to-read, exhausted, interrupted (timeout or cancellation) and
; failed (other) partition the stream progress at an operation boundary.
(define-fun open () Int 0)
(define-fun exhausted () Int 1)
(define-fun timed () Int 2)
(define-fun broken () Int 3)
(declare-const prior Int)
(assert (<= open prior broken))
(assert (=> (= prior exhausted) eom))
; A call without an event ends delivery. Every earlier call delivered one.
(assert (= (= prior open) (= calls delivered)))
(define-fun reading () Bool (and (= prior open) (or suspended (= action drain))))
; For drain, parse is the terminal observation after discarding all events.
; Suppression by the decoder is a premise of this boundary model.
(assert (=> (and reading (= action drain)) (distinct parse event)))
; The post-read clock check only happens after a successful parse.
(define-fun observed () Int
    (ite (not reading) prior
    (ite (not before-ok) timed
    (ite (= parse fault) broken
    (ite (or (= parse interrupted) (not after-ok)) timed
    (ite (= parse event) open exhausted))))))
(assert (=> (= observed exhausted) eom))
(define-fun handoff () Bool (and suspended (= observed open)))
(define-fun finish () Bool (and (= action drain) (= observed exhausted)))
(define-fun interrupt () Bool
    (and settling (distinct observed broken)
         (or (= action cancel) (= observed timed))))
; valid represents a terminal decoder result. The host can still reject
; the session changes or report a validated automatic transaction rollback.
(declare-const applied Bool)
(declare-const rolled-back Bool)
(define-fun checked-terminal () Bool (and eom valid boundary))
(assert (=> rolled-back (and checked-terminal pinned rejected (not applied))))
(define-fun accepted () Bool (and checked-terminal applied))
(define-fun success () Bool (and finish accepted (not rejected) published-in-time))
(define-fun delivery-error () Bool (and settling (not success)))
(define-fun published ((delivers Bool)) Bool
    (= (+ (tick delivers) (tick (and suspended (not handoff)))
          (tick success) (tick delivery-error) (tick abandon)) 1))

(echo "pull.progress")
(push 1)
(assert (and (= prior broken) (= action cancel) (not before-ok)))
(check-sat)
(pop 1)
(push 1)
(assert (not (and (<= open observed broken)
                  (=> (not reading) (= observed prior))
                  (=> (and suspended (not handoff)) (distinct observed open))
                  (=> (and suspended (= observed exhausted)) eom)
                  (=> (and reading (not before-ok)) (= observed timed))
                  (=> (and reading before-ok (= parse fault)) (= observed broken))
                  (=> (and settling (= observed broken))
                      (and (not interrupt) (not finish) delivery-error))
                  (=> (and settling (= observed timed)) interrupt)
                  (=> (and (= prior exhausted) (= action drain)) finish))))
(check-sat)
(pop 1)
(push 1)
; A second read cannot turn an already observed end into a timeout.
(assert (and suspended (= prior exhausted) (not before-ok) (distinct observed timed)))
(check-sat)
(pop 1)

(echo "pull.publish")
(push 1)
; A provisional row can be buffered before an invalid end.
(assert (and handoff eom (not valid)))
(check-sat)
(pop 1)
(push 1)
(assert (not (and (published handoff)
                  (=> handoff (and reading before-ok after-ok suspended (= parse event)))
                  (=> suspended (and (not settling) (not interrupt) (not success)))
                  (=> success (and (= action drain) (not interrupt) eom valid boundary
                                   published-in-time (not rejected)
                                   (or (= prior exhausted) (and before-ok after-ok))))
                  (=> (and finish (or rejected (not accepted))) delivery-error)
                  (=> (= action drain) (not handoff)))))
(check-sat)
(pop 1)
(push 1)
; Replaying a prior event on successful finish publishes two outcomes.
(assert (and (= action drain) reading (= parse end) (> delivered 0)
             success (not (published true))))
(check-sat)
(pop 1)

; No new read is required after exhaustion. The completed statement
; still needs its own final checkpoint before publishing the summary.
(echo "pull.completion")
(push 1)
(assert (and (= prior exhausted) finish accepted (not rejected)
             (< then deadline) (= resume deadline) (not cancelled-at-publication)))
(check-sat)
(pop 1)
(push 1)
(assert (not (and (=> success (and (< after expires) (< publication expires)
                                   (not cancelled-at-publication)))
                  (=> (and finish accepted (not rejected)
                           (or (>= publication expires) cancelled-at-publication))
                      (and delivery-error (not interrupt) (not success)))
                  (=> (and (= prior exhausted) (= action drain) (>= resume expires))
                      (and delivery-error (not reading) (not interrupt))))))
(check-sat)
(pop 1)
(push 1)
; Publishing a previous End without checking the clock loses a timeout.
(assert (and (= prior exhausted) (= action drain) accepted (not rejected)
             (= resume expires) (not success) (not cancelled-at-publication)))
(check-sat)
(pop 1)

; One interruption, one attempt before EOM and no recursive ATTENTION.
; A raced ordinary completion requires a second, distinct reply. The
; inputs summarize all header, payload, transaction and boundary checks.
; first-ok includes the acknowledgment when the first reply did not race.
; tries counts attempted sends, independent of successful delivery.
(declare-const sent Bool)
(declare-const raced Bool)
(declare-const first-ok Bool)
(declare-const ack-ok Bool)
(declare-const cleanup-in-time Bool)
(define-fun tries () Int (tick (and interrupt (not eom))))
(define-fun replies () Int (ite (and (= tries 1) sent)
    (+ 1 (tick (and raced first-ok))) 0))
(define-fun acknowledged () Bool
    (and sent first-ok (ite raced (and (= replies 2) ack-ok) (= replies 1))))
(define-fun recovered () Bool (and interrupt cleanup-in-time
    (ite eom accepted (and boundary (not peer-closed) acknowledged))))
(define-fun cleanup-fault () Bool (and interrupt (not recovered)))
(define-fun ready () Bool (and (not peer-closed) (or recovered (and finish accepted))))
(define-fun rollback () Bool (and ready pinned (or interrupt delivery-error)))
(echo "pull.attention")
(push 1)
(assert (and interrupt (not eom) raced recovered pinned))
(check-sat)
(pop 1)
(push 1)
(assert (not (and (<= 0 tries 1) (<= 0 replies 2)
                  (=> (or eom abandon (not interrupt)) (= tries 0))
                  (=> (and interrupt (not eom)) (= tries 1))
                  (=> (= replies 2) (and raced sent first-ok (= tries 1)))
                  (=> (and interrupt ready)
                      (and (not success) (not handoff) cleanup-in-time boundary
                           (ite eom (and valid (= replies 0))
                               (and sent first-ok (ite raced (and ack-ok (= replies 2))
                                                        (= replies 1))))))
                  (=> (and pinned ready interrupt) rollback)
                  (=> cleanup-fault (not ready)))))
(check-sat)
(pop 1)
(push 1)
; An ordinary reply that raced cancellation cannot stand in for DONE_ATTN.
(assert (and interrupt (not eom) sent raced first-ok (not ack-ok)
             boundary (not peer-closed) cleanup-in-time (not ready) cleanup-fault))
(check-sat)
(pop 1)

; Statement outcome and channel reuse have different conditions.
; A server rollback in finish is a completed failure. During recovery
; accept_terminal must return normally before the primary outcome changes.
; The cleanup checkpoint comes after that change and can still fail.
(define-fun known-terminal () Bool
    (or (and finish (or accepted rolled-back)) (and interrupt accepted)))
(define-fun error-completed () Bool (and delivery-error known-terminal))
(echo "pull.outcome")
(push 1)
(assert (and finish rolled-back (not peer-closed) error-completed (not ready)))
(check-sat)
(pop 1)
(push 1)
(assert (not (and
    (=> (or success error-completed) (and eom valid boundary (or finish interrupt)))
    (=> (and finish rolled-back) (and error-completed (not success) (not ready)))
    (=> (and interrupt rolled-back) (and cleanup-fault (not error-completed) (not ready)))
    (=> (and finish accepted rejected) error-completed)
    (=> (and finish accepted peer-closed (not rejected) published-in-time)
        (and success (not ready)))
    (=> (and interrupt accepted (not cleanup-in-time))
        (and error-completed cleanup-fault (not ready)))
    (=> (and interrupt (not eom)) (not error-completed))
    (=> (and finish (not valid)) (and (not ready) (not error-completed))))))
(check-sat)
(pop 1)
(push 1)
; Deriving the outcome from reusability loses the completed error when
; the final checkpoint times out after a validated buffered reply.
(assert (and interrupt accepted (not peer-closed) (not cleanup-in-time)
             (distinct error-completed ready)))
(check-sat)
(pop 1)

; The consuming operation hands back one Conn unless explicitly
; abandoned. Releasing a channel can itself fail. It still consumes the
; resource, even when the owner must report an independent shutdown fault.
(define-fun back () Bool (not (or abandon suspended)))
(define-fun release () Int (tick (not (or ready suspended))))
(define-fun after-call ((slot Bool) (drops Int)) Bool
    (ledger issued (+ spent (tick (not suspended))) (+ delivered (tick handoff))
            suspended back abandon suspended slot drops))
(echo "pull.owner")
(push 1)
(assert (and (> delivered 0) (= action close) eom))
(check-sat)
(pop 1)
(push 1)
(assert (not (and (after-call ready release)
                  (=> ready (and back (not peer-closed) boundary (= release 0)))
                  (=> abandon (and (not back) (= tries 0) (= release 1)))
                  (=> suspended (and (not back) (= release 0) (= tries 0)
                                     (continued issued handoff deadline)
                                     (= (= observed open)
                                        (= (+ calls 1) (+ delivered (tick handoff))))))
                  (=> (and back (= observed broken))
                      (and (not ready) (= tries 0) (= release 1)))
                  (=> (and back (not ready)) (= release 1))
                  (=> (and pinned delivery-error ready) rollback)
                  (=> (and finish peer-closed) (= release 1)))))
(check-sat)
(pop 1)
(push 1)
; Exposing the connection slot while a stream exists duplicates its owner.
(assert (and suspended (not handoff) (not (after-call true release))))
(check-sat)
(pop 1)

; Three independent records. Preserve the primary interruption, the
; first server diagnostic seen before or during draining and any secondary
; cleanup error. A later socket or poller error belongs to close_checked.
(declare-const primary Int)
(declare-const previous Int)
(declare-const during Int)
(declare-const cleanup Int)
(declare-const shutdown Int)
(assert (and (<= 1 primary 2) (<= 0 previous) (<= 0 during) (> cleanup 0) (>= shutdown 0)))
(define-fun first-diagnostic () Int (ite (> previous 0) previous during))
(define-fun secondary () Int (ite cleanup-fault cleanup 0))
(define-fun close-error () Int (ite (= release 1) shutdown 0))
(define-fun preserves ((kind Int) (diagnostic Int)) Bool
    (and (= kind primary) (= (= secondary 0) recovered)
         (=> (> previous 0) (= diagnostic previous))
         (=> (= previous 0) (= diagnostic during))
         (=> cleanup-fault (and (= secondary cleanup) (= close-error shutdown)))))
(echo "pull.diagnostics")
(push 1)
(assert (and interrupt eom cleanup-fault (> previous 0) (> during 0)
             (distinct previous during) (> shutdown 0) (= primary cleanup) (distinct cleanup shutdown)))
(check-sat)
(pop 1)
(push 1)
(assert (not (=> interrupt (and delivery-error back
                               (preserves primary first-diagnostic)))))
(check-sat)
(pop 1)
(push 1)
; Replacing the triggering error with a later cleanup error loses provenance.
(assert (and cleanup-fault (not (preserves secondary first-diagnostic))))
(check-sat)
(pop 1)

; Event ownership inside one resumed next_into. Zero is a vacant slot.
; A positive ID names one logical event, not an allocation address. The
; new event has its own ID even when it reuses an old row's storage.
; Caller-held clones are outside this exclusive slot.
(declare-const slot-id Int)
(declare-const fresh-id Int)
(assert (<= 0 slot-id))
(assert (> fresh-id slot-id))
(define-fun live ((id Int)) Bool (> id 0))

; A parser step can reach no event, metadata, a row, or EndSet. An
; incomplete row has not reached row_storage. A failure can occur
; before the attempt or after taking storage, including a commit error.
(declare-const candidate Int)
(assert (<= 0 candidate 3))
(declare-const parser-error Bool)
(declare-const suppress Bool)
(declare-const server-error Bool)
(declare-const cancelling Bool)
(define-fun permit () Bool (not (or suppress server-error cancelling)))
(define-fun select-row () Bool (and (= candidate 2) permit))
(define-fun take-control () Bool (and (or (= candidate 1) (= candidate 3)) permit))
(define-fun decoded () Bool (and (not parser-error) (or select-row take-control)))
(define-fun slot-after ((take-row Bool)) Int
    (ite parser-error 0 (ite decoded fresh-id (ite take-row 0 slot-id))))
(define-fun polled () Int (slot-after select-row))
(define-fun pending-input () Bool (and (not parser-error) (not decoded)))
(define-fun observed-slot ((id Int)) Bool
    (and (= (not (live id)) (or parser-error (and pending-input (not (live slot-id)))))
         (= (= id fresh-id) (and (not parser-error) permit (> candidate 0)))
         (=> pending-input (= id slot-id))))
(echo "pull.polled")
(push 1)
(assert (and (live slot-id) select-row parser-error (= polled 0)))
(check-sat)
(pop 1)
(push 1)
(assert (not (observed-slot polled)))
(check-sat)
(pop 1)
(push 1)
; Taking a suppressed row loses the event retained across a silent drain.
(assert (and (= candidate 2) suppress (not (observed-slot (slot-after true)))))
(check-sat)
(pop 1)

; Each nonfinal packet supplies at least one byte. A final, empty
; packet is allowed, so include an outstanding EOM in the rank. Model
; only successful pushes. Packet, parser and budget failures exit.
(define-fun stream-limit () Int 1073741824)
(define-fun queue-limit () Int (+ 16777216 32767))
(declare-const first-slot Int)
(declare-const received Int)
(declare-const buffered Int)
(declare-const consumed Int)
(declare-const payload Int)
(declare-const final-packet Bool)
(declare-const refills Int)
(define-fun packet-prefix ((id Int) (total Int) (queued Int) (n Int) (last Bool)) Bool
    (and (= id first-slot) (<= 0 queued total stream-limit)
         (<= queued queue-limit) (<= 0 n (+ total (tick last)))))
(define-fun outstanding ((total Int) (last Bool)) Int
    (+ (- stream-limit total) (tick (not last))))
(define-fun wait-for-input () Bool
    (and (packet-prefix slot-id received buffered refills false)
         pending-input (<= 0 consumed buffered)
         (<= 0 payload 32759)
         (<= payload (- stream-limit received))
         (<= payload (- queue-limit (- buffered consumed)))))
(define-fun refill-step () Bool
    (and (packet-prefix polled (+ received payload) (+ (- buffered consumed) payload)
                        (+ refills 1) final-packet)
         (<= 0 (outstanding (+ received payload) final-packet))
         (< (outstanding (+ received payload) final-packet) (outstanding received false))))
(echo "pull.refill")
(push 1)
(assert (and wait-for-input (live slot-id) (= payload 0) final-packet
             (= received stream-limit) (= refills received) (= buffered queue-limit)))
(check-sat)
(pop 1)
(push 1)
(assert (not (and (=> (and (= slot-id first-slot) (<= 0 buffered received stream-limit)
                           (<= buffered queue-limit))
                      (packet-prefix slot-id received buffered 0 false))
                  (=> (and wait-for-input (or final-packet (> payload 0))) refill-step))))
(check-sat)
(pop 1)
(push 1)
; Accepting an empty nonfinal packet admits a stuttering refill.
(assert (and wait-for-input (= payload 0) (not final-packet) (not refill-step)))
(check-sat)
(pop 1)

; Connect that packet prefix to the last outcome of the call. A transport
; fault can bypass the decoder. A decoder fault has already cleared the
; slot. Both routes converge on the same error branch in the caller.
(declare-const decoder-fault Bool)
(define-fun attempted () Bool (and suspended reading before-ok))
(define-fun poll-returned () Bool
    (and attempted (distinct parse interrupted) (or (distinct parse fault) decoder-fault)))
(assert (=> poll-returned
            (and (= parser-error (= parse fault)) (= decoded (= parse event))
                 (=> (= parse end) eom))))
(define-fun made () Bool (and poll-returned decoded))
(define-fun provisional () Int (ite poll-returned polled slot-id))
(define-fun retain-item () Bool (and made after-ok))
(define-fun caller-slot ((retain Bool)) Int (ite retain provisional 0))
(define-fun delivered-slot ((id Int)) Bool
    (and (= id (ite handoff fresh-id 0)) (= (live id) handoff)))
(echo "pull.visibility")
(push 1)
(assert (and suspended made (live slot-id) after-ok (live (caller-slot retain-item))))
(check-sat)
(pop 1)
(push 1)
(assert (and suspended (not (delivered-slot (caller-slot retain-item)))))
(check-sat)
(pop 1)
(push 1)
; A successful poll preserves the old slot at EOM. A caller that relies
; on the decoder to have cleared it would publish an old event again.
(assert (and suspended poll-returned (= parse end) after-ok
             (not (delivered-slot provisional))))
(check-sat)
(pop 1)

; Count semantic retirements of old and newly decoded events. The move
; into a recycled vector consumes the old event. A decoder failure can
; do so too. A post-check failure must also revoke a provisional event.
(define-fun retired-by-poll () Int
    (tick (and poll-returned (live slot-id) (or parser-error decoded))))
(define-fun retired-by-owner () Int (tick (and (not retain-item) (live provisional))))
(define-fun accounted ((released Int)) Bool
    (and (= (+ (tick (live slot-id)) (tick made))
            (+ retired-by-poll released (tick handoff)))
         (=> handoff (= released 0))
         (=> (and (live slot-id) (not made)) (= (+ retired-by-poll released) 1))))
(echo "pull.retirement")
(push 1)
(assert (and suspended made (live slot-id) stopped-after
             (= retired-by-poll 1) (= retired-by-owner 1)))
(check-sat)
(pop 1)
(push 1)
(assert (and suspended (not (accounted retired-by-owner))))
(check-sat)
(pop 1)
(push 1)
; Skip only the revoke after decoding a new event across the deadline.
(assert (and suspended made (>= after deadline) (not stopped-after)
             (not (accounted 0))))
(check-sat)
(pop 1)

; mssql/connection/stream.blood, stream_delivery. This separate induction
; follows arbitrary finite prefixes of returned visitor calls. The inputs
; below are independent of QueryStream.next. An acquired channel is counted
; only after start_delivery has returned it to the caller. A release denotes
; a transfer into release_exchange, whether replacement or retirement wins.
;
; Calls return with a valid active payload and take the owners indicated
; by their signatures. The decoder returns no new item after discard_events
; has returned. No assumption here chooses success for a terminal exchange.
(declare-const visit-started Bool)
(declare-const visit-takes Int)
(declare-const visit-calls Int)
(declare-const visit-discards Int)
(declare-const visit-action Int)
(declare-const visit-read-ok Bool)
(declare-const visit-raw Bool)
(declare-const visit-field Int)
(declare-const visit-result Int)
(declare-const visit-finish-ok Bool)
(define-fun visit-continue () Int 0)
(define-fun visit-drain () Int 1)
(define-fun visit-cancel-action () Int 2)
(define-fun visit-prefix ((takes Int) (calls Int) (discards Int) (last Int)) Bool
    (and (<= 0 calls) (= takes calls) (<= visit-continue last visit-cancel-action)
         (=> (= calls 0) (= last visit-continue))
         (= discards (tick (= last visit-drain)))))
(define-fun visit-initial () Bool
    (and (= visit-takes 0) (= visit-calls 0) (= visit-discards 0) (= visit-action visit-continue)))
(assert (ite visit-started
             (visit-prefix visit-takes visit-calls visit-discards visit-action)
             visit-initial))

; A transfer into a handler consumes the original cursor. A visitor error
; reaches neither handler and drops that cursor in the caller.
(define-fun visit-cancel () Bool (and visit-started (= visit-action visit-cancel-action)))
(define-fun visit-fetch () Bool (and visit-started (not visit-cancel)))
(define-fun visit-option () Bool (and visit-fetch visit-read-ok))
; On successful pull the event discriminator is a byte in 0..1. For
; a raw fragment the discriminator is the capacity word, all ones for
; absence. The other option fields are never needed by the two tests.
(define-fun visit-sentinel () Int 18446744073709551615)
(assert (=> visit-option (<= 0 visit-field (ite visit-raw visit-sentinel 1))))
(define-fun visit-acquired () Bool
    (and visit-option (ite visit-raw (< visit-field visit-sentinel) (= visit-field 1))))
(assert (=> (= visit-discards 1) (not visit-acquired)))
(define-fun visit-empty () Bool
    (ite visit-raw (= visit-field visit-sentinel) (= visit-field 0)))
(define-fun visit-drop () Bool
    (ite visit-raw (not (= visit-field visit-sentinel)) (= visit-field 1)))
(define-fun visit-item () Bool (and visit-option (not visit-empty)))
(define-fun visit-finish () Bool (and visit-option visit-empty))
(define-fun visit-stop () Bool (or visit-cancel (and visit-fetch (not visit-read-ok))))

; The visitor returns its status in the low byte, followed by its action.
; No constraint on the upper 48 bits or the action of a failed callback.
(assert (<= 0 visit-result visit-sentinel))
(define-fun visit-body-failed () Bool (and visit-item (not (= (mod visit-result 256) 0))))
(define-fun visit-returned () Int (mod (div visit-result 256) 256))
(define-fun visit-loop () Bool (and visit-item (not visit-body-failed)))
(assert (=> visit-loop (<= visit-continue visit-returned visit-cancel-action)))
(define-fun visit-suppress () Bool (and visit-loop (= visit-returned visit-drain)))
(define-fun visit-advance ((last Int) (suppress Bool)) Bool
    (visit-prefix (+ visit-takes (tick visit-acquired)) (+ visit-calls (tick visit-item))
                  (+ visit-discards (tick suppress)) last))

; A refused start has only the outer request. A successful start enters
; the same invariant independently of mode and of the visitor's behavior.
(echo "pull.visit_entry")
(push 1)
(assert (and (not visit-started) visit-initial))
(check-sat)
(pop 1)
(push 1)
(assert (not (and (visit-prefix 0 0 0 visit-continue)
                  (=> (not visit-started)
                      (not (or visit-fetch visit-loop visit-stop visit-finish visit-body-failed)))
                  (=> (and visit-started visit-initial) (and visit-fetch (not visit-cancel))))))
(check-sat)
(pop 1)
(push 1)
; Use a stale Drain action before the first visitor.
(assert (and visit-started visit-initial (not (visit-prefix 0 0 0 visit-drain))))
(check-sat)
(pop 1)

; Only the absent branch asks the compiler's destructor question. Even
; an empty live raw vector must reach its visitor without a local drop.
(define-fun visit-transfer ((called Bool) (destroyed Bool)) Bool
    (and (= called visit-acquired) (not destroyed)
         (= visit-finish (and visit-option (not visit-acquired)))))
(echo "pull.visit_item")
(push 1)
(assert (and visit-raw visit-option (= visit-field 0) visit-item))
(check-sat)
(pop 1)
(push 1)
(assert (not (visit-transfer visit-item (and visit-finish visit-drop))))
(check-sat)
(pop 1)
(push 1)
; Confuse the capacity-zero empty vector with the all-ones sentinel.
(assert (and visit-raw visit-option (= visit-field 0)
             (not (visit-transfer (> visit-field 0) false))))
(check-sat)
(pop 1)

(echo "pull.visit_step")
(push 1)
(assert (and visit-loop (= visit-calls 57) (= visit-returned visit-drain)
             (visit-advance visit-returned visit-suppress)))
(check-sat)
(pop 1)
(push 1)
(assert (and visit-loop
             (not (and (= visit-action visit-continue)
                       (= visit-discards 0)
                       (visit-advance visit-returned visit-suppress)
                       (= visit-suppress (= visit-returned visit-drain))))))
(check-sat)
(pop 1)
(push 1)
; A caller that tests the status byte for Drain skips the one required
; discard and then uses the actual action to decide the next iteration.
(assert (and visit-loop (= visit-returned visit-drain)
             (not (visit-advance visit-returned (= (mod visit-result 256) visit-drain)))))
(check-sat)
(pop 1)

; For any prefix, count the independently selected arm at each consumer.
; One cursor reaches stop, finish or the local destructor. The same three
; exits each transfer the original channel and consume the original request.
(define-fun visit-channel-transfers () Int
    (+ (tick visit-stop) (tick visit-finish) (tick visit-body-failed)))
(define-fun visit-request-drops () Int (+ (tick (not visit-started)) visit-channel-transfers))
(define-fun visit-returns () Bool (not visit-loop))
(define-fun visit-balanced ((transfers Int) (drops Int)) Bool
    (and (= (tick visit-started) (+ transfers (tick visit-loop)))
         (= (+ drops (tick visit-loop)) 1)
         (= drops (tick visit-returns))
         (=> visit-started (= transfers drops))
         (= (+ visit-takes (tick visit-acquired))
            (+ visit-calls (tick visit-body-failed) (tick visit-loop)))))
(echo "pull.visit_ownership")
(push 1)
(assert (and visit-body-failed (= visit-result 1) (= visit-channel-transfers 1)
             (visit-balanced visit-channel-transfers visit-request-drops)))
(check-sat)
(pop 1)
(push 1)
(assert (not (visit-balanced visit-channel-transfers visit-request-drops)))
(check-sat)
(pop 1)
(push 1)
; A visitor exception bypasses the common release but still drops its request.
(assert (and visit-body-failed
             (not (visit-balanced (+ (tick visit-stop) (tick visit-finish)) visit-request-drops))))
(check-sat)
(pop 1)

; Outcome of the current iteration, -1 for a backedge. The caller publishes
; after its chosen release returned. A successful result alone has the
; completed-delivery flag, which describes a visitor-requested drain.
(define-fun visit-success () Bool (and visit-finish visit-finish-ok))
(define-fun visit-answer () Int
    (ite (not visit-started) 1
        (ite visit-stop 1
            (ite visit-finish (ite visit-finish-ok 0 1)
                (ite (= (mod visit-result 256) 0) (- 1) 2)))))
(define-fun visit-drained () Bool (and visit-success (= visit-action visit-drain)))
(define-fun visit-publication ((answer Int) (drained Bool)) Bool
    (and (= (= answer 0) (and visit-started visit-finish visit-finish-ok))
         (= drained (and (= answer 0) (= visit-discards 1)))
         (= (= answer 2) visit-body-failed)
         (= (= answer (- 1)) visit-loop)
         (= (= answer 1) (or (not visit-started) visit-stop (and visit-finish (not visit-finish-ok))))
         (=> (or (= visit-action visit-drain) (= visit-action visit-cancel-action))
             (and (not visit-item) visit-returns (= visit-channel-transfers 1)))))
(echo "pull.visit_publication")
(push 1)
(assert (and visit-drained (= visit-answer 0) (> visit-calls 0)))
(check-sat)
(pop 1)
(push 1)
(assert (not (visit-publication visit-answer visit-drained)))
(check-sat)
(pop 1)
(push 1)
; Treat absence after a drain as final permission before checking the
; terminal result. The mutant succeeds despite a late error.
(assert (and visit-finish (= visit-action visit-drain) (not visit-finish-ok)
             (not (visit-publication 0 true))))
(check-sat)
(pop 1)

; Cancel must stop with the cursor, before polling. A drain still polls
; to get either the final absence or a late failure, never an item.
(define-fun visit-gate ((poll Bool)) Bool
    (and (=> (= visit-action visit-cancel-action)
             (and (not poll) visit-stop (= visit-answer 1) (not visit-finish)))
         (=> (= visit-action visit-drain)
             (and poll (not visit-item) (xor visit-stop visit-finish)))
         (=> (and visit-item (not visit-loop))
             (and (= visit-answer 2) (not (or visit-finish visit-stop))))))
(echo "pull.visit_gate")
(push 1)
(assert (and visit-cancel (= visit-calls 1) (= visit-answer 1) (not visit-fetch)))
(check-sat)
(pop 1)
(push 1)
(assert (not (visit-gate visit-fetch)))
(check-sat)
(pop 1)
(push 1)
; Check Cancel only after an extra pull from the active decoder.
(assert (and visit-cancel (not (visit-gate visit-started))))
(check-sat)
(pop 1)

; Connect the earlier visitor prefix to the returning effects on both
; sides. Inputs describe call results, never a successful network trace.
; Each control consuming an owner accepts a valid, disjoint payload.
; No callback or host may mutate an owner outside its borrow.
(declare-const visit-bound Bool)
(declare-const visit-available Bool)
(declare-const visit-sent Bool)

; Local arm numbers: entered, rejected cursor, absent channel, send error.
(define-fun visit-arm () Int
    (ite visit-bound (ite visit-available (ite visit-sent 0 3) 2) 1))
(assert (= visit-started (= visit-arm 0)))
(define-fun visit-taken () Bool (and visit-bound visit-available))
(define-fun visit-early-release () Bool (= visit-arm 3))
(define-fun visit-unissued-cursor () Bool (or (= visit-arm 2) (= visit-arm 3)))
(define-fun visit-activation ((release Bool) (destroy Bool)) Bool
    (and (= (tick visit-taken) (+ (tick release) (tick visit-started)))
         (= visit-started (and visit-taken visit-sent))
         (= (tick visit-bound) (+ (tick destroy) (tick visit-started)))
         (=> (not visit-started) (and (= visit-answer 1) (= visit-request-drops 1)))))
(echo "pull.visit_activation")
(push 1)
(assert (and visit-bound (not visit-available) visit-unissued-cursor (not visit-early-release)))
(check-sat)
(pop 1)
(push 1)
(assert (not (visit-activation visit-early-release visit-unissued-cursor)))
(check-sat)
(pop 1)
(push 1)
; Refuse the send and forget to return its taken channel.
(assert (and visit-taken (not visit-sent) (not (visit-activation false visit-unissued-cursor))))
(check-sat)
(pop 1)

; stop_delivery receives the original error or constructs Cancelled.
; A returning recovery may add server details or update the outcome.
; Its primary kind is unchanged. The cleanup slot is initially absent.
(declare-const visit-stop-phase Int)
(declare-const visit-command Int)
(declare-const visit-read-cause Int)
(declare-const visit-cleanup-cause Int)
(declare-const visit-worker-failed Bool)
(assert (and (<= 0 visit-stop-phase 6) (<= 0 visit-command 4)
             (<= 0 visit-read-cause 19) (<= 0 visit-cleanup-cause 19)))
(define-fun visit-primary () Int (ite visit-cancel 14 visit-read-cause))
(define-fun visit-interruptible () Bool
    (and (= visit-stop-phase 3) (= visit-command 0)
         (or (= visit-primary 13) (= visit-primary 14))))
(define-fun visit-recover () Bool (and visit-stop visit-interruptible))
(define-fun visit-cleanup-failed () Bool (and visit-recover visit-worker-failed))
(define-fun visit-diagnostics ((entered Bool) (primary Int) (secondary Int)) Bool
    (and (= entered (and (= visit-command 0) (= visit-stop-phase 3)
                         (or visit-cancel (and visit-fetch (not visit-read-ok) (<= 13 visit-read-cause 14)))))
         (=> visit-stop (and (= primary (ite visit-cancel 14 visit-read-cause))
                             (= secondary (ite (and entered visit-worker-failed) visit-cleanup-cause (- 1)))))))
(define-fun visit-secondary () Int (ite visit-cleanup-failed visit-cleanup-cause (- 1)))
(echo "pull.visit_diagnostics")
(push 1)
(assert (and visit-cancel visit-cleanup-failed (= visit-secondary 3) (= visit-primary 14)))
(check-sat)
(pop 1)
(push 1)
(assert (not (visit-diagnostics visit-recover visit-primary visit-secondary)))
(check-sat)
(pop 1)
(push 1)
; Replace a timed-out pull with its cleanup error.
(assert (and visit-fetch (= visit-primary 13) visit-cleanup-failed
             (not (visit-diagnostics visit-recover visit-secondary visit-primary))))
(check-sat)
(pop 1)

; A cursor that survives the constructor either stays live at the loop
; head, is dropped locally or reaches exactly one terminal consumer.
(define-fun visit-local-drops () Int
    (+ (tick visit-unissued-cursor) (tick visit-body-failed)
       (tick (and visit-stop (not visit-interruptible)))))
(define-fun visit-cursor-balance ((drops Int)) Bool
    (and (= (tick visit-bound) (+ drops (tick visit-recover) (tick visit-finish) (tick visit-loop)))
         (<= 0 drops 1)
         (=> visit-bound (= visit-request-drops (+ drops (tick visit-recover) (tick visit-finish))))))
(echo "pull.visit_cursor")
(push 1)
(assert (and visit-loop (> visit-calls 2) (= visit-local-drops 0)))
(check-sat)
(pop 1)
(push 1)
(assert (not (visit-cursor-balance visit-local-drops)))
(check-sat)
(pop 1)
(push 1)
; Drop a cursor again after moving it to the interruption worker.
(assert (and visit-recover (not (visit-cursor-balance (+ 1 visit-local-drops)))))
(check-sat)
(pop 1)

; The terminal decoder produces a reply and one output descriptor,
; including for a query with an empty vector. The response handler
; receives only the reply. Its own failure can still veto publication.
(declare-const visit-decoded Bool)
(declare-const visit-accepted Bool)
(assert (= visit-finish-ok (and visit-decoded visit-accepted)))
(define-fun visit-response () Bool (and visit-finish visit-decoded))
(define-fun visit-output-drop () Bool (and visit-response (not visit-accepted)))
(define-fun visit-output-move () Bool (and visit-response visit-accepted))
(define-fun visit-output-balance ((dropped Bool) (published Bool)) Bool
    (and (= (tick visit-response) (+ (tick dropped) (tick published)))
         (= published (= visit-answer 0))
         (=> visit-finish (= (= visit-answer 1) (or (not visit-decoded) dropped)))
         (=> visit-drained (and published (= visit-discards 1)))))
(echo "pull.visit_outputs")
(push 1)
(assert (and visit-drained visit-output-move (> visit-calls 0)))
(check-sat)
(pop 1)
(push 1)
(assert (not (visit-output-balance visit-output-drop visit-output-move)))
(check-sat)
(pop 1)
(push 1)
; A successful decoder is insufficient if the terminal handler failed.
(assert (and visit-output-drop (= visit-discards 1)
             (not (visit-output-balance false visit-response))))
(check-sat)
(pop 1)

; The channel has one location after every finite prefix. In a release,
; the current phase selects replacement or retirement. A failed cleanup
; forces Retired. A send that succeeded left the session Reading. Neither
; a callback nor finish_cursor owns the session. A stop without recovery
; leaves the observed phase untouched. For all session-mutating effects,
; leave the phase to the returning operation, even after a valid terminal
; reply, as a peer close can retire a successful query.
; Disposal counts transfer into discard_channel, regardless of close result.
(declare-const visit-effect-phase Int)
(assert (<= 0 visit-effect-phase 6))
(define-fun visit-abandoned () Bool (or visit-body-failed (and visit-finish (not visit-decoded))))
(define-fun visit-final-phase () Int
    (ite visit-cleanup-failed 6
        (ite visit-abandoned 3
            (ite (and visit-stop (not visit-recover)) visit-stop-phase visit-effect-phase))))
(define-fun visit-ready () Bool (= visit-final-phase 1))
(define-fun visit-releases () Int (+ (tick visit-early-release) visit-channel-transfers))
(define-fun visit-slot () Int
    (+ (tick (and visit-available (not visit-bound))) (ite visit-ready visit-releases 0)))
(define-fun visit-disposed () Int (ite visit-ready 0 visit-releases))
(define-fun visit-locations ((slot Int) (disposed Int)) Bool
    (and (= (tick visit-available) (+ slot disposed (tick visit-loop)))
         (= (tick visit-taken) (+ visit-releases (tick visit-loop)))
         (= visit-releases (tick (and visit-taken visit-returns)))
         (=> (or visit-abandoned visit-cleanup-failed
                 (and visit-stop (not visit-recover) (= visit-stop-phase 3)))
             (and (= slot 0) (= disposed 1)))
         (=> (and visit-taken visit-returns) (= (= slot 1) visit-ready))))
(echo "pull.visit_release")
(push 1)
(assert (and visit-output-move (= visit-final-phase 6) (= visit-slot 0) (= visit-disposed 1)))
(check-sat)
(pop 1)
(push 1)
(assert (not (visit-locations visit-slot visit-disposed)))
(check-sat)
(pop 1)
(push 1)
; Preserve the total but return the retired channel after cleanup failed.
(assert (and visit-cleanup-failed (not (visit-locations 1 0))))
(check-sat)
(pop 1)
