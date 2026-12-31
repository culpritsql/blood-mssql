; tds/requests/{request,procedure,procedure_table}.blood. Extents are
; mathematical integers. The per-value premise is that a successful
; planner prices the same TYPE_INFO and cell bytes that its writer emits.
; This suite checks composition of those extents and reservation order.
(set-logic QF_LIA)
(define-fun limit () Int 16777216)
(define-fun u64-max () Int 18446744073709551615)
(define-fun reserve ((before Int) (amount Int)) Bool
    (and (<= 0 before limit) (<= 0 amount (- limit before))))

; Sum the digit columns independently of the current decimal width.
; All type spellings have 3..17 ASCII bytes. Each declaration adds a
; generated @P name and a space, and each adjacent pair shares a comma.
(define-fun above ((x Int) (k Int)) Int (ite (> x k) (- x k) 0))
(define-fun names ((n Int)) Int
    (+ (* 3 n) (above n 9) (above n 99) (above n 999)))
(define-fun digits ((x Int)) Int
    (ite (< x 10) 1 (ite (< x 100) 2 (ite (< x 1000) 3 4))))
(define-fun signature ((n Int) (spellings Int)) Int
    (+ (names n) n (above n 1) spellings))
(define-fun capacity ((n Int)) Int (ite (<= n 1) 23 (* 25 n)))
(define-fun declarations ((n Int) (i Int) (types Int) (used Int)) Bool
    (and (<= 0 i n 2098) (<= (* 3 i) types (* 17 i))
         (= used (signature i types)) (<= 0 used (capacity n) 52450)))
(declare-const n Int)
(declare-const i Int)
(declare-const types Int)
(declare-const used Int)
(declare-const spelling Int)
(define-fun label () Int (+ 2 (digits (+ i 1))))
(define-fun first () Int (+ used (ite (= i 0) 0 1)))
(define-fun after () Int (+ first label))
(define-fun appended () Int (+ after 1 spelling))

; Replay the stored offsets against any completed prefix through n.
; Each earlier argument contributes one space and one comma before the
; new name. The cumulative digit formula locates both endpoints without
; referring to the captured cursor or the active decimal width.
(declare-const later Int)
(declare-const suffix Int)
(define-fun later-count () Int (- later i 1))
(define-fun later-bytes () Int (signature later (+ types spelling suffix)))
(define-fun name-span ((lo Int) (hi Int)) Bool
    (and (= lo (+ (names i) (* 2 i) types))
         (= hi (+ (names (+ i 1)) (* 2 i) types))
         (<= used lo (+ (* 25 i) 1)) (= (= lo 0) (= i 0))
         (<= 3 (- hi lo) 6)
         (<= (+ hi 4) appended later-bytes (capacity n))
         (<= (+ hi 18) (* 25 (+ i 1)))))
(push 1)
(assert (<= 0 n 2098))
(echo "request.seed")
(check-sat)
(push 1)
(assert (not (and (declarations n 0 0 0) (= (names 2098) 11481)
                  (= (signature 2098 (* 2098 17)) 51342))))
(check-sat)
(pop 1)
(assert (and (declarations n i types used) (< i n) (<= 3 spelling 17)
             (<= (+ i 1) later n) (<= (* 3 later-count) suffix (* 17 later-count))))
(echo "request.declaration")
(check-sat)
(push 1)
(assert (not (and (<= 3 label 6)
                  (= (+ (names i) label) (names (+ i 1)))
                  (<= used (* 25 i)) (< used appended)
                  (name-span first after)
                  (declarations n (+ i 1) (+ types spelling) appended))))
(check-sat)
(pop 1)
; Ordinal ten distinguishes a missing second digit and a start offset
; captured before the comma. The latter preserves every charged byte.
(push 1)
(assert (and (= i 9) (= n 10)
             (not (name-span used after))
             (not (declarations n 10 (+ types spelling) (+ used 1 3 1 spelling)))))
(check-sat)
(pop 1)
(pop 1)

; Each unnamed Unicode argument has an empty name and status, a type tag,
; maximum length, collation, then the short length or PLP total, nonempty
; chunk length and terminator. A long argument always has a nonempty chunk.
(define-fun text-charge ((units Int)) Int
    (+ 2 8 (* 2 units) (ite (> (* 2 units) 8000) 16 2)))
(define-fun text-output ((units Int)) Int
    (+ 1 1 1 2 5 (ite (<= units 4000) 2 (+ 8 4 4)) (* 2 units)))
(declare-const sql Int)
(declare-const before Int)
(push 1)
(assert (and (<= 0 sql (div limit 2)) (<= 0 before limit)))
(echo "request.text")
(check-sat)
(push 1)
(assert (not (and (= (text-charge sql) (text-output sql))
                  (<= 12 (text-charge sql) u64-max)
                  (= (and (reserve before 2)
                          (reserve (+ before 2) (- (text-charge sql) 2)))
                     (<= (+ before (text-output sql)) limit)))))
(check-sat)
(pop 1)
; A missing PLP terminator lets one over-budget argument pass.
(push 1)
(assert (and (= sql 4001) (reserve before (- (text-charge sql) 4))
             (= (+ before (text-output sql)) (+ limit 1))))
(check-sat)
(pop 1)
(pop 1)

; The signature is priced last and sent second. Sum the first i named
; extents in closed form. Contents are supplied by the cell encoders.
(define-fun named ((j Int) (bodies Int)) Int
    (+ (* 2 j) (* 2 (names j)) bodies))
(declare-const bodies Int)
(declare-const spent Int)
(declare-const amount Int)
(declare-const cursor Int)
(define-fun planned-prefix () Int (+ 28 (text-charge sql)))
(define-fun planned-at ((count Int) (extent Int)) Int
    (+ planned-prefix (named count extent)))

; The named prefix is charged in order. A failure at either guard is
; equivalent to exceeding the remaining budget for the complete argument.
(define-fun active-start () Int (planned-at i spent))
(define-fun after-name () Int (+ active-start (* 2 label) 2))
(define-fun active-end () Int (planned-at (+ i 1) (+ spent amount)))
(push 1)
(assert (and (<= 0 i) (< i n) (<= n 2098) (<= 0 sql (div limit 2))
             (<= 0 spent limit) (=> (= i 0) (= spent 0))
             (<= active-start limit) (<= 0 amount u64-max)))
(echo "request.admit")
(check-sat)
(push 1)
(assert (not (and (= active-end (+ after-name amount))
                  (= (and (reserve active-start (+ 2 (* 2 label)))
                          (reserve after-name amount)) (<= active-end limit))
                  (<= planned-prefix active-start after-name u64-max)
                  (> active-end active-start))))
(check-sat)
(pop 1)
; Dropping just the status byte admits a final INT over the limit.
(push 1)
(assert (and (= n 3) (= i 2) (= sql 0) (= amount 7)
             (reserve active-start (+ 1 (* 2 label) amount)) (> active-end limit)))
(check-sat)
(pop 1)
(pop 1)

(define-fun planned-named () Int (planned-at n bodies))
(define-fun total () Int (+ planned-named (text-charge used)))
(define-fun preamble () Int (+ 22 2 2 2 (text-output sql) (text-output used)))
(define-fun admitted () Bool
    (and (reserve 28 (text-charge sql))
         (reserve planned-prefix (named n bodies))
         (reserve planned-named (text-charge used))))
(define-fun writing ((j Int) (prefix Int) (offset Int)) Bool
    (and (<= 0 j n) (<= 0 prefix bodies)
         (=> (= j 0) (= prefix 0)) (=> (= j n) (= prefix bodies))
         (= offset (+ preamble (named j prefix))) (<= preamble offset total limit)))
(push 1)
(assert (and (declarations n n types used) (<= 0 sql (div limit 2))
             (<= 0 bodies (* n limit))))
(echo "request.order")
(check-sat)
(push 1)
(assert (not (and (= admitted (<= total limit))
                  (<= planned-prefix planned-named total u64-max)
                  (=> admitted (and (writing 0 0 preamble)
                                    (writing n bodies total))))))
(check-sat)
(pop 1)
; The mixed-request fixture has two PLP binaries, 2,095 null
; datetimeoffset(7) arguments and a non-NULL bit. Skipping the
; declaration charge would accept exactly one byte over the limit.
(push 1)
(assert (and (= n 2098) (= sql 0) (= types (+ (* 2 14) (* 2095 17) 3))
             (= bodies (+ 16641022 (* 2 19) (* 2095 3) 4))
             (= used 51322) (<= planned-named limit)
             (= total (+ limit 1)) (not admitted)))
(check-sat)
(pop 1)
(assert (and admitted (writing i spent cursor) (< i n) (<= 0 amount limit)
             (<= (+ spent amount) bodies) (=> (= (+ i 1) n) (= (+ spent amount) bodies))))
(define-fun next-cursor () Int (+ cursor 1 (* 2 label) 1 amount))
(echo "request.output")
(check-sat)
(push 1)
(assert (not (and (writing (+ i 1) (+ spent amount) next-cursor)
                  (< cursor next-cursor) (< (- n (+ i 1)) (- n i))
                  (= (- total next-cursor)
                     (- (named n bodies) (named (+ i 1) (+ spent amount)))))))
(check-sat)
(pop 1)
; Repricing the signature between two named arguments shifts the suffix.
(push 1)
(assert (and (= n 2) (= i 1) (= sql 0) (= types 6) (= bodies 14)
             (= spent 7) (= amount 7) (> (+ next-cursor (text-output used)) total)))
(check-sat)
(pop 1)
(pop 1)

; A procedure starts with ALL_HEADERS, a counted name, then option bits.
; A general argument consumes its name/status header, optional TYPE_INFO,
; and the planned payload. Input and TVP use one body charge. Outputs
; split their TYPE_INFO and cell charges. Table conservation is below.
(declare-const units Int)
(declare-const binding Int)
(declare-const info Int)
(define-fun proc-header () Int (+ 22 4 (* 2 units)))
(define-fun arg-header () Int (+ 2 (* 2 binding)))
(define-fun proc-admit () Bool
    (and (reserve before arg-header)
         (reserve (+ before arg-header) info)
         (reserve (+ before arg-header info) amount)))
(define-fun procedure-next () Int (+ before 1 (* 2 binding) 1 info amount))
(push 1)
(assert (and (<= 1 units 523) (<= 0 binding 128) (<= 0 info 8)
             (<= proc-header before limit) (<= 0 amount u64-max)))
(echo "request.procedure")
(check-sat)
(push 1)
(assert (not (and (= proc-header (+ 22 2 (* 2 units) 2))
                  (= proc-admit (<= procedure-next limit))
                  (=> proc-admit (and (< before procedure-next)
                                      (<= (+ before arg-header info) procedure-next u64-max))))))
(check-sat)
(pop 1)
; Omitting the by-reference status admits an oversize INT output.
(push 1)
(assert (and (= binding 2) (= info 2) (= amount 5)
             (reserve before (+ 1 (* 2 binding) info amount)) (not proc-admit)))
(check-sat)
(pop 1)
(pop 1)

; TVP planning includes both terminators in the first charge. The
; declaration closes after column metadata. The table closes after zero
; or more whole rows. Only the matching marker can consume a held byte.
(declare-const schema Int)
(declare-const type-name Int)
(declare-const charged Int)
(declare-const held Int)
(define-fun pending ((budget Int) (offset Int) (debt Int)) Bool
    (and (<= 0 offset budget limit) (<= 0 debt 2)
         (= budget (+ offset debt))))
(define-fun table-charge () Int (+ 8 (* 2 (+ schema type-name))))
(define-fun table-start () Int (+ before 1 1 1 (* 2 schema) 1 (* 2 type-name) 2))
(push 1)
(assert (and (<= 0 before limit) (<= 0 schema 128) (<= 0 type-name 128)))
(echo "request.table")
(check-sat)
(push 1)
(assert (not (= (reserve before table-charge)
                (pending (+ before table-charge) table-start 2))))
(check-sat)
(pop 1)
; Omitting the last terminator admits a one-column INT table with no
; rows. Its metadata takes nine bytes.
(push 1)
(assert (and (= schema 0) (= type-name 1)
             (reserve before (+ (- table-charge 1) 9)) (> (+ table-start 9 2) limit)))
(check-sat)
(pop 1)
(pop 1)

; An open table either appends its next priced span or consumes one
; reserved terminator. At zero held bytes the cursors must coincide.
(declare-const close Bool)
(declare-const row-marker Bool)
(define-fun metadata () Bool (= held 2))
(define-fun price () Int
    (ite close 0 (ite metadata (+ 7 info) (ite row-marker 1 amount))))
(define-fun advance () Int
    (ite close 1 (ite metadata (+ 4 2 info 1) (ite row-marker 1 amount))))
(define-fun remaining () Int (ite close (- held 1) held))
(define-fun new-budget () Int (+ charged price))
(define-fun new-cursor () Int (+ cursor advance))
(assert (and (pending charged cursor held) (> held 0)
             (<= 1 info 8) (<= 1 amount u64-max)))
(echo "request.table_step")
(check-sat)
(push 1)
(assert (not (and (= (reserve charged price) (<= (+ new-cursor remaining) limit))
                  (=> (reserve charged price)
                      (and (pending new-budget new-cursor remaining)
                           (< cursor new-cursor)
                           (= (= new-budget new-cursor) (and close (= held 1))))))))
(check-sat)
(pop 1)
; Checking only the cursor can spend the final reserved terminator.
(push 1)
(assert (and (= held 1) (not close) (not row-marker) (= amount 5)
             (<= new-cursor limit) (not (reserve charged price))))
(check-sat)
(pop 1)
