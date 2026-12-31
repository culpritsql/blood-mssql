; Named RPCs with outputs preserve every argument ordinal. Quantify
; ordinals and arbitrary prefixes of the declaration, receipt and publication
; scans. No output array is assumed to be dense or in wire order.
(set-logic QF_LIA)
(define-fun tick ((x Bool)) Int (ite x 1 0))
(declare-const n Int)
(declare-const x Int)
(declare-const target Bool)
(declare-const seen Bool)
(declare-const previous Int)
(declare-const previous-large Bool)
(declare-const large Bool)
(declare-const status Int)
(declare-const name-ok Bool)
(declare-const type-ok Bool)
(declare-const value-ok Bool)
(declare-const nullable Bool)
(declare-const null-value Bool)
(assert (<= 0 n 2100))
(assert (<= 0 x 65535))

; ProcedureOutputs.slots is absent until the first output. Watch any u16
; ordinal x throughout the declaration scan. Its physical state is -1
; outside the vector, 0 for None, or the declaring ordinal plus one for
; Some. Grant counts requested elements, excluding allocator slack.
(define-fun cell-at ((length Int) (marked Bool)) Int
    (ite (>= x length) (- 1) (ite marked (+ x 1) 0)))
(define-fun append-cell ((length Int) (prior Int) (entry Int)) Int
    (ite (= x length) entry prior))
(define-fun mapping ((p Int) (k Int) (length Int) (grant Int) (marked Bool) (cell Int)) Bool
    (and (<= 0 k p n)
         (=> marked (and (< x p) (> k 0)))
         (=> (and (= k p) (< x p)) marked)
         (= length (ite (= k 0) 0 p))
         (= grant (ite (= k 0) 0 n))
         (= cell (cell-at length marked))))

; prepare_output_slots reserves arity n once, then appends None for
; every earlier argument. No prior output exists on this branch.
(declare-const p Int)
(declare-const k Int)
(declare-const width Int)
(declare-const cell Int)
(define-fun filling () Bool
    (and (<= 0 width) (< width p n) (= cell (cell-at width false))))
(echo "returns.prepare")
(push 1)
(assert filling)
(check-sat)
(pop 1)
(push 1)
(assert (or (distinct (- 1) (cell-at 0 false))
            (and filling
                 (or (distinct (append-cell width cell 0) (cell-at (+ width 1) false))
                     (not (<= (+ width 1) n))
                     (not (< (- p (+ width 1)) (- p width)))))))
(check-sat)
(pop 1)
(push 1)
; Initializing the next ordinal instead leaves the first input unmarked.
(assert (and filling (= x 0) (= width 0) (= p 1) (= n 2)
             (distinct (append-cell (+ width 1) cell 0) (cell-at p false))))
(check-sat)
(pop 1)

; One admitted input, TVP or output. Failed calls publish no map and
; are outside this induction over successful additions. During the first
; output, start-cell follows from returns.prepare at width p.
(declare-const grant Int)
(declare-const marked Bool)
(declare-const output Bool)
(define-fun first-output () Bool (and output (= k 0)))
(define-fun start-width () Int (ite first-output p width))
(define-fun start-cell () Int (ite first-output (cell-at p false) cell))
(define-fun granted () Int (ite first-output n grant))
(define-fun append-slot () Bool (or output (> k 0)))
(define-fun new-width () Int (+ start-width (tick append-slot)))
(define-fun new-count () Int (+ k (tick output)))
(define-fun new-mark () Bool (or marked (and output (= x p))))
(define-fun new-cell () Int
    (ite append-slot (append-cell start-width start-cell (ite output (+ p 1) 0)) start-cell))
(define-fun adding () Bool
    (and (mapping p k width grant marked cell) (< p n)))
(echo "returns.declare")
(push 1)
(assert adding)
(check-sat)
(pop 1)
(push 1)
(assert (or (not (mapping 0 0 0 0 false (- 1)))
            (and adding
                 (or (not (mapping (+ p 1) new-count new-width granted new-mark new-cell))
                     (and first-output (or (> width 0) (> grant 0)))
                     (and append-slot (not (< start-width granted)))
                     (not (<= 0 new-count new-width granted n))))))
(check-sat)
(pop 1)
(push 1)
; A compact vector of outputs would give the last argument ordinal zero.
(assert (and adding (= n 2100) (= p 2099) (= x p) first-output
             (not (mapping n new-count 1 n new-mark (append-cell width cell (+ p 1))))))
(check-sat)
(pop 1)

; read_return_header may read the cell only after both physical guards.
; Retain the completed map for the receipt proof below. At zero outputs
; empty_returns and the publication scan both have length zero.
(declare-const expected Int)
(declare-const physical Int)
(declare-const reserved Int)
(declare-const final-cell Int)
(assert (mapping n expected physical reserved target final-cell))
(define-fun in-map () Bool (and (distinct physical 0) (< x physical)))
(define-fun selected () Bool (and in-map (> final-cell 0)))
(echo "returns.select")
(check-sat)
(push 1)
(assert (or (distinct selected target)
            (and selected (distinct final-cell (+ x 1)))
            (distinct (= expected 0) (= physical 0))
            (distinct physical reserved)
            (and (not in-map) (distinct final-cell (- 1)))))
(check-sat)
(pop 1)
(push 1)
; Bounding by output count instead of total arity rejects a legal slot.
(assert (and (= n 2) (= x 1) (= expected 1) selected (>= x expected)))
(check-sat)
(pop 1)

(assert (=> seen target))
(assert (<= (- 1) previous (- n 1)))
(assert (=> (< previous 0) (and (not previous-large) (not seen))))
(assert (=> (= x previous) seen))
(assert (<= 0 status 255))

; No previous output has key -1. Every large (PLP) output follows all
; regular ones, regardless of ordinal. A repeat is always illegal, even
; if the same declaration could fit a different returned physical width.
(define-fun key ((p Int) (plp Bool)) Int (+ p (ite plp 65536 0)))
(define-fun ordered () Bool
    (and (not (and previous-large (not large)))
         (not (and (= previous-large large) (<= x previous)))))
(define-fun acceptable () Bool
    (and selected (not seen) name-ok (= status 1) type-ok ordered
         value-ok (or nullable (not null-value))))
(define-fun slot-ok () Bool (and target (not seen) name-ok (= status 1) type-ok
                                value-ok (=> null-value nullable)))

(echo "returns.receipt")
(check-sat)
(push 1)
(assert (or (distinct acceptable (and slot-ok (< (key previous previous-large) (key x large))))
            (and acceptable (or (>= x n) (and previous-large (not large))))))
(check-sat)
(pop 1)
(push 1)
; A duplicate can sort after its original if checked as a larger class.
(assert (and (= x previous) large (not previous-large) ordered target
             name-ok (= status 1) type-ok value-ok (not null-value) (not acceptable)))
(check-sat)
(pop 1)

; Streaming scan_output reserves a combined byte allowance. A complete
; packet may contain later tokens. An incomplete one needs at least the
; next byte or the known endpoint, whichever is farther.
(declare-const used Int)
(declare-const offset Int)
(declare-const available Int)
(declare-const ready Bool)
(define-fun limit () Int 16777216)
(assert (<= 0 used limit))
(assert (<= 0 offset limit))
(assert (<= 0 available 16809983))
(assert (=> ready (<= 1 offset available)))
(define-fun room () Int (- limit used))
(define-fun fits () Bool (not (or (> offset room) (and (not ready) (>= available room)))))
(define-fun demand () Int
    (ite (or ready (> offset available)) offset (+ available 1)))
(define-fun write () Bool (and fits ready acceptable))
(define-fun used2 () Int (ite write (+ used offset) used))

(echo "returns.charge")
(check-sat)
(push 1)
(assert (or (distinct fits (<= (+ used demand) limit))
            (not (<= used used2 limit))
            (distinct (> used2 used) write)
            (and (not ready) (distinct used2 used))
            (and ready acceptable (= offset room) (not (= used2 limit)))))
(check-sat)
(pop 1)
(push 1)
; Charging the entire visible fragment would include the following DONE.
(assert (and write (= offset room) (= available (+ offset 13)) (> (+ used available) limit)))
(check-sat)
(pop 1)

; i is any slot. An output receipt updates just its own slot. Per-slot
; induction and the parallel prefix counts below bind received to slots.
(declare-const i Int)
(declare-const declared Bool)
(declare-const present Bool)
(declare-const prior-id Int)
(declare-const id Int)
(define-fun assigned ((slot Bool) (owned Bool) (item Int)) Bool
    (and (=> owned slot) (>= item 0) (= owned (> item 0))))
(define-fun at-slot () Bool (and write (= i x)))
(define-fun present2 () Bool (or present at-slot))
(define-fun next-id () Int (ite at-slot id prior-id))
(declare-const before Int)
(declare-const after Int)
(define-fun vacancy ((p Int) (d Int) (r Int)) Bool
    (=> (and write (< x p)) (< r d)))
(define-fun delta ((p Int) (old Int) (new Int)) Bool
    (= new (+ old (tick (and write (< x p))))))
(push 1)
(assert (and (<= 0 i) (< i n) (> id 0)))
(assert (assigned declared present prior-id))
(assert (=> (= i x) (and (= declared target) (= present seen))))
(echo "returns.slot")
(check-sat)
(push 1)
(assert (or (not (assigned declared false 0))
            (not (assigned declared present2 next-id))
            (and present (distinct next-id prior-id))
            (and at-slot (or (not declared) (not present2) (distinct next-id id)))
            (and (not at-slot) (distinct present2 present))))
(check-sat)
(pop 1)
(push 1)
; Filling the next unused output by position would overwrite another
; argument, including a positional input or a TVP with no output slot.
(assert (and write (= i 0) (> x 0) (not declared) (distinct next-id id)))
(check-sat)
(pop 1)

; Sums before and after the same receipt over [0,i). The difference
; becomes one precisely when the index passes the target ordinal x.
(push 1)
(assert (delta i before after))
(echo "returns.prefix")
(check-sat)
(push 1)
(assert (or (not (delta 0 0 0))
            (not (delta (+ i 1) (+ before (tick present)) (+ after (tick present2))))))
(check-sat)
(pop 1)
(push 1)
; Incrementing on a duplicate receipt.
(assert (and (= i x) present (not (delta (+ i 1) (+ before 1) (+ after 2)))))
(check-sat)
(pop 1)
(pop 1)

; Count missing declarations by another prefix scan. A missing slot
; contributes one, and no later slot can subtract it. Publication walks
; the same slots from left to right with a strictly increasing ordinal.
(declare-const declarations Int)
(declare-const receipts Int)
(declare-const gap Bool)
(declare-const publish Bool)
(declare-const emitted Int)
(declare-const last Int)
(define-fun prefix
    ((p Int) (d Int) (r Int) (missing Bool) (size Int) (tail Int)) Bool
    (and (<= 0 r d p) (vacancy p d r) (= missing (< r d)) (= size (ite publish r 0))
         (<= (- 1) tail (- p 1)) (= (= size 0) (= tail (- 1)))))
(assert (prefix i declarations receipts gap emitted last))
(define-fun publish-slot () Bool (and publish present))
(define-fun tail2 () Int (ite publish-slot i last))
(echo "returns.publication")
(check-sat)
(push 1)
(assert (or (not (prefix 0 0 0 false 0 (- 1)))
            (not (prefix (+ i 1) (+ declarations (tick declared)) (+ receipts (tick present))
                         (or gap (and declared (not present)))
                         (+ emitted (tick publish-slot)) tail2))
            (and publish-slot (<= tail2 last))
            (and (not publish) (or (> emitted 0) (> tail2 (- 1))))))
(check-sat)
(pop 1)
(push 1)
; A skipped declaration with no returned value cannot be counted as present.
(assert (and declared (not present) (not gap)
             (not (prefix (+ i 1) (+ declarations 1) receipts false emitted last))))
(check-sat)
(pop 1)
(pop 1)

; End of the receipt prefix. Even when the declaration is empty, the
; maintained count agrees with the number of occupied slots.
(push 1)
(assert (delta n before after))
(assert (<= 0 before expected n))
(assert (vacancy n expected before))
(echo "returns.total")
(check-sat)
(push 1)
(assert (or (distinct after (+ before (tick write)))
            (not (<= before after expected))
            (and write (>= before expected))
            (and (= n 0) (or write (> after 0)))))
(check-sat)
(pop 1)
(push 1)
; Ignoring a real final receipt misses the last expected slot.
(define-fun skipped-final () Int (ite (= x (- n 1)) before after))
(assert (and write (= x (- n 1)) (= after n) (distinct skipped-final expected)))
(check-sat)
(pop 1)
(pop 1)
