; # x-javascript -- JavaScript on x-lang
;
; ## lib/javascript/promise.x -- Promise and the job queue
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; ECMA-262 6th edition: Promise objects (25.4) and the PromiseJobs queue
; (8.4).  A Promise holds its state in its internal slot:
;
;   #(promise STATUS RESULT FULFILL-REACTIONS REJECT-REACTIONS HANDLED?)
;
; STATUS is pending, fulfilled or rejected.  The reactions, newest first,
; are each #(CAPABILITY KIND HANDLER), KIND fulfill or reject, CAPABILITY
; #(PROMISE RESOLVE REJECT).  HANDLED? is whether a reaction was ever
; added, which is what the host's rejection tracker asks (25.4.1.9).
;
; A job is an x function of no arguments.  The jobs run when the code that
; queued them has finished: javascript-run-jobs runs every job, those the
; jobs queue among them, then answers the reasons of the promises rejected
; meanwhile that no reaction was added to.

(module javascript/promise)
(import x/type/list)
(import x/type/str)
(import x/type/vector)
(import x/core/doors int+ int- int= str->sym)
(import javascript/object
  javascript-undefined javascript-null javascript-object? javascript-object-make javascript-internal javascript-internal-set!
  javascript-callable? javascript-constructor? javascript-call javascript-construct javascript-construct-slot-set!
  javascript-symbol-species javascript-symbol-to-string-tag javascript-intrinsic-set! javascript-define!
  javascript-throw-type)
(import javascript/runtime javascript-get javascript-error-value)
(import javascript/realm
  javascript-flags-method javascript-object-prototype javascript-global-object javascript-native javascript-method!
  javascript-array-of)
(import javascript/builtins javascript-species-getter!)
(import javascript/iterate javascript-get-iterator javascript-iterator-step javascript-iterator-close)
(import javascript/collections javascript-show)

(def %p-key (fn (_ s) (str->sym s)))
(def %p-arg (fn (_ args) (if (null? args) javascript-undefined (first args))))
(def %p-arg2 (fn (_ args) (if (null? args) javascript-undefined (%p-arg (rest args)))))
(def %p-configurable 4)

; (THUNK) as an outcome: (#t . its value), or (#f . the value it threw)
(def %p-try
  (fn (_ thunk) (guard (e (pair #f (javascript-error-value e))) (pair #t (thunk)))))

; The TypeError a throw of MESSAGE makes, as a value
(def %p-type-error
  (fn (_ message) (rest (%p-try (fn (_) (javascript-throw-type message))))))

(def %p-call1 (fn (_ f v) (javascript-call f javascript-undefined (list v))))

; --- the job queue (8.4) ---------------------------------------------------------------------

; #(FRONT BACK): jobs are taken from FRONT, added to BACK, newest first
(def %p-queue (Vector of () ()))

(def %p-enqueue! (fn (_ job) (Vector set! 1 (pair job (Vector ref 1 %p-queue)) %p-queue)))

; The oldest job, nil when there is none
(def %p-dequeue!
  (fn (_)
    (when (null? (Vector ref 0 %p-queue))
      (Vector set! 0 (List reverse (Vector ref 1 %p-queue)) %p-queue)
      (Vector set! 1 () %p-queue))
    (let ((front (Vector ref 0 %p-queue)))
      (if (null? front) ()
        (do (Vector set! 0 (rest front) %p-queue) (first front))))))

; The promises rejected since the queue last ran, newest first
(def %p-rejected (Vector of ()))

; (javascript-run-jobs) -- every queued job run, in order; the reasons of
; the promises rejected meanwhile that are still without a handler
(def javascript-run-jobs
  (fn (self)
    (let ((job (%p-dequeue!)))
      (if (null? job)
        (let ((rejected (List reverse (Vector ref 0 %p-rejected))))
          (Vector set! 0 () %p-rejected)
          (List map (fn (_ s) (Vector ref 2 s))
            (List filter (fn (_ s) (not (Vector ref 5 s))) rejected)))
        (do (job) (self))))))

; --- promise state ---------------------------------------------------------------------------

; O's state, nil when O is not a Promise
(def %p-state-of
  (fn (_ o)
    (let ((s (if (javascript-object? o) (javascript-internal o) ())))
      (if (if (Vector vector? s) (eq? (Vector ref 0 s) (lit promise)) #f) s ()))))

(def %p-promise? (fn (_ o) (not (null? (%p-state-of o)))))

; The reaction R to ARG as a job (25.4.2.1)
(def %p-reaction-job
  (fn (_ r arg)
    (fn (_)
      (let ((cap (Vector ref 0 r)) (h (Vector ref 2 r)))
        (let ((outcome (if (javascript-callable? h)
                         (%p-try (fn (_) (%p-call1 h arg)))
                         (pair (eq? (Vector ref 1 r) (lit fulfill)) arg))))
          (%p-call1 (Vector ref (if (first outcome) 1 2) cap) (rest outcome)))))))

; FulfillPromise and RejectPromise (25.4.1.4, 25.4.1.7): S settled as
; STATUS with VALUE, its reactions of that kind queued
(def %p-settle!
  (fn (_ s status value)
    (let ((reactions (List reverse (Vector ref (if (eq? status (lit fulfilled)) 3 4) s))))
      (Vector set! 1 status s)
      (Vector set! 2 value s)
      (Vector set! 3 () s)
      (Vector set! 4 () s)
      (List for-each (fn (_ r) (%p-enqueue! (%p-reaction-job r value))) reactions))))

(def %p-reject!
  (fn (_ s reason)
    (unless (Vector ref 5 s) (Vector set! 0 (pair s (Vector ref 0 %p-rejected)) %p-rejected))
    (%p-settle! s (lit rejected) reason)))

; The resolution V of the promise P, its state S (25.4.1.3.2): a thenable
; is followed by a job that calls its then
(def %p-resolve!
  (fn (_ p s v)
    (if (eq? v p)
      (%p-reject! s (%p-type-error "Chaining cycle detected for promise #<Promise>"))
      (if (not (javascript-object? v))
        (%p-settle! s (lit fulfilled) v)
        (let ((then (%p-try (fn (_) (javascript-get v (%p-key "then"))))))
          (match
            ((not (first then)) (%p-reject! s (rest then)))
            ((not (javascript-callable? (rest then))) (%p-settle! s (lit fulfilled) v))
            ; PromiseResolveThenableJob (25.4.2.2)
            (#t
              (%p-enqueue!
                (fn (_)
                  (let ((fns (%p-resolving-functions p)))
                    (let ((r (%p-try (fn (_) (javascript-call (rest then) v (list (first fns) (rest fns)))))))
                      (unless (first r) (%p-call1 (rest fns) (rest r))))))))))))))

; CreateResolvingFunctions (25.4.1.3): (RESOLVE . REJECT) of P, which
; between them act once
(def %p-resolving-functions
  (fn (_ p)
    (let ((s (%p-state-of p)) (done (Vector of #f)))
      (let ((once (fn (_ act)
                    (javascript-native "" 1
                      (fn (_ this args)
                        (unless (Vector ref 0 done)
                          (Vector set! 0 #t done)
                          (act (%p-arg args)))
                        javascript-undefined)))))
        (pair (once (fn (_ v) (%p-resolve! p s v)))
              (once (fn (_ reason) (%p-reject! s reason))))))))

; NewPromiseCapability (25.4.1.5): #(PROMISE RESOLVE REJECT), PROMISE made
; by the constructor C
(def %p-capability
  (fn (_ c)
    (unless (javascript-constructor? c)
      (javascript-throw-type (Str8 append (javascript-show c) " is not a constructor")))
    (let ((fns (Vector of javascript-undefined javascript-undefined)))
      (let ((executor
              (javascript-native "" 2
                (fn (_ this args)
                  (unless (if (eq? (Vector ref 0 fns) javascript-undefined) (eq? (Vector ref 1 fns) javascript-undefined) #f)
                    (javascript-throw-type "Promise executor has already been invoked with non-undefined arguments"))
                  (Vector set! 0 (%p-arg args) fns)
                  (Vector set! 1 (%p-arg2 args) fns)
                  javascript-undefined))))
        (let ((p (javascript-construct c (list executor) c)))
          (unless (if (javascript-callable? (Vector ref 0 fns)) (javascript-callable? (Vector ref 1 fns)) #f)
            (javascript-throw-type "Promise resolve or reject function is not callable"))
          (Vector of p (Vector ref 0 fns) (Vector ref 1 fns)))))))

; PerformPromiseThen (25.4.5.3.1): the promise of CAP
(def %p-then!
  (fn (_ s on-fulfilled on-rejected cap)
    (let ((fr (Vector of cap (lit fulfill) on-fulfilled))
          (rr (Vector of cap (lit reject) on-rejected))
          (status (Vector ref 1 s)))
      (match
        ((eq? status (lit pending))
          (do (Vector set! 3 (pair fr (Vector ref 3 s)) s)
              (Vector set! 4 (pair rr (Vector ref 4 s)) s)))
        ((eq? status (lit fulfilled)) (%p-enqueue! (%p-reaction-job fr (Vector ref 2 s))))
        (#t (%p-enqueue! (%p-reaction-job rr (Vector ref 2 s)))))
      (Vector set! 5 #t s)
      (Vector ref 0 cap))))

; SpeciesConstructor (7.3.20) of the promise O
(def %p-species
  (fn (_ o)
    (let ((c (javascript-get o (%p-key "constructor"))))
      (match
        ((eq? c javascript-undefined) %p-promise)
        ((not (javascript-object? c)) (javascript-throw-type "The .constructor property is not an object"))
        (#t
          (let ((s (javascript-get c javascript-symbol-species)))
            (match
              ((if (eq? s javascript-undefined) #t (eq? s javascript-null)) %p-promise)
              ((javascript-constructor? s) s)
              (#t (javascript-throw-type "object.constructor[Symbol.species] is not a constructor")))))))))

(def %p-invoke (fn (_ o name args) (javascript-call (javascript-get o (%p-key name)) o args)))

; --- the constructor (25.4.3) ----------------------------------------------------------------

(def %p-proto (javascript-object-make (lit Object) javascript-object-prototype))
(javascript-intrinsic-set! (lit PromisePrototype) %p-proto)

(def %p-promise
  (javascript-native "Promise" 1
    (fn (_ this args) (javascript-throw-type "Promise constructor cannot be invoked without 'new'"))))

(javascript-construct-slot-set! %p-promise
  (fn (_ args nt)
    (let ((executor (%p-arg args)))
      (unless (javascript-callable? executor)
        (javascript-throw-type (Str8 append "Promise resolver " (javascript-show executor) " is not a function")))
      (let ((proto (javascript-get nt (%p-key "prototype"))))
        (let ((p (javascript-object-make (lit Promise) (if (javascript-object? proto) proto %p-proto))))
          (javascript-internal-set! p (Vector of (lit promise) (lit pending) javascript-undefined () () #f))
          (let ((fns (%p-resolving-functions p)))
            (let ((r (%p-try (fn (_) (javascript-call executor javascript-undefined (list (first fns) (rest fns)))))))
              (unless (first r) (%p-call1 (rest fns) (rest r)))))
          p)))))

(javascript-define! %p-promise (%p-key "prototype") %p-proto 0)
(javascript-define! %p-proto (%p-key "constructor") %p-promise javascript-flags-method)
(javascript-define! javascript-global-object (%p-key "Promise") %p-promise javascript-flags-method)
(javascript-intrinsic-set! (lit Promise) %p-promise)
(javascript-species-getter! %p-promise)

; The constructor C a static method was called on; a TypeError naming WHAT
; when it is not an object
(def %p-receiver
  (fn (_ c what)
    (if (javascript-object? c) c (javascript-throw-type (Str8 append what " called on non-object")))))

; --- Promise.resolve and Promise.reject (25.4.4.5, 25.4.4.4) -----------------------------------

(javascript-method! %p-promise "resolve" 1
  (fn (_ this args)
    (let ((c (%p-receiver this "PromiseResolve")) (x (%p-arg args)))
      (if (if (%p-promise? x) (eq? (javascript-get x (%p-key "constructor")) c) #f) x
        (let ((cap (%p-capability c)))
          (%p-call1 (Vector ref 1 cap) x)
          (Vector ref 0 cap))))))

(javascript-method! %p-promise "reject" 1
  (fn (_ this args)
    (let ((cap (%p-capability (%p-receiver this "PromiseReject"))))
      (%p-call1 (Vector ref 2 cap) (%p-arg args))
      (Vector ref 0 cap))))

; --- Promise.all and Promise.race (25.4.4.1, 25.4.4.3) -----------------------------------------

; Each value of ITERABLE given to (EACH VALUE), under the capability
; CAP; then (DONE).  An error rejects CAP's promise, the iterator closed
; when the error is not its own.
(def %p-each-value
  (fn (_ cap iterable each done)
    (let ((outcome
            (%p-try
              (fn (_)
                (let ((record (javascript-get-iterator iterable)))
                  (let ((go (fn (self)
                              (let ((step (%p-try (fn (_) (javascript-iterator-step record)))))
                                (match
                                  ((not (first step)) (javascript-call (Vector ref 2 cap) javascript-undefined (list (rest step))))
                                  ((null? (rest step)) (done))
                                  (#t
                                    (let ((r (%p-try (fn (_) (each (first (rest step)))))))
                                      (if (first r) (self)
                                        (do (guard (_ ()) (javascript-iterator-close record))
                                            (%p-call1 (Vector ref 2 cap) (rest r)))))))))))
                    (go)))))))
      (unless (first outcome) (%p-call1 (Vector ref 2 cap) (rest outcome)))
      (Vector ref 0 cap))))

(javascript-method! %p-promise "all" 1
  (fn (_ this args)
    (let ((c (%p-receiver this "Promise.all")))
      (let ((cap (%p-capability c))
            ; each value's cell, newest first, and how many are yet to settle
            (cells (Vector of ()))
            (remaining (Vector of 1)))
        (let ((settled
                (fn (_)
                  (Vector set! 0 (int- (Vector ref 0 remaining) 1) remaining)
                  (when (int= (Vector ref 0 remaining) 0)
                    (%p-call1 (Vector ref 1 cap)
                      (javascript-array-of (List map (fn (_ cell) (Vector ref 0 cell)) (List reverse (Vector ref 0 cells)))))))))
          (%p-each-value cap (%p-arg args)
            (fn (_ v)
              (let ((cell (Vector of javascript-undefined)) (called (Vector of #f)))
                (Vector set! 0 (pair cell (Vector ref 0 cells)) cells)
                (Vector set! 0 (int+ (Vector ref 0 remaining) 1) remaining)
                (%p-invoke (%p-invoke c "resolve" (list v)) "then"
                  (list (javascript-native "" 1
                          (fn (_ this args)
                            (unless (Vector ref 0 called)
                              (Vector set! 0 #t called)
                              (Vector set! 0 (%p-arg args) cell)
                              (settled))
                            javascript-undefined))
                        (Vector ref 2 cap)))))
            settled))))))

(javascript-method! %p-promise "race" 1
  (fn (_ this args)
    (let ((c (%p-receiver this "Promise.race")))
      (let ((cap (%p-capability c)))
        (%p-each-value cap (%p-arg args)
          (fn (_ v)
            (%p-invoke (%p-invoke c "resolve" (list v)) "then" (list (Vector ref 1 cap) (Vector ref 2 cap))))
          (fn (_) ()))))))

; --- Promise.prototype (25.4.5) ----------------------------------------------------------------

(javascript-method! %p-proto "then" 2
  (fn (_ this args)
    (let ((s (%p-state-of this)))
      (when (null? s)
        (javascript-throw-type
          (Str8 append "Method Promise.prototype.then called on incompatible receiver " (javascript-show this))))
      (%p-then! s (%p-arg args) (%p-arg2 args) (%p-capability (%p-species this))))))

(javascript-method! %p-proto "catch" 1
  (fn (_ this args) (%p-invoke this "then" (list javascript-undefined (%p-arg args)))))

(javascript-define! %p-proto javascript-symbol-to-string-tag "Promise" %p-configurable)

; --- what console shows ------------------------------------------------------------------------

; (javascript-promise O) -- nil unless O is a Promise; else (STATUS RESULT),
; STATUS pending, fulfilled or rejected
(def javascript-promise
  (fn (_ o)
    (let ((s (%p-state-of o)))
      (if (null? s) () (list (Vector ref 1 s) (Vector ref 2 s))))))

(provide javascript/promise javascript-run-jobs javascript-promise)
