; # x-javascript -- JavaScript on x-lang
;
; ## lib/javascript/reflect.x -- the Reflect object
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; ECMA-262 6th edition: Reflect (26.1), the object internal methods as
; functions.  Each takes its target as it is, where Object's functions make
; one with ToObject, and answers with a Boolean where an Object function
; would throw.  Reflect.enumerate, dropped in ES2016 and absent from V8, is
; not here.

(module javascript/reflect)
(import x/type/list)
(import x/type/str)
(import x/core/doors int- int< int= str->sym)
(import javascript/object
  javascript-undefined javascript-null javascript-object? javascript-object-make javascript-proto javascript-proto-set!
  javascript-extensible? javascript-prevent-extensions! javascript-own-keys javascript-key->string
  javascript-object-get javascript-object-set! javascript-object-has? javascript-object-delete!
  javascript-call javascript-construct javascript-callable? javascript-constructor?
  javascript-throw-type javascript-define! javascript-symbol-to-string-tag)
(import javascript/runtime javascript-to-key javascript-typeof)
(import javascript/realm
  javascript-flags-method javascript-object-prototype javascript-global-object javascript-method! javascript-array-of
  javascript-array-list)
(import javascript/builtins javascript-define-property! javascript-descriptor-of)
(import javascript/collections javascript-show)

(def %r-arg (fn (self args i) (if (null? args) javascript-undefined (if (int= i 0) (first args) (self (rest args) (int- i 1))))))

(def %r-reflect (javascript-object-make (lit Object) javascript-object-prototype))
(javascript-define! javascript-global-object (str->sym "Reflect") %r-reflect javascript-flags-method)
(javascript-define! %r-reflect javascript-symbol-to-string-tag "Reflect" 4)

; Reflect.NAME, its LENGTH, whose first argument must be an object: CALL
; given it and the rest
(def %r-method!
  (fn (_ name length call)
    (javascript-method! %r-reflect name length
      (fn (_ this args)
        (let ((target (%r-arg args 0)))
          (unless (javascript-object? target)
            (javascript-throw-type (Str8 append "Reflect." name " called on non-object")))
          (call target (rest args)))))))

; A receiver given or, when there is none, the target
(def %r-receiver (fn (_ target args i) (if (int< i (List length args)) (%r-arg args i) target)))

; CreateListFromArrayLike (7.3.17)
(def %r-list
  (fn (_ v)
    (if (javascript-object? v) (javascript-array-list v)
      (javascript-throw-type "CreateListFromArrayLike called on non-object"))))

(%r-method! "get" 2
  (fn (_ target args) (javascript-object-get target (javascript-to-key (%r-arg args 0)) (%r-receiver target args 1))))
(%r-method! "set" 3
  (fn (_ target args)
    (javascript-object-set! target (javascript-to-key (%r-arg args 0)) (%r-arg args 1) (%r-receiver target args 2))))
(%r-method! "has" 2
  (fn (_ target args) (javascript-object-has? target (javascript-to-key (%r-arg args 0)))))
(%r-method! "deleteProperty" 2
  (fn (_ target args) (javascript-object-delete! target (javascript-to-key (%r-arg args 0)))))
(%r-method! "defineProperty" 3
  (fn (_ target args) (javascript-define-property! target (javascript-to-key (%r-arg args 0)) (%r-arg args 1) #f)))
(%r-method! "getOwnPropertyDescriptor" 2
  (fn (_ target args) (javascript-descriptor-of target (javascript-to-key (%r-arg args 0)))))
(%r-method! "ownKeys" 1
  (fn (_ target args)
    (javascript-array-of (List map (fn (_ k) (if (symbol? k) (javascript-key->string k) k)) (javascript-own-keys target)))))
(%r-method! "getPrototypeOf" 1 (fn (_ target args) (javascript-proto target)))
(%r-method! "isExtensible" 1 (fn (_ target args) (javascript-extensible? target)))
(%r-method! "preventExtensions" 1 (fn (_ target args) (javascript-prevent-extensions! target) #t))

; OrdinarySetPrototypeOf (9.1.2): #f when TARGET is not extensible or when
; PROTO has TARGET among its prototypes
(%r-method! "setPrototypeOf" 2
  (fn (_ target args)
    (let ((proto (%r-arg args 0)))
      (unless (if (javascript-object? proto) #t (eq? proto javascript-null))
        (javascript-throw-type
          (Str8 append "Object prototype may only be an Object or null: " (javascript-show proto))))
      (match
        ((same? proto (javascript-proto target)) #t)
        ((not (javascript-extensible? target)) #f)
        ((let ((cycle? (fn (self p) (if (eq? p javascript-null) #f (if (same? p target) #t (self (javascript-proto p)))))))
           (cycle? proto))
          #f)
        (#t (do (javascript-proto-set! target proto) #t))))))

; What V8 says a value is that apply was called on
(def %r-kind
  (fn (_ v)
    (match
      ((eq? v javascript-undefined) "undefined")
      ((eq? v javascript-null) "null")
      ((javascript-object? v) "an object")
      (#t (Str8 append "a " (javascript-typeof v))))))

(javascript-method! %r-reflect "apply" 3
  (fn (_ this args)
    (let ((f (%r-arg args 0)))
      (unless (javascript-callable? f)
        (javascript-throw-type
          (Str8 append "Function.prototype.apply was called on " (javascript-show f) ", which is " (%r-kind f) " and not a function")))
      (javascript-call f (%r-arg args 1) (%r-list (%r-arg args 2))))))

(javascript-method! %r-reflect "construct" 2
  (fn (_ this args)
    (let ((f (%r-arg args 0)))
      (let ((nt (if (int< 2 (List length args)) (%r-arg args 2) f)))
        (unless (javascript-constructor? f) (javascript-throw-type (Str8 append (javascript-show f) " is not a constructor")))
        (unless (javascript-constructor? nt) (javascript-throw-type (Str8 append (javascript-show nt) " is not a constructor")))
        (javascript-construct f (%r-list (%r-arg args 1)) nt)))))

(provide javascript/reflect)
