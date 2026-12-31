; Composition of the session contracts. Explicit caller assumptions model
; release_exchange, accept_terminal and recover_interruption. Commands
; and decoded reply fields are inputs. State and descriptor are outputs.
(set-logic QF_BV)
(define-sort Label () (_ BitVec 3))
(define-sort Byte () (_ BitVec 8))
(define-sort Id () (_ BitVec 64))
(define-sort Pin () (_ BitVec 66))
(define-sort State () (_ BitVec 72))

(define-fun statement () Label #b000)
(define-fun begin-tx () Label #b001)
(define-fun commit-tx () Label #b010)
(define-fun rollback () Label #b011)
(define-fun savepoint () Label #b100)
(define-fun opening () Label #b000)
(define-fun ready () Label #b001)
(define-fun sending () Label #b010)
(define-fun reading () Label #b011)
(define-fun cancelling () Label #b100)
(define-fun raced () Label #b101)
(define-fun retired () Label #b110)
(define-fun zero () Id (_ bv0 64))
(define-fun ok () Byte #x00)
(define-fun protocol () Byte #x0b)
(define-fun server () Byte #x0c)
(define-fun tx-error () Byte #x0f)

(define-fun idle () Pin (concat #b00 zero))
(define-fun active ((d Id)) Pin (concat #b01 d))
(define-fun poisoned ((d Id)) Pin (concat #b10 d))
(define-fun descriptor ((x Pin)) Id ((_ extract 63 0) x))
(define-fun committable ((x Pin)) Bool (= ((_ extract 65 64) x) #b01))
(define-fun valid ((x Pin)) Bool
    (or (= x idle) (and (distinct (descriptor x) zero)
                        (or (committable x) (= ((_ extract 65 64) x) #b10)))))
(define-fun mark ((x Pin)) Pin (ite (committable x) (poisoned (descriptor x)) x))
(define-fun allows ((x Pin) (cmd Label)) Bool
    (ite (= x idle) (or (= cmd statement) (= cmd begin-tx))
         (ite (committable x) (distinct cmd begin-tx) (= cmd rollback))))

; Phase plus the caller's in-flight operation and the driver's actual pin.
; Canonical idle descriptors are zero regardless of unused union bytes.
(define-fun phase ((s State)) Label ((_ extract 71 69) s))
(define-fun command ((s State)) Label ((_ extract 68 66) s))
(define-fun pin ((s State)) Pin ((_ extract 65 0) s))
(define-fun at ((p Label) (cmd Label) (x Pin)) State (concat p cmd x))
(define-fun initial () State (at opening statement idle))
(define-fun closed () State (at retired statement idle))
(define-fun settled ((x Pin)) State (at ready statement x))
(define-fun draining ((p Label)) Bool (or (= p cancelling) (= p raced)))
(define-fun invariant ((s State)) Bool
    (and (valid (pin s)) (bvule (command s) savepoint)
         (or (= s initial) (= s closed)
             (and (= (phase s) ready) (= (command s) statement))
             (and (allows (pin s) (command s))
                  (or (= (phase s) sending) (= (phase s) reading)
                      (and (draining (phase s)) (= (command s) statement)))))))

; A successful ENVCHANGE prefix can carry at most one descriptor event.
; Its witness is zero for no event, the new ID for BEGIN, or the exact
; original ID for COMMIT/ROLLBACK. Ordinary fields project to no pin change.
(define-fun summary ((base Pin) (cmd Label) (witness Id) (current Pin)) Bool
    (ite (= witness zero) (= current base)
         (or (and (= cmd begin-tx) (= base idle) (= current (active witness)))
             (and (= current idle) (= witness (descriptor base))
                  (or (and (= cmd commit-tx) (committable base)) (= cmd rollback))))))

(declare-const before State)
(declare-const expected Label)
(define-fun source () Label (phase before))
(define-fun op () Label (command before))
(define-fun old () Pin (pin before))
(declare-const witness Id)
(declare-const changed Pin)
(assert (invariant before))
(assert (bvule expected savepoint))

(echo "session.seed")
(check-sat)
(push 1)
(assert (not (and (invariant initial) (invariant closed) (summary old expected zero old))))
(check-sat)
(pop 1)

(assert (summary old expected witness changed))
(define-fun seen () Bool (distinct witness zero))
(push 1)
; The decoder admits at most 256 records. The emitted apply_changes
; loop increments a 64-bit index and reads a 32-byte Change at the old
; index. Relative offsets assume a live aligned vector of that length.
(declare-const entries (_ BitVec 64))
(declare-const index (_ BitVec 64))
(assert (and (bvule entries (_ bv256 64)) (bvult index entries)))
(assert (=> seen (distinct index (_ bv0 64))))
(define-fun stride ((i (_ BitVec 64))) (_ BitVec 64) (bvshl i (_ bv5 64)))
(define-fun advanced () (_ BitVec 64) (bvadd index (_ bv1 64)))
(define-fun contiguous () Bool
    (and (bvult index advanced) (bvule advanced entries)
         (bvult (bvsub entries advanced) (bvsub entries index))
         (= (bvadd (stride index) (_ bv32 64)) (stride advanced))
         (bvule (stride advanced) (stride entries)) (bvule (stride entries) (_ bv8192 64))))
(declare-const token Label)
(declare-const wire Id)
(assert (bvule token #b110))
(define-fun size () (_ BitVec 16) ((_ extract 15 0) wire))
(define-fun bad-size () Bool
    (and (= token #b000)
         (or (distinct source opening) (bvult size #x0200) (bvugt size #x7fff))))
(define-fun legal-packet () Bool
    (and (= source opening) (bvuge ((_ extract 15 8) size) #x02)
         (bvule ((_ extract 15 8) size) #x7f)))
(define-fun control () Bool (bvuge token #b100))
; transaction_change tests the *current* pin. The independent summary checks
; the original pin and command, with the first event as its only witness.
(define-fun accepts ((x Pin)) Bool
    (and (distinct wire zero)
         (or (and (= token #b100) (= expected begin-tx) (= x idle))
             (and (= token #b101) (= expected commit-tx) (= x (active wire)))
             (and (= token #b110) (= expected rollback) (= (descriptor x) wire)))))
(define-fun error () Byte
    (ite bad-size protocol (ite (and control (not (accepts changed))) tx-error ok)))
(define-fun updated () Bool (and control (= error ok)))
(define-fun next-pin () Pin
    (ite updated (ite (= token #b100) (active wire) idle) changed))
(define-fun next-witness () Id (ite updated wire witness))
(echo "session.prefix")
(check-sat)
(push 1)
(assert (not (and contiguous (valid changed) (valid next-pin)
                  (summary old expected next-witness next-pin)
                  (= updated (and control (not seen) (accepts old)))
                  (=> (and seen control) (= error tx-error))
                  (=> (distinct error ok) (and (= next-pin changed) (= witness next-witness)))
                  (=> (not control) (= (= error ok) (or (distinct token #b000) legal-packet))))))
(check-sat)
(pop 1)
(push 1)
; Mutant validates every event against the original pin.
(assert (and seen control (accepts old) (not (accepts changed))))
(check-sat)
(pop 1)
(pop 1)

; Arbitrary-length change lists enter the caller through their successful
; prefix and the first rejection, if any. Subsequent changes are ignored.
(declare-const fault Byte)
(assert (or (= fault ok) (= fault protocol) (= fault tx-error)))
(declare-const login-ack Bool)
(declare-const attention-ack Bool)
(declare-const failed Bool)
(declare-const fatal Bool)
(declare-const withhold Bool)
(declare-const peer-closed Bool)
(declare-const redirected Bool)
(declare-const interrupted-tail Bool)
(declare-const cleanup-failed Bool)
(declare-const cause Byte)
(assert (bvule cause #x11))
(declare-const request Label)
(assert (bvule request savepoint))
(declare-const action Label)
(define-fun pause () Bool (= action #b000))
(define-fun start () Bool (= action #b001))
(define-fun flush () Bool (= action #b010))
(define-fun interrupt () Bool (= action #b011))
(define-fun login () Bool (= action #b100))
(define-fun complete () Bool (= action #b101))
(define-fun drain () Bool (= action #b110))
(define-fun abort () Bool (= action #b111))
(define-fun pinned-error () Bool (and failed (= op statement) (distinct old idle)))
(assert (= expected (ite (and complete pinned-error) rollback op)))

; The three compiled handoff functions use distinct error priorities.
; A failed handoff in Reading or Opening is subsequently retired.
(define-fun login-code () Byte
    (ite (or failed fatal) server (ite (or (not login-ack) attention-ack) protocol fault)))
(define-fun postcondition () Bool
    (or (= op statement)
        (ite (or (= op begin-tx) (= op savepoint)) (committable changed) (= changed idle))))
(define-fun failed-control () Bool (or (distinct op statement) (and pinned-error (= changed idle))))
(define-fun completion-code () Byte
    (ite (or login-ack attention-ack) protocol
         (ite fatal server
              (ite (distinct fault ok) fault
                   (ite failed (ite failed-control server ok) (ite postcondition ok tx-error))))))
(define-fun can-interrupt () Bool
    (and (= source reading) (= op statement) (or (= cause #x0d) (= cause #x0e))))
; A stream interruption after EOM consumes an ordinary reply without
; sending ATTENTION. Its final cleanup checkpoint can still fail.
(assert (=> interrupted-tail (and complete can-interrupt withhold)))
; During recovery the decoder rejects LOGINACK. discard_response itself
; observes only fatal, any change failure, the attention bit and phase.
(define-fun drain-code () Byte
    (ite login-ack protocol
         (ite fatal server
              (ite (distinct fault ok) fault
                   (ite (and (not attention-ack) (= source raced)) protocol ok)))))

; Connection policy after a response. A peer close or failed cleanup
; invalidates further use even after the command itself completed.
(define-fun received () Pin (ite failed (mark changed) changed))
(define-fun withheld () Pin (ite (or (= op statement) (= op savepoint)) (mark received) received))
(define-fun on-complete () State
    (ite (or (distinct completion-code ok) peer-closed (and withhold (= op begin-tx))
             (and interrupted-tail cleanup-failed)) closed
         (settled (ite withhold withheld received))))
(define-fun on-drain () State
    (ite (or (distinct drain-code ok) cleanup-failed (and attention-ack peer-closed)) closed
         (ite attention-ack (settled (mark changed)) (at raced op changed))))
(define-fun on-start () State
    (ite (and (= source ready) (allows old request)) (at sending request old) before))
; An out-of-order wire input or transport failure aborts. A refused local
; start and a pause leave the owner unchanged. A retired owner is terminal.
(define-fun after () State
    (ite pause before
    (ite start on-start
    (ite (and flush (= source sending)) (at reading op old)
    (ite (and interrupt can-interrupt) (at cancelling op old)
    (ite (and login (= source opening) (= login-code ok)
              (not redirected) (not peer-closed) (not withhold)) (settled changed)
    (ite (and complete (= source reading)) on-complete
    (ite (and drain (draining source)) on-drain closed))))))))
(define-fun live () Bool (distinct after closed))
(define-fun final () Pin (pin after))
(define-fun in-flight () Bool (or (= source sending) (= source reading) (draining source)))

(echo "session.step")
(check-sat)
(push 1)
(assert (not (and (invariant after)
                  (=> (or abort (= source retired)) (= after closed))
                  (=> (and start (distinct source ready)) (= after before))
                  (=> (and login live) (= after (settled idle)))
                  (=> (and flush live) (= after (at reading op old))))))
(check-sat)
(pop 1)
(push 1)
; Mutant admits an otherwise forbidden second BEGIN.
(assert (and start (= source ready) (committable old) (= request begin-tx)
             (not (invariant (at sending request old)))))
(check-sat)
(pop 1)

(push 1)
(assert (and complete (= source reading)))
; Exact success conditions use the independent descriptor witness.
(define-fun proven () Bool
    (and (not login-ack) (not attention-ack) (not fatal) (= fault ok)
         (ite failed (and (= op statement) (not seen))
              (= seen (or (= op begin-tx) (= op commit-tx) (= op rollback))))))
(echo "session.completion")
(check-sat)
(push 1)
(assert (not (and (= (= completion-code ok) proven)
                  (=> (or (not proven) peer-closed) (= after closed))
                  (=> live (= (phase after) ready))
                  (=> (and live (= op begin-tx)) (= final (active witness)))
                  (=> (and live (or (= op commit-tx) (= op rollback))) (= final idle))
                  (=> (and live (or (= op statement) (= op savepoint)))
                      (= final (ite (or withhold failed) (mark old) old))))))
(check-sat)
(pop 1)
(push 1)
; Mutant reuses a connection after COMMIT with no matching ENVCHANGE.
(assert (and (= op commit-tx) (not seen) (not failed) (not fatal) (not peer-closed)
             (= fault ok) (not login-ack) (not attention-ack) (= completion-code tx-error)))
(check-sat)
(pop 1)

; Matching server rollback during a failed statement keeps Server primary.
; A malformed change overrides it with the first protocol/transaction fault.
(push 1)
(assert (and pinned-error (not login-ack) (not attention-ack) (not fatal)))
(echo "session.rollback")
(check-sat)
(push 1)
(assert (not (and (=> seen (and (= witness (descriptor old)) (= changed idle) (not live)))
                  (= completion-code (ite (distinct fault ok) fault (ite seen server ok)))
                  (=> live (= after (settled (poisoned (descriptor old))))))))
(check-sat)
(pop 1)
(push 1)
; Mutant treats a confirmed automatic rollback as a reusable idle session.
(assert (and seen (= fault ok) (not peer-closed) (= completion-code server)
             (distinct after (settled idle))))
(check-sat)
(pop 1)
(pop 1)

(push 1)
(assert (and proven (not failed) withhold (not peer-closed) (not interrupted-tail)))
(echo "session.withhold")
(check-sat)
(push 1)
(assert (not (and (= live (distinct op begin-tx))
                  (=> (or (= op statement) (= op savepoint)) (= after (settled (mark old))))
                  (=> (or (= op commit-tx) (= op rollback)) (= after (settled idle))))))
(check-sat)
(pop 1)
(push 1)
; Mutant publishes the new BEGIN pin when the result was lost.
(assert (and (= op begin-tx) (distinct changed idle) (distinct after (settled changed))))
(check-sat)
(pop 1)
(pop 1)
(pop 1)

; A clean, unrouted login is the only opening publication path.
(push 1)
(assert (and login (= source opening)))
(define-fun clean-login () Bool
    (and login-ack (not attention-ack) (not failed) (not fatal)
         (= fault ok) (not peer-closed) (not redirected) (not withhold)))
(echo "session.login")
(check-sat)
(push 1)
(assert (not (and (= live clean-login) (not seen)
                  (=> (or failed fatal) (= login-code server))
                  (=> live (= after (settled idle))))))
(check-sat)
(pop 1)
(push 1)
; Mutant publishes the origin on a routing response.
(assert (and (= login-code ok) redirected (not peer-closed) (not withhold) (not live)))
(check-sat)
(pop 1)
(pop 1)

(push 1)
(assert start)
(define-fun requested-pin () Bool
    (ite (= request statement) (or (= old idle) (committable old))
         (ite (= request begin-tx) (= old idle)
              (ite (= request rollback) (distinct old idle) (committable old)))))
(echo "session.admit")
(check-sat)
(push 1)
(assert (not (and (= (distinct before after) (and (= source ready) requested-pin))
                  (=> (distinct before after) (= after (at sending request old)))
                  (= final old))))
(check-sat)
(pop 1)
(push 1)
; Mutant treats a SAVE request like BEGIN on an idle connection.
(assert (and (= before (settled idle)) (= request savepoint)
             (allows old begin-tx) (= after before)))
(check-sat)
(pop 1)
(pop 1)

(push 1)
(assert interrupt)
(echo "session.interrupt")
(check-sat)
(push 1)
(assert (not (and (= live (and (= source reading) (= op statement)
                               (bvule #x0d cause) (bvule cause #x0e)))
                  (=> live (= after (at cancelling statement old))))))
(check-sat)
(pop 1)
(push 1)
; Mutant sends ATTENTION for an in-flight transaction-control operation.
(assert (and (= source reading) (= op commit-tx) (= cause #x0e) (not live)))
(check-sat)
(pop 1)
(pop 1)

(push 1)
(assert interrupted-tail)
(echo "session.tail")
(check-sat)
(push 1)
(assert (not (and (=> live (= after (settled (mark old))))
                  (=> cleanup-failed (= after closed))
                  (not (draining (phase after))))))
(check-sat)
(pop 1)
(push 1)
; Mutant sends a needless ATTENTION after receiving the entire message.
(assert (and live (committable old) (distinct (at cancelling op old) after)))
(check-sat)
(pop 1)
(pop 1)

(push 1)
(assert (and drain (draining source)))
(define-fun clean-recovery () Bool
    (and (not login-ack) (not fatal) (= fault ok) (not cleanup-failed)))
(echo "session.drain")
(check-sat)
(push 1)
(assert (not (and (not seen)
                  (= (= (phase after) ready) (and clean-recovery attention-ack (not peer-closed)))
                  (= (= (phase after) raced) (and clean-recovery (not attention-ack) (= source cancelling)))
                  (=> (and attention-ack live) (= after (settled (mark old))))
                  (=> (and (not attention-ack) live) (= after (at raced statement old))))))
(check-sat)
(pop 1)
(push 1)
; Mutant treats an ordinary DONE as an acknowledgement.
(assert (and (= source cancelling) (not attention-ack) clean-recovery
             (distinct after (settled (mark old)))))
(check-sat)
(pop 1)
(pop 1)

; This is the induction step for the origin of every live descriptor.
; No insertion or replacement is possible except a witnessed BEGIN.
; Release of an existing descriptor requires its exact wire match.
(define-fun change-id () Bool (distinct (descriptor old) (descriptor final)))
(define-fun end-control () Bool (or (= op commit-tx) (= op rollback)))
(push 1)
(assert live)
(echo "session.authority")
(check-sat)
(push 1)
(assert (not (and
    (=> change-id (and complete (= source reading) (not failed) seen
        (or (and (= old idle) (= op begin-tx) (= final (active witness)))
            (and end-control (= witness (descriptor old)) (= final idle)))))
    (=> (and (not change-id) (distinct old final))
        (and (committable old) (= final (poisoned (descriptor old))) (= (phase after) ready)))
    (=> (and (= old (poisoned (descriptor old))) (distinct final old))
        (and (= op rollback) (= final idle) (= witness (descriptor old)))))))
(check-sat)
(pop 1)
(push 1)
; Mutant clears the rollback-only obligation after refusing a local COMMIT.
(assert (and start (= source ready) (= request commit-tx)
             (= old (poisoned (descriptor old))) (distinct final (active (descriptor old)))))
(check-sat)
(pop 1)
(pop 1)

; Any continuing in-flight operation descends this rank whenever an
; actual progress event occurs. Pause and a refused local start can stutter.
(define-fun rank ((q Label)) Label
    (ite (= q sending) #b100 (ite (= q reading) #b011 (ite (= q cancelling) #b010
         (ite (or (= q raced) (= q opening)) #b001 #b000)))))
(push 1)
(assert (and (or in-flight (= source opening)) (not pause) (not start)))
(echo "session.progress")
(check-sat)
(push 1)
(assert (not (bvult (rank (phase after)) (rank source))))
(check-sat)
(pop 1)
(push 1)
; Mutant stays in Raced for a second ordinary completion.
(assert (and (= source raced) drain (not attention-ack) (not login-ack)
             (= fault ok) (not fatal) (not cleanup-failed)
             (not (bvult (rank raced) (rank source))) (= after closed)))
(check-sat)
(pop 1)
(pop 1)

; Conn.tx composes with the session step above. A public Tx method
; checks out a linear owner while user callbacks can borrow the same
; handle. The lock protects take and swap only. A second checkout while
; busy must observe the empty slot and leave the in-flight state intact.
; At callback return all child borrows have ended. The guard alone may
; issue a final COMMIT or ROLLBACK. A retirement still owns a Conn value.
(push 1)
(define-fun callback () Label #b000)
(define-fun visiting () Label #b001)
(define-fun committing () Label #b010)
(define-fun closing () Label #b011)
(define-fun recovering () Label #b100)
(define-fun restored () Label #b101)

; Track the captured descriptor through arbitrary callback steps. A
; successful BEGIN is the only constructor for this authority.
(define-fun same-pin ((x Pin) (d Id)) Bool (or (= x (active d)) (= x (poisoned d))))
(define-fun released ((s State)) Bool (or (= s closed) (= s (settled idle))))
(define-fun scoped ((s State) (d Id)) Bool
    (or (= s closed) (and (= (phase s) ready) (same-pin (pin s) d))))
(define-fun user-command ((cmd Label)) Bool (or (= cmd statement) (= cmd savepoint)))
(define-fun in-visitor ((s State) (d Id)) Bool
    (or (= s closed) (and (same-pin (pin s) d) (user-command (command s)))))
(define-fun controlling ((s State) (d Id) (cmd Label)) Bool
    (and (same-pin (pin s) d)
         (or (= (phase s) ready)
             (and (or (= (phase s) sending) (= (phase s) reading)) (= (command s) cmd)))))
(define-fun location ((site Label) (s State) (d Id)) Bool
    (ite (= site callback) (scoped s d)
    (ite (= site visiting) (in-visitor s d)
    (ite (= site committing) (or (= s closed) (controlling s d commit-tx))
    (ite (= site closing) (or (scoped s d) (released s))
    (ite (= site recovering) (controlling s d rollback)
         (and (= site restored) (released s))))))))
; A completed guard carries either a confirmed COMMIT or a primary
; error. Error identities are arbitrary nonzero tokens, independent of
; the descriptor. A failed implicit rollback has its own diagnostic.
(define-fun finishing ((site Label)) Bool
    (or (= site closing) (= site recovering) (= site restored)))
(define-fun authority ((site Label) (s State) (d Id)
                       (committed Bool) (primary Id) (secondary Id)) Bool
    (and (invariant s) (distinct d zero) (location site s d)
         (ite (finishing site)
              (= committed (= primary zero))
              (and (not committed) (= primary zero)))
         (=> committed (released s))
         (=> (distinct secondary zero)
             (and (= site restored) (= s closed) (distinct primary zero)))))
(define-fun placement ((site Label) (slot Bool) (borrowed Bool) (caller Bool)) Bool
    (and (= slot (or (= site callback) (= site closing)))
         (= borrowed (or (= site visiting) (= site committing) (= site recovering)))
         (= caller (= site restored))))
(define-fun unique ((slot Bool) (borrowed Bool) (caller Bool)) Bool
    (and (or slot borrowed caller) (not (or (and slot borrowed) (and slot caller) (and borrowed caller)))))

(push 1)
(assert (and (= source reading) (= op begin-tx) complete))
(define-fun begin-ok () Bool (and (= completion-code ok) (not failed) (not peer-closed) (not withhold)))
(define-fun captured () Bool
    (and (authority callback after witness false zero zero) (= final (active witness))
         (placement callback true false false) (unique true false false)))
(echo "session.capture")
(check-sat)
(push 1)
(assert (not (and (= begin-ok captured) (=> (not begin-ok) (= after closed)))))
(check-sat)
(pop 1)
(push 1)
; Publishing a late BEGIN would let a callback run without a pin.
(assert (and (= completion-code ok) (not peer-closed) withhold (not captured)))
(check-sat)
(pop 1)
(pop 1)

(declare-const site Label)
(declare-const saved Id)
(declare-const committed Bool)
(declare-const primary Id)
(declare-const secondary Id)
(declare-const slot Bool)
(declare-const borrowed Bool)
(declare-const caller Bool)
(assert (authority site before saved committed primary secondary))
(assert (placement site slot borrowed caller))
; Actions outside a session step are independent of its wire inputs.
(declare-const checkout Bool)
(declare-const done Bool)
(declare-const body-ok Bool)
(declare-const admitted Bool)
(declare-const diagnostic Id)
(assert (distinct diagnostic zero))
(define-fun available () Bool (= site callback))
(define-fun busy () Bool (= site visiting))
(define-fun guard () Bool (= site committing))
(define-fun restore () Bool (= site closing))
(define-fun cleanup () Bool (= site recovering))
(define-fun control-call () Bool (or guard cleanup))
(define-fun body-exit () Bool (and available done))
(define-fun acquire () Bool (and available (not done) checkout))
(define-fun nested () Bool (and busy checkout))
(define-fun give-back () Bool (and busy (not checkout) done))
(define-fun visitor-step () Bool (and busy (not checkout) (not done)))
(assert (=> give-back (or (= source ready) (= source retired))))
(assert (=> (and visitor-step start) (user-command request)))

; A local preflight refusal preserves a current pin. A failed admission
; after losing synchronization instead uses the abort edge. Each control
; issues at most one start and cannot interrupt, retry or swap commands.
(define-fun requested () Label (ite guard commit-tx rollback))
(define-fun denied () Bool
    (and control-call
         (or (= source retired)
             (and (= source ready) (or (not admitted) (not (allows old requested)))))))
(define-fun control-step () Bool (and control-call (not denied)))
(assert (=> control-step
    (or pause abort
        (and (= source ready) start (= request requested))
        (and (= source sending) flush)
        (and (= source reading) complete))))
(define-fun terminal-control () Bool (and control-step (or abort complete)))
(define-fun finished-control () Bool (or denied terminal-control))
(define-fun control-ok () Bool
    (and control-step complete (= completion-code ok) (not failed) (not withhold)))
(define-fun guard-end () Bool (and guard finished-control))
(define-fun cleanup-end () Bool (and cleanup finished-control))
(define-fun recovery-needed () Bool (and restore (distinct source retired) (distinct old idle)))
(define-fun cleanup-error () Bool (and cleanup-end (not control-ok)))

; The three physical transfers are take, return and consume. Reinstall
; swaps the old placeholder out of the parent after any rollback work.
(define-fun take () Bool (or acquire (and body-exit body-ok)))
(define-fun deposit () Bool (or give-back guard-end))
(define-fun reinstall () Bool (or (and restore (not recovery-needed)) cleanup-end))
(define-fun slot-out () Bool (or deposit (and slot (not take) (not restore))))
(define-fun loan-out () Bool (and (or take restore (and borrowed (not deposit))) (not reinstall)))
(define-fun caller-out () Bool (or caller reinstall))
(define-fun site-out () Label
    (ite body-exit (ite body-ok committing closing)
    (ite acquire visiting
    (ite give-back callback
    (ite guard-end closing
    (ite recovery-needed recovering
    (ite reinstall restored site)))))))
(define-fun owner-out () State
    (ite cleanup-error closed (ite (or visitor-step control-step) after before)))
(define-fun primary-out () Id
    (ite (or (and body-exit (not body-ok)) (and guard-end (not control-ok))) diagnostic primary))
(define-fun secondary-out () Id (ite cleanup-error diagnostic secondary))
(define-fun commit-out () Bool (or committed (and guard-end control-ok)))
(define-fun preserved ((s State)) Bool (authority site-out s saved commit-out primary-out secondary-out))
(echo "session.guard")
(check-sat)
(push 1)
(assert (not (and (preserved owner-out)
                  (placement site-out slot-out loan-out caller-out)
                  (unique slot-out loan-out caller-out))))
(check-sat)
(pop 1)
(push 1)
; Returning a failed rollback's still-pinned owner violates restoration.
(assert (and cleanup denied (not (preserved before))))
(check-sat)
(pop 1)

; with_pinned always puts the checked-out owner back, including visitor
; failures. A concurrent or recursive attempt cannot consume it again.
(push 1)
(assert (or acquire nested give-back))
(define-fun transfer ((next-slot Bool) (next-loan Bool)) Bool
    (and (unique next-slot next-loan caller-out) (= owner-out before)
         (=> acquire (and slot (not next-slot) next-loan))
         (=> nested (and (not slot) borrowed (not take) (not visitor-step)
                         (= site-out visiting) (not next-slot) next-loan))
         (=> give-back (and (not slot) borrowed next-slot (not next-loan)))))
(echo "session.reentry")
(check-sat)
(push 1)
(assert (not (transfer slot-out loan-out)))
(check-sat)
(pop 1)
(push 1)
; Leaving a second copy in the slot authorizes overlapping submissions.
(assert (and acquire (not (transfer true loan-out))))
(check-sat)
(pop 1)
(pop 1)

; Dispatch from the caller's operation to the session guard. The control
; byte is relevant only for operation 3. Action 4 is ROLLBACK TO.
(push 1)
(declare-const operation (_ BitVec 2))
(declare-const subcommand Label)
(define-fun management () Bool (= operation #b11))
(assert (=> management (bvule subcommand #b100)))
(define-fun dispatched () Label
    (ite (not management) statement
    (ite (= subcommand #b000) begin-tx
    (ite (= subcommand #b001) commit-tx
    (ite (= subcommand #b010) rollback savepoint)))))
(define-fun permitted () Bool
    (and (= source ready)
         (ite (= old idle) (or (not management) (= subcommand #b000))
         (ite (committable old) (or (not management) (distinct subcommand #b000))
              (and management (= subcommand #b010))))))
(define-fun routes ((cmd Label)) Bool
    (= permitted (and (= source ready) (allows old cmd))))
(echo "session.dispatch")
(check-sat)
(push 1)
(assert (not (and (routes dispatched)
    (=> (and permitted (= old (poisoned saved))) (= dispatched rollback))
    (=> (and permitted (distinct old idle)) (= (descriptor old) saved))
    (=> (and permitted (= dispatched begin-tx)) (= (descriptor old) zero)))))
(check-sat)
(pop 1)
(push 1)
; Classifying a user RPC as rollback exposes a rollback-only descriptor.
(assert (and (= operation #b01) (= old (poisoned saved)) (not (routes rollback))))
(check-sat)
(pop 1)
(pop 1)

; Only application statements and savepoints can be started by Tx.
; An accepted statement, stream event or attention exchange cannot
; change the captured ID. A lost pin forces retirement.
(push 1)
(assert visitor-step)
(define-fun same-authority ((s State)) Bool
    (and (or (= s closed) (= (descriptor (pin s)) saved))
         (=> (= old (poisoned saved)) (or (= s closed) (= s before)))
         (=> (and start (= source ready) (committable old))
             (and (= (phase s) sending) (user-command (command s))))
         (=> (and (= source ready) start (not (committable old))) (= s before))))
(echo "session.visitor")
(check-sat)
(push 1)
(assert (not (and (same-authority owner-out)
    (=> (and (= source reading) complete live (or failed withhold))
        (= final (poisoned saved)))
    (=> (and drain live attention-ack) (= final (poisoned saved))))))
(check-sat)
(pop 1)
(push 1)
; Silently resetting to autocommit after ATTENTION drops the captured ID.
(assert (and drain live attention-ack (not (same-authority (settled idle)))))
(check-sat)
(pop 1)
(pop 1)

; COMMIT and ROLLBACK must finish the same descriptor. An uncertain
; control result cannot cause a second request. A refusal before a
; control starts leaves the pin available for cleanup by the guard.
(push 1)
(assert control-call)
(define-fun exact-ack () Bool
    (and control-step complete (not failed) (not fatal) (not login-ack) (not attention-ack)
         (= fault ok) (= witness saved) (= changed idle)))
(define-fun confirmed ((reported Bool)) Bool
    (and (= reported (and exact-ack (not withhold)))
         (=> reported (and (same-pin old saved) (=> guard (committable old)) (released owner-out)))))
(echo "session.confirmation")
(check-sat)
(push 1)
(assert (not (and (confirmed control-ok)
    (=> (and control-step start)
        (and (= owner-out (at sending requested old)) (= (descriptor old) saved)))
    (=> (and guard control-step start) (committable old))
    (=> (and guard-end exact-ack withhold) (and (not commit-out) (distinct primary-out zero)))
    (=> terminal-control (released owner-out))
    (=> (and denied guard) (= owner-out before))
    (=> (and exact-ack peer-closed (not withhold)) (and control-ok (= owner-out closed))))))
(check-sat)
(pop 1)
(push 1)
; A proper TLS close after an acknowledged COMMIT cannot undo that fact.
(assert (and guard exact-ack peer-closed (not withhold)
             (not (confirmed (and control-ok live)))))
(check-sat)
(pop 1)
(pop 1)

; Callback failure bypasses COMMIT. A failed implicit COMMIT also restores
; the slot before cleanup. Only a remaining pin requires ROLLBACK.
(define-fun must-clean ((attempt Bool)) Bool
    (and (= attempt (and restore (same-pin old saved)))
         (=> attempt (and (not committed) (distinct primary zero) (allows old rollback)))))
(echo "session.unwind")
(check-sat)
(push 1)
(assert (not (and (must-clean recovery-needed)
    (=> body-exit (= site-out (ite body-ok committing closing)))
    (=> guard-end (and (= site-out closing) (= commit-out control-ok) slot-out))
    (=> (and guard terminal-control) (released owner-out))
    (=> (and restore (not recovery-needed)) (and reinstall (released before)))
    (=> recovery-needed (and (= site-out recovering) loan-out (not slot-out))))))
(check-sat)
(pop 1)
(push 1)
; A caught SQL error can leave rollback as the only remaining authority.
(assert (and restore (= old (poisoned saved)) (not (must-clean (and restore (committable old))))))
(check-sat)
(pop 1)

; Primary failure identities survive a second failure. A failed implicit
; rollback always consumes the session, even on a local refusal.
(define-fun errors ((first Id) (second Id)) Bool
    (and (=> (distinct primary zero) (= first primary))
         (=> (and body-exit (not body-ok)) (= first diagnostic))
         (=> (and guard-end (not control-ok)) (= first diagnostic))
         (=> cleanup-error (and (= second diagnostic) (= owner-out closed)))
         (=> (not cleanup-error) (= second secondary))))
(echo "session.diagnostics")
(check-sat)
(push 1)
(assert (not (errors primary-out secondary-out)))
(check-sat)
(pop 1)
(push 1)
; Replacing the triggering error with the rollback diagnostic loses it.
(assert (and cleanup-error (not (errors diagnostic secondary-out))))
(check-sat)
(pop 1)

; The callback result belongs to the caller only after the parent has
; been restored and the explicit guard commit was acknowledged on time.
(define-fun publish () Bool (and reinstall commit-out))
(define-fun result ((visible Bool)) Bool
    (and (= visible (and reinstall (= primary-out zero)))
         (=> visible (and (released owner-out) (= secondary-out zero) caller-out))
         (=> reinstall (and (not caller) (= site-out restored)))
         (=> caller (and (= site-out restored) (= owner-out before) (not reinstall) (not visible)))))
(echo "session.publication")
(check-sat)
(push 1)
(assert (not (result publish)))
(check-sat)
(pop 1)
(push 1)
; A successful rollback after an error cannot publish the callback value.
(assert (and cleanup-end control-ok (not (result reinstall))))
(check-sat)
(pop 1)

; The rank counts driver transitions after callback return. Host calls,
; callback code, and time spent in a paused request are outside the bound.
(define-fun phase-cost ((s State)) Byte
    (ite (= (phase s) reading) #x01 (ite (= (phase s) sending) #x02 #x03)))
(define-fun work ((where Label) (s State)) Byte
    (ite (= where restored) #x00
    (ite (= where recovering) (phase-cost s)
    (ite (= where closing) #x04
    (ite (= where committing) (bvadd #x04 (phase-cost s)) #x08)))))
(push 1)
(assert (or body-exit guard restore cleanup))
(define-fun blocked () Bool (and control-step pause))
(define-fun decreases ((where Label) (s State)) Bool
    (ite blocked (= (work where s) (work site before)) (bvult (work where s) (work site before))))
(echo "session.settlement")
(check-sat)
(push 1)
(assert (not (and (decreases site-out owner-out)
                  (bvule (work site before) #x08)
                  (= (= (work site-out owner-out) #x00) reinstall))))
(check-sat)
(pop 1)
(push 1)
; Re-entering COMMIT after a local refusal can loop without reducing work.
(assert (and guard denied (not (decreases committing owner-out))))
(check-sat)
(pop 1)
(pop 1)
(pop 1)
