; One response, at complete-token boundaries. The induction parameter n
; counts consumed tokens. There is no depth bound. Authentication extensions
; use a different entry point and are outside this ordinary dispatcher.
(set-logic QF_LIA)
(declare-const base Int)             ; Login, Query, Rpc
(declare-const stream Bool)
(declare-const named Bool)
(assert (<= 0 base 2))
(assert (=> stream (> base 0)))
(assert (=> named (= base 2)))

; Independent history summary. Each position is zero if absent. A fence
; is the most recent nonterminal DONE. LastIn records the most recent
; DONEINPROC. The final kind is 0 for none, 1 for DONE, 2 for DONEPROC
; and 3 for DONE_ATTN. The latter is a statement DONE on the wire.
(define-fun open-set ((end Int) (fence Int) (meta Int)) Bool
    (and (= end 0) (> meta fence)))
(define-fun rows-of ((end Int) (fence Int) (meta Int) (ord Int) (r Int)) Int
    (ite (not (open-set end fence meta)) 0
         (ite (> r meta) 3 (ite (> ord meta) 2 1))))
(define-fun phase-of ((end Int) (fence Int) (lastIn Int) (ret Int)) Int
    (ite (> end 0) 3 (ite (> ret fence) 2
         (ite (and (> fence 0) (= fence lastIn)) 1 0))))
(define-fun reply-kind ((cancel Bool)) Int (ite cancel (+ base 2) base))
(define-fun bad ((first Int) (marked Int)) Bool (or (> first 0) (> marked 0)))
(define-fun history
    ((n Int) (cancel Bool) (end Int) (fence Int) (lastIn Int) (meta Int) (ord Int)
     (r Int) (ret Int) (out Int) (login Int) (first Int) (marked Int) (severe Int)) Bool
    (and (<= 0 lastIn fence n) (<= 0 meta n) (<= 0 ord n) (<= 0 r n)
         (<= 0 ret n) (<= 0 out n) (<= 0 login n)
         (<= 0 first n) (<= 0 marked n) (<= 0 severe n)
         (<= 0 end 3) (=> (> end 0) (> n 0))
         (=> (or cancel (> meta 0) (> ret 0) (> fence 0)) (> base 0))
         (=> (> login 0) (= base 0))
         (=> (and (= base 0) (> end 0)) (= end 1))
         (=> (> severe 0) (bad first marked))
         (=> (= end 3) cancel)
         (=> (open-set end fence meta) (<= ret fence))
         (=> (> out 0) (and named (> ret fence) (> out ret)))
         (=> (and (= base 2) (<= 1 end 2) (not (bad first marked)))
             (and (= end 2) (> ret fence)))))

; Equal observations connect the concrete ReplyDecoder fields and the
; history. A diagnostic's identity is its token position, even for two
; messages with identical text. A stale status can be present without
; authorizing a clean outer RPC completion.
(define-fun matches
    ((cancel Bool) (end Int) (fence Int) (lastIn Int) (meta Int) (ord Int)
     (r Int) (ret Int) (out Int) (login Int) (first Int) (marked Int) (severe Int)
     (kind Int) (phase Int) (pending Int) (has-status Bool) (has-outputs Bool)
     (login-ack Bool) (attention Bool) (server Int) (failed Bool) (fatal Bool)) Bool
    (and (= kind (reply-kind cancel)) (= phase (phase-of end fence lastIn ret))
         (= pending (rows-of end fence meta ord r)) (= has-status (> ret 0))
         (= has-outputs (> out 0)) (= login-ack (> login 0))
         (= attention (= end 3)) (= server first)
         (= failed (bad first marked)) (= fatal (> severe 0))))

(declare-const cancel Bool)
(assert (=> cancel (> base 0)))
(echo "reply.initial")
(check-sat)
(push 1)
(assert (not (and (history 0 cancel 0 0 0 0 0 0 0 0 0 0 0 0)
     (matches cancel 0 0 0 0 0 0 0 0 0 0 0 0
              (ite cancel (+ 2 base) base) 0 0 false false false false 0 false false))))
(check-sat)
(pop 1)

(declare-const n Int)
(declare-const end Int)
(declare-const fence Int)
(declare-const lastIn Int)
(declare-const meta Int)
(declare-const ord Int)
(declare-const r Int)
(declare-const ret Int)
(declare-const out Int)
(declare-const login Int)
(declare-const first Int)
(declare-const marked Int)
(declare-const severe Int)
(declare-const kind Int)
(declare-const phase Int)
(declare-const pending Int)
(declare-const has-status Bool)
(declare-const has-outputs Bool)
(declare-const login-ack Bool)
(declare-const attention Bool)
(declare-const server Int)
(declare-const failed Bool)
(declare-const fatal Bool)
(assert (history n cancel end fence lastIn meta ord r ret out login first marked severe))
(assert (matches cancel end fence lastIn meta ord r ret out login first marked severe
                 kind phase pending has-status has-outputs login-ack attention server failed fatal))

(declare-const expected-count Int)
(declare-const received Int)
(assert (<= 0 received expected-count 2100))
(assert (= (> received 0) has-outputs))
(assert (=> (not named) (= expected-count 0)))

; One transition is a byte tag, a pending fragment, interruption or EOM.
; Payload verdicts include format and quota errors, at their checked point
; after dispatch and placement. These compose with the separate ledger.
(declare-const a Int)
(declare-const flags Int)
(declare-const severity Int)
(declare-const payload Int)          ; 0 ok, 1 Protocol, 2 Unsupported, 3 Limit
(assert (<= 0 a 258))
(assert (=> (<= 256 a 257) stream))
(assert (<= 0 flags 65535))
(assert (<= 0 severity 255))
(assert (<= 0 payload 3))
(define-fun token () Bool (< a 256))
(define-fun wait () Bool (= a 256))
(define-fun interrupt () Bool (= a 257))
(define-fun eom () Bool (= a 258))
(define-fun columns () Bool (= a 129))
(define-fun row () Bool (or (= a 209) (= a 210)))
(define-fun status () Bool (= a 121))
(define-fun ordered () Bool (= a 169))
(define-fun error () Bool (= a 170))
(define-fun info () Bool (= a 171))
(define-fun output () Bool (= a 172))
(define-fun logged () Bool (= a 173))
(define-fun change () Bool (= a 227))
(define-fun done () Bool (<= 253 a 255))
(define-fun statement () Bool (= a 253))
(define-fun procedure () Bool (= a 254))
(define-fun in-procedure () Bool (= a 255))
(define-fun bit ((place Int)) Bool (= (mod (div flags place) 2) 1))
(define-fun more () Bool (bit 1))
(define-fun count () Bool (bit 16))
(define-fun ack () Bool (bit 32))
(define-fun srv () Bool (bit 256))
(define-fun fault () Bool (or (bit 2) srv))
(define-fun allowed () Bool
    (and (< (mod flags 16) 8) (< (mod flags 256) 64) (< flags 512)))
(define-fun declared () Bool
    (= flags (+ (ite more 1 0) (ite (bit 2) 2 0) (ite (bit 4) 4 0)
                (ite count 16 0) (ite ack 32 0) (ite srv 256 0))))
(define-fun accepted-mark () Bool (or failed fault))
(define-fun rpc () Bool (or (= kind 2) (= kind 4)))
(define-fun simple () Bool (and statement (not more) (not count)))

; Branch structure of validate_done with the caller's separate boundary
; and post-token nested-output guard. Failure waives the status requirement.
(define-fun done-with ((returned Bool)) Bool
    (and allowed (or (not (= kind 0)) simple)
         (ite ack (and (>= kind 3) simple)
              (and (=> in-procedure more)
                   (=> (and rpc (not more) (not accepted-mark)) returned)
                   (=> (= phase 2) procedure)
                   (=> (and (= phase 1) statement) (or (= kind 1) (= kind 3)))))
         (not (and has-outputs more))))
(define-fun known () Bool
    (or columns row status ordered error info logged change done (and named output)))
(define-fun placed () Bool
    (and (=> (or columns status) (and (> kind 0) (not (= phase 2)) (= pending 0)))
         (=> row (> pending 0)) (=> ordered (= pending 1))
         (=> logged (and (= kind 0) (not login-ack)))
         (=> output (= phase 2))
         (=> done (done-with (= phase 2)))))
(define-fun local () Int
    (ite (= phase 3) 1 (ite (not known) 2 (ite (not placed) 1
        (ite (> payload 0) payload
             (ite (or (and error (> severity 25)) (and info (> severity 10))) 1 0))))))

; A status is fresh only to the right of the last nonterminal completion.
; After DONEINPROC an RPC still requires procedure completion. A SQL batch
; may resume with DONE after trigger work. Reserved flags cannot be generated.
(define-fun fresh () Bool (> ret fence))
(define-fun opened () Bool (open-set end fence meta))
(define-fun can-end () Bool
    (or (not (= base 2)) (bad first marked) fault (and procedure fresh)))
(define-fun permitted-done () Bool
    (and declared
         (ite ack (and cancel (= a 253) (not (or more count)))
              (and (=> (= base 0) (and (= a 253) (not (or more count))))
                   (ite more (= out 0) (and (not (= a 255)) can-end))
                   (or (= a 254) (and (not fresh)
                       (or (= a 255) (= base 1) (= lastIn 0) (< lastIn fence))))))))
(define-fun in-language () Bool
    (or (= a 121) (= a 129) (<= 169 a 171) (and named (= a 172))
        (= a 173) (<= 209 a 210) (= a 227) (<= 253 a 255)))
(define-fun next-token () Bool
    (or (and (or columns status) (> base 0) (not (or fresh opened)))
        (and row opened) (and ordered opened (<= ord meta) (<= r meta))
        (and logged (= base 0) (= login 0)) (and named output fresh)
        (and done permitted-done) error info change))
(define-fun expected () Int
    (ite (> end 0) 1 (ite (not in-language) 2 (ite (not next-token) 1
        (ite (and (= payload 0) (or (and (= a 170) (>= severity 26))
                                    (and (= a 171) (>= severity 11)))) 1 payload)))))

(echo "reply.flags")
(check-sat)
(push 1)
(assert (distinct declared allowed))
(check-sat)
(pop 1)
(push 1)
; An extra bit between COUNT and SRVERROR must not be admitted.
(define-fun extra-bit () Bool
    (and (< (mod flags 16) 8) (< (mod flags 256) 128) (< flags 512)))
(assert (and (= flags 64) extra-bit (not declared)))
(check-sat)
(pop 1)

(push 1)
(assert token)
(echo "reply.placement")
(check-sat)
(push 1)
; A well-formed ordinary DONE after DONEINPROC can resume a SQL batch
; exactly when the original request is a batch, also during cancellation.
(define-fun resume () Bool
    (and (= phase 1) statement allowed (not ack) (= payload 0)))
(assert (or (distinct local expected)
            (and resume (distinct (= local 0) (= base 1)))))
(check-sat)
(pop 1)
(push 1)
; A stale status would let a clean outer RPC end without its own status.
(assert (and rpc procedure (= flags 0) (= payload 0) (= end 0)
             (not failed) has-status (= phase 0) (= out 0)
             (> fence ret) (= local 1) (done-with has-status)))
(check-sat)
(pop 1)
(pop 1)

; returns.slot, prefix, publication and total justify this component premise.
; A successfully resolved return token always occupies a vacant declaration.
; A rejected header or value may have any of the three error classes.
(assert (=> (and output named (= phase 2) (= payload 0)) (< received expected-count)))

; A rejected step enters a separate terminal state below. Decoder fields
; inside a failed parse are not available at the API boundary.
(define-fun consume () Bool (and token (= local 0)))
(define-fun advance () Bool (or consume interrupt wait))
(define-fun index () Int (+ n 1))
(define-fun n2 () Int (ite consume index n))
(define-fun hit ((p Int) (test Bool)) Int (ite (and consume test) index p))
(define-fun cancel2 () Bool (or cancel interrupt))
(define-fun end2 () Int
    (ite (and consume done (not more)) (ite ack 3 (ite procedure 2 1)) end))
(define-fun fence2 () Int (hit fence (and done more)))
(define-fun lastIn2 () Int (hit lastIn in-procedure))
(define-fun meta2 () Int (hit meta columns))
(define-fun ord2 () Int (hit ord ordered))
(define-fun r2 () Int (hit r row))
(define-fun ret2 () Int (hit ret status))
(define-fun out2 () Int (hit out output))
(define-fun login2 () Int (hit login logged))
(define-fun first2 () Int (hit first (and error (= first 0))))
(define-fun marked2 () Int (hit marked (and done fault)))
(define-fun severe2 () Int (hit severe (or (and error (>= severity 20)) (and done srv))))

; Concrete projection of decoder, completion, rows, procedure and stream.
(define-fun kind2 () Int (ite interrupt (ite rpc 4 3) kind))
(define-fun phase2 () Int
    (ite status 2 (ite done (ite (not more) 3 (ite in-procedure 1 0)) phase)))
(define-fun pending2 () Int
    (ite columns 1 (ite ordered 2 (ite row 3 (ite done 0 pending)))))
(define-fun has-status2 () Bool (or has-status status))
(define-fun has-outputs2 () Bool (or has-outputs output))
(define-fun received2 () Int (ite (and consume output) (+ received 1) received))
(define-fun login-ack2 () Bool (or login-ack logged))
(define-fun attention2 () Bool (or attention (and done ack)))
(define-fun failed2 () Bool (or failed error (and done fault)))
(define-fun fatal2 () Bool (or fatal (and error (> severity 19)) (and done srv)))
(define-fun server2 () Int (ite (and error (= server 0)) index server))

(push 1)
(assert advance)
(echo "reply.step")
(check-sat)
(push 1)
(assert (not (history n2 cancel2 end2 fence2 lastIn2 meta2 ord2 r2 ret2 out2
                      login2 first2 marked2 severe2)))
(check-sat)
(pop 1)
(push 1)
; Resetting cancellation on receipt of DONE_ATTN detaches its provenance.
(assert (and consume done ack
             (not (history n2 false end2 fence2 lastIn2 meta2 ord2 r2 ret2 out2
                           login2 first2 marked2 severe2))))
(check-sat)
(pop 1)
(pop 1)

(push 1)
(assert advance)
(echo "reply.simulation")
(check-sat)
(push 1)
(assert (not (matches cancel2 end2 fence2 lastIn2 meta2 ord2 r2 ret2 out2
                      login2 first2 marked2 severe2
                      kind2 phase2 pending2 has-status2 has-outputs2 login-ack2
                      attention2 server2 failed2 fatal2)))
(check-sat)
(pop 1)
(push 1)
; Losing InProcedure in an RPC would admit a following DONE with MORE.
(assert (and rpc in-procedure (distinct 0 (phase-of end2 fence2 lastIn2 ret2))))
(check-sat)
(pop 1)
(pop 1)

; Output slots remain tied to the final, current RPC return section. They
; may survive a terminal ERROR or DONE_ATTN but cannot cross a MORE fence.
(push 1)
(assert advance)
(echo "reply.outputs")
(check-sat)
(push 1)
(assert (or (not (<= 0 received2 expected-count))
            (distinct (> received2 0) has-outputs2)
            (and (> received2 0) (or (not named) (<= ret2 fence2)
                (< phase2 2) (<= out2 ret2)))
            (and output (or (not (= phase 2)) (not fresh)))
            (and (> received 0) done more)
            (and (not output) (distinct received received2))))
(check-sat)
(pop 1)
(push 1)
; Counting a single occupied slot twice can exceed a real declaration.
(assert (and output (= received 0) (= expected-count 1)
             (> (+ received 2) expected-count) (= received2 expected-count)))
(check-sat)
(pop 1)
(pop 1)

; Diagnostic identities survive arbitrarily many further tokens, even
; after failure. ERROR has an identity. A failure from DONE alone has none.
(push 1)
(assert advance)
(echo "reply.diagnostics")
(check-sat)
(push 1)
(assert (or (and (> first 0) (distinct server2 first))
            (and error (or (not failed2) (= server2 0)))
            (and failed (not failed2))
            (and fatal (not fatal2))
            (and fatal2 (not failed2))
            (and info (or (distinct failed failed2) (distinct server server2)))
            (and done (distinct server server2))
            (and (= first 0) (not error) (not (= server2 0)))))
(check-sat)
(pop 1)
(push 1)
; Replacing the first ERROR by the later, more severe one.
(assert (and error (>= severity 20) (> first 0) (not fatal) (distinct index server2)))
(check-sat)
(pop 1)
(pop 1)

; Events are provisional. A successful streamed close can produce EndSet
; even for an empty projection. The new DONE error bits take effect first.
(define-fun eligible () Bool (and stream (not failed2) (< kind2 3)))
(define-fun event () Int
    (ite (not eligible) 0
         (ite columns 1 (ite row 2 (ite (and done (> pending 0)) 3 0)))))
(define-fun visible () Bool
    (and stream (not cancel2) (not (bad first2 marked2))))
(define-fun observed () Int
    (ite (not visible) 0
         (ite (> meta2 meta) 1 (ite (> r2 r) 2
             (ite (and opened (not (open-set end2 fence2 meta2))) 3 0)))))
(push 1)
(assert advance)
(echo "reply.events")
(check-sat)
(push 1)
(assert (or (distinct event observed)
            (and (or cancel interrupt failed wait) (> event 0))
            (and (= event 2) (or (= meta 0) (not opened)))
            (and (= event 3) (= meta 0))))
(check-sat)
(pop 1)
(push 1)
; Publishing EndSet under the failure state before DONE_ERROR.
(define-fun publish-early () Bool (and stream (not failed) (< kind 3) done (> pending 0)))
(assert (and stream (not failed) (not cancel) opened done fault publish-early (= event 0)))
(check-sat)
(pop 1)
(pop 1)

; Terminal checks operate on a drained token boundary. Trailing incomplete
; input and an undrained stream event are separate refusals at EOM.
(declare-const partial Bool)
(declare-const unvisited Bool)
(assert (=> unvisited stream))
(define-fun clean () Bool (and (not failed) (not attention)))
(define-fun complete () Bool
    (and (= phase 3) (not partial) (not unvisited)
         (or (not (= kind 0)) failed login-ack)
         (or (not named) (not clean) (= received expected-count))))
(define-fun whole () Bool
    (and (> end 0) (not (or partial unvisited))
         (=> (not (bad first marked))
             (and (=> (= base 0) (> login 0))
                  (=> (and (= base 2) (not (= end 3)))
                      (and (= end 2) fresh (= received expected-count)))))))
(define-fun release () Bool (and complete (not failed) (< kind 3)))
(define-fun status-id () Int (ite (and release has-status) ret 0))
(define-fun output-size () Int (ite release received 0))
(push 1)
(assert eom)
(echo "reply.terminal")
(check-sat)
(push 1)
(assert (or (distinct complete whole)
            (distinct release (and whole (not (bad first marked)) (not cancel)))
            (and release (= base 2) (or (<= status-id fence) (distinct output-size expected-count)))
            (and release (= base 0) (not login-ack))
            (and (or failed cancel partial unvisited) (or (> status-id 0) (> output-size 0)))))
(check-sat)
(pop 1)
(push 1)
; Waiving missing outputs on any cancellation would accept a malformed
; raced completion rather than only a direct interrupt or server failure.
(define-fun waive-all-cancel () Bool
    (and (= phase 3) (not partial) (not unvisited) (or cancel (= received expected-count))))
(assert (and cancel named clean (= end 2) (> expected-count received)
             waive-all-cancel (not complete)))
(check-sat)
(pop 1)
(pop 1)

; Error tags are sticky. A malformed ERROR is not a validated diagnostic.
; Failed parses can mutate other private fields, none observable thereafter.
(declare-const previous Int)
(assert (<= 0 previous 3))
(define-fun cause () Int
    (ite (> previous 0) previous
         (ite token local (ite (and eom (not complete)) 1 0))))
(define-fun diagnostic () Int
    (ite (and (= previous 0) consume) server2 server))
(define-fun deliver () Bool
    (and (= previous 0) (or (and advance (> event 0)) (and eom release))))
(push 1)
(assert (> cause 0))
(echo "reply.rejection")
(check-sat)
(push 1)
(assert (or deliver (distinct diagnostic first)
            (and (> previous 0) (distinct cause previous))
            (and (= previous 0) token (distinct cause expected))
            (and (= previous 0) (> end 0) token (distinct cause 1))
            (and (= previous 0) eom (or whole (distinct cause 1)))))
(check-sat)
(pop 1)
(push 1)
; Letting a malformed second ERROR replace the first would report index.
(assert (and (= previous 0) (> first 0) error (= payload 1) (= end 0)
             (distinct diagnostic index)))
(check-sat)
(pop 1)
(pop 1)

; Interrupt preserves all previously established grammar facts and selects
; the same RPC or batch rules. A pending fragment cannot act as a token.
(push 1)
(assert (or interrupt wait))
(echo "reply.stutter")
(check-sat)
(push 1)
(assert (or (distinct n n2) (distinct phase phase2) (distinct pending pending2)
            (distinct server server2) (distinct failed failed2) (distinct fatal fatal2)
            (distinct has-status has-status2) (distinct has-outputs has-outputs2)
            (distinct login-ack login-ack2) (distinct attention attention2)
            (and wait (distinct kind kind2))
            (and interrupt (or (distinct kind2 (+ base 2)) eligible))))
(check-sat)
(pop 1)
(push 1)
; Erasing the RPC obligation when interrupted would select Cancel.
(assert (and interrupt (= base 2) (distinct kind2 3)))
(check-sat)
(pop 1)
(pop 1)

; Ordered SQLBatch projection. The caller chooses next_batch from the
; first pull through None. Feed the same accepted token and placement
; verdicts as above. An interrupt is a separate transition, including
; when requested by a callback. A callback which fails has no successor.
(push 1)
(assert (and stream (= base 1)))
(declare-const watch Int)
(assert (> watch 0))

; A token's position identifies it even when its bytes repeat. Wanted is
; the public category at one arbitrary history position, zero for internal
; tokens and future positions. Saved records what reached the callback.
; A negative cutoff means delivery remains open. On Drain the last
; delivered position is the cutoff. Interruption can also close delivery
; between events, including before the first one.
(define-fun projection
    ((depth Int) (cancelled Bool) (drained Bool) (cut Int) (events Int)
     (last-event Int) (first-error Int) (wanted Int) (saved Int)) Bool
    (and (<= 0 events last-event depth)
         (= (= events 0) (= last-event 0))
         (<= (- 1) cut depth)
         (= (>= cut 0) (or cancelled drained))
         (=> (>= cut 0) (<= last-event cut))
         (=> drained (and (> events 0) (= cut last-event)))
         (<= 0 wanted 6)
         (=> (> watch depth) (= wanted 0))
         (=> (= first-error watch) (= wanted 5))
         (= saved (ite (or (< cut 0) (<= watch cut)) wanted 0))
         (=> (> saved 0) (<= watch last-event))
         (=> (= last-event watch) (> saved 0))))

(echo "reply.batch_start")
(check-sat)
(push 1)
(assert (not (projection 0 false false (- 1) 0 0 0 0 0)))
(check-sat)
(pop 1)

(declare-const drained Bool)
(declare-const cut Int)
(declare-const events Int)
(declare-const last-event Int)
(declare-const wanted Int)
(declare-const saved Int)
(assert (projection n cancel drained cut events last-event first wanted saved))

; next_batch first checks sticky errors and mode. advance_batch invokes
; batch_event exactly at the consumed boundary. The typed fallback for
; discard and cancel checks the rest of the response without delivery.
(define-fun selecting () Bool
    (and (= previous 0) consume (= kind 1) (not drained)))
(define-fun batch-event () Int
    (ite (not selecting) 0
         (ite columns 1 (ite row 2 (ite done 3 (ite info 4
              (ite error 5 (ite status 6 0))))))))
(define-fun sent () Bool (> batch-event 0))

; Compare with history changes independent of diagnostic suppression.
; Closing a set belongs to DONE, including an empty set or failed DONE.
(define-fun historical () Int
    (ite (> meta2 meta) 1 (ite (> r2 r) 2
         (ite (or (> fence2 fence) (> end2 end)) 3
              (ite (and consume (= a 171)) 4 (ite (and consume (= a 170)) 5
                   (ite (> ret2 ret) 6 0)))))))
(define-fun delivery-open () Bool (and (= previous 0) (< cut 0)))
(echo "reply.batch_events")
(check-sat)
(push 1)
(assert (or (distinct batch-event (ite delivery-open historical 0))
            (distinct sent (and delivery-open consume (not ordered) (not change)))
            (and sent (or (> cause 0) (not (= n2 index))))
            (and (= batch-event 2) (not opened))
            (and (= batch-event 5) (not failed2))))
(check-sat)
(pop 1)
(push 1)
; Reusing typed suppression would lose a row after the first ERROR.
(assert (and (= n 2) (= first 1) (= meta 2) (= events 2) (= r 0)
             row (= event 0) (= batch-event 2)))
(check-sat)
(pop 1)

(declare-const ask-drain Bool)
(assert (=> ask-drain sent))
(define-fun drained2 () Bool (or drained ask-drain))
(define-fun cut2 () Int
    (ite (and (< cut 0) (or ask-drain interrupt)) n2 cut))
(define-fun events2 () Int (ite sent (+ events 1) events))
(define-fun last-event2 () Int (ite sent index last-event))
(define-fun wanted2 () Int (ite (and consume (= watch index)) historical wanted))
(define-fun saved2 () Int (ite (and sent (= watch n2)) batch-event saved))

(push 1)
(assert (and (= previous 0) advance))
(echo "reply.batch_step")
(check-sat)
(push 1)
(assert (or (not (projection n2 cancel2 drained2 cut2 events2 last-event2 first2 wanted2 saved2))
            (and sent (or (<= last-event2 last-event) (distinct events2 (+ events 1))))
            (and (<= watch n) (distinct saved2 saved))
            (and (= batch-event 5) (> first 0) (or (distinct diagnostic first) (<= n2 first)))))
(check-sat)
(pop 1)
(push 1)
; Treating an ERROR event as the first retained error would give the
; wrong source position for a later ERROR with its own fields.
(assert (and (= n 1) (= first 1) (= events 1) (= batch-event 5) (= watch n2) (= saved2 5)
             (distinct diagnostic n2)))
(check-sat)
(pop 1)
(pop 1)

; Row count -1 is the option's absent case. A procedure summary may
; have an explicit count, including zero, without recording a statement.
(declare-const affected Int)
(assert (<= 0 affected 18446744073709551615))
(define-fun raw-count () Int (ite count affected (- 1)))
(define-fun recorded () Bool (and count (not procedure)))
(define-fun closes () Bool (> pending 0))
(push 1)
(assert (= batch-event 3))
(echo "reply.batch_done")
(check-sat)
(push 1)
(assert (or (distinct closes (and opened (not (open-set end2 fence2 meta2))))
            (distinct more (= fence2 index))
            (distinct (>= raw-count 0) (= 1 (mod (div flags 16) 2)))
            (and (>= raw-count 0) (distinct raw-count affected))
            (distinct recorded (and (>= raw-count 0) (or (= a 253) (= a 255))))
            (and fault (or (not failed2) (> event 0)))))
(check-sat)
(pop 1)
(push 1)
; Using the aggregate's contribution as the public count drops this zero.
(assert (and (= n 1) (= ret 1) (= events 1) (= flags 16)
             procedure (= raw-count 0) (not recorded)))
(check-sat)
(pop 1)
(pop 1)

(echo "reply.batch_stop")
(check-sat)
(push 1)
(assert (or (and (or drained cancel interrupt wait (> cause 0))
                 (or sent (distinct last-event2 last-event) (distinct saved2 saved)))
            (and (>= cut 0) (distinct cut2 cut))
            (and ask-drain (or (not sent) (distinct cut2 last-event2)))
            (and (> previous 0) (distinct diagnostic first))
            (and (= previous 0) advance (distinct diagnostic first2))))
(check-sat)
(pop 1)
(push 1)
; Stopping validation on Drain would miss the first late ERROR.
(assert (and (= n 1) (= events 1) (= watch 1) (= saved 4)
             drained (not cancel) (= previous 0) consume error (= first 0)
             (not sent) (= diagnostic index)))
(check-sat)
(pop 1)

; Terminal publication at the client after EOM. No clean-looking final
; DONE can revoke an earlier failure. Deliveries are still provisional.
(push 1)
(assert eom)
(echo "reply.batch_terminal")
(check-sat)
(push 1)
(assert (or sent (distinct diagnostic first)
            (distinct (and (= cause 0) release)
                      (and (= previous 0) whole (not cancel) (= first 0) (= marked 0)))
            (and (or cancel failed) release)))
(check-sat)
(pop 1)
(push 1)
; Accepting a successful parse as successful execution loses a retained
; first ERROR even if a later statement produced a result.
(assert (and (= cause 0) (not cancel) (= first 1) (= meta 2) (= r 3)
             (= n 4) (= end 1) (= marked 0) (= events 3) (= last-event 3)
             drained (= saved 2) (= watch 3) (not release)))
(check-sat)
(pop 1)
(pop 1)
(pop 1)
