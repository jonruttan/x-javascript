; # x-javascript -- JavaScript on x-lang
;
; ## lib/javascript/proxy.x -- the Proxy object
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; ECMA-262 6th edition: Proxy (26.2) and the proxy object internal methods
; (9.5).  Each method asks the handler for its trap: with none, the target
; does the work; with one, what the trap answers is held to the invariants
; of 6.1.7.3, and a TypeError worded as V8's says which one it broke.
; javascript/object calls the methods made here for an object that is a
; proxy.  [[Enumerate]], dropped in ES2016 and absent from V8, is not here:
; a for-in asks ownKeys and getOwnPropertyDescriptor.

(module javascript/proxy)
(import x/type/list)
(import x/type/str)
(import x/type/vector)
(import x/core/doors int= int- str->sym)
(import javascript/object
  javascript-undefined javascript-null javascript-undefined? javascript-nullish? javascript-object?
  javascript-symbol? javascript-proto javascript-set-prototype! javascript-extensible? javascript-prevent-extensions!
  javascript-proxy-make javascript-proxy-target javascript-proxy-handler javascript-proxy-method-set!
  javascript-internal-set! javascript-call-slot-set! javascript-construct-slot-set!
  javascript-callable? javascript-constructor? javascript-call javascript-construct javascript-throw-type
  javascript-key-of-string javascript-key->string javascript-own javascript-own-keys javascript-define!
  javascript-data? javascript-prop-value javascript-prop-getter javascript-prop-setter
  javascript-prop-writable? javascript-prop-configurable? javascript-flags-all
  javascript-object-get javascript-object-set! javascript-object-has? javascript-object-delete!)
(import javascript/string javascript-string? javascript-string->utf8)
(import javascript/runtime
  javascript-get javascript-truthy? javascript-same-value? javascript-key->text javascript-show)
(import javascript/realm
  javascript-flags-method javascript-global-object javascript-object-new javascript-native javascript-method!
  javascript-array-of javascript-array-list)
(import javascript/builtins
  javascript-to-descriptor javascript-from-descriptor javascript-prop-descriptor javascript-descriptor-prop
  javascript-descriptor-fits? javascript-define-own!)

(def %proxy-arg (fn (self args i) (if (null? args) javascript-undefined (if (int= i 0) (first args) (self (rest args) (int- i 1))))))

; A property key as a trap is given it: a String or a Symbol
(def %proxy-key (fn (_ k) (if (symbol? k) (javascript-key->string k) k)))
(def %proxy-name (fn (_ k) (javascript-string->utf8 (javascript-key->text k))))

(def %proxy-same-key? (fn (_ k keys) (List any? (fn (_ x) (eq? x k)) keys)))

; Is own property P, or nil, one that is there for good?
(def %proxy-fixed? (fn (_ p) (if (null? p) #f (not (javascript-prop-configurable? p)))))

; A TypeError about what the trap NAME answered
(def %proxy-broken
  (fn (_ name . texts)
    (javascript-throw-type
      (Str8 append "'" name "' on proxy: " (List fold (fn (_ acc t) (Str8 append acc t)) "" texts)))))

; The proxy O's method NAME (9.5.1 to 9.5.14, steps 1 to 7): PASS given the
; target when the handler has no such trap; else ASK given the target and
; TRAP, an x function that calls the trap with the target and a list
(def %proxy-method
  (fn (_ o name pass ask)
    (let ((target (javascript-proxy-target o)) (handler (javascript-proxy-handler o)))
      (when (null? handler)
        (javascript-throw-type (Str8 append "Cannot perform '" name "' on a proxy that has been revoked")))
      (let ((trap (javascript-get handler (str->sym name))))
        (match
          ((javascript-nullish? trap) (pass target))
          ((javascript-callable? trap)
            (ask target (fn (_ args) (javascript-call trap handler (pair target args)))))
          (#t
            (javascript-throw-type
              (Str8 append "'" (javascript-show trap) "' returned for property '" name "' of object '" (javascript-show handler)
                "' is not a function"))))))))

; --- the prototype and extensibility ----------------------------------------------

; [[GetPrototypeOf]] (9.5.1)
(javascript-proxy-method-set! (lit getPrototypeOf)
  (fn (_ o)
    (%proxy-method o "getPrototypeOf" javascript-proto
      (fn (_ target trap)
        (let ((p (trap ())))
          (unless (if (javascript-object? p) #t (eq? p javascript-null))
            (%proxy-broken "getPrototypeOf" "trap returned neither object nor null"))
          (unless (if (javascript-extensible? target) #t (eq? p (javascript-proto target)))
            (%proxy-broken "getPrototypeOf" "proxy target is non-extensible but the trap did not return its actual prototype"))
          p)))))

; [[SetPrototypeOf]] (9.5.2)
(javascript-proxy-method-set! (lit setPrototypeOf)
  (fn (_ o p)
    (%proxy-method o "setPrototypeOf" (fn (_ target) (javascript-set-prototype! target p))
      (fn (_ target trap)
        (if (not (javascript-truthy? (trap (list p)))) #f
          (do (unless (if (javascript-extensible? target) #t (eq? p (javascript-proto target)))
                (%proxy-broken "setPrototypeOf" "trap returned truish for setting a new prototype on the non-extensible proxy target"))
              #t))))))

; [[IsExtensible]] (9.5.3)
(javascript-proxy-method-set! (lit isExtensible)
  (fn (_ o)
    (%proxy-method o "isExtensible" javascript-extensible?
      (fn (_ target trap)
        (let ((r (javascript-truthy? (trap ()))) (extensible (javascript-extensible? target)))
          (unless (eq? r extensible)
            (%proxy-broken "isExtensible" "trap result does not reflect extensibility of proxy target (which is '"
              (if extensible "true" "false") "')"))
          r)))))

; [[PreventExtensions]] (9.5.4)
(javascript-proxy-method-set! (lit preventExtensions)
  (fn (_ o)
    (%proxy-method o "preventExtensions" javascript-prevent-extensions!
      (fn (_ target trap)
        (let ((r (javascript-truthy? (trap ()))))
          (when (if r (javascript-extensible? target) #f)
            (%proxy-broken "preventExtensions" "trap returned truish but the proxy target is extensible"))
          r)))))

; --- own properties ---------------------------------------------------------------

; [[GetOwnProperty]] (9.5.5): a property made of what the trap answered
(javascript-proxy-method-set! (lit getOwnPropertyDescriptor)
  (fn (_ o k)
    (%proxy-method o "getOwnPropertyDescriptor" (fn (_ target) (javascript-own target k))
      (fn (_ target trap)
        (let ((r (trap (list (%proxy-key k)))) (name (%proxy-name k))
              (broken (fn (_ a b) (%proxy-broken "getOwnPropertyDescriptor" a " for property '" (%proxy-name k) "' " b))))
          (unless (if (javascript-object? r) #t (javascript-undefined? r))
            (%proxy-broken "getOwnPropertyDescriptor" "trap returned neither object nor undefined for property '" name "'"))
          (let ((old (javascript-own target k)))
            (if (javascript-undefined? r)
              (do (when (%proxy-fixed? old)
                    (broken "trap returned undefined" "which is non-configurable in the proxy target"))
                  (unless (if (null? old) #t (javascript-extensible? target))
                    (broken "trap returned undefined" "which exists in the non-extensible proxy target"))
                  ())
              (let ((extensible (javascript-extensible? target)))
                (let ((p (javascript-descriptor-prop (javascript-to-descriptor r) ())))
                  (unless (javascript-descriptor-fits? extensible (javascript-prop-descriptor p) old)
                    (broken "trap returned descriptor" "that is incompatible with the existing property in the proxy target"))
                  (when (%proxy-fixed? p)
                    (unless (%proxy-fixed? old)
                      (broken "trap reported non-configurability" "which is either non-existent or configurable in the proxy target"))
                    (when (if (javascript-data? p) (if (javascript-prop-writable? p) #f (javascript-prop-writable? old)) #f)
                      (broken "trap reported non-configurable and non-writable"
                        "which is non-configurable, writable in the proxy target")))
                  p)))))))))

; [[DefineOwnProperty]] (9.5.6)
(javascript-proxy-method-set! (lit defineProperty)
  (fn (_ o k d)
    (%proxy-method o "defineProperty" (fn (_ target) (javascript-define-own! target k d))
      (fn (_ target trap)
        (if (not (javascript-truthy? (trap (list (%proxy-key k) (javascript-from-descriptor d))))) #f
          (let ((old (javascript-own target k)) (fixing (eq? (Vector ref 5 d) #f))
                (broken (fn (_ a b) (%proxy-broken "defineProperty" "trap returned truish for " a " property '" (%proxy-name k) "' " b))))
            (when (null? old)
              (unless (javascript-extensible? target)
                (broken "adding" " to the non-extensible proxy target")))
            (unless (if (null? old) #t (javascript-descriptor-fits? #t d old))
              (broken "adding" " that is incompatible with the existing property in the proxy target"))
            (when (if fixing (not (%proxy-fixed? old)) #f)
              (broken "defining non-configurable" "which is either non-existent or configurable in the proxy target"))
            (when (if (%proxy-fixed? old)
                    (if (javascript-data? old) (if (javascript-prop-writable? old) (eq? (Vector ref 1 d) #f) #f) #f)
                    #f)
              (broken "defining non-configurable"
                "which cannot be non-writable, unless there exists a corresponding non-configurable, non-writable own property of the target object."))
            #t))))))

; [[HasProperty]] (9.5.7)
(javascript-proxy-method-set! (lit has)
  (fn (_ o k)
    (%proxy-method o "has" (fn (_ target) (javascript-object-has? target k))
      (fn (_ target trap)
        (let ((r (javascript-truthy? (trap (list (%proxy-key k))))))
          (unless r
            (let ((old (javascript-own target k)))
              (when (%proxy-fixed? old)
                (%proxy-broken "has" "trap returned falsish for property '" (%proxy-name k)
                  "' which exists in the proxy target as non-configurable"))
              (unless (if (null? old) #t (javascript-extensible? target))
                (%proxy-broken "has" "trap returned falsish for property '" (%proxy-name k) "' but the proxy target is not extensible"))))
          r)))))

; [[Get]] (9.5.8)
(javascript-proxy-method-set! (lit get)
  (fn (_ o k receiver)
    (%proxy-method o "get" (fn (_ target) (javascript-object-get target k receiver))
      (fn (_ target trap)
        (let ((v (trap (list (%proxy-key k) receiver))) (old (javascript-own target k)))
          (when (%proxy-fixed? old)
            (if (javascript-data? old)
              (unless (if (javascript-prop-writable? old) #t (javascript-same-value? v (javascript-prop-value old)))
                (%proxy-broken "get" "property '" (%proxy-name k)
                  "' is a read-only and non-configurable data property on the proxy target but the proxy did not return its actual value (expected '"
                  (javascript-show (javascript-prop-value old)) "' but got '" (javascript-show v) "')"))
              (unless (if (javascript-undefined? (javascript-prop-getter old)) (javascript-undefined? v) #t)
                (%proxy-broken "get" "property '" (%proxy-name k)
                  "' is a non-configurable accessor property on the proxy target and does not have a getter function, but the trap did not return 'undefined' (got '"
                  (javascript-show v) "')"))))
          v)))))

; [[Set]] (9.5.9)
(javascript-proxy-method-set! (lit set)
  (fn (_ o k v receiver)
    (%proxy-method o "set" (fn (_ target) (javascript-object-set! target k v receiver))
      (fn (_ target trap)
        (if (not (javascript-truthy? (trap (list (%proxy-key k) v receiver)))) #f
          (let ((old (javascript-own target k)))
            (when (%proxy-fixed? old)
              (if (javascript-data? old)
                (unless (if (javascript-prop-writable? old) #t (javascript-same-value? v (javascript-prop-value old)))
                  (%proxy-broken "set" "trap returned truish for property '" (%proxy-name k)
                    "' which exists in the proxy target as a non-configurable and non-writable data property with a different value"))
                (when (javascript-undefined? (javascript-prop-setter old))
                  (%proxy-broken "set" "trap returned truish for property '" (%proxy-name k)
                    "' which exists in the proxy target as a non-configurable and non-writable accessor property without a setter"))))
            #t))))))

; The end of an ordinary [[Set]] whose receiver is the proxy O (9.1.9, step
; 4): O's own KEY given the value V, or made
(javascript-proxy-method-set! (lit receive)
  (fn (_ o k v)
    (let ((old (javascript-own o k)))
      (match
        ((null? old) (javascript-define-own! o k (Vector of v #t () () #t #t)))
        ((not (javascript-data? old)) #f)
        ((not (javascript-prop-writable? old)) #f)
        (#t (javascript-define-own! o k (Vector of v () () () () ())))))))

; [[Delete]] (9.5.10); a target that is not extensible keeps its properties
; (ES2020)
(javascript-proxy-method-set! (lit deleteProperty)
  (fn (_ o k)
    (%proxy-method o "deleteProperty" (fn (_ target) (javascript-object-delete! target k))
      (fn (_ target trap)
        (if (not (javascript-truthy? (trap (list (%proxy-key k))))) #f
          (let ((old (javascript-own target k)))
            (when (%proxy-fixed? old)
              (%proxy-broken "deleteProperty" "trap returned truish for property '" (%proxy-name k)
                "' which is non-configurable in the proxy target"))
            (unless (if (null? old) #t (javascript-extensible? target))
              (%proxy-broken "deleteProperty" "trap returned truish for property '" (%proxy-name k)
                "' but the proxy target is non-extensible"))
            #t))))))

; What the ownKeys trap answered, as keys: Strings and Symbols, each once
; (ES2018)
(def %proxy-key-list
  (fn (_ r)
    (unless (javascript-object? r) (javascript-throw-type "CreateListFromArrayLike called on non-object"))
    (List reverse
      (List fold
        (fn (_ acc v)
          (let ((k (match
                     ((javascript-string? v) (javascript-key-of-string v))
                     ((javascript-symbol? v) v)
                     (#t (javascript-throw-type (Str8 append (javascript-show v) " is not a valid property name"))))))
            (when (%proxy-same-key? k acc) (%proxy-broken "ownKeys" "trap returned duplicate entries"))
            (pair k acc)))
        () (javascript-array-list r)))))

; [[OwnPropertyKeys]] (9.5.12)
(javascript-proxy-method-set! (lit ownKeys)
  (fn (_ o)
    (%proxy-method o "ownKeys" javascript-own-keys
      (fn (_ target trap)
        (let ((keys (%proxy-key-list (trap ()))))
          (let ((extensible (javascript-extensible? target)) (theirs (javascript-own-keys target)))
            ; the keys that must be among them: the fixed ones, or every one
            ; of a target that is not extensible
            (List for-each
              (fn (_ k)
                (when (if extensible (%proxy-fixed? (javascript-own target k)) #t)
                  (unless (%proxy-same-key? k keys)
                    (%proxy-broken "ownKeys" "trap result did not include '" (%proxy-name k) "'"))))
              theirs)
            (unless (if extensible #t (List all? (fn (_ k) (%proxy-same-key? k theirs)) keys))
              (%proxy-broken "ownKeys" "trap returned extra keys but proxy target is non-extensible"))
            keys))))))

; --- calls ------------------------------------------------------------------------

; [[Call]] (9.5.13)
(def %proxy-call
  (fn (_ o)
    (fn (_ this args)
      (%proxy-method o "apply" (fn (_ target) (javascript-call target this args))
        (fn (_ target trap) (trap (list this (javascript-array-of args))))))))

; [[Construct]] (9.5.14)
(def %proxy-construct
  (fn (_ o)
    (fn (_ args nt)
      (%proxy-method o "construct" (fn (_ target) (javascript-construct target args nt))
        (fn (_ target trap)
          (let ((r (trap (list (javascript-array-of args) nt))))
            (unless (javascript-object? r)
              (%proxy-broken "construct" "trap returned non-object ('" (javascript-show r) "')"))
            r))))))

; --- the constructor (26.2.1, 26.2.2) -----------------------------------------------

; ProxyCreate (9.5.15): callable, and a constructor, as its target is
(def %proxy-create
  (fn (_ target handler)
    (unless (if (javascript-object? target) (javascript-object? handler) #f)
      (javascript-throw-type "Cannot create proxy with a non-object as target or handler"))
    (let ((o (javascript-proxy-make target handler)))
      (when (javascript-callable? target) (javascript-call-slot-set! o (%proxy-call o)))
      (when (javascript-constructor? target) (javascript-construct-slot-set! o (%proxy-construct o)))
      o)))

(def %proxy-proxy
  (javascript-native "Proxy" 2 (fn (_ this args) (javascript-throw-type "Constructor Proxy requires 'new'"))))
(javascript-construct-slot-set! %proxy-proxy (fn (_ args nt) (%proxy-create (%proxy-arg args 0) (%proxy-arg args 1))))
(javascript-define! javascript-global-object (str->sym "Proxy") %proxy-proxy javascript-flags-method)

(javascript-method! %proxy-proxy "revocable" 2
  (fn (_ this args)
    (let ((o (%proxy-create (%proxy-arg args 0) (%proxy-arg args 1))) (r (javascript-object-new)))
      (javascript-define! r (str->sym "proxy") o javascript-flags-all)
      (javascript-define! r (str->sym "revoke")
        (javascript-native "" 0
          (fn (_ this args) (javascript-internal-set! o (Vector of (lit proxy) () ())) javascript-undefined))
        javascript-flags-all)
      r)))

(provide javascript/proxy)
