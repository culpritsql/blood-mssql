; mssql/connection/{channel,health,exchange}.blood.
; One arbitrary observation of a ready session. The buffered TLS read
; may consume control records. "partial" describes the bytes that remain
; after the socket attempt. No fairness or future peer progress is assumed.
(set-logic QF_LIA)
(declare-const packet-idle Bool)
(declare-const buffered Bool)
(declare-const partial Bool)
(declare-const old-input Int)
(declare-const available Int)
(define-fun waiting () Int 0)
(define-fun bytes () Int 1)
(define-fun closed () Int 2)
(define-fun failure () Int 3)
(assert (and (<= waiting old-input failure) (<= waiting available failure)))

; Boundary inspection can skip the buffered read. It never consults the
; socket after a boundary failure, including when a partial packet exists.
(define-fun quiet () Int 0)
(define-fun prefix () Int 1)
(define-fun stale () Int 2)
(define-fun eof () Int 3)
(define-fun broken () Int 4)
(define-fun classify ((progress Int) (next Int)) Int
    (ite (= progress waiting) next
    (ite (= progress bytes) stale (ite (= progress closed) eof broken))))
(define-fun at-socket () Int (classify available (ite partial prefix quiet)))
(define-fun result () Int
    (ite packet-idle (ite buffered (classify old-input at-socket) at-socket) stale))
(define-fun read-socket () Bool (and packet-idle (or (not buffered) (= old-input waiting))))
(define-fun blocked () Bool (and read-socket (= available waiting)))
(define-fun last-read () Int (ite read-socket available old-input))

(echo "health.boundary")
(check-sat)
(push 1)
(assert (not (and
    (= (= result quiet) (and blocked (not partial)))
    (= (= result prefix) (and blocked partial))
    (= (= result stale) (or (not packet-idle) (= last-read bytes)))
    (= (= result eof) (and packet-idle (= last-read closed)))
    (= (= result broken) (and packet-idle (= last-read failure))))))
(check-sat)
(pop 1)
(push 1)
; Looking only at the socket would miss a buffered application record.
(assert (and packet-idle buffered (= old-input bytes) (= at-socket quiet) (= result stale)))
(check-sat)
(pop 1)

; Each trip around wait_until_idle starts from this same guard. A
; successful wait re-enters it and confers no permission to transmit.
(declare-const explicit-probe Bool)
(declare-const active Bool)
(declare-const cancelled Bool)
(declare-const expired Bool)
(define-fun ready () Bool (and active (not cancelled) (not expired)))
(define-fun waiting-for-peer () Bool (and (not explicit-probe) (= result prefix)))
(define-fun may-start () Bool (and (not explicit-probe) (= result quiet) ready))
(define-fun may-return () Bool (and explicit-probe (< result stale)))

(echo "health.gate")
(check-sat)
(push 1)
(assert (not (and
    (=> (or explicit-probe (not ready) partial (not blocked)) (not may-start))
    (= waiting-for-peer (and (not explicit-probe) partial blocked))
    (= may-return (and explicit-probe blocked))
    (=> (and (not explicit-probe) ready blocked) (xor may-start waiting-for-peer)))))
(check-sat)
(pop 1)
(push 1)
; Permitting any blocked read to start a request admits a TLS prefix.
(assert (and (not explicit-probe) ready blocked (not may-start)))
(check-sat)
(pop 1)

; Exclusive ownership from entry to the deferred release of check_idle.
; The pin and admission gates can refuse before the channel is taken.
(declare-const owner Bool)
(declare-const busy Bool)
(declare-const rollback-only Bool)
(declare-const descriptor Int)
(declare-const residue Int)
(assert (>= residue 0))
(assert (= partial (> residue 0)))
(define-fun took () Bool (and owner active (not busy) (not rollback-only) (not cancelled)))
(define-fun retired () Bool (and took (>= result stale)))
(define-fun returned () Bool (and took (not retired)))
(define-fun retained () Bool (or (and owner (not took)) returned))
(define-fun descriptor-after () Int (ite retired 0 descriptor))
(define-fun still-buffered () Int (ite retired 0 residue))
(define-fun tick ((condition Bool)) Int (ite condition 1 0))

(echo "health.release")
(check-sat)
(push 1)
(assert (not (and
    (= (tick owner) (+ (tick retained) (tick retired)))
    (= (tick took) (+ (tick returned) (tick retired)))
    (= retired (and took (not blocked)))
    (=> (or busy rollback-only cancelled) (not took))
    (=> retained (= descriptor descriptor-after))
    (=> (and took (= result prefix)) (and retained (> still-buffered 0)))
    (=> retired (and (= descriptor-after 0) (= still-buffered 0))))))
(check-sat)
(pop 1)
(push 1)
; Keeping the owner after disposing its resources would duplicate it.
(assert (> (+ (tick owner) (tick retired)) (tick owner)))
(check-sat)
(pop 1)

; Short-circuit access to borrowed sets, columns, rows and values. The
; dynamic types and payload beyond a missing entry are unconstrained.
(declare-const sets Int)
(declare-const columns Int)
(declare-const rows Int)
(declare-const cells Int)
(declare-const int-column Bool)
(declare-const int-cell Bool)
(declare-const value Int)
(assert (and (>= sets 0) (>= columns 0) (>= rows 0) (>= cells 0)))
(define-fun load-set () Bool (= sets 1))
(define-fun load-column () Bool (and load-set (= columns 1)))
(define-fun load-row () Bool (and load-column int-column (= rows 1)))
(define-fun load-cell () Bool (and load-row (= cells 1)))
(define-fun accepted () Bool (and load-cell int-cell (= value 1)))
(define-fun present () Bool (and (> sets 0) (> columns 0) (> rows 0) (> cells 0)))
(define-fun has-answer () Bool (and present int-column int-cell (= value 1)))

(echo "health.answer")
(check-sat)
(push 1)
(assert (not (and
    (=> load-set (> sets 0))
    (=> load-column (and (> sets 0) (> columns 0)))
    (=> load-row (and (> sets 0) (> rows 0)))
    (=> load-cell present)
    (= accepted (and has-answer (= (+ sets columns rows cells) 4))))))
(check-sat)
(pop 1)
; Checking only the first entry would accept a second row.
(assert (and has-answer (= sets 1) (= columns 1) (= cells 1) (> rows 1) (not accepted)))
(check-sat)
