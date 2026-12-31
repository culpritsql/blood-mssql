; Induction over the storage projection of reply.smt2. A step is one
; placed token. The grammar supplies the active row and suppression state.
; Ordinary rows, NBCROW, each completion tag and notices remain distinct.
(set-logic QF_LIA)
(declare-const streaming Bool)
(define-fun tick ((x Bool)) Int (ite x 1 0))
(define-fun row-limit () Int (ite streaming 10000000 100000))
(define-fun cell-limit () Int (ite streaming 100000000 1000000))
(define-fun valid
    ((opens Int) (closed Int) (held Int) (width Int) (peak Int)
     (rows Int) (cells Int) (counts Int) (diag Int) (errors Int) (infos Int) (changes Int)) Bool
    (and (<= 0 closed opens 256) (= opens (+ closed (tick (> width 0))))
         (= held (ite streaming 0 closed)) (<= 0 width peak 4096)
         (<= 0 rows row-limit) (<= rows cells cell-limit) (<= cells (* 4096 rows))
         (<= 0 counts 4096) (<= 0 diag 256) (<= 0 errors diag) (<= 0 infos diag)
         (= diag (+ errors infos)) (<= 0 changes 256)))

(echo "reply_data.initial")
(check-sat)
(push 1)
(assert (not (valid 0 0 0 0 0 0 0 0 0 0 0 0)))
(check-sat)
(pop 1)

(declare-const opens Int)
(declare-const closed Int)
(declare-const held Int)
(declare-const width Int)
(declare-const peak Int)
(declare-const rows Int)
(declare-const cells Int)
(declare-const counts Int)
(declare-const diag Int)
(declare-const errors Int)
(declare-const infos Int)
(declare-const changes Int)
(assert (valid opens closed held width peak rows cells counts diag errors infos changes))

(declare-const tag Int)
(declare-const flags Int)
(declare-const value Int)
(declare-const severity Int)
(declare-const declared Int)
(declare-const available Int)
(assert (<= 0 tag 255))
(assert (<= 0 flags 65535))
(assert (<= 0 value 18446744073709551615))
(assert (<= 0 severity 255))
(assert (<= 0 declared 65535))
(assert (<= 0 available 1073741824))
(define-fun meta () Bool (= tag 129))
(define-fun row () Bool (or (= tag 209) (= tag 210)))
(define-fun done () Bool (>= tag 253))
(define-fun warning () Bool (= tag 171))
(define-fun problem () Bool (= tag 170))
(define-fun notice () Bool (or warning problem))
(define-fun env () Bool (= tag 227))
(define-fun count-bit () Bool (= (mod (div flags 16) 2) 1))
(define-fun counted () Bool (and done (not (= tag 254)) count-bit))
(define-fun close () Bool (and done (> width 0)))
(assert (=> meta (= width 0)))
(assert (=> row (> width 0)))

; Precedence when payloads reach the specified guards. In a streaming
; metadata window availability refers to the complete metadata body.
(define-fun metadata-code () Int
    (ite (>= closed 256) 3 (ite (or (= declared 0) (= declared 65535)) 1
        (ite (> declared 4096) 3 (ite (> declared (div available 8)) 1 0)))))
(define-fun row-code () Int
    (ite (or (>= rows row-limit) (> cells cell-limit) (> width (- cell-limit cells))) 3 0))
(define-fun diagnostic-code () Int
    (ite (>= diag 256) 3 (ite (or (> severity 25) (and warning (> severity 10))) 1 0)))
(define-fun code () Int
    (ite meta metadata-code (ite row row-code (ite notice diagnostic-code
        (ite (or (and counted (>= counts 4096)) (and env (>= changes 256))) 3 0)))))
(define-fun admissible () Bool
    (and (=> meta (and (<= 1 declared 4096) (<= (* declared 8) available) (<= (+ opens 1) 256)))
         (=> row (and (<= (+ rows 1) row-limit) (<= (+ cells width) cell-limit)))
         (=> notice (and (<= (+ errors infos 1) 256)
                         (<= severity (ite problem 25 10))))
         (=> env (<= (+ changes 1) 256))
         (<= (+ counts (tick (and (or (= tag 253) (= tag 255)) (>= (mod flags 32) 16)))) 4096)))

(echo "reply_data.quotas")
(check-sat)
(push 1)
(assert (or (distinct (= code 0) admissible)
            (and meta (= closed 256) (distinct code 3))
            (and meta (< closed 256) (= declared 65535) (distinct code 1))
            (and notice (= diag 256) (distinct code 3))
            (and notice (< diag 256) (not admissible) (distinct code 1))))
(check-sat)
(pop 1)
(push 1)
; Using the retained set length in the streaming placement check
; admits an extra declaration after all 256 sets were drained.
(assert (and streaming meta (= closed 256) (= declared 1) (= available 8)
             (< held 256) (= code 3)))
(check-sat)
(pop 1)

; The initial wire buffer is empty. Validation of the width and of the
; conservative eight-byte minimum precedes a request for more capacity.
; A later bad column can reject metadata after a legal reservation.
(push 1)
(assert meta)
(define-fun reserve () Int (ite (= metadata-code 0) declared 0))
(define-fun high-water () Int (ite (> reserve peak) reserve peak))
(echo "reply_data.reserve")
(check-sat)
(push 1)
(assert (or (not (<= peak high-water 4096))
            (and (> reserve 0) (or (= closed 256) (> (* 8 reserve) available)))
            (and (> high-water peak) (distinct high-water declared))
            (and (not (= code 0)) (distinct high-water peak))
            (and (= code 0) (< high-water declared))))
(check-sat)
(pop 1)
(push 1)
; Requesting storage from an unverified, possibly truncated width.
(assert (and (= declared 4096) (< peak declared) (= available 32767)
             (< closed 256) (= high-water peak) (distinct declared high-water)))
(check-sat)
(pop 1)
(pop 1)

; A rejected value or malformed payload terminates the trace. Only a
; committed token can update a public observation or become a new prefix.
(declare-const parsed Bool)
(define-fun commit () Bool (and (= code 0) parsed))
(define-fun advance ((n Int) (p Bool)) Int (+ n (tick (and commit p))))
(define-fun opens2 () Int (advance opens meta))
(define-fun closed2 () Int (advance closed close))
(define-fun temporary () Int (advance held close))
(define-fun held2 () Int (- temporary (tick (and streaming commit close))))
(define-fun width2 () Int
    (ite (not commit) width (ite meta declared (ite done 0 width))))
(define-fun peak2 () Int (ite (> width2 peak) width2 peak))
(define-fun rows2 () Int (advance rows row))
(define-fun cells2 () Int (ite (and row commit) (+ cells width) cells))
(define-fun counts2 () Int (advance counts counted))
(define-fun diag2 () Int (advance diag notice))
(define-fun errors2 () Int (advance errors problem))
(define-fun infos2 () Int (advance infos warning))
(define-fun changes2 () Int (advance changes env))

(echo "reply_data.step")
(check-sat)
(push 1)
(assert (or (not (valid opens2 closed2 held2 width2 peak2 rows2 cells2 counts2 diag2 errors2 infos2 changes2))
            (not (<= 0 temporary (ite streaming 1 256)))
            (and (> width2 0) (= closed2 256))
            (and (> width2 width) (or (not meta) (not commit) (> (* 8 width2) available)))
            (and row (not commit) (or (distinct rows rows2) (distinct cells cells2)))))
(check-sat)
(pop 1)
(push 1)
; Charging a malformed row before parsing would overstate consumed cells.
(assert (and row (= code 0) (not parsed) (distinct (+ cells width) cells2)))
(check-sat)
(pop 1)

; A count has no relationship to the number of row tokens. The projection
; gets an optional count regardless of MORE. A DONEPROC summary never
; enters either the statement vector or the finished set.
(define-fun no-count () Int (- 1))
(define-fun set-count () Int (ite (and commit close counted) value no-count))
(define-fun record () Int (ite (> counts2 counts) value no-count))
(define-fun ordinary-count () Bool
    (and (or (= tag 253) (= tag 255)) (>= (mod flags 32) 16)))
(push 1)
(assert (and done commit))
(echo "reply_data.multiplicity")
(check-sat)
(push 1)
(assert (or (distinct record (ite ordinary-count value no-count))
            (distinct set-count (ite (< closed opens) record no-count))
            (distinct (- closed2 closed) (- opens closed))
            (and (= tag 254) (or (>= record 0) (>= set-count 0)))
            (and (= tag 255) count-bit (distinct record value))))
(check-sat)
(pop 1)
(push 1)
; Counting a nonzero procedure summary a second time.
(assert (and (= tag 254) (= flags 17) (> value 0) close (distinct record value)))
(check-sat)
(pop 1)
(pop 1)

; For any channel choose an arbitrary index j. Its witness is zero
; until assigned, then keeps the exact issuing token's index. An
; entire ordered sequence follows by applying this lemma at each j.
(push 1)
(declare-const channel Int)
(assert (<= 0 channel 4))
(define-fun length () Int
    (ite (= channel 0) rows (ite (= channel 1) closed (ite (= channel 2) counts
         (ite (= channel 3) infos changes)))))
(define-fun next-length () Int
    (ite (= channel 0) rows2 (ite (= channel 1) closed2 (ite (= channel 2) counts2
         (ite (= channel 3) infos2 changes2)))))
(declare-const j Int)
(declare-const k Int)
(declare-const witness Int)
(declare-const later Int)
(declare-const position Int)
(define-fun append () Bool
    (and parsed admissible
         (ite (= channel 0) (<= 209 tag 210)
              (ite (= channel 1) (and (>= tag 253) (< closed opens))
                   (ite (= channel 2) (and (or (= tag 253) (= tag 255)) (>= (mod flags 32) 16))
                        (ite (= channel 3) (= tag 171) (= tag 227)))))))
(define-fun tracked ((i Int) (used Int) (entry Int) (n Int)) Bool
    (and (<= 0 used n) (<= 0 entry n) (= (< i used) (> entry 0))))
(assert (and (<= 0 j) (< j k)))
(assert (tracked j length witness position))
(assert (tracked k length later position))
(assert (=> (< k length) (< witness later)))
(define-fun after () Int (ite (and append (= length j)) (+ position 1) witness))
(define-fun next-later () Int (ite (and append (= length k)) (+ position 1) later))
(define-fun used2 () Int (+ length (tick append)))
(echo "reply_data.order")
(check-sat)
(push 1)
(assert (or (distinct used2 next-length) (not (tracked j 0 0 0))
            (not (tracked j used2 after (+ position 1)))
            (not (tracked k used2 next-later (+ position 1)))
            (and (< k used2) (>= after next-later))
            (and (< k length) (distinct later next-later))
            (and (< j length) (distinct witness after))
            (and append (= length j) (distinct after (+ position 1)))))
(check-sat)
(pop 1)
(push 1)
; Overwriting the last entry instead of appending to the next position.
(define-fun overwrite () Int (ite (and append (= length (+ j 1))) (+ position 1) witness))
(assert (and append (= (+ j 1) length) (distinct after overwrite)))
(check-sat)
(pop 1)
(pop 1)

; Each row starts after a checked bitmap when compressed. For every cell
; compare the implementation's null check to the allowed encodings:
; explicit non-NULL, ordinary nullable NULL and omitted nullable NULL.
(push 1)
(assert row)
(declare-const compressed-bit Bool)
(declare-const nullable Bool)
(declare-const explicit-null Bool)
(declare-const retain Bool)
(declare-const i Int)
(declare-const fields Int)
(declare-const omitted Int)
(declare-const kept Int)
(define-fun compressed () Bool (= tag 210))
(define-fun absent () Bool (and compressed compressed-bit))
(define-fun null-value () Bool (or absent explicit-null))
(define-fun legal () Bool
    (not (and null-value (or (not nullable) (and compressed (not absent))))))
(define-fun encoding () Bool
    (ite compressed (ite compressed-bit nullable (not explicit-null))
                    (or (not explicit-null) nullable)))
(define-fun partition ((j Int) (read Int) (skipped Int) (stored Int)) Bool
    (and (<= 0 j width) (<= 0 read) (<= 0 skipped) (= j (+ read skipped))
         (= stored (ite retain j 0)) (=> (not compressed) (= skipped 0))))
(assert (partition i fields omitted kept))
(assert (< i width))
(echo "reply_data.cells")
(check-sat)
(push 1)
(assert (or (not (partition 0 0 0 0)) (distinct encoding legal)
            (and legal (not (partition (+ i 1) (+ fields (tick (not absent)))
                                      (+ omitted (tick absent)) (+ kept (tick retain)))))
            (and absent (not (< (div i 8) (div (+ width 7) 8))))
            (and absent (not nullable) legal)))
(check-sat)
(pop 1)
(push 1)
; Ignoring an explicit NULL in a compressed, non-omitted field.
(define-fun lax-null () Bool (or (not null-value) nullable))
(assert (and nullable compressed (not absent) explicit-null lax-null (not legal)))
(check-sat)
(pop 1)
(pop 1)

; ORDER has an independent, even byte length. It may contain more
; keys than the number of columns. Zero is a nonprojected sort key.
(push 1)
(assert (> width 0))
(declare-const bytes Int)
(declare-const cursor Int)
(declare-const accepted-keys Int)
(declare-const key Int)
(assert (and (<= 1 bytes 65535) (= (mod bytes 2) 0) (<= 0 key 65535)))
(define-fun ordered-prefix ((k Int) (offset Int)) Bool
    (and (<= 0 offset bytes) (= offset (* 2 k))))
(assert (ordered-prefix accepted-keys cursor))
(assert (< cursor bytes))
(echo "reply_data.keys")
(check-sat)
(push 1)
(assert (or (not (ordered-prefix 0 0))
            (< (- bytes cursor) 2)
            (not (ordered-prefix (+ accepted-keys 1) (+ cursor 2)))
            (not (< (- bytes (+ cursor 2)) (- bytes cursor)))
            (distinct (not (> key width)) (or (= key 0) (<= 1 key width)))))
(check-sat)
(pop 1)
(push 1)
; Capping the list by the width loses a legal extra nonprojected key.
(define-fun capped-list () Bool (and (<= key width) (<= bytes (* 2 width))))
(assert (and (= key 0) (= accepted-keys width) (= cursor (- bytes 2)) (not capped-list)))
(check-sat)
(pop 1)
(pop 1)
