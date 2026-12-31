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
