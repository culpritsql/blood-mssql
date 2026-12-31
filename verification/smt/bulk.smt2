; Independent induction for tds.BulkPackets and mssql.charge_row.
; All quantities are mathematical integers. Each step proves the actual
; bounds needed before narrowing or subtracting in Blood.
(set-logic QF_LIA)
(define-fun limit () Int 1073741824)
(define-fun maxrows () Int 10000000)
(define-fun maxcells () Int 100000000)
(declare-const packet Int)
(assert (<= 512 packet 32767))
(define-fun cap () Int (- packet 8))
(define-fun number ((index Int)) Int (mod (+ index 1) 256))

; The unflushed suffix may fill an entire packet. It must remain available
; for EOM if the producer ends without another byte. 'issued' counts only
; payload, excluding the packet headers.
(define-fun valid ((accepted Int) (issued Int) (held Int)) Bool
    (and (<= 0 issued accepted limit) (<= 0 held cap)
         (= accepted (+ issued held))))
(echo "bulk.initial")
(check-sat)
(push 1)
(assert (not (and (valid 0 0 0) (= (number 0) 1) (<= 504 cap 32759))))
(check-sat)
(pop 1)

(declare-const accepted Int)
(declare-const issued Int)
(declare-const held Int)
(declare-const rest Int)
(assert (valid accepted issued held))
(assert (<= 0 rest (- limit accepted)))
(define-fun room () Int (- cap held))
(define-fun n () Int (ite (< room rest) room rest))
(define-fun send () Bool (< n rest))
(define-fun held2 () Int (ite send 0 (+ held n)))
(define-fun issued2 () Int (ite send (+ issued cap) issued))
(define-fun accepted2 () Int (+ accepted n))
(define-fun rest2 () Int (- rest n))

(echo "bulk.prefix")
(check-sat)
(push 1)
(assert (not (and (<= 0 n rest) (<= 0 room cap) (<= 0 rest2 rest)
                  (= (+ accepted2 rest2) (+ accepted rest))
                  (valid accepted2 issued2 held2)
                  (=> send (and (= (+ held n 8) packet) (> rest2 0)))
                  (=> (not send) (and (= issued issued2) (= rest2 0))))))
(check-sat)
(pop 1)
; Losing the already buffered prefix during a flush.
(push 1)
(assert (and send (not (valid accepted2 (+ issued n) held2))))
(check-sat)
(pop 1)

; Each call consumes a nonempty prefix or flushes a held full packet.
; A zero-consumption flush strictly decreases the low bit of the rank.
(define-fun rank ((remaining Int) (occupied Int)) Int
    (+ (* 2 remaining) (ite (= occupied cap) 1 0)))
(push 1)
(assert (> rest 0))
(echo "bulk.progress")
(check-sat)
(push 1)
(assert (not (and (<= 0 (rank rest2 held2)) (< (rank rest2 held2) (rank rest held))
                  (=> (= n 0) (and send (= held cap) (= held2 0))))))
(check-sat)
(pop 1)
; Retaining the full buffer after returning it permits a stutter.
(push 1)
(assert (and send (= (rank rest2 held) (rank rest held))))
(check-sat)
(pop 1)
(pop 1)

(declare-const index Int)
(assert (<= 0 index limit))
(define-fun advance ((id Int)) Int (mod (+ id 1) 256))
(echo "bulk.sequence")
(check-sat)
(push 1)
(assert (not (and (<= 0 (number index) 255)
                  (= (advance (number index)) (number (+ index 1)))
                  (= (number (+ index 256)) (number index)))))
(check-sat)
(pop 1)
(push 1)
(assert (not (= (mod (+ (number index) 1) 255) (number (+ index 1)))))
(check-sat)
(pop 1)

(push 1)
(assert (> accepted 0))
(assert (= rest 0))
(echo "bulk.terminal")
(check-sat)
(push 1)
(assert (not (and (not send) (= n 0) (= held2 held)
                  (<= 8 (+ 8 held) packet 65535)
                  (= (- (+ issued 8 held) 8) accepted))))
(check-sat)
(pop 1)
; Flushing with <= at a tie loses the final full packet.
(push 1)
(assert (and (<= room rest) (not send)))
(check-sat)
(pop 1)
(pop 1)

; 'index' is the number of immediately issued nonfinal packets. A pending
; buffer still contains a borrowed packet. Its logical unissued suffix is
; empty. Advance is permitted only after the borrow ends.
(declare-const pending Bool)
(declare-const stored Int)
(declare-const id Int)
(define-fun represents ((k Int) (busy Bool) (used Int) (pid Int) (suffix Int)) Bool
    (and (>= k 0) (<= 0 suffix cap)
         (ite busy
              (and (> k 0) (= suffix 0) (= used packet) (= pid (number (- k 1))))
              (and (= used (+ 8 suffix)) (= pid (number k))))))
(assert (represents index pending stored id held))
(assert (<= index issued))
(define-fun available-from () Int (ite pending 8 stored))
(define-fun next-id () Int (ite pending (advance id) id))
(echo "bulk.reuse")
(check-sat)
(push 1)
(assert (not (and (represents 0 false 8 1 0)
                  (represents index false available-from next-id held)
                  (<= 8 available-from stored packet)
                  (<= 0 next-id 255)
                  (= (- packet available-from) room))))
(check-sat)
(pop 1)
; Reapplying the last full packet's number would duplicate it on the wire.
(push 1)
(assert (not (represents index false available-from id held)))
(check-sat)
(pop 1)

(define-fun new-end () Int (+ available-from n))
(define-fun next-index () Int (ite send (+ index 1) index))
(echo "bulk.append")
(check-sat)
(push 1)
(assert (not (and (represents next-index send new-end next-id held2)
                  (<= 8 new-end packet)
                  (<= 0 next-index issued2 accepted2 limit)
                  (=> send (and (= new-end packet) (< n rest)))
                  (=> (= n rest) (and (not send) (= new-end (+ 8 held2)))))))
(check-sat)
(pop 1)
; Clearing the issued flag immediately would treat old bytes as unsent.
(push 1)
(assert (not (represents next-index false new-end next-id held2)))
(check-sat)
(pop 1)

; Payload offsets exposed by either a full packet or its sealed final
; prefix must belong to exactly one of the held or freshly copied ranges.
(declare-const position Int)
(define-fun visible () Bool (and (<= 8 position) (< position new-end)))
(define-fun retained () Bool (and (not pending) (<= 8 position) (< position stored)))
(define-fun copied () Bool (and (<= available-from position) (< (- position available-from) n)))
(echo "bulk.exposure")
(check-sat)
(push 1)
(assert (not (and (= visible (or retained copied)) (not (and retained copied))
                  (=> copied (< (- position available-from) rest))
                  (=> pending (not retained))
                  (=> (and pending (= rest 0)) (and (= new-end 8) (not visible))))))
(check-sat)
(pop 1)
; Publishing allocation capacity exposes a stale byte after a rollover.
(push 1)
(assert (and pending (< 0 rest cap) (<= 8 position) (< position packet) (not visible)))
(check-sat)
(pop 1)

; Reserve the final DONE before charging the first row. Simultaneous quotas
; independently bound work even on all-NULL tables.
(declare-const rows Int)
(declare-const cells Int)
(declare-const width Int)
(declare-const bytes Int)
(assert (<= 0 rows maxrows))
(assert (<= 0 cells maxcells))
(assert (<= 1 width 1024))
(assert (<= 1 bytes 16777216))
(define-fun allowed () Bool
    (and (< rows maxrows) (<= width (- maxcells cells)) (<= bytes (- limit accepted))))
(define-fun charged () Bool
    (and (<= (+ rows 1) maxrows) (<= (+ cells width) maxcells) (<= (+ accepted bytes) limit)))
(echo "bulk.charge")
(check-sat)
(push 1)
(assert (not (= allowed charged)))
(check-sat)
(pop 1)
; Replacing the cell guard with a row guard admits an excessive width.
(push 1)
(assert (and (< rows maxrows) (<= bytes (- limit accepted)) (not charged)))
(check-sat)
(pop 1)

; A reusable row starts empty. Grow from the prior addressable length
; only on demand. This counts requested byte storage, excluding allocator
; rounding, the fixed plan vector and temporary storage inside codecs.
(define-fun row-limit () Int 16777216)
(define-fun row-capacity ((old Int) (need Int)) Int
    (let ((doubled (* 2 old)))
        (ite (<= need old) old
            (ite (<= doubled need) need
                (ite (< doubled row-limit) doubled row-limit)))))
(define-fun storage-bound ((size Int) (total Int)) Bool
    (and (<= 0 size row-limit) (<= size total)
         (ite (= size 0) (= total 0)
             (< total (ite (= size row-limit) (* 3 size) (* 2 size))))))

(declare-const previous Int)
(declare-const requested Int)
(assert (storage-bound previous requested))
(define-fun next-size () Int (row-capacity previous bytes))
(define-fun next-total () Int (+ requested (ite (> bytes previous) next-size 0)))

(echo "bulk.growth")
(check-sat)
(push 1)
(assert (not (and
    (storage-bound 0 0)
    (= (row-capacity 0 bytes) bytes)
    (<= bytes next-size row-limit)
    (= (= next-size previous) (<= bytes previous))
    (=> (< previous bytes) (< (* 2 previous) 33554432))
    (storage-bound next-size next-total)
    (< next-total (* 3 row-limit)))))
(check-sat)
(pop 1)
; Three legal short binary rows require 3, 4 and 7 bytes. Replacing
; capacity by the exact third demand loses the geometric sum bound.
(push 1)
(assert (= previous (row-capacity (row-capacity 0 3) 4)))
(assert (= requested (+ 3 previous)))
(assert (= bytes 7))
(assert (not (storage-bound bytes (+ requested bytes))))
(check-sat)
(pop 1)

; The producer owner is checked against mssql.write_bulk_rows.cfg.
; Service outcomes and callback bits are independent inputs. This is
; one transition, from entry or any live iteration, through a backedge
; or a terminal return. No fairness assumption is needed for safety.
(declare-const created Bool)
(declare-const header-sent Bool)
(declare-const checkpoint-ok Bool)
(declare-const encoded Bool)
(declare-const space Bool)
(declare-const row-sent Bool)
(declare-const done-sent Bool)
(declare-const capacity-word Int)
(define-fun mod64 () Int 18446744073709551616)
(assert (<= 0 capacity-word (- mod64 1)))
(define-fun live () Bool (and created header-sent))
(define-fun called () Bool (and live checkpoint-ok))
(define-fun rejected-by-producer () Bool (= capacity-word (- mod64 2)))
(define-fun empty-batch () Bool (= capacity-word (- mod64 1)))
(define-fun offer () Bool (and called (not rejected-by-producer)))
(define-fun has-row () Bool (and offer (not empty-batch)))
(define-fun writes-done () Bool (and offer empty-batch))
(define-fun increment () Bool (and has-row encoded space (< rows maxrows)))
(define-fun next-rows () Int (ite increment (+ rows 1) rows))

; The two sentinel tests and the independent final capacity reread.
(define-fun stop-index () Int (- mod64 capacity-word))
(define-fun code () Int
  (ite (not created) 0
  (ite (not header-sent) 1
  (ite (not checkpoint-ok) 2
  (ite rejected-by-producer 3
  (ite empty-batch (ite done-sent 6 5)
    (ite (and increment row-sent) 7 4)))))))
(define-fun exits ((a Int) (b Int)) Bool (or (= code a) (= code b)))
(echo "bulk.producer")
(check-sat)
(push 1)
(assert (not (and
    (= (<= 3 code 7) called)
    (= (= code 3) (and called (= stop-index 2)))
    (= (exits 5 6) (and called (= stop-index 1)))
    (= (exits 4 7) (and called (> stop-index 2)))
    (= writes-done (exits 5 6))
    (=> (exits 5 6) (= capacity-word 18446744073709551615))
    (=> (= code 6) (and done-sent (= next-rows rows))))))
(check-sat)
(pop 1)
; Treating callback failure as exhaustion permits an erroneous DONE.
(push 1)
(assert (and (= code 3) done-sent
             (not (= writes-done (and called (<= 1 stop-index 2))))))
(check-sat)
(pop 1)

; Each successful writer call consumes one unit of the row quota.
; 'encoded' includes the row writer's own checkpoint. 'space' abstracts
; both remaining cell and byte quotas. Even a failed send after a charge
; has no successor iteration and cannot publish a submitted count.
(define-fun remaining-rows ((count Int)) Int (- maxrows count))
(echo "bulk.row_rank")
(check-sat)
(push 1)
(assert (not (and
    (= (remaining-rows 0) 10000000)
    (<= 0 (remaining-rows next-rows) (remaining-rows rows) maxrows)
    (= (= code 7) (and called (> stop-index 2) encoded space row-sent (< rows maxrows)))
    (=> (= code 7)
        (and (= (remaining-rows next-rows) (- (remaining-rows rows) 1))
             (> (remaining-rows rows) 0)))
    (=> (= rows maxrows) (not (= code 7)))
    (=> (and increment (not row-sent)) (= code 4))
    (=> (and (= rows maxrows) writes-done done-sent) (= code 6)))))
(check-sat)
(pop 1)
; Omitting the charge on the final allowed row repeats the old rank.
(push 1)
(define-fun skipped () Int (ite (= rows (- maxrows 1)) rows next-rows))
(assert (and (= code 7) (= rows (- maxrows 1))
             (not (< (remaining-rows skipped) (remaining-rows rows)))))
(check-sat)
(pop 1)

; Release calls are listed by physical exit. The reference counts
; acquisitions independently from entry, header and callback outcomes.
; Each resource must have exactly one sink or one live backedge owner.
(define-fun unit ((b Bool)) Int (ite b 1 0))
(define-fun discard-count () Int (unit (<= 1 code 5)))
(define-fun release-count () Int (unit (<= 2 code 6)))
(define-fun drop-count () Int (unit (exits 4 7)))
(define-fun retained-count () Int (unit (= code 7)))
(define-fun tail-count () Int (unit (= code 6)))
(echo "bulk.row_ownership")
(check-sat)
(push 1)
(assert (not (and
    (= (unit created) (+ discard-count retained-count tail-count))
    (= (unit live) (+ release-count retained-count))
    (= (unit has-row) drop-count)
    (= tail-count (unit (and writes-done done-sent)))
    (=> (and live (not checkpoint-ok)) (= 2 (+ discard-count release-count)))
    (=> (= code 3) (= 2 (+ discard-count release-count)))
    (=> (and increment (not row-sent)) (= 3 (+ drop-count discard-count release-count))))))
(check-sat)
(pop 1)
; Skipping the release on a cancelled checkpoint leaks one encoder.
(push 1)
(assert (and live (not checkpoint-ok)
             (not (= (unit live) (+ (unit (<= 3 code 6)) retained-count)))))
(check-sat)
(pop 1)

; Conn.bulk_insert materializes a callback over one captured vector.
; Assume the pinned Vec.reverse effect maps slot k to input n - 1 - k,
; and leaves a private writable vector for nonempty input. The verified
; pop and owner effects are linked here by descriptor size and stop code.
; A slot labels an owner, so equal or duplicate row values are allowed.
(declare-const materialized Int)
(declare-const allocated-slots Int)
(declare-const slot Int)
(assert (<= 0 materialized allocated-slots 281474976710655))
(define-fun in-source ((i Int)) Bool (and (<= 0 i) (< i materialized)))
(define-fun original-index ((i Int)) Int (- materialized 1 i))
(define-fun row-offset ((i Int)) Int (* 24 i))
(define-fun balanced ((done Int) (available Int)) Bool
    (and (<= 0 done maxrows) (<= 0 available materialized)
         (= (+ done available) materialized)))

; Base case, inverse index and complete descriptor extent.
(echo "bulk.insert_order")
(push 1)
(assert (and (= materialized 281474976710655) (= slot 0)))
(check-sat)
(pop 1)
(push 1)
(assert (not (and
    (balanced 0 materialized)
    (< (row-offset allocated-slots) mod64)
    (=> (in-source slot) (and
        (in-source (original-index slot))
        (=> (> slot 0) (= (+ (original-index slot) 1) (original-index (- slot 1))))
        (= (original-index (original-index slot)) slot)
        (<= 0 (row-offset slot))
        (<= (+ (row-offset slot) 24) (row-offset materialized)))))))
(check-sat)
(pop 1)
; Omitting the reversal swaps the first two rows of a two-row input.
(push 1)
(assert (and (= materialized 2) (= slot 1) (not (= (original-index slot) slot))))
(check-sat)
(pop 1)

; 'rows' is the submitted count before the next checkpoint. The producer
; shortens the vector before encoding. Even the last permitted row may
; be consumed before a failed send. Do not equate popping with charging.
(declare-const available Int)
(assert (balanced rows available))
(define-fun pop-row () Bool (and called (> available 0)))
(define-fun residual () Int (- available (unit pop-row)))
(declare-const cell-capacity Int)
; Each owned cell needs 32 addressable bytes. A static backing may carry
; capacity zero. No sentinel inequality is assumed for the inner row.
(assert (and (<= 0 cell-capacity) (< (* cell-capacity 32) mod64)))
(assert (=> called (= capacity-word (ite (= available 0) 18446744073709551615 cell-capacity))))

(echo "bulk.insert_step")
(push 1)
(assert (and (= materialized maxrows) (= available 1) (= code 7)
             (= cell-capacity 576460752303423487)))
(check-sat)
(pop 1)
(push 1)
(assert (not (and
    (<= 0 residual available)
    (= (+ rows residual (unit pop-row)) materialized)
    (=> pop-row (and
        (= (original-index residual) rows)
        (= (+ (row-offset residual) 24) (row-offset available))
        (<= (row-offset available) (row-offset allocated-slots))))
    (=> (= code 7) (and
        (balanced next-rows residual)
        (= residual (- available 1))
        (< rows next-rows))))))
(check-sat)
(pop 1)
; Reading at the old length would cross the initialized prefix.
(push 1)
(assert (and pop-row (= materialized 1) (= available allocated-slots)
             (> (+ (row-offset available) 24) (row-offset allocated-slots))))
(check-sat)
(pop 1)

(echo "bulk.insert_status")
(push 1)
(assert (and (= materialized 0) (= allocated-slots 0) (= code 6)))
(check-sat)
(pop 1)
(push 1)
(assert (not (and
    (< cell-capacity (- mod64 2))
    (= has-row pop-row)
    (= writes-done (and called (= available 0)))
    (not (= code 3))
    (=> (and called (= rows maxrows) (> available 0)) (= code 4))
    (=> (= code 6) (= next-rows materialized)))))
(check-sat)
(pop 1)
; Treating a static row with zero capacity as exhaustion would finish
; the transfer while one row is still pending.
(push 1)
(assert (and (= materialized maxrows) (= available 1) (= cell-capacity 0) (= code 7)
             (not (= writes-done (and called (= capacity-word 0))))))
(check-sat)
(pop 1)

; The row-loop owner drops a transferred row on both exits 4 and 7.
; On a backedge only the prefix is still live. On a terminal return
; the pinned residual-vector destructor receives the same prefix.
(define-fun prior-row () Bool (< (original-index slot) rows))
(define-fun consumed-row () Bool (and (exits 4 7) (= slot residual)))
(define-fun in-prefix () Bool (< slot residual))
(define-fun keep-slot () Bool (and in-prefix (= code 7)))
(define-fun drop-slot () Bool (and in-prefix (not (= code 7))))
(define-fun slot-owners ((moved Bool)) Int
    (+ (unit prior-row) (unit moved) (unit keep-slot) (unit drop-slot)))
(echo "bulk.insert_release")
(push 1)
(assert (and (= materialized 2) (= available 2) (= code 2) (= slot 1) drop-slot))
(check-sat)
(pop 1)
(push 1)
(assert (and (in-source slot) (not (and
    (= (slot-owners consumed-row) 1)
    (= consumed-row (and pop-row (= (original-index slot) rows)))
    (=> (= code 7) (= keep-slot (>= (original-index slot) next-rows)))
    (=> (and (not called) (not prior-row)) drop-slot)))))
(check-sat)
(pop 1)
; Interrupted after pop but before charging. A success-only row drop
; would lose the selected descriptor from both cleanup paths.
(push 1)
(assert (and (= materialized 2) (= available 2) (= slot 1) called (not encoded)
             (= code 4) (not (= (slot-owners (and consumed-row (= code 7))) 1))))
(check-sat)
(pop 1)

; mssql.insert_bulk has four independent options followed by ORDER.
; The input bytes and edges are checked in continuation_clause_slots.
; A packed four-bit reference supplies independent ranks and coverage.
(push 1)
(declare-const check-constraints Bool)
(declare-const table-lock Bool)
(declare-const keep-nulls Bool)
(declare-const fire-triggers Bool)
(declare-const keep-identity Bool)
(define-fun pack-flags ((a Bool) (b Bool) (c Bool) (d Bool)) Int
    (+ (unit a) (* 2 (unit b)) (* 4 (unit c)) (* 8 (unit d))))
(define-fun flags () Int (pack-flags check-constraints table-lock keep-nulls fire-triggers))
(define-fun bit-set ((mask Int) (i Int)) Bool
    (= 1 (mod (ite (= i 0) mask (ite (= i 1) (div mask 2)
              (ite (= i 2) (div mask 4) (div mask 8)))) 2)))
(define-fun option-on ((i Int)) Bool
    (ite (= i 0) check-constraints (ite (= i 1) table-lock
        (ite (= i 2) keep-nulls fire-triggers))))
(declare-const mask Int)
(declare-const stage Int)
(assert (and (<= 0 mask 15) (<= 0 stage 3)))
(echo "bulk.clause_flags")
(push 1)
(assert (and (= flags 15) (= stage 3) keep-identity))
(check-sat)
(pop 1)
(push 1)
(assert (not (and
    (<= 0 flags 15) (= (option-on stage) (bit-set flags stage))
    (= mask (pack-flags (bit-set mask 0) (bit-set mask 1)
                        (bit-set mask 2) (bit-set mask 3))))))
(check-sat)
(pop 1)
; Reading byte 28 instead of 26 would inject KEEP_NULLS.
(push 1)
(assert (and (= stage 2) (= flags 0) keep-identity (not (= keep-identity (bit-set flags stage)))))
(check-sat)
(pop 1)

; Each live slot names the unique option with that many enabled
; predecessors. A vacant position is -1. The proof advances one of
; the four tests and tracks an arbitrary slot in the five-slot result.
(define-fun preceding ((k Int)) Int
    (+ (unit (and (> k 0) (bit-set flags 0))) (unit (and (> k 1) (bit-set flags 1)))
       (unit (and (> k 2) (bit-set flags 2))) (unit (and (> k 3) (bit-set flags 3)))))
(declare-const watched Int)
(declare-const old-clause Int)
(declare-const candidate Int)
(assert (<= 0 watched 4))
(define-fun clause-at ((k Int) (item Int)) Bool
    (ite (< watched (preceding k))
        (and (<= 0 item) (< item k) (bit-set flags item) (= watched (preceding item)))
        (= item (- 1))))
(define-fun filled () Int (preceding stage))
(define-fun added-at ((offset Int)) Int
    (ite (and (option-on stage) (= watched offset)) stage old-clause))
(echo "bulk.clause_prefix")
(push 1)
(assert (and (= flags 10) (= stage 3) (= watched 0) (clause-at stage old-clause)))
(check-sat)
(pop 1)
(push 1)
(assert (clause-at stage old-clause))
(assert (not (and (clause-at 0 (- 1)) (<= 0 filled stage)
    (= (+ filled (unit (option-on stage))) (preceding (+ stage 1)))
    (clause-at (+ stage 1) (added-at filled))
    (=> (clause-at (+ stage 1) candidate) (= candidate (added-at filled)))
    (=> (and (<= 0 candidate stage) (bit-set flags candidate))
        (and (< (preceding candidate) (preceding (+ stage 1)))
             (=> (= watched (preceding candidate)) (= candidate (added-at filled)))))
    (=> (and (option-on stage) (= watched filled)) (= old-clause (- 1)))
    (=> (and (< watched filled) (option-on stage)) (= old-clause (added-at filled))))))
(check-sat)
(pop 1)
; Incrementing the index before the write leaves the intended slot empty.
(push 1)
(assert (and (= flags 15) (= stage 3) (= watched 3) (clause-at stage old-clause)
             (not (clause-at 4 (added-at (+ filled 1))))))
(check-sat)
(pop 1)

; The fifth slot is reached only after four prior appends. Growth is
; an external grant with at least one free slot and preserved prefix.
; These are the descriptor dimensions used by sql_append_field.
(define-fun slot-limit () Int 288230376151711744) ; 2^58
(declare-const before-append Int)
(declare-const old-space Int)
(declare-const grant Int)
(assert (and (<= 0 before-append 4) (<= before-append old-space) (< old-space slot-limit)))
(define-fun fits-slot () Bool (< before-append old-space))
(assert (=> (not fits-slot) (and (< before-append grant) (< grant slot-limit))))
(define-fun active-space () Int (ite fits-slot old-space grant))
(define-fun slot-end () Int (+ (* 24 before-append) 24))
(echo "bulk.clause_extent")
(push 1)
(assert (and (= before-append 4) (= old-space 4) (= grant 5) (= slot-end (* 24 grant))))
(check-sat)
(pop 1)
(push 1)
(assert (not (and
    (= (not fits-slot) (= before-append old-space))
    (<= 1 (+ before-append 1) 5)
    (< before-append active-space slot-limit)
    (= slot-end (* 24 (+ before-append 1)))
    (<= 24 slot-end (* 24 active-space))
    (< (* 24 active-space) 9223372036854775808))))
(check-sat)
(pop 1)
; A doubled descriptor stride can wrap the signed extent bound.
(push 1)
(assert (and (= before-append 4) (= old-space 4) (= grant (- slot-limit 1))
             (>= (* 48 active-space) 9223372036854775808)))
(check-sat)
(pop 1)

; codeRepl27 skips ORDER when there are no hints. Otherwise bb240
; selects the rejection at codeRepl34 or the single append at bb282.
(declare-const hints Int)
(declare-const bad-order Bool)
(declare-const last-literal Int)
(assert (<= 0 hints 281474976710655))
(define-fun has-order () Bool (> hints 0))
(define-fun abandon () Bool (and has-order bad-order))
(define-fun append-order () Bool (and has-order (not bad-order)))
(define-fun literals () Int (preceding 4))
(define-fun final-count () Int (+ literals (unit append-order)))
(define-fun with-list () Bool (and (not abandon) (> final-count 0)))
(define-fun clause-result () Int
    (ite (and append-order (= watched literals)) 4 last-literal))
(echo "bulk.clause_order")
(push 1)
(assert (and (= flags 15) (= hints 1) (= watched 4) (clause-at 4 last-literal)
             (= final-count 5) (= clause-result 4)))
(check-sat)
(pop 1)
(push 1)
(assert (clause-at 4 last-literal))
(assert (not (and
    (<= 0 literals final-count 5)
    (= with-list (and (not abandon) (or (> flags 0) has-order)))
    (= (= clause-result 4) (and append-order (= watched (- final-count 1))))
    (= (< watched final-count) (not (= clause-result (- 1))))
    (=> (< watched literals) (= clause-result last-literal))
    (=> (or abandon (= hints 0)) (= clause-result last-literal)))))
(check-sat)
(pop 1)
; Treating an absent ORDER as a successful append manufactures WITH.
(push 1)
(assert (and (= flags 0) (= hints 0) (not bad-order)
             (not (= with-list (> (+ literals (unit (not bad-order))) 0)))))
(check-sat)
(pop 1)

; Runtime owners denote the current descriptor after any successful
; growth. The vector is dropped at codeRepl34, bb406 or bb314.
(declare-const statement-owned Bool)
(define-fun no-options () Bool (and (not abandon) (= final-count 0)))
(define-fun vector-releases ((reject Bool)) Int
    (+ (unit reject) (unit with-list) (unit no-options)))
(define-fun output-transfers () Int (+ (unit with-list) (unit no-options)))
(define-fun statement-releases () Int (unit (and abandon statement-owned)))
(echo "bulk.clause_release")
(push 1)
(assert (and (= flags 15) (= hints 1) abandon statement-owned (= statement-releases 1)))
(check-sat)
(pop 1)
(push 1)
(assert (not (and
    (= (vector-releases abandon) 1)
    (= output-transfers (unit (or (= hints 0) (not bad-order))))
    (= (+ statement-releases (ite statement-owned output-transfers 0)) (unit statement-owned))
    (=> append-order (and with-list (= output-transfers 1)))
    (=> abandon (and (= final-count literals) (= output-transfers 0))))))
(check-sat)
(pop 1)
; Omitting the error-arm drop loses the only owner of the clause vector.
(push 1)
(assert (and (= hints 1) bad-order (= flags 1) (not (= (vector-releases false) 1))))
(check-sat)
(pop 1)
(pop 1)
