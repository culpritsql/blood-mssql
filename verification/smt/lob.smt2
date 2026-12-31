; MS-TDS 2.2.5.5, 2.2.7.4, 2.2.7.15 and 2.2.7.20.
; Integer offsets complement the machine-width and array contracts.
(set-logic QF_LIA)
(define-fun limit () Int 16777216)
(declare-const base Int)
(declare-const available Int)
(assert (<= 0 base available limit))

; The longest TYPE_INFO prefix before names is TEXT or NTEXT (11 bytes).
; Every XML schema, CLR type and legacy table contains at most four names.
(declare-const fields Int)
(declare-const at Int)
(declare-const units Int)
(declare-const short Bool)
(define-fun header () Int (ite short 1 2))
(define-fun body () Int (+ at header))
(define-fun next () Int (+ body (* 2 units)))
(define-fun bounded ((n Int) (p Int)) Bool
    (and (<= 0 n 4) (<= 0 p (+ 11 (* 131072 n)))))
(push 1)
(assert (and (bounded fields at) (< fields 4)
             (<= 0 units (ite short 255 65535))))
(echo "lob.names")
(check-sat)
(push 1)
(assert (not (and (bounded (+ fields 1) next) (< at body)
                  (<= body next 524299) (= (mod (- next body) 2) 0))))
(check-sat)
(pop 1)
(push 1)
; Counting bytes instead of UTF-16 code units cuts a supplementary scalar.
(assert (and (= units 2) (distinct (+ body units) next)))
(check-sat)
(pop 1)

; Each successfully read name commits the whole body. Even a partially
; available final body gives the scanner a definitive end. A visible
; count implies every earlier name already fits.
(define-fun count-end () Int (+ base body))
(define-fun field-end () Int (+ base next))
(define-fun predicted () Bool (<= count-end available))
(define-fun complete () Bool (and predicted (<= units (div (- available count-end) 2))))
(echo "lob.prefix")
(check-sat)
(push 1)
(assert (not (and (= complete (<= field-end available))
                  (=> predicted (<= (+ base at) available))
                  (=> (and predicted (not complete)) (< available field-end)))))
(check-sat)
(pop 1)
(push 1)
; Waiting for the final body before predicting its endpoint delays progress.
(assert (and predicted (< available field-end)))
(check-sat)
(pop 1)
(pop 1)

; The expanded TYPE_INFO visibility check in response.saw names all
; previous prefixes. Let their widths vary independently. This includes
; every actual XML, UDT, IMAGE, TEXT and NTEXT chain. The final count
; is a USHORT. wire.name_bytes checks the packed byte arithmetic.
(declare-const tag Int)
(declare-const xml-flag Int)
(declare-const reported Int)
(declare-const origin Int)
(declare-const fragment Int)
(declare-const short1 Bool)
(declare-const short2 Bool)
(declare-const short3 Bool)
(declare-const word1 Int)
(declare-const word2 Int)
(declare-const word3 Int)
(declare-const word4 Int)
(define-fun xml () Bool (= tag 241))
(define-fun udt () Bool (= tag 240))
(define-fun image () Bool (= tag 34))
(define-fun legacy () Bool (or image (= tag 35) (= tag 99)))
(define-fun parts () Int (ite (> reported 4) 5 reported))
(define-fun named () Bool
    (or (and xml (= xml-flag 1)) udt (and legacy (<= 1 parts 4))))
(define-fun fixed-prefix () Int
    (ite xml 2 (ite udt 3 (ite image 6 (ite legacy 11 1)))))
(define-fun count-limit ((small Bool)) Int (ite small 255 65535))
(define-fun prefix ((small Bool)) Int (ite small 1 2))
(define-fun advance ((pos Int) (small Bool) (n Int)) Int (+ pos (prefix small) (* 2 n)))
(define-fun safe ((pos Int) (small Bool) (end Int)) Bool
    (and (< pos (+ pos (prefix small))) (<= (+ pos (prefix small)) end)
         (<= (- end pos) (ite small 511 131072))))
(define-fun second () Int (advance fixed-prefix short1 word1))
(define-fun third () Int (advance second short2 word2))
(define-fun fourth () Int (advance third short3 word3))
(define-fun last () Int
    (ite xml third (ite udt fourth (ite (<= parts 1) fixed-prefix
        (ite (= parts 2) second (ite (= parts 3) third fourth))))))
; Count preceding bodies independently of the selected cursor. A
; reported count above four is an invalid class, never a fifth name.
(define-fun names () Int
    (ite (and xml (= xml-flag 1)) 3 (ite udt 4 (ite (and legacy (<= reported 4)) reported 0))))
(define-fun previous-size () Int
    (+ (ite (> names 1) (+ (prefix short1) (* 2 word1)) 0)
       (ite (> names 2) (+ (prefix short2) (* 2 word2)) 0)
       (ite (> names 3) (+ (prefix short3) (* 2 word3)) 0)))
(define-fun need () Int (ite named (+ last 2) fixed-prefix))
(define-fun names-end () Int (ite named (advance last false word4) fixed-prefix))
(define-fun compact () Bool (>= fragment need))
(define-fun prior () Bool
    (ite xml (and (> fragment 2) (> fragment second))
    (ite udt (and (> fragment 3) (> fragment second) (> fragment third))
        (and (or (< parts 2) (>= fragment (+ fixed-prefix 2)))
             (or (< parts 3) (>= fragment (+ second 2)))
             (or (< parts 4) (>= fragment (+ third 2)))))))
(define-fun expanded () Bool (and compact (or (not named) prior)))
(push 1)
(assert (and (<= 0 tag 255) (<= 0 xml-flag 255) (<= 0 reported 255)
             (<= 0 origin (+ limit 32767)) (<= 0 fragment 18446744073709551615)
             (<= 0 word1 (count-limit short1)) (<= 0 word2 (count-limit short2))
             (<= 0 word3 (count-limit short3)) (<= 0 word4 65535)))
(echo "lob.name_chain")
(push 1)
; A four-part NTEXT reaches the maximum. Only the last body is missing.
(assert (and (= tag 99) (= reported 4) (= names-end 524299)
             (= fragment need) (< fragment names-end) expanded))
(check-sat)
(pop 1)
(push 1)
(assert (not (and
    (= (= parts 5) (> reported 4))
    (=> (<= reported 4) (= parts reported))
    (= named (> names 0))
    (=> named (= last (+ fixed-prefix previous-size)))
    (safe fixed-prefix short1 second) (safe second short2 third) (safe third short3 fourth)
    (=> named (safe last false names-end))
    (<= fixed-prefix need names-end 524299)
    (<= (+ origin fourth) 18446744073709551615)
    (<= (+ origin names-end) 18446744073709551615)
    (= compact expanded))))
(check-sat)
(pop 1)
(push 1)
; One byte of the final length cannot determine the end of the field.
(assert (and image (= reported 4) (not short1) (not short2) (not short3)
             prior (= fragment (+ last 1)) (not compact)))
(check-sat)
(pop 1)
(pop 1)

; Legacy data has a one-byte pointer length, pointer bytes, an eight-byte
; timestamp and a signed four-byte size. NULL has only its zero octet.
(declare-const pointer Int)
(declare-const size Int)
(declare-const capacity Int)
(assert (<= 0 size 4294967295))
(push 1)
(assert (and (<= 0 pointer 255) (<= 0 capacity 2147483647)))
(define-fun absent () Bool (= pointer 0))
(define-fun first () Int (+ base 1))
(define-fun timestamp-end () Int (+ first pointer 8))
(define-fun payload () Int (+ timestamp-end 4))
(define-fun known () Bool (<= (ite absent first payload) available))
(define-fun over-width () Bool (> size capacity))
(define-fun over-budget () Bool (and (not over-width) (> size limit)))
(define-fun fits () Bool (and (not over-width) (not over-budget)))
(define-fun accepted () Bool (and known (or absent fits)))
(define-fun window () Int (ite absent 1 (+ 13 pointer size)))
(define-fun ready () Bool (and accepted (<= (+ base window) available)))
(define-fun read-ok () Bool (and (<= first available) (or absent
    (and (<= timestamp-end available) (<= payload available) (<= size capacity)
         (<= size limit) (<= size (- available payload))))))
(define-fun cursor () Int
    (ite (> first available) base
    (ite (or absent (> timestamp-end available)) first
    (ite (> payload available) timestamp-end
    (ite read-ok (+ payload size) payload)))))
(echo "lob.cursor")
(check-sat)
(push 1)
(assert (not (and (= ready read-ok) (<= base cursor available)
                  (=> read-ok (= cursor (+ base window)))
                  (=> (and accepted (not ready)) (= cursor payload)))))
(check-sat)
(pop 1)
(push 1)
; Dropping the timestamp exposes eight bytes as the following field.
(assert (and ready (not absent) (distinct cursor (+ base pointer 5 size))))
(check-sat)
(pop 1)

; A signed negative LONGLEN cannot pass a legal nonnegative capacity.
; Width contradictions always take precedence over a local size limit.
(push 1)
(assert (and known (not absent)))
(echo "lob.signed")
(check-sat)
(push 1)
(assert (not (and (=> (>= size 2147483648) over-width)
                  (= over-budget (and (> size limit) (<= size capacity)))
                  (= (not accepted) (or over-width over-budget))
                  (=> (not accepted) (= cursor payload)))))
(check-sat)
(pop 1)
(push 1)
; A premature message limit test would misclassify negative lengths.
(assert (and (>= size 2147483648) (> size limit) (not over-budget)))
(check-sat)
(pop 1)
(pop 1)
(pop 1)

; Compose the PLP invariant (sum of committed payload lengths) with the
; CLR declaration and final fixed-width requirement. Here size denotes
; that sum at termination. A NULL bypasses the body and its equality test.
(declare-const fixed Bool)
(declare-const null-value Bool)
(declare-const measured Bool)
(declare-const hint Int)
(assert (and (<= 0 capacity 65535) (<= 0 hint 18446744073709551613)
             (<= size limit) (=> null-value (= size 0))))
(define-fun large () Bool (= capacity 65535))
(define-fun metadata () Bool (or (<= 1 capacity 8000) (and large (not fixed))))
(define-fun bound () Int (ite large limit capacity))
(define-fun total-ok () Bool (or (not measured) (= hint size)))
(define-fun admitted () Bool
    (and metadata (or null-value (and (or (not measured) (<= hint bound))
         (<= size bound) total-ok (or (not fixed) (= size capacity))))))
(define-fun reference () Bool
    (or (and fixed (<= 1 capacity 8000)
             (or null-value (and total-ok (= size capacity))))
        (and (not fixed) (or large (<= 1 capacity 8000))
             (or null-value (and total-ok (or large (<= size capacity)))))))
(echo "lob.clr")
(check-sat)
(push 1)
(assert (distinct admitted reference))
(check-sat)
(pop 1)
(push 1)
; A fixed CLR value cannot use a variable-length prefix.
(assert (and metadata fixed (not null-value) total-ok (< size capacity)
             (or (not measured) (<= hint capacity)) (not admitted)))
(check-sat)
(pop 1)

(push 1)
(assert (and large (not fixed) (not null-value) total-ok))
(echo "lob.large")
(check-sat)
(push 1)
(assert (not (and admitted (= bound limit) (=> measured (= hint size)))))
(check-sat)
(pop 1)
(push 1)
; The 65535 sentinel does not cap a large UDT at 65535 bytes.
(assert (and (<= (+ size 16) limit) (> size capacity)))
(check-sat)
(pop 1)
(pop 1)
(exit)
