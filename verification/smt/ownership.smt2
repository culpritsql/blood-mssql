; One descriptor from prepare_socket through secure_socket and release_transport.
; TLS errors that consume the fd leave only a spent registration to retire.
; A close error consumes ownership. Its underlying OS result is uncertain.
(set-logic QF_LIA)
(define-fun tick ((flag Bool)) Int (ite flag 1 0))

; Control locations distinguish handoff, handshake and both release orders.
(define-fun raw () Int 0)
(define-fun registering () Int 1)
(define-fun prepared () Int 2)
(define-fun pending () Int 3)
(define-fun waiting () Int 4)
(define-fun selecting () Int 5)
(define-fun channel () Int 6)
(define-fun client () Int 7)
(define-fun socket-only () Int 8)
(define-fun spent () Int 9)
(define-fun done () Int 10)
(define-fun live-watch ((where Int)) Bool (or (<= registering where client) (= where spent)))
(define-fun live-fd ((where Int)) Bool (<= raw where socket-only))

; Events name host outcomes. Failures with the same effect share an event.
(define-fun setup-fail () Int 0)
(define-fun opened () Int 1)
(define-fun registration-fail () Int 2)
(define-fun registered () Int 3)
(define-fun started () Int 4)
(define-fun handshake-fail () Int 5)
(define-fun blocked () Int 6)
(define-fun advanced () Int 7)
(define-fun wait-retry () Int 8)
(define-fun wait-ready () Int 9)
(define-fun wait-abort () Int 10)
(define-fun accepted () Int 11)
(define-fun traffic () Int 12)
(define-fun publish () Int 13)
(define-fun retire () Int 14)
(define-fun release-watch () Int 15)
(define-fun release-fd () Int 16)

(define-fun edge ((a Int) (e Int) (b Int)) Bool
    (or (and (= a raw) (or (and (= e setup-fail) (= b socket-only))
                            (and (= e opened) (= b registering))))
        (and (= a registering) (or (and (= e registration-fail) (= b socket-only))
                                    (and (= e registered) (= b prepared))))
        (and (= a prepared) (= e started) (= b pending))
        (and (or (= a prepared) (= a pending) (= a selecting)) (= e handshake-fail) (= b spent))
        (and (= a pending) (or (and (= e blocked) (= b waiting))
                                (and (= e advanced) (= b selecting))))
        (and (= a waiting) (or (and (= e wait-retry) (= b waiting))
                                (and (= e wait-ready) (= b pending))
                                (and (= e wait-abort) (= b spent))))
        (and (= a selecting) (= e accepted) (= b channel))
        (and (= a channel) (= e publish) (= b client))
        (and (or (= a channel) (= a client))
             (or (and (or (= e traffic) (= e wait-retry) (= e wait-ready)) (= b a))
                 (and (= e retire) (= b socket-only))))
        (and (= a spent) (= e release-watch) (= b done))
        (and (= a socket-only) (= e release-fd) (= b done))))

; acquired counts successful Poll.open calls. Each close attempt contributes
; to exactly one acknowledgement or one unknown result for that resource.
(define-fun conserved ((where Int) (acquired Int) (fd-ok Int) (fd-unknown Int)
                       (poll-ok Int) (poll-unknown Int) (verified Int) (published Int)) Bool
    (and (<= raw where done) (<= 0 acquired 1) (=> (= where raw) (= acquired 0))
         (<= 0 fd-ok) (<= 0 fd-unknown) (<= 0 poll-ok) (<= 0 poll-unknown)
         (= 1 (+ fd-ok fd-unknown (tick (live-fd where))))
         (= acquired (+ poll-ok poll-unknown (tick (live-watch where))))
         (<= 0 published verified 1)
         (=> (or (<= where selecting) (= where spent)) (= verified 0))
         (=> (= where channel) (and (= verified 1) (= published 0)))
         (=> (= where client) (= published 1))))

(echo "ownership.initial")
(check-sat)
(push 1)
(assert (not (conserved raw 0 0 0 0 0 0 0)))
(check-sat)
(pop 1)

(declare-const here Int)
(declare-const event Int)
(declare-const there Int)
(declare-const acquired Int)
(declare-const fd-ok Int)
(declare-const fd-unknown Int)
(declare-const poll-ok Int)
(declare-const poll-unknown Int)
(declare-const verified Int)
(declare-const published Int)
(declare-const fault Bool)
(assert (conserved here acquired fd-ok fd-unknown poll-ok poll-unknown verified published))
(define-fun moves () Bool (edge here event there))
(define-fun consumes-watch () Bool (or (= event registration-fail) (= event retire) (= event release-watch)))
(define-fun consumes-fd () Bool (or (= event handshake-fail) (= event wait-abort) (= event release-fd)))
(define-fun after ((count-unknown Bool)) Bool
    (conserved there (+ acquired (tick (= event opened)))
        (+ fd-ok (tick (and consumes-fd (not fault))))
        (+ fd-unknown (tick (and consumes-fd fault count-unknown)))
        (+ poll-ok (tick (and consumes-watch (not fault))))
        (+ poll-unknown (tick (and consumes-watch fault count-unknown)))
        (+ verified (tick (= event accepted))) (+ published (tick (= event publish)))))

(push 1)
(assert moves)
(echo "ownership.step")
(check-sat)
(push 1)
(assert (not (and (after true)
                  (=> consumes-fd (= (+ fd-ok fd-unknown) 0))
                  (=> consumes-watch (and (= acquired 1) (= (+ poll-ok poll-unknown) 0)))
                  (=> (= event publish) (= verified 1))
                  (=> (= there done) (and (not (live-fd there)) (not (live-watch there)))))))
(check-sat)
(pop 1)
(push 1)
; Mutant treats an ambiguous close as a retained descriptor.
(assert (and fault consumes-fd (not (after false))))
(check-sat)
(pop 1)
(pop 1)

; Registration alone is insufficient to permit any wait. A TLS failure can
; spend its socket before the queue closes, even if the close reports error.
(define-fun is-wait () Bool (or (= event wait-retry) (= event wait-ready) (= event wait-abort)))
(define-fun borrowable () Bool
    (and (= (+ fd-ok fd-unknown) 0) (= acquired 1) (= (+ poll-ok poll-unknown) 0)
         (or (= here waiting) (= here channel) (= here client))))
(push 1)
(assert is-wait)
(echo "ownership.borrow")
(push 1)
(assert moves)
(check-sat)
(assert (not borrowable))
(check-sat)
(pop 1)
(push 1)
; Mutant polls a just-opened queue before registering the descriptor.
(assert (and (= here registering) (edge waiting event there) (not borrowable)))
(check-sat)
(pop 1)
(pop 1)

(push 1)
; Witness the path to the spent state, including a successful wait before
; an advance failure. Any attempted subsequent wait must be refused.
(assert (and (edge raw opened registering) (edge registering registered prepared)
             (edge prepared started pending) (edge pending blocked waiting)
             (edge waiting wait-ready pending) (edge pending handshake-fail here) is-wait))
(echo "ownership.spent")
(check-sat)
(push 1)
(assert moves)
(check-sat)
(pop 1)
(push 1)
; Mutant authorizes wait solely on the existence of the registration.
(assert (and (= acquired 1) (= (+ poll-ok poll-unknown) 0) (= fd-unknown 1)))
(check-sat)
(pop 1)
(pop 1)

(define-fun outstanding ((where Int)) Int (+ (tick (live-watch where)) (tick (live-fd where))))
(push 1)
(assert (or (= here spent) (= here socket-only) (= here done)))
(echo "ownership.cleanup")
(check-sat)
(push 1)
(assert (not (and (= moves (or (and (= here spent) (= event release-watch) (= there done))
                               (and (= here socket-only) (= event release-fd) (= there done))))
                  (=> moves (< (outstanding there) (outstanding here)))
                  (=> (not (= here done)) (edge here (ite (= here spent) release-watch release-fd) done)))))
(check-sat)
(pop 1)
(push 1)
; Mutant loops on any release error with no decrease in outstanding work.
(assert (and moves fault (= here spent) (= (outstanding (ite fault here there)) (outstanding here))))
(check-sat)
(pop 1)
(pop 1)

; Refine the authenticated channel subgraph with the login dialogue.
; A provider and the TLS engine are host contracts. Each operation returns
; or fails, a failed start cleans up internally, and release consumes the
; unique successful start even when it runs over budget. Successful token
; parsing, I/O and server acceptance are inputs, not assumed outcomes.
(define-fun options () Int 0)
(define-fun starting () Int 1)
(define-fun first-send () Int 2)
(define-fun receiving () Int 3)
(define-fun release-success () Int 4)
(define-fun release-failure () Int 5)
(define-fun candidate () Int 6)
(define-fun unwind () Int 7)
(define-fun exposed () Int 8)
(define-fun finishing () Int 9)
(define-fun terminated () Int 10)
(define-fun project ((s Int)) Int
    (ite (< s exposed) channel (ite (= s exposed) client (ite (= s finishing) socket-only done))))
(define-fun releasing ((s Int)) Bool (or (= s release-success) (= s release-failure)))

; Distinguish the causes whose priority can change at an asynchronous
; boundary. Other errors retain their identity as a single opaque class.
(define-fun success () Int 0)
(define-fun authentication () Int 1)
(define-fun timeout () Int 2)
(define-fun cancelled () Int 3)
(define-fun other-error () Int 4)
(define-fun u64-max () Int 18446744073709551615)
(declare-const deadline Int)
(declare-const now Int)
(declare-const later Int)
(declare-const stop Bool)
(declare-const stopped Bool)
(assert (and (<= 0 deadline u64-max) (<= 0 now later u64-max) (=> stop stopped)))
(define-fun budget ((time Int) (cancel Bool)) Int
    (ite cancel cancelled (ite (>= time deadline) timeout success)))
(define-fun before-call () Int (budget now stop))
(define-fun after-call () Int (budget later stopped))

(declare-const integrated Bool)
(declare-const bearer Bool)
; The negotiated federation capability belongs to this connection.
(declare-const offered Bool)
(assert (not (and integrated bearer)))
(define-fun has-context ((s Int)) Bool
    (and integrated (or (= s first-send) (= s receiving) (releasing s))))
(define-fun rejected ((s Int) (public Int)) Bool
    (or (= s release-failure) (= s unwind) (and (>= s finishing) (= public 0))))
(define-fun approved ((s Int) (public Int)) Bool
    (or (= s release-success) (= s candidate) (= public 1)))
(define-fun valid-login ((s Int) (opened-count Int) (released Int) (calls Int) (complete Bool)
                         (primary Int) (public Int)) Bool
    (and (<= options s terminated) (<= 0 public 1)
         (=> (< s exposed) (= public 0)) (=> (= s exposed) (= public 1))
         (=> (or (= s starting) (releasing s)) integrated)
         (<= 0 released opened-count (tick integrated))
         (= opened-count (+ released (tick (has-context s))))
         (=> (< s first-send) (= opened-count 0))
         (<= 0 calls (* 16 opened-count))
         (=> (< s receiving) (= calls 0))
         (=> complete (= opened-count 1))
         (=> (approved s public) (= complete integrated))
         (=> (and bearer (or (= s first-send) (= s receiving) (approved s public))) offered)
         (<= success primary other-error)
         (= (distinct primary success) (rejected s public))))

; An authenticated handshake reaches selecting. check_selection examines
; an optional ALPN before checkpoint. A refusal consumes the TLS socket
; first. Only the spent registration remains for handshake_failure.
(declare-const selected-protocol Bool)
(declare-const is-tds Bool)
(define-fun selection-result () Int
    (ite (and selected-protocol (not is-tds)) other-error before-call))
(push 1)
(assert (and (= here selecting)
             (= event (ite (= selection-result success) accepted handshake-fail))
             (= there (ite (= selection-result success) channel spent))))
(echo "ownership.prelogin")
(push 1)
(assert (and (not selected-protocol) (= there channel)))
(check-sat)
(pop 1)
(push 1)
(assert (not (and moves (after true) (= acquired 1) (= verified 0) (= published 0)
                  (= (= there channel)
                     (and (or (not selected-protocol) is-tds) (not stop) (< now deadline)))
                  (=> (= there channel)
                      (and (= there (project options)) (valid-login options 0 0 0 false success 0)))
                  (=> (distinct there channel)
                      (and consumes-fd (not consumes-watch) (= there spent)
                           (not (edge there wait-ready pending)))))))
(check-sat)
(pop 1)
(push 1)
; A deadline-only gate permits an explicitly wrong negotiated protocol.
(assert (and (= before-call success) selected-protocol (not is-tds) (distinct there channel)))
(check-sat)
(pop 1)
(pop 1)

(declare-const stage Int)
(declare-const starts Int)
(declare-const releases Int)
(declare-const advances Int)
(declare-const complete Bool)
(declare-const primary Int)
(assert (valid-login stage starts releases advances complete primary published))
(assert (and (= here (project stage)) (= acquired 1) (= verified 1) (distinct stage terminated)))

; Conditions returned by PRELOGIN, the provider, I/O and the reply parser.
; A false federation echo is supported. A missing option is not.
(declare-const prelogin-ok Bool)
(declare-const provider-ok Bool)
(declare-const proof Bool)
(declare-const sent Bool)
(declare-const received Bool)
(declare-const challenge Bool)
(declare-const coalesced Bool)
; Server denial and a cleanly parsed positive reply differ before the
; local proof check. A boundary error or route may still block acceptance.
(declare-const server-denied Bool)
(declare-const login-ok Bool)
(assert (=> login-ok (not server-denied)))
(declare-const length Int)
(declare-const retry Bool)
(declare-const close Bool)
(assert (<= 0 length u64-max))

; A blocked transport may stutter only within the admission window.
; More detailed interruption and progress rules are in retry.smt2.
(assert (=> retry (and (= before-call success)
                       (or (= stage options) (= stage first-send) (= stage receiving)))))
(define-fun can-start () Bool (and (= stage starting) (= before-call success)))
(define-fun started-ok () Bool (and can-start provider-ok))
(define-fun saw-challenge () Bool (and (= stage receiving) (not retry) received challenge))
(define-fun eligible () Bool (and integrated (not complete) (< advances 16)))
(define-fun step-call () Bool (and saw-challenge eligible (= before-call success)))
(define-fun acceptable-shape () Bool
    (ite coalesced (and proof (= length 0)) (and (distinct length 0) (<= length 131071))))
(define-fun step-result () Int
    (ite (not integrated) other-error
    (ite (not eligible) authentication
    (ite (distinct before-call success) before-call
    (ite (not provider-ok) authentication
    (ite (distinct after-call success) after-call
    (ite (not acceptable-shape) authentication
    (ite (ite coalesced login-ok sent) success other-error))))))))
(define-fun incoming-result () Int
    (ite (not received) other-error
    (ite challenge step-result
    (ite (and integrated (not complete) (not server-denied)) authentication
    (ite login-ok success other-error)))))
(define-fun first-outcome ((time Int) (cancel Bool)) Int
    (ite (and integrated (distinct (budget time cancel) success)) (budget time cancel)
         (ite sent success other-error)))
(define-fun refusal () Int
    (ite retry success
    (ite (= stage options) (ite (and prelogin-ok (or (not bearer) offered)) success other-error)
    (ite (= stage starting) (ite (distinct before-call success) before-call
                                  (ite provider-ok success authentication))
    (ite (= stage first-send) (first-outcome now stop)
    (ite (= stage receiving) incoming-result
    (ite (= stage candidate) before-call success)))))))

; An accepted result becomes a candidate only after wiping the response
; and releasing a context if one exists. Unwind takes the same route.
(define-fun onward () Int
    (ite (= stage options) (ite integrated starting first-send)
    (ite (= stage starting) first-send
    (ite (= stage first-send) receiving
    (ite (= stage receiving)
         (ite (and challenge (not coalesced)) receiving (ite integrated release-success candidate))
    (ite (= stage release-success) candidate
    (ite (= stage release-failure) unwind
    (ite (= stage candidate) exposed
    (ite (= stage unwind) finishing
    (ite (= stage exposed) (ite close finishing exposed) terminated))))))))))
(define-fun next-stage () Int
    (ite retry stage
    (ite (distinct refusal success) (ite (has-context stage) release-failure unwind) onward)))
(define-fun next-starts () Int (+ starts (tick started-ok)))
(define-fun next-releases () Int (+ releases (tick (releasing stage))))
(define-fun next-advances () Int (+ advances (tick step-call)))
(define-fun next-complete () Bool
    (ite (or started-ok (and step-call (= step-result success))) proof complete))
(define-fun next-primary () Int (ite (= primary success) refusal primary))
(define-fun handing-off () Bool (and (= stage candidate) (= next-stage exposed)))
(define-fun next-published () Int (+ published (tick handing-off)))
(assert (= event (ite handing-off publish (ite (= next-stage finishing) retire
                 (ite (= next-stage terminated) release-fd traffic)))))
(assert (= there (project next-stage)))
(define-fun correct-after ((count Int)) Bool
    (valid-login next-stage next-starts count next-advances next-complete next-primary next-published))

(echo "ownership.dialogue")
(push 1)
(assert (and bearer (= stage receiving) (= next-stage candidate)))
(check-sat)
(pop 1)
(push 1)
(assert (not (and moves (after true) (correct-after next-releases)
                  (=> (releasing stage) (and (= starts 1) (= releases 0)))
                  (=> step-call (and (= starts 1) (= releases 0)))
                  (=> (and bearer (= stage first-send)) offered)
                  (=> (or handing-off consumes-watch consumes-fd) (= starts releases))
                  (=> (distinct primary success) (= next-primary primary)))))
(check-sat)
(pop 1)
(push 1)
; Dropping the release on any early failure strands a context.
(assert (and (= stage release-failure) (not (correct-after releases))))
(check-sat)
(pop 1)

; No credential-bearing first message without supported PRELOGIN.
; A failed start must not schedule a release. A successful start that
; runs late transfers exactly one context and no permission to send.
(push 1)
(assert (and (or (= stage options) (= stage starting)) (not retry)))
(echo "ownership.mechanism")
(push 1)
(assert (and started-ok (= later deadline) (not stopped) (= next-starts 1)
             (= (first-outcome later stopped) timeout)))
(check-sat)
(pop 1)
(push 1)
(assert (not (and
    (=> (= stage options)
        (and (= (= next-stage starting) (and integrated prelogin-ok))
             (= (= next-stage first-send)
                (and (not integrated) prelogin-ok (or offered (not bearer))))
             (= next-starts 0)))
    (=> (= stage starting)
        (and (= (= next-stage first-send) (and (not stop) (< now deadline) provider-ok))
             (= next-starts (tick (= next-stage first-send)))
             (= next-releases 0)
             (=> (and can-start (not provider-ok)) (= next-primary authentication))
             (=> (and started-ok (or stopped (>= later deadline)))
                 (= (first-outcome later stopped) (ite stopped cancelled timeout)))
             (=> (distinct next-stage first-send)
                 (and (= next-stage unwind) (= next-starts 0))))))))
(check-sat)
(pop 1)
(push 1)
; Treating an omitted federation option as false discloses a token.
(assert (and (= stage options) prelogin-ok bearer (not offered)
             (distinct next-stage first-send)))
(check-sat)
(pop 1)
(pop 1)

; Each challenge consumes one of 16 calls, including a failed callback.
; A stand-alone challenge requires a nonempty continuation. Coalescing
; requires a final local proof with no remaining output to send.
(push 1)
(assert saw-challenge)
(define-fun dialogue-live () Bool
    (and integrated (not complete) (<= advances 15) (< now deadline) (not stop)))
(define-fun callback-ok () Bool (and dialogue-live provider-ok (< later deadline) (not stopped)))
(echo "ownership.challenge")
(push 1)
(assert (and coalesced (= advances 15) (= next-stage release-success)))
(check-sat)
(pop 1)
(push 1)
(assert (not (and
    (= step-call dialogue-live)
    (= next-advances (ite dialogue-live (+ advances 1) advances))
    (= (= next-stage receiving)
       (and callback-ok (not coalesced) (<= 1 length 131071) sent))
    (= (= next-stage release-success)
       (and callback-ok coalesced proof (= length 0) login-ok))
    (=> (or (= next-stage receiving) (= next-stage release-success)) (= next-complete proof))
    (=> (not integrated) (= next-primary other-error))
    (=> (and integrated (or complete (= advances 16))) (= next-primary authentication))
    (=> (and dialogue-live (not provider-ok)) (= next-primary authentication))
    (=> (and dialogue-live provider-ok stopped) (= next-primary cancelled))
    (=> (and dialogue-live provider-ok (not stopped) (<= deadline later)) (= next-primary timeout)))))
(check-sat)
(pop 1)
(push 1)
; An inclusive round limit admits a seventeenth provider call.
(assert (and integrated (not complete) (<= advances 16) (< now deadline) (not stop)
             (not step-call) (= (+ advances 1) 17)))
(check-sat)
(pop 1)
(pop 1)

; Refinement of the last legal application-data decision in either mode.
(push 1)
(assert (and (= stage receiving) received (not retry)))
(echo "ownership.continuation")
(push 1)
(assert (and challenge (not coalesced) (= length 131071) (= next-stage receiving)))
(check-sat)
(pop 1)
(push 1)
(assert (not (and
    (=> (and challenge (not coalesced) (or (= length 0) (> length 131071)))
        (and (not (= next-stage receiving)) (not (= next-stage release-success))))
    (=> (and challenge coalesced (or (not proof) (distinct length 0)))
        (not (= next-stage release-success)))
    (=> (not challenge)
        (and (= (= next-stage candidate) (and login-ok (not integrated)))
             (= (= next-stage release-success) (and login-ok integrated complete))
             (=> (and integrated (not complete))
                 (= next-primary (ite server-denied other-error authentication)))
             (= next-advances advances))))))
(check-sat)
(pop 1)
(push 1)
; Ignoring a final nonempty output would strand an unsent proof.
(assert (and challenge coalesced step-call provider-ok proof (= after-call success)
             login-ok (= length 1) (= next-stage release-failure)))
(check-sat)
(pop 1)
(pop 1)

; Adjacent transitions share the same deadline. For a provider release,
; its post-step clock and cancellation sample become the earliest possible
; finish_open checkpoint. Allow additional time before that check.
(declare-const handoff-time Int)
(declare-const handoff-stop Bool)
(assert (and (<= later handoff-time u64-max) (=> stopped handoff-stop)))
(define-fun finish-result ((s Int) (prior Int) (time Int) (cancel Bool)) Int
    (ite (= s candidate) (budget time cancel) prior))
(push 1)
(assert (releasing stage))
(define-fun result () Int (finish-result next-stage next-primary handoff-time handoff-stop))
(echo "ownership.release")
(push 1)
(assert (and (= stage release-success) (< now deadline) (not stop)
             (= later deadline) stopped (= result cancelled)))
(check-sat)
(pop 1)
(push 1)
(assert (not (and (= next-releases 1) (not (has-context next-stage))
                  (= (= result success) (and (= stage release-success)
                                             (< handoff-time deadline) (not handoff-stop)))
                  (=> (= stage release-failure) (and (= result primary) (distinct result success)))
                  (=> (and (= stage release-success) stopped) (= result cancelled))
                  (=> (and (= stage release-success) (not handoff-stop) (<= deadline later))
                      (= result timeout)))))
(check-sat)
(pop 1)
(push 1)
; Reusing the pre-release result publishes after the deadline.
(assert (and (= stage release-success) (< now deadline) (= later deadline)
             (not handoff-stop) (= (finish-result next-stage next-primary now stop) success)
             (= result timeout)))
(check-sat)
(pop 1)
(pop 1)

(push 1)
(assert (= stage candidate))
(echo "ownership.publish")
(push 1)
(assert (and integrated handing-off (= releases 1) (= starts 1) (= advances 16)))
(check-sat)
(pop 1)
(push 1)
(assert (not (and (= (= event publish) (and (< now deadline) (not stop)))
                  (= next-primary (finish-result stage primary now stop))
                  (=> (distinct event publish)
                      (and (= next-stage unwind) (= next-primary (ite stop cancelled timeout))))
                  (=> handing-off
                      (and (= here channel) (= there client) (= verified 1)
                           (= starts releases (tick integrated)) (= complete integrated)
                           (= next-published 1) (= next-primary success))))))
(check-sat)
(pop 1)
(push 1)
; A timeout-first gate loses simultaneous cancellation.
(assert (and stop (= now deadline) (distinct next-primary timeout)))
(check-sat)
(pop 1)
(pop 1)

; Bounded dialogue progress counts semantic transitions, not elapsed
; time or host retries. Each accepted continuation spends another round.
(define-fun rank ((s Int) (calls Int)) Int
    (ite (< s receiving) (- 23 s)
    (ite (= s receiving) (- 20 calls)
    (ite (releasing s) 3 (ite (= s candidate) 2 (ite (= s unwind) 1 0))))))
(push 1)
(assert (< stage exposed))
(echo "ownership.progress")
(check-sat)
(push 1)
(assert (not (and (<= 1 (rank stage advances) 23)
                  (<= 0 (rank next-stage next-advances))
                  (= retry (and (= next-stage stage) (= next-advances advances)))
                  (=> (not retry) (< (rank next-stage next-advances) (rank stage advances))))))
(check-sat)
(pop 1)
(push 1)
; Forgetting the round counter creates a nondecreasing dialogue loop.
(assert (and (not retry) (= stage receiving) (= next-stage receiving)
             (= (rank next-stage advances) (rank stage advances))))
(check-sat)
(pop 1)
(pop 1)

; On a rejected opening close_opening uses abortive release_transport.
; It stores only the poller error. The socket is consumed even if close fails.
; An ambiguous outcome cannot rewrite the primary failure or trigger a
; second close. release.smt2 covers preservation of all returned errors.
(push 1)
(assert (and (= published 0) (or (= stage unwind) (= stage finishing))))
(define-fun lost-watch () Int (+ poll-unknown (tick (and consumes-watch fault))))
(echo "ownership.abort")
(push 1)
(assert (and (= stage finishing) (= primary authentication) (= poll-unknown 1) fault))
(check-sat)
(pop 1)
(push 1)
(assert (not (and moves (after true) (distinct next-primary success)
                  (= next-primary primary) (= starts releases)
                  (= consumes-watch (= stage unwind)) (= consumes-fd (= stage finishing))
                  (= lost-watch (ite (= stage unwind) (tick fault) poll-unknown))
                  (< (outstanding there) (outstanding here))
                  (=> (= stage finishing) (= there done)))))
(check-sat)
(pop 1)
(push 1)
; Replacing the triggering error with a poller error loses its cause.
(assert (and (= stage unwind) fault (= primary authentication) (distinct other-error next-primary)))
(check-sat)
(pop 1)
(pop 1)
