; tds/codec/scalar.blood and time.blood. A packed byte stream places the
; first transmitted byte in its most significant eight bits. Bit-vector
; operations model fixed-width casts, byte stores and loads.
(set-logic QF_BV)
(define-sort U16 () (_ BitVec 16))
(define-sort U24 () (_ BitVec 24))
(define-sort U32 () (_ BitVec 32))
(define-sort U40 () (_ BitVec 40))
(define-sort U64 () (_ BitVec 64))
(define-sort U128 () (_ BitVec 128))

; Store low bytes first. Reconstruct by shifting the later bytes up.
(define-fun put16 ((x U16)) U16
    (concat ((_ extract 7 0) x) ((_ extract 15 8) x)))
(define-fun put24 ((x U24)) U24
    (concat (put16 ((_ extract 15 0) x)) ((_ extract 23 16) x)))
(define-fun put32 ((x U32)) U32
    (concat (put16 ((_ extract 15 0) x)) (put16 ((_ extract 31 16) x))))
(define-fun put40 ((x U40)) U40
    (concat (put32 ((_ extract 31 0) x)) ((_ extract 39 32) x)))
(define-fun put64 ((x U64)) U64
    (concat (put32 ((_ extract 31 0) x)) (put32 ((_ extract 63 32) x))))

(define-fun get16 ((x U16)) U16
    (bvor (bvlshr x #x0008) (bvshl x #x0008)))
(define-fun get24 ((x U24)) U24
    (bvor ((_ zero_extend 8) (get16 ((_ extract 23 8) x))) (bvshl x #x000010)))
(define-fun get32 ((x U32)) U32
    (bvor ((_ zero_extend 16) (get16 ((_ extract 31 16) x)))
          (bvshl ((_ zero_extend 16) (get16 ((_ extract 15 0) x))) #x00000010)))
(define-fun get40 ((x U40)) U40
    (bvor ((_ zero_extend 8) (get32 ((_ extract 39 8) x))) (bvshl x #x0000000020)))
(define-fun get64 ((x U64)) U64
    (bvor ((_ zero_extend 32) (get32 ((_ extract 63 32) x)))
          (bvshl ((_ zero_extend 32) (get32 ((_ extract 31 0) x))) #x0000000000000020)))
(declare-const a U16)
(declare-const b U24)
(declare-const c U32)
(declare-const d U40)
(declare-const e U64)
(declare-const g U128)
(echo "wire.endian")
(check-sat)
(push 1)
(assert (not (and (= a (get16 (put16 a))) (= a (put16 (get16 a)))
                  (= b (get24 (put24 b))) (= b (put24 (get24 b)))
                  (= c (get32 (put32 c))) (= c (put32 (get32 c)))
                  (= d (get40 (put40 d))) (= d (put40 (get40 d)))
                  (= e (get64 (put64 e))) (= e (put64 (get64 e))))))
(check-sat)
(pop 1)
(push 1)
; Mutant drops the highest byte of a five-byte TIME.
(assert (distinct d ((_ zero_extend 8) (get32 ((_ extract 39 8) (put40 d))))))
(check-sat)
(pop 1)

; MONEY puts the high 32-bit word first. Each word is little-endian.
(define-fun money-put ((x U64)) U64 (put64 ((_ rotate_left 32) x)))
(define-fun money-get ((x U64)) U64 ((_ rotate_left 32) (get64 x)))
(define-fun money-layout ((x U64)) U64
    (concat (put32 ((_ extract 63 32) x)) (put32 ((_ extract 31 0) x))))
(echo "wire.money")
(check-sat)
(push 1)
(assert (not (and (= (money-put e) (money-layout e))
                  (= e (money-get (money-put e))) (= e (money-put (money-get e))))))
(check-sat)
(pop 1)
(push 1)
; Mutant encodes MONEY as an ordinary little-endian BIGINT.
(assert (distinct (put64 e) (money-layout e)))
(check-sat)
(pop 1)

; GUID high half consists of three little-endian fields. Its low half
; remains in UUID byte order. The independent layout lists byte positions.
(define-fun guid-put ((x U128)) U128
    (concat (put32 ((_ extract 127 96) x))
            (put16 ((_ extract 95 80) x)) (put16 ((_ extract 79 64) x))
            ((_ extract 63 0) x)))
(define-fun guid-get ((x U128)) U128
    (let ((a64 ((_ zero_extend 32) (get32 ((_ extract 127 96) x))))
          (b64 ((_ zero_extend 48) (get16 ((_ extract 95 80) x))))
          (c64 ((_ zero_extend 48) (get16 ((_ extract 79 64) x))))
          (low (get64 ((_ extract 63 0) x))))
        (concat (bvor (bvshl a64 #x0000000000000020) (bvshl b64 #x0000000000000010) c64)
                (put64 low))))
; The reader loads a complete prefix as one little-endian word. The
; upper half holds the second and third fields in reverse field order.
(define-fun guid-get-packed ((x U128)) U128
    (let ((prefix (get64 ((_ extract 127 64) x)))
          (low (get64 ((_ extract 63 0) x))))
        (concat (bvor (bvshl prefix #x0000000000000020)
                      ((_ zero_extend 32) ((_ rotate_left 16) ((_ extract 63 32) prefix))))
                (put64 low))))
(define-fun guid-layout ((x U128)) U128
    (concat ((_ extract 103 96) x) ((_ extract 111 104) x)
            ((_ extract 119 112) x) ((_ extract 127 120) x)
            ((_ extract 87 80) x) ((_ extract 95 88) x)
            ((_ extract 71 64) x) ((_ extract 79 72) x)
            ((_ extract 63 0) x)))
(echo "wire.guid")
(check-sat)
(push 1)
(assert (not (and (= (guid-put g) (guid-layout g))
                  (= (guid-get-packed g) (guid-get g))
                  (= g (guid-get (guid-put g))) (= g (guid-put (guid-get g))))))
(check-sat)
(pop 1)
(push 1)
; Mutant omits the final byte swap in read_guid.
(assert (distinct (get64 ((_ extract 63 0) (guid-put g))) ((_ extract 63 0) g)))
(check-sat)
(pop 1)

; RETURNVALUE and TYPE_INFO count UTF-16 code units. Check the packed
; offsets in response.saw independently by multiplying the two-byte
; little-endian count. The short form uses only the first byte.
(declare-const name-low (_ BitVec 8))
(declare-const name-high (_ BitVec 8))
(define-fun lo () U64 ((_ zero_extend 56) name-low))
(define-fun hi () U64 ((_ zero_extend 56) name-high))
(define-fun units () U64 (bvadd lo (bvmul (_ bv256 64) hi)))
(define-fun short-body () U64 (bvshl lo (_ bv1 64)))
(define-fun wide-body ((l U64) (h U64)) U64
    (bvor (bvshl l (_ bv1 64)) (bvshl h (_ bv9 64))))
(define-fun info () U64 (bvadd (_ bv11 64) short-body))
(define-fun short-step () U64 (bvor (_ bv1 64) short-body))
(define-fun wide-step () U64 (bvadd (_ bv2 64) (wide-body lo hi)))
(echo "wire.name_bytes")
(push 1)
(assert (and (= name-low #xff) (= name-high #xff)
             (= info (_ bv521 64)) (= short-step (_ bv511 64)) (= wide-step (_ bv131072 64))))
(check-sat)
(pop 1)
(push 1)
(assert (not (and
    (= info (bvadd (_ bv11 64) (bvmul (_ bv2 64) lo)))
    (= short-step (bvadd (_ bv1 64) (bvmul (_ bv2 64) lo)))
    (= wide-step (bvadd (_ bv2 64) (bvmul (_ bv2 64) units)))
    (bvule (_ bv11 64) info) (bvule info (_ bv521 64))
    (bvule (_ bv1 64) short-step) (bvule short-step (_ bv511 64))
    (bvule (_ bv2 64) wide-step) (bvule wide-step (_ bv131072 64)))))
(check-sat)
(pop 1)
(push 1)
; Reversing the length bytes turns a 256-unit name into a one-unit name.
(assert (and (= name-low #x00) (= name-high #x01) (= wide-step (_ bv514 64))
             (= (bvadd (_ bv2 64) (wide-body hi lo)) (_ bv4 64))))
(check-sat)
(pop 1)
