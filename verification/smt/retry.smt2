; Retry prefixes between consecutive checkpoints of one operation.
; Work means a guarded action such as advance, try_send or read. A poll
; episode can contain any number of EINTR, quiet or stale wake-ups.
; Terminal success and host faults return to the caller, outside this loop.
; The deadline is absolute. Counters and elapsed-time ledgers are ghosts.
(set-logic QF_LIA)
(define-fun maximum () Int 18446744073709551615)
(define-fun tick ((flag Bool)) Int (ite flag 1 0))
(declare-const origin Int)
(declare-const end Int)
(declare-const total Int)
(assert (<= 0 origin end maximum))
(assert (<= 0 total maximum))
(define-fun prefix ((polling Bool) (at Int) (limit Int)
                    (worked Int) (waited Int) (parks Int) (wakes Int)
                    (sent Int) (moves Int)) Bool
    (and (<= origin at maximum) (= limit end)
         (<= 0 worked) (<= 0 waited) (= (+ worked waited) (- at origin))
         (<= 0 wakes parks) (= (- parks wakes) (tick polling))
         (<= 0 moves sent total) (= (= sent 0) (= moves 0))))

; A first park can be the entry checkpoint of a pending connect race.
(declare-const parked Bool)
(echo "retry.initial")
(check-sat)
(push 1)
(assert (not (prefix parked origin end 0 0 (tick parked) 0 0 0)))
(check-sat)
(pop 1)
(push 1)
; Mutant forgets ownership of the initial poll episode.
(assert (and parked (not (prefix parked origin end 0 0 0 0 0 0))))
(check-sat)
(pop 1)

(declare-const now Int)
(declare-const deadline Int)
(declare-const work-ns Int)
(declare-const poll-ns Int)
(declare-const parks Int)
(declare-const wakes Int)
(declare-const sent Int)
(declare-const moves Int)
(assert (prefix parked now deadline work-ns poll-ns parks wakes sent moves))
; Admitted operation with a following sample. Time can stutter or overshoot.
(declare-const later Int)
(assert (and (< now deadline) (<= now later maximum)))
(define-fun elapsed () Int (- later now))
; A retry after work can park, retry directly or advance the write prefix.
; A poll retry can report quiet, interruption, or a fresh event batch.
(declare-const blocked Bool)
(declare-const accepted Int)
(declare-const interrupted Bool)
(declare-const count Int)
(assert (and (<= 0 count maximum) (<= 0 accepted (- total sent))))
(assert (=> (or parked blocked) (= accepted 0)))
; wait_ready ignores all interrupted results. wait_for_attempt explicitly
; clears the vector. A failed host call can have dirtied that vector.
(define-fun events () Int (ite interrupted 0 count))
(define-fun wake () Bool (and parked (> events 0)))
(define-fun park () Bool (and (not parked) blocked))
(define-fun polling () Bool (ite parked (= events 0) blocked))
(define-fun sent-next () Int (+ sent accepted))
(define-fun next-prefix ((limit Int)) Bool
    (prefix polling later limit
        (+ work-ns (ite parked 0 elapsed)) (+ poll-ns (ite parked elapsed 0))
        (+ parks (tick park)) (+ wakes (tick wake))
        sent-next (+ moves (tick (> accepted 0)))))

(echo "retry.step")
(check-sat)
(push 1)
(assert (not (and (next-prefix deadline) (<= sent sent-next)
                  (=> (or parked blocked) (= sent sent-next))
                  (=> (and parked interrupted) (and polling (not wake)))
                  (=> wake (and (not interrupted) (> count 0))))))
(check-sat)
(pop 1)
(push 1)
; Mutant restarts a relative timeout after an interrupted poll.
(assert (and parked interrupted (<= (+ later (- end origin)) maximum)
             (not (next-prefix (+ later (- end origin))))))
(check-sat)
(pop 1)

; wait_ready can return ready before the caller's checkpoint, while
; wait_for_attempt checkpoints before returning. Admission to a *next*
; action always depends on the checkpoint, including a tie at the limit.
(declare-const cancel Bool)
(define-fun stop () Int (ite cancel 2 (ite (>= later deadline) 1 0)))
(define-fun run () Bool (= stop 0))
(define-fun issue () Bool (and run (not polling)))
(define-fun repoll () Bool (and run polling))
(define-fun before-cutoff () Bool (< (+ work-ns poll-ns elapsed) (- end origin)))
(echo "retry.admit")
(check-sat)
(push 1)
(assert (not (and (= (or issue repoll) (and before-cutoff (not cancel)))
                  (not (and issue repoll))
                  (=> (and parked issue) (and (> count 0) (not interrupted)))
                  (=> cancel (= stop 2))
                  (=> (and (not cancel) (not before-cutoff)) (= stop 1)))))
(check-sat)
(pop 1)
(push 1)
; Mutant trusts readiness over the caller's checkpoint.
(assert (and wake (= later end) (not cancel) (not issue)))
(check-sat)
(pop 1)

; Conditional progress only. On any schedule with finite runs of equal
; samples, the number of equal samples still ahead is a finite natural.
; It decreases within a run and has no fixed bound between runs.
(declare-const same-left Int)
(declare-const next-left Int)
(assert (and run (<= 0 same-left) (<= 0 next-left)))
(assert (=> (= now later) (= next-left (- same-left 1))))
(define-fun falls ((prior Int) (fresh Int) (tail Int)) Bool
    (and (<= 1 fresh prior)
         (or (< fresh prior) (and (= fresh prior) (< tail same-left)))))
(echo "retry.progress")
(check-sat)
(push 1)
(assert (not (falls (- deadline now) (- deadline later) next-left)))
(check-sat)
(pop 1)
(push 1)
; Mutant drops the second component by treating an equal sample as a
; strict decrease. The interrupted retry can stutter in available time.
(assert (and parked interrupted (= later now)
             (not (falls (- deadline now) (- deadline later) same-left))))
(check-sat)
(pop 1)
