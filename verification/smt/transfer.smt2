; One step of mssql/connection/channel.blood transfer and
; mssql/transport/transport.blood try_send, using exact integer arithmetic.
(set-logic QF_LIA)
(define-fun maximum () Int 18446744073709551615)
(define-fun record () Int 16384)
(define-fun minimum ((a Int) (b Int)) Int (ite (< a b) a b))
(declare-const total Int)
(declare-const packet Int)
(assert (<= 0 total maximum))
; transfer rejects zero. Bulk sends choose the actual packet length,
; which can be shorter than the minimum negotiated packet capacity.
(assert (<= 1 packet 65535))

; lo is a ghost variable recording the last TDS packet start. The
; validated frame is partitioned at multiples of packet with a short tail.
(define-fun window ((lo Int) (sent Int) (hi Int)) Bool
    (and (<= 0 lo sent hi total)
         (or (= lo sent hi 0)
             (= hi (minimum total (+ lo packet))))))
(echo "transfer.initial")
(check-sat)
(push 1)
(assert (not (window 0 0 0)))
(check-sat)
(pop 1)

(declare-const lo Int)
(declare-const sent Int)
(declare-const hi Int)
(assert (window lo sent hi))
(define-fun boundary () Bool (= sent hi))
(define-fun start () Int (ite boundary sent lo))
(define-fun advance () Int (minimum packet (- total sent)))
(define-fun stop () Int (ite boundary (+ hi advance) hi))
(define-fun offered () Int (minimum record (- stop sent)))

; A short write keeps its original packet end. The next interval has
; strictly positive length iff any plaintext remains. All additions fit.
(echo "transfer.offer")
(check-sat)
(push 1)
(assert (not (and (<= 0 (- total sent) maximum)
                  (window start sent stop)
                  (= stop (minimum total (+ start packet)))
                  (<= sent stop total maximum)
                  (<= 0 offered record)
                  (<= (+ sent offered) stop)
                  (= (> offered 0) (< sent total))
                  (=> (not boundary) (= stop hi)))))
(check-sat)
(pop 1)
; Mutant resets the packet window at every retry and can cross its end.
(push 1)
(assert (< lo sent hi total))
(assert (> (+ sent (minimum record advance)) hi))
(check-sat)
(pop 1)

; For any positive count accepted by TLS there is exactly one advancing
; prefix. If more bytes in the same packet remain, its end is unchanged.
(declare-const accepted Int)
(push 1)
(assert (<= 1 accepted offered))
(define-fun next () Int (+ sent accepted))
(echo "transfer.prefix")
(check-sat)
(push 1)
(assert (not (and (window start next stop)
                  (<= 0 sent next stop total maximum)
                  (= (- next sent) accepted)
                  (< (- total next) (- total sent))
                  (=> (< next stop) (< next total))
                  (=> (and (= next stop) (< next total)) (= (- next start) packet)))))
(check-sat)
(pop 1)
; Mutant credits the entire offer after TLS accepts only a prefix.
(push 1)
(assert (> (+ sent offered) next))
(check-sat)
(pop 1)
(pop 1)

; A blocked write delivers zero additional bytes. No adjacent packet
; opens on a retry while the original still has data. A blocked or
; completed flush leaves the plaintext cursor at the exact end.
(push 1)
(define-fun retry-stop () Int (ite (= sent stop) (+ stop advance) stop))
(echo "transfer.retry")
(check-sat)
(push 1)
(assert (not (and (= retry-stop stop)
                  (= offered (minimum record (- retry-stop sent)))
                  (window start sent retry-stop))))
(check-sat)
(pop 1)
; Mutant restarts at the beginning of a partially accepted packet.
(push 1)
(assert (< start sent total))
(check-sat)
(pop 1)
(pop 1)

; An empty input slice requests a ciphertext flush. Completion depends
; on the actual pending bit after that step, even for an empty request.
(declare-const pending Bool)
(define-fun looping () Bool (or (< sent total) pending))
(echo "transfer.flush")
(check-sat)
(push 1)
(assert (not (and (= (not looping) (and (= sent total) (not pending)))
                  (=> (and looping (= offered 0)) (and pending (= sent total)))
                  (=> (= sent total) (and (= stop sent) (= offered 0))))))
(check-sat)
(pop 1)
; Mutant reports completion with queued ciphertext.
(push 1)
(assert (and (= sent total) pending looping))
(check-sat)
(pop 1)
