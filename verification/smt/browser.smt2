; MC-SQLR single-instance records. Arithmetic lemmas for protocol.blood,
; transports.blood and std/bytes/ops.blood on the pinned Blood release.
; Lane zero is the first byte of a load. An offset fits in 32 bits because
; the accepted data section is at most 1024 bytes including its terminator.
(set-logic QF_BV)
(define-sort Byte () (_ BitVec 8))
(define-sort Table () (_ BitVec 128))
(define-sort Word () (_ BitVec 32))

; Index zero lives at the least significant end of each byte table.
(define-fun control-low () Table #x03010101010101010101010101010101)
(define-fun control-high () Table #x00000000000000000200000000000101)
(define-fun lookup ((table Table) (index (_ BitVec 4))) Byte
    ((_ extract 7 0) (bvlshr table (bvshl ((_ zero_extend 124) index) (_ bv3 128)))))
(define-fun hit ((b Byte)) Byte
    (bvand (lookup control-low ((_ extract 3 0) b))
           (lookup control-high ((_ extract 7 4) b))))
(define-fun forbidden ((b Byte)) Bool (or (bvult b #x20) (= b #x7f)))

; Any one lane in both halves of a 64-byte stride. A hit in either half
; must survive the combined test, including DEL next to a C0 control.
(declare-const left Byte)
(declare-const right Byte)
(echo "browser.controls")
(check-sat)
(push 1)
(assert (not (and
    (= (distinct (hit left) #x00) (forbidden left))
    (= (distinct (bvor (hit left) (hit right)) #x00)
       (or (forbidden left) (forbidden right))))))
(check-sat)
(pop 1)
(push 1)
; Ignoring the second half misses a single DEL in that half.
(assert (and (= right #x7f) (= (hit left) #x00) (forbidden right)))
(check-sat)
(pop 1)

(define-fun zero () Word (_ bv0 32))
(define-fun one () Word (_ bv1 32))
(define-fun lanes ((width Word)) Word
    (ite (= width (_ bv32 32)) #xffffffff (bvsub (bvshl one width) one)))
(define-fun marked ((mask Word) (i Word)) Bool
    (distinct (bvand mask (bvshl one i)) zero))
(declare-const cursor Word)
(declare-const remaining Word)
(declare-const i Word)
(define-fun maximum () Word (_ bv1024 32))
(define-fun size () Word (bvadd cursor remaining))
(define-fun in-bounds () Bool
    (and (bvule cursor maximum) (bvule remaining maximum) (bvule size maximum)))

; A full forward step extends the prefix by exactly one load or by
; two consecutive 32-byte loads. The same relation covers scalar bytes.
(push 1)
(assert in-bounds)
(declare-const stride Word)
(assert (or (= stride one) (= stride (_ bv16 32))
            (= stride (_ bv32 32)) (= stride (_ bv64 32))))
(assert (and (bvule stride remaining) (bvult i stride)))
(define-fun next () Word (bvadd cursor stride))
(echo "browser.advance")
(check-sat)
(push 1)
(assert (not (and
    (bvule cursor (bvadd cursor i)) (bvult (bvadd cursor i) next)
    (bvule next size) (bvult (bvsub size next) remaining)
    (= remaining (bvadd stride (bvsub size next))))))
(check-sat)
(pop 1)
; A one-byte skip after a full stride can miss the final byte.
(assert (= remaining (bvadd stride one)))
(assert (= (bvadd next one) size))
(check-sat)
(pop 1)

; Tail loads end exactly at the record boundary. Discard the portion
; already inspected. Bits above the logical width are clear.
(push 1)
(assert in-bounds)
(declare-const width Word)
(declare-const loaded Word)
(assert (and (or (= width (_ bv16 32)) (= width (_ bv32 32)))
    (bvule width size) (bvult zero remaining) (bvult remaining width)
    (= (bvand loaded (lanes width)) loaded)))
(define-fun start () Word (bvsub size width))
(define-fun drop () Word (bvsub width remaining))
(define-fun tail () Word (bvlshr loaded drop))
(assert (bvult i remaining))
(echo "browser.overlap")
(check-sat)
(push 1)
(assert (not (and
    (bvult start cursor) (bvult drop width) (= drop (bvsub cursor start))
    (= (bvadd start width) size)
    (bvult (bvadd drop i) width)
    (= (bvadd cursor i) (bvadd start (bvadd drop i)))
    (= (marked tail i) (marked loaded (bvadd drop i)))
    (= (bvand tail (lanes remaining)) tail))))
(check-sat)
(pop 1)
; Discarding one more lane loses a hit at the first unread byte.
(assert (and (= i zero) (= loaded (bvshl one drop))
    (distinct tail zero) (= (bvlshr loaded (bvadd drop one)) zero)))
(check-sat)
(pop 1)

; A nonzero lane mask selects its first matching byte. Model the
; trailing-zero count by five binary steps independent of the oracle.
(define-fun low-clear ((mask Word) (width Word)) Word
    (ite (= (bvand mask (lanes width)) zero) width zero))
(define-fun skip ((mask Word) (count Word) (width Word)) Word
    (bvadd count (low-clear (bvlshr mask count) width)))
(define-fun first ((mask Word)) Word
    (skip mask
        (skip mask (skip mask (skip mask (low-clear mask (_ bv16 32))
            (_ bv8 32)) (_ bv4 32)) (_ bv2 32)) one))
(push 1)
(assert in-bounds)
(declare-const mask Word)
(assert (and (distinct mask zero) (bvule remaining (_ bv32 32))
             (= (bvand mask (lanes remaining)) mask)))
(define-fun index () Word (first mask))
(echo "browser.first")
(check-sat)
(push 1)
(assert (not (and
    (bvult index remaining) (marked mask index)
    (= (bvand mask (lanes index)) zero)
    (= (bvshl one index) (bvand mask (bvneg mask)))
    (bvult (bvadd cursor index) size))))
(check-sat)
(pop 1)
; Selecting the next candidate instead skips the leftmost separator.
(assert (and (distinct (bvand mask (bvsub mask one)) zero)
             (bvult index (first (bvand mask (bvsub mask one))))))
(check-sat)
(pop 1)

; Field parsing receives the first semicolon or the size sentinel.
; A failed field does not consume any byte. Each accepted field removes
; the value AND its separator from the unread suffix without wraparound.
(push 1)
(assert in-bounds)
(declare-const end Word)
(assert (and (bvule cursor end) (bvule end size)))
(define-fun length () Word (bvsub end cursor))
(define-fun ok () Bool
    (and (distinct cursor end) (distinct end size) (bvule length (_ bv255 32))))
(define-fun committed () Word (ite ok (bvadd end one) cursor))
(echo "browser.field")
(check-sat)
(push 1)
(assert (not (and
    (= ok (and (bvult cursor end) (bvult end size)
        (bvult end (bvadd cursor (_ bv256 32)))))
    (=> (not ok) (= committed cursor))
    (=> ok (and
        (bvult cursor committed) (bvule committed size)
        (= end (bvadd cursor length))
        (bvult (bvsub size committed) remaining)
        (= remaining (bvadd (bvadd length one) (bvsub size committed))))))))
(check-sat)
(pop 1)
; Admitting 256 payload bytes consumes a field outside the grammar.
(assert (and (= length (_ bv256 32)) (bvult end size) (not ok)))
(check-sat)
(pop 1)

; Each protocol takes one of seven positions. The TCP tag is one.
; Induction over the low seven bits is valid from the all-clear mask.
; On success, the high bits stay clear by the compiled insertion check.
(define-fun count-bit ((word Byte) (position Byte)) Byte
    (bvand (bvlshr word position) #x01))
(define-fun count ((word Byte)) Byte
    (bvadd (count-bit word #x00) (count-bit word #x01)
        (count-bit word #x02) (count-bit word #x03) (count-bit word #x04)
        (count-bit word #x05) (count-bit word #x06)))
(define-fun has-tcp ((word Byte)) Bool (= (count-bit word #x01) #x01))
(declare-const seen Byte)
(declare-const protocol Byte)
(declare-const block-valid Bool)
(declare-const port (_ BitVec 16))
(declare-const offered (_ BitVec 16))
(define-fun invariant ((set Byte) (choice (_ BitVec 16))) Bool
    (and (bvult set #x80) (bvule (count set) #x07)
        (= (has-tcp set) (distinct choice #x0000))))
(define-fun tcp () Bool (= protocol #x01))
(assert (and (bvult protocol #x07) (invariant seen port)
    (=> (and tcp block-valid) (distinct offered #x0000))))
(define-fun flag () Byte (bvshl #x01 protocol))
(define-fun unique () Bool (= (bvand seen flag) #x00))
(define-fun appended () Byte (bvor seen flag))
(define-fun choice () (_ BitVec 16) (ite tcp offered port))
(define-fun accept () Bool (and unique block-valid))
(define-fun rank ((word Byte)) Byte (bvsub #x07 (count word)))
(echo "browser.transports")
(check-sat)
(push 1)
(assert (not (and
    (invariant #x00 #x0000) (= (rank #x00) #x07)
    (= unique (= (count-bit seen protocol) #x00))
    (=> accept (and (invariant appended choice)
        (= (count appended) (bvadd (count seen) #x01))
        (bvult (rank appended) (rank seen))
        (=> (has-tcp seen) (= choice port))))
    (=> (= (rank seen) #x00) (not accept)))))
(check-sat)
(pop 1)
(push 1)
; A duplicate cannot be allowed to overwrite the port.
(assert (and tcp (has-tcp seen) block-valid (distinct offered port) (not accept)))
(check-sat)
(pop 1)

; Port publication has an independent final guard. Zero represents no
; authorized endpoint, including a rejected block after a valid TCP port.
(declare-const last Bool)
(define-fun endpoint () (_ BitVec 16) (ite (and last accept) choice #x0000))
(echo "browser.publication")
(check-sat)
(push 1)
(assert (not (and
    (= (distinct endpoint #x0000) (and last accept (or tcp (has-tcp seen))))
    (=> (and (distinct endpoint #x0000) (has-tcp seen)) (= endpoint port))
    (=> (and (distinct endpoint #x0000) tcp) (= endpoint offered)))))
(check-sat)
(pop 1)
; Publishing after a malformed final block would use a provisional port.
(assert (and last unique (has-tcp seen) (not block-valid) (distinct port endpoint)))
(check-sat)
