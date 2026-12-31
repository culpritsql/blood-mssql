; mssql/update.blood and identifiers.blood. A handwritten refinement.
; SET membership is exact string identity. The caller supplies raw names
; and typed values, never SQL fragments. All lengths are UTF-16 units.
(set-logic QF_AUFLIA)
(define-fun tick ((b Bool)) Int (ite b 1 0))
(define-fun max-terms () Int 2098)
(define-fun max-units () Int 128)

; SQL's bracketed identifier grammar. Pending means we have seen ']'
; and still need to distinguish a doubled bracket from a terminator.
; The following token always begins with a fixed delimiter or end of text.
(define-fun inside () Int 0)
(define-fun pending () Int 1)
(define-fun outside () Int 2)
(define-fun close-char () Int 93)
(define-fun consume ((context Int) (code Int)) Int
    (ite (= context inside) (ite (= code close-char) pending inside)
         (ite (and (= context pending) (= code close-char)) inside outside)))
(define-fun emitted ((context Int) (code Int)) Int
    (ite (= (consume context code) inside) code 0))
(declare-const code Int)
(declare-const delimiter Int)
(push 1)
(assert (and (<= 1 code 65535) (not (= delimiter close-char))))
(define-fun first () Int (consume inside code))
(define-fun doubled () Bool (= code 93))
(define-fun after () Int (ite doubled (consume first code) first))
(define-fun output () Int (+ (emitted inside code) (ite doubled (emitted first code) 0)))
(echo "update.brackets")
(check-sat)
(push 1)
(assert (not (and (= after inside) (= output code)
    (= (consume (consume after close-char) delimiter) outside))))
(check-sat)
(pop 1)
; A single unescaped close would leave the parser pending on a name byte.
(assert (not (= first inside)))
(check-sat)
(pop 1)

; Counts independently characterize the accepted grammar. The invalid
; state preserves the last completed prefix but cannot be executed.
(define-fun empty () Int 0)
(define-fun assignments () Int 1)
(define-fun predicates () Int 2)
(define-fun invalid () Int 3)
(define-fun grammar ((phase Int) (n Int) (a Int) (w Int) (slots Int) (omitted Int)) Bool
    (and (<= 0 n max-terms) (<= 0 a n) (= n (+ a w)) (<= 0 omitted w)
         (= slots (- n omitted)) (=> (> w 0) (> a 0))
         (or (= phase invalid) (= phase (ite (= n 0) empty (ite (= w 0) assignments predicates))))))
(declare-const phase Int)
(declare-const terms Int)
(declare-const assigned Int)
(declare-const conditions Int)
(declare-const slots Int)
(declare-const omitted Int)
(declare-const assign Bool)
(declare-const is-null Bool)
(declare-const valid-name Bool)
(declare-const columns (Array Int Bool))
(declare-const column Int)
(define-fun unique () Bool (not (select columns column)))
(define-fun room () Bool (< terms max-terms))
(define-fun transition () Bool
    (and (not (= phase invalid)) room
         (ite assign (not (= phase predicates)) (not (= phase empty)))))
(define-fun accepted () Bool (and transition valid-name (or (not assign) unique)))
(define-fun next-phase () Int (ite accepted (ite assign assignments predicates) invalid))
(define-fun null-filter () Bool (and (not assign) is-null))
(define-fun binds () Bool (and accepted (not null-filter)))
(define-fun terms2 () Int (+ terms (tick accepted)))
(define-fun assigned2 () Int (+ assigned (tick (and assign accepted))))
(define-fun conditions2 () Int (+ conditions (tick (and (not assign) accepted))))
(define-fun slots2 () Int (+ slots (tick binds)))
(define-fun omitted2 () Int (+ omitted (tick (and accepted null-filter))))
(assert (grammar phase terms assigned conditions slots omitted))

(echo "update.grammar")
(check-sat)
(push 1)
(assert (not (and
    (grammar empty 0 0 0 0 0)
    (= accepted (and (< (+ assigned conditions) 2098) valid-name (not (= phase invalid))
                     (ite assign (and (= conditions 0) unique) (> assigned 0))))
    (grammar next-phase terms2 assigned2 conditions2 slots2 omitted2)
    (= (= next-phase predicates) (and accepted (> assigned2 0) (> conditions2 0)))
    (<= assigned2 slots2 terms2 2098))))
(check-sat)
(pop 1)
(push 1)
; Counting only bound parameters admits unbounded null filters.
(assert (and (= phase predicates) valid-name null-filter (< slots max-terms) (not accepted)))
(check-sat)
(pop 1)

; Count separators emitted before each accepted term independently of
; the clause tags. In particular every executable prefix has one WHERE.
(define-fun separators ((n Int)) Int (ite (> n 0) (- n 1) 0))
(define-fun comma () Bool (and assign (= phase assignments)))
(define-fun conjunction () Bool (and (not assign) (= phase predicates)))
(define-fun first-filter () Bool (and (not assign) (not conjunction)))
(push 1)
(assert accepted)
(echo "update.separators")
(check-sat)
(push 1)
(assert (not (and
    (= (+ (separators assigned) (tick comma)) (separators assigned2))
    (= (+ (separators conditions) (tick conjunction)) (separators conditions2))
    (= (+ (tick (> conditions 0)) (tick first-filter)) (tick (> conditions2 0)))
    (= first-filter (and (not assign) (= conditions 0)))
    (=> (= next-phase predicates) (= 1 (+ (tick (> conditions 0)) (tick first-filter)))))))
(check-sat)
(pop 1)
; Repeating WHERE for every predicate would produce two WHERE tokens.
(assert (and (not assign) (> conditions 0)))
(check-sat)
(pop 1)

; The wrong filter is dangerous even when a caller catches the error.
; Execution must require a successful WHERE. A failure is permanent.
(echo "update.refusal")
(push 1)
(assert (not accepted))
(check-sat)
(push 1)
(assert (not (and (= next-phase invalid) (= terms2 terms) (= slots2 slots)
    (= assigned2 assigned) (= conditions2 conditions)
    (not (and (= next-phase predicates) (> assigned2 0)))) ))
(check-sat)
(pop 1)
; Leaving the clause unchanged would run a less restrictive update.
(assert (and (= phase predicates) (not assign) (not valid-name)))
(check-sat)
(pop 1)

; An ordinal is a one-based key. Array values stand for uninterpreted
; identities of complete typed values. The arbitrary probe proves the
; previous binding relation is maintained for every earlier key.
(declare-const markers (Array Int Int))
(declare-const values (Array Int Int))
(declare-const probe Int)
(declare-const old-value Int)
(declare-const new-value Int)
(define-fun markers2 () (Array Int Int) (ite binds (store markers slots2 slots2) markers))
(define-fun values2 () (Array Int Int) (ite binds (store values slots2 new-value) values))
(define-fun in-prefix ((n Int)) Bool (<= 1 probe n))
(push 1)
(assert (=> (in-prefix slots) (and (= (select markers probe) probe) (= (select values probe) old-value))))
(assert (in-prefix slots2))
(echo "update.ordinal")
(check-sat)
(push 1)
(assert (not (and (= (select markers2 probe) probe)
    (= (select values2 probe) (ite (in-prefix slots) old-value new-value))
    (= (not (in-prefix slots)) (and binds (= probe slots2)))
    (=> (and assign accepted is-null) binds)
    (=> null-filter (= slots2 slots)))))
(check-sat)
(pop 1)
; Generating the name from term count skips a slot after IS NULL.
(assert (and binds (= probe slots2) (not (= (+ terms 1) probe))))
(check-sat)
(pop 1)

; An exact identifier can be assigned only once. Predicates may mention
; that identifier, even repeatedly. Collation equivalence is external.
(declare-const other Int)
(define-fun columns2 () (Array Int Bool)
    (ite (and accepted assign) (store columns column true) columns))
(push 1)
(echo "update.assignment")
(check-sat)
(push 1)
(assert (not (and
    (= (select columns2 other)
       (or (select columns other) (and accepted assign (= other column))))
    (=> (and assign (select columns column)) (not accepted))
    (=> (and (not assign) transition valid-name) accepted))))
(check-sat)
(pop 1)
; Forgetting the membership update permits a repeated assignment.
(assert (and accepted assign (not (select columns column)) (select columns2 column)))
(check-sat)
(pop 1)

; One escaped component takes at most 2 + 2*128 UTF-16 units.
; UPDATE + three components + two dots + SET takes at most 788.
; A term costs at most WHERE (7) + identifier (258) + IS NULL (8).
; The 80-byte envelope charges both Unicode metadata and worst-case PLP.
(declare-const prior-units Int)
(declare-const units Int)
(declare-const closes Int)
(define-fun quoted () Int (+ 2 units closes))
(define-fun prefix () Int (ite assign (tick (> assigned 0)) (ite (> conditions 0) 5 7)))
(define-fun digits () Int (ite (< slots2 10) 1 (ite (< slots2 100) 2 (ite (< slots2 1000) 3 4))))
(define-fun suffix () Int (ite null-filter 8 (+ 3 digits)))
(define-fun width ((n Int)) Int (+ 788 (* 273 n)))
(define-fun total () Int (+ prior-units prefix quoted suffix))
(push 1)
(assert (and accepted (<= 1 units max-units) (<= 0 closes units) (<= 0 prior-units (width terms))))
(echo "update.budget")
(check-sat)
(push 1)
(assert (not (and (<= (+ 7 (* 3 quoted) 2 5) (width 0))
    (<= total (width terms2))
    (<= (+ 80 (* 2 total) (* 50 slots2)) 16777216))))
(check-sat)
(pop 1)
; Underpricing a bracketed name by a single doubled character.
(assert (> total (+ (width terms) 272)))
(check-sat)
(pop 1)
