; # x-javascript -- JavaScript on x-lang
;
; ## lib/javascript/generator.x -- generator objects and their steps
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; ECMA-262 6th edition: generator functions (14.4, 25.2), generator
; objects and %GeneratorPrototype% (25.3).  A generator's body is compiled
; to continuation-passing forms (javascript/compile), so running it to its
; next yield is a call that answers a step:
;
;   #(%yield VALUE RESUME RAW?)  suspended at a yield; RESUME, of a mode
;                                (next, throw or return) and a value, goes on
;   #(%done COMPLETION)          the body finished
;   #(%exit COMPLETION)          a protected part of the body finished
;
; RAW? marks a yield* passing its inner iterator's result object on as it
; is.  generator.return(v) raises js-gen-return at the yield, so the
; finally clauses the body is inside run, and the driver takes it as the
; body returning v.

(module javascript/generator)
(import x/type/list)
(import x/type/str)
(import x/type/vector)
(import x/sys/collect collect-tick!)
(import x/type/err)
(import x/core/doors str->sym)
(import javascript/string javascript-string->utf8)
(import javascript/object
  javascript-undefined javascript-nullish? javascript-object? javascript-object-make
  javascript-internal javascript-internal-set! javascript-callable? javascript-call javascript-call-slot-set!
  javascript-intrinsic javascript-intrinsic-set! javascript-throw javascript-throw-type javascript-define!
  javascript-symbol-to-string-tag)
(import javascript/runtime javascript-get javascript-to-string javascript-truthy?)
(import javascript/realm javascript-flags-method javascript-function-prototype javascript-native javascript-method!)
(import javascript/iterate javascript-get-iterator javascript-iterator-close javascript-iterator-result)
; after %IteratorPrototype%
(import javascript/iterators)

(def %gen-key (fn (_ s) (str->sym s)))
(def %gen-key-prototype (%gen-key "prototype"))
(def %gen-key-constructor (%gen-key "constructor"))
(def %gen-key-done (%gen-key "done"))
(def %gen-key-value (%gen-key "value"))
(def %gen-arg (fn (_ args) (if (null? args) javascript-undefined (first args))))

; --- %GeneratorFunction.prototype% and %GeneratorPrototype% (25.2.3, 25.3.1) ---------

(def %gen-function-proto (javascript-object-make (lit Object) javascript-function-prototype))
(def %gen-proto (javascript-object-make (lit Object) (javascript-intrinsic (lit IteratorPrototype))))
(javascript-intrinsic-set! (lit GeneratorPrototype) %gen-proto)
(javascript-define! %gen-function-proto %gen-key-prototype %gen-proto 4)
(javascript-define! %gen-proto %gen-key-constructor %gen-function-proto 4)
(javascript-define! %gen-function-proto javascript-symbol-to-string-tag "GeneratorFunction" 4)
(javascript-define! %gen-proto javascript-symbol-to-string-tag "Generator" 4)

; GeneratorFunction (25.2.1), reached only as a generator function's constructor
(def %gen-function
  (javascript-native "GeneratorFunction" 1
    (fn (_ this args) (javascript-throw-type "GeneratorFunction: making code from text is not implemented yet"))))
(javascript-define! %gen-function %gen-key-prototype %gen-function-proto 0)
(javascript-define! %gen-function-proto %gen-key-constructor %gen-function 4)

; --- generator functions ----------------------------------------------------------

; (javascript-make-generator-function NAME LENGTH CALL) -- a generator
; function (14.4.11): CALL, of this and the arguments, binds the parameters
; and answers the body's start, a function of no arguments.  Its prototype
; property is the generators' prototype; it has no [[Construct]].
(def javascript-make-generator-function
  (fn (_ name length call)
    (let ((f (javascript-object-make (lit Function) %gen-function-proto)))
      (javascript-call-slot-set! f (fn (_ this args) (%gen-object f (call this args))))
      (javascript-define! f (%gen-key "length") length 4)
      (javascript-define! f (%gen-key "name") name 4)
      (javascript-define! f %gen-key-prototype (javascript-object-make (lit Object) %gen-proto) 1)
      (javascript-internal-set! f (lit generator))
      f)))

(def javascript-generator-function?
  (fn (_ f) (if (javascript-callable? f) (eq? (javascript-internal f) (lit generator)) #f)))

; A generator object of F (9.1.14): its state #(generator STATUS STEP),
; STATUS start, suspended, running or done, STEP the start or the resume
(def %gen-object
  (fn (_ f start)
    (let ((p (javascript-get f %gen-key-prototype)))
      (let ((g (javascript-object-make (lit Object) (if (javascript-object? p) p %gen-proto))))
        (javascript-internal-set! g (Vector of (lit generator) (lit start) start))
        g))))

; --- the steps the compiled body takes ---------------------------------------------

(def javascript-gen-done (fn (_ completion) (Vector of (lit %done) completion)))
(def javascript-gen-exit (fn (_ completion) (Vector of (lit %exit) completion)))

; yield VALUE (14.4.14): suspended, then going on to KV with what next sends
(def javascript-gen-yield
  (fn (_ value kv) (Vector of (lit %yield) value (fn (_ mode sent) (%gen-continue mode sent kv)) #f)))

(def %gen-continue
  (fn (_ mode sent kv)
    (match
      ((eq? mode (lit next)) (kv sent))
      ((eq? mode (lit throw)) (javascript-throw sent))
      (#t (Err raise (lit js-gen-return) "generator return" sent)))))

(def javascript-gen-return?
  (fn (_ e) (eq? (guard (_ ()) (Err label e)) (lit js-gen-return))))

; (javascript-gen-protect BODY HANDLER AFTER) -- BODY, a function of no
; arguments answering a step, run with what it raises given to HANDLER, and
; so each time a yield in it is resumed; its exit's completion given to
; AFTER.  HANDLER and AFTER run outside the guard.
(def javascript-gen-protect
  (fn (self body handler after)
    (let ((r (guard (e (pair (lit %raised) e)) (body))))
      (match
        ((pair? r) (handler (rest r)))
        ((eq? (Vector ref 0 r) (lit %yield))
          (let ((resume (Vector ref 2 r)))
            (Vector of (lit %yield) (Vector ref 1 r)
              (fn (_ mode sent) (self (fn (_) (resume mode sent)) handler after))
              (Vector ref 3 r))))
        ((eq? (Vector ref 0 r) (lit %exit)) (after (Vector ref 1 r)))
        (#t r)))))

; yield* ITERABLE (14.4.14): each mode passed to its iterator, each result
; it gives not done passed out as it is, its done value given to KV
(def javascript-gen-delegate
  (fn (_ iterable kv)
    (%gen-delegate-step (javascript-get-iterator iterable) (lit next) javascript-undefined kv)))

(def %gen-method
  (fn (_ o name)
    (let ((m (javascript-get o (%gen-key name))))
      (if (javascript-nullish? m) () m))))

(def %gen-delegate-step
  (fn (_ record mode sent kv)
    (let ((it (first record)))
      (let ((r (match
                 ((eq? mode (lit next)) (javascript-call (rest record) it (list sent)))
                 ((eq? mode (lit throw))
                   (let ((m (%gen-method it "throw")))
                     (if (null? m)
                       (do (javascript-iterator-close record)
                           (javascript-throw-type "The iterator does not provide a 'throw' method"))
                       (javascript-call m it (list sent)))))
                 (#t
                   (let ((m (%gen-method it "return")))
                     (if (null? m) (Err raise (lit js-gen-return) "generator return" sent)
                       (javascript-call m it (list sent))))))))
        (unless (javascript-object? r)
          (javascript-throw-type
            (Str8 append "Iterator result " (javascript-string->utf8 (javascript-to-string r)) " is not an object")))
        (if (javascript-truthy? (javascript-get r %gen-key-done))
          (let ((v (javascript-get r %gen-key-value)))
            (if (eq? mode (lit return)) (Err raise (lit js-gen-return) "generator return" v) (kv v)))
          (Vector of (lit %yield) r (fn (_ mode sent) (%gen-delegate-step record mode sent kv)) #t))))))

; --- the driver (25.3.3) --------------------------------------------------------------

(def %gen-state
  (fn (_ this name)
    (let ((s (if (javascript-object? this) (javascript-internal this) ())))
      (if (if (Vector vector? s) (eq? (Vector ref 0 s) (lit generator)) #f) s
        (javascript-throw-type (Str8 append name " method called on incompatible receiver"))))))

(def %gen-finish!
  (fn (_ s) (Vector set! 1 (lit done) s) (Vector set! 2 () s)))

; STEP, a function of no arguments, run to the body's next yield or its end.
; x collects only where code asks: each step ticks x/sys/collect, which
; collects once the heap has doubled since its last collect.
(def %gen-run
  (fn (_ s step)
    (collect-tick!)
    (Vector set! 1 (lit running) s)
    (let ((r (guard (e (do (%gen-finish! s)
                           (if (javascript-gen-return? e) (Vector of (lit %done) (pair (lit return) (e data))) (error e))))
               (step))))
      (if (eq? (Vector ref 0 r) (lit %yield))
        (do (Vector set! 1 (lit suspended) s)
            (Vector set! 2 (Vector ref 2 r) s)
            (if (Vector ref 3 r) (Vector ref 1 r) (javascript-iterator-result (Vector ref 1 r) #f)))
        (let ((c (Vector ref 1 r)))
          (%gen-finish! s)
          (javascript-iterator-result
            (if (if (pair? c) (eq? (first c) (lit return)) #f) (rest c) javascript-undefined) #t))))))

; GeneratorResume and GeneratorResumeAbrupt (25.3.3.3, 25.3.3.4)
(def %gen-resume
  (fn (_ this name mode value)
    (let ((s (%gen-state this name)))
      (let ((status (Vector ref 1 s)))
        (match
          ((eq? status (lit running)) (javascript-throw-type "Generator is already running"))
          ((if (eq? status (lit start)) (not (eq? mode (lit next))) #f)
            (do (%gen-finish! s) (%gen-resume this name mode value)))
          ((eq? status (lit done))
            (match
              ((eq? mode (lit next)) (javascript-iterator-result javascript-undefined #t))
              ((eq? mode (lit throw)) (javascript-throw value))
              (#t (javascript-iterator-result value #t))))
          ((eq? status (lit start)) (%gen-run s (Vector ref 2 s)))
          (#t (let ((resume (Vector ref 2 s))) (%gen-run s (fn (_) (resume mode value))))))))))

(javascript-method! %gen-proto "next" 1
  (fn (_ this args) (%gen-resume this "next" (lit next) (%gen-arg args))))
(javascript-method! %gen-proto "return" 1
  (fn (_ this args) (%gen-resume this "return" (lit return) (%gen-arg args))))
(javascript-method! %gen-proto "throw" 1
  (fn (_ this args) (%gen-resume this "throw" (lit throw) (%gen-arg args))))

(provide javascript/generator
  javascript-make-generator-function javascript-generator-function?
  javascript-gen-done javascript-gen-exit javascript-gen-yield javascript-gen-return?
  javascript-gen-protect javascript-gen-delegate)
