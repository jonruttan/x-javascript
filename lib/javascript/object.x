; # x-javascript -- JavaScript on x-lang
;
; ## lib/javascript/object.x -- the language's values and objects
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; The ECMAScript language types (6.1) as x values:
;
;   Undefined, Null   one value each, of a type of its own
;   Boolean           #t and #f
;   Number            javascript/number
;   String            javascript/string
;   Symbol            a JS-SYMBOL, its description inside
;   Object            a JS-OBJECT around a vector of its slots:
;                     #(CLASS PROTO PROPS EXTENSIBLE? CALL CONSTRUCT INTERNAL WEAK)
;
; CLASS names what kind of object it is (Object, Function, Array, Error, ...),
; PROTO is [[Prototype]], an object or null.  PROPS lists the own properties
; newest first, each (KEY . PROP): a data property is #(VALUE FLAGS), an
; accessor #(GET SET FLAGS), FLAGS the writable (1), enumerable (2) and
; configurable (4) bits.  CALL is [[Call]], an x function of THIS and the
; argument list; CONSTRUCT is [[Construct]], an x function of the argument
; list and the new target; either is nil where the object has none.  WEAK
; lists the entries of the WeakMaps and WeakSets the object is a key of,
; each (TABLE . VALUE), so that an entry goes when its key does.
;
; A Proxy (9.5) is a JS-OBJECT of class Proxy whose PROTO is nil and whose
; PROPS stay empty, so an ordinary object's property is found before a proxy
; is asked about: a miss, and nothing else, looks at PROTO and goes to the
; proxy's method.  javascript/proxy makes those methods.
;
; A property key is an x symbol for a String key -- the same symbol however
; the string was built -- and the JS-SYMBOL itself for a Symbol key.
;
; The language's errors are raised as x errors labelled with their kind,
; js-type, js-range, js-reference or js-syntax, their message the text.  A
; value a program throws is raised labelled js-throw, the value its data.
; A catch makes the Error object a kind names (javascript/runtime).

(module javascript/object)
(import x/type/list)
(import x/type/str)
(import x/type/vector)
(import x/type/dict)
(import x/type/err)
(import x/core/doors int+ int- int* int< int= int& int| int>> int<< str-byte-len str-byte-sub str->sym type-make type-make-instance type?)
(import x/sys/collect collect-tick!)
(import javascript/bytes javascript-byte-at)
(import javascript/string javascript-string? javascript-string-units javascript-string-of-units)

; --- Undefined, Null, Symbol -------------------------------------------------

(def %js-undefined-t (type-make "JS-UNDEFINED" (list (pair (lit write) (fn (_ self) (display "undefined"))))))
(def %js-null-t (type-make "JS-NULL" (list (pair (lit write) (fn (_ self) (display "null"))))))
(def javascript-undefined (type-make-instance %js-undefined-t (list (lit undefined))))
(def javascript-null (type-make-instance %js-null-t (list (lit null))))
(def javascript-undefined? (fn (_ x) (eq? x javascript-undefined)))
(def javascript-null? (fn (_ x) (eq? x javascript-null)))
; undefined or null: what has no properties
(def javascript-nullish? (fn (_ x) (if (eq? x javascript-undefined) #t (eq? x javascript-null))))

(def %js-symbol-t (type-make "JS-SYMBOL" (list (pair (lit write) (fn (_ self) (display "#<symbol>"))))))
(def javascript-symbol? (fn (_ x) (type? x %js-symbol-t)))
; A Symbol is its own cell, whatever its description: no two are one
(def javascript-symbol-make (fn (_ description) (type-make-instance %js-symbol-t (Vector of description))))
(def javascript-symbol-description (fn (_ s) (Vector ref 0 (first s))))

; The well-known symbols (6.1.5.1)
(def javascript-symbol-has-instance (javascript-symbol-make "Symbol.hasInstance"))
(def javascript-symbol-is-concat-spreadable (javascript-symbol-make "Symbol.isConcatSpreadable"))
(def javascript-symbol-iterator (javascript-symbol-make "Symbol.iterator"))
(def javascript-symbol-match (javascript-symbol-make "Symbol.match"))
(def javascript-symbol-replace (javascript-symbol-make "Symbol.replace"))
(def javascript-symbol-search (javascript-symbol-make "Symbol.search"))
(def javascript-symbol-species (javascript-symbol-make "Symbol.species"))
(def javascript-symbol-split (javascript-symbol-make "Symbol.split"))
(def javascript-symbol-to-primitive (javascript-symbol-make "Symbol.toPrimitive"))
(def javascript-symbol-to-string-tag (javascript-symbol-make "Symbol.toStringTag"))
(def javascript-symbol-unscopables (javascript-symbol-make "Symbol.unscopables"))

; --- objects -----------------------------------------------------------------

(def %js-object-t (type-make "JS-OBJECT" (list (pair (lit write) (fn (_ self) (display "#<object>"))))))
(def javascript-object? (fn (_ x) (type? x %js-object-t)))

(def javascript-object-make
  (fn (_ class proto)
    (type-make-instance %js-object-t (Vector of class proto () #t () () () ()))))

(def javascript-class (fn (_ o) (Vector ref 0 (first o))))
(def %js-proto (fn (_ o) (Vector ref 1 (first o))))
(def javascript-proto-set! (fn (_ o p) (Vector set! 1 p (first o))))
(def %js-props (fn (_ o) (Vector ref 2 (first o))))
(def %js-props-set! (fn (_ o ps) (Vector set! 2 ps (first o))))
(def javascript-call-slot (fn (_ o) (Vector ref 4 (first o))))
(def javascript-call-slot-set! (fn (_ o f) (Vector set! 4 f (first o))))
(def javascript-construct-slot (fn (_ o) (Vector ref 5 (first o))))
(def javascript-construct-slot-set! (fn (_ o f) (Vector set! 5 f (first o))))
(def javascript-internal (fn (_ o) (Vector ref 6 (first o))))
(def javascript-internal-set! (fn (_ o v) (Vector set! 6 v (first o))))
(def javascript-weak-entries (fn (_ o) (Vector ref 7 (first o))))
(def javascript-weak-entries-set! (fn (_ o es) (Vector set! 7 es (first o))))

(def javascript-callable? (fn (_ x) (if (type? x %js-object-t) (not (null? (javascript-call-slot x))) #f)))
(def javascript-constructor? (fn (_ x) (if (type? x %js-object-t) (not (null? (javascript-construct-slot x))) #f)))

; --- proxies ------------------------------------------------------------------

; A proxy's internal is #(proxy TARGET HANDLER), both nil once it is revoked
(def javascript-proxy-make
  (fn (_ target handler)
    (let ((o (javascript-object-make (lit Proxy) ())))
      (javascript-internal-set! o (Vector of (lit proxy) target handler))
      o)))
(def javascript-proxy? (fn (_ x) (if (type? x %js-object-t) (null? (%js-proto x)) #f)))
(def javascript-proxy-target (fn (_ o) (Vector ref 1 (javascript-internal o))))
(def javascript-proxy-handler (fn (_ o) (Vector ref 2 (javascript-internal o))))

; The internal methods of a proxy, by name: x functions of the proxy and the
; method's arguments
(def %js-proxy-methods (Dict make))
(def javascript-proxy-method (fn (_ name) (%js-proxy-methods get name)))
(def javascript-proxy-method-set! (fn (_ name f) (%js-proxy-methods set! name f)))

; (javascript-proto O) -- [[GetPrototypeOf]] (9.1.1)
(def javascript-proto
  (fn (_ o)
    (let ((p (%js-proto o)))
      (if (null? p) ((javascript-proxy-method (lit getPrototypeOf)) o) p))))

; (javascript-extensible? O) -- [[IsExtensible]] (9.1.3)
(def javascript-extensible?
  (fn (_ o)
    (if (null? (%js-proto o)) ((javascript-proxy-method (lit isExtensible)) o) (Vector ref 3 (first o)))))

; (javascript-prevent-extensions! O) -- [[PreventExtensions]] (9.1.4): #f
; when a proxy refuses
(def javascript-prevent-extensions!
  (fn (_ o)
    (if (null? (%js-proto o)) ((javascript-proxy-method (lit preventExtensions)) o)
      (do (Vector set! 3 #f (first o)) #t))))

; Is P, or an ordinary object up its chain, O?  A proxy ends the walk
(def %js-inherits?
  (fn (self p o)
    (match
      ((null? p) #f)
      ((eq? p javascript-null) #f)
      ((eq? p o) #t)
      (#t (self (%js-proto p) o)))))

; (javascript-set-prototype! O P) -- [[SetPrototypeOf]] (9.1.2): #f when O
; is not extensible or P inherits from it
(def javascript-set-prototype!
  (fn (_ o p)
    (match
      ((null? (%js-proto o)) ((javascript-proxy-method (lit setPrototypeOf)) o p))
      ((eq? p (%js-proto o)) #t)
      ((not (javascript-extensible? o)) #f)
      ((%js-inherits? p o) #f)
      (#t (do (javascript-proto-set! o p) #t)))))

; --- the realm's intrinsics ---------------------------------------------------

; %Object.prototype% and the rest, by name, set as javascript/builtins
; makes them
(def %js-intrinsics (Dict make))
(def javascript-intrinsic (fn (_ name) (%js-intrinsics get name)))
(def javascript-intrinsic-set! (fn (_ name v) (%js-intrinsics set! name v)))

; --- errors ------------------------------------------------------------------

(def javascript-throw-type (fn (_ message) (Err raise (lit js-type) message ())))
(def javascript-throw-range (fn (_ message) (Err raise (lit js-range) message ())))
(def javascript-throw-reference (fn (_ message) (Err raise (lit js-reference) message ())))
(def javascript-throw-syntax (fn (_ message) (Err raise (lit js-syntax) message ())))
(def javascript-throw (fn (_ value) (Err raise (lit js-throw) "uncaught exception" value)))

; (javascript-array? V) -- IsArray (7.2.2): an array, or a proxy of one
(def javascript-array?
  (fn (self v)
    (if (javascript-object? v)
      (match
        ((eq? (javascript-class v) (lit Array)) #t)
        ((not (javascript-proxy? v)) #f)
        ((null? (javascript-proxy-handler v))
          (javascript-throw-type "Cannot perform 'IsArray' on a proxy that has been revoked"))
        (#t (self (javascript-proxy-target v))))
      #f)))

; --- keys --------------------------------------------------------------------

; A String key no x string can carry is the symbol of byte 192 and four hex
; digits a unit: no x-string key starts with byte 192.
(def %js-hex (fn (_ d) (if (int< d 10) (int+ d 48) (int+ d 87))))

(def javascript-key-of-string
  (fn (_ s)
    (if (str? s) (str->sym s)
      (str->sym
        (bytes->str
          (pair 192
            (List fold
              (fn (_ acc u)
                (List append acc
                  (list (%js-hex (int& (int>> u 12) 15)) (%js-hex (int& (int>> u 8) 15))
                        (%js-hex (int& (int>> u 4) 15)) (%js-hex (int& u 15)))))
              () (javascript-string-units s))))))))

(def %js-div4 (fn (_ n) (int>> n 2)))
(def %js-unhex (fn (_ b) (if (int< b 58) (int- b 48) (int- b 87))))

; (javascript-key->string KEY) -- the String a String key was made of
(def javascript-key->string
  (fn (_ k)
    (let ((name (symbol->str k)))
      (if (if (int< 0 (str-byte-len name)) (int= (javascript-byte-at name 0) 192) #f)
        (javascript-string-of-units
          (List map
            (fn (_ i)
              (let ((at (int+ 1 (int* i 4))))
                (int| (int<< (%js-unhex (javascript-byte-at name at)) 12)
                  (int| (int<< (%js-unhex (javascript-byte-at name (int+ at 1))) 8)
                    (int| (int<< (%js-unhex (javascript-byte-at name (int+ at 2))) 4)
                      (%js-unhex (javascript-byte-at name (int+ at 3))))))))
            (List range 0 (%js-div4 (int- (str-byte-len name) 1)))))
        name))))


; (javascript-array-index KEY) -- the array index (6.1.7) a key is, nil
; when it is none: the canonical digits of an integer below 2^32 - 1
(def javascript-array-index
  (fn (_ k)
    (if (javascript-symbol? k) ()
      (let ((s (symbol->str k)))
        (let ((n (str-byte-len s)))
          (if (if (int< 0 n) (if (int< n 11) (if (int= n 1) #t (not (int= (javascript-byte-at s 0) 48))) #f) #f)
            (let ((go (fn (self i acc)
                        (if (int< i n)
                          (let ((b (javascript-byte-at s i)))
                            (if (if (int< 47 b) (int< b 58) #f) (self (int+ i 1) (int+ (int* acc 10) (int- b 48))) ()))
                          acc))))
              (let ((v (go 0 0)))
                (if (null? v) () (if (int< v 4294967295) v ()))))
            ()))))))

; --- own properties ----------------------------------------------------------

(def %js-w 1)
(def %js-e 2)
(def %js-c 4)
(def javascript-flags-all 7)

(def javascript-data? (fn (_ p) (int= (Vector length p) 2)))
(def javascript-prop-value (fn (_ p) (Vector ref 0 p)))
(def javascript-prop-getter (fn (_ p) (Vector ref 0 p)))
(def javascript-prop-setter (fn (_ p) (Vector ref 1 p)))
(def javascript-prop-flags (fn (_ p) (Vector ref (int- (Vector length p) 1) p)))
(def javascript-prop-flags-set! (fn (_ p flags) (Vector set! (int- (Vector length p) 1) flags p)))
(def javascript-prop-writable?(fn (_ p) (not (int= (int& (javascript-prop-flags p) %js-w) 0))))
(def javascript-prop-enumerable? (fn (_ p) (not (int= (int& (javascript-prop-flags p) %js-e) 0))))
(def javascript-prop-configurable? (fn (_ p) (not (int= (int& (javascript-prop-flags p) %js-c) 0))))

; An ordinary object's own property KEY, nil when it has none; nil of a proxy
(def %js-own
  (fn (_ o k)
    (let ((go (fn (self ps) (if (null? ps) () (if (eq? (first (first ps)) k) (rest (first ps)) (self (rest ps)))))))
      (go (%js-props o)))))

; (javascript-own O KEY) -- [[GetOwnProperty]] (9.1.5): O's own property
; KEY, nil when it has none.  A proxy's is made for the asking, so it is
; read and never changed.
(def javascript-own
  (fn (_ o k)
    (let ((p (%js-own o k)))
      (if (null? p)
        (if (null? (%js-proto o)) ((javascript-proxy-method (lit getOwnPropertyDescriptor)) o k) ())
        p))))

; Has O an own enumerable property KEY?
(def javascript-own-enumerable?
  (fn (_ o k) (let ((p (javascript-own o k))) (if (null? p) #f (javascript-prop-enumerable? p)))))

; Put PROP as O's own KEY: in place of the one there, or newest
(def %js-own-put!
  (fn (_ o k prop)
    (if (null? (%js-own o k))
      (%js-props-set! o (pair (pair k prop) (%js-props o)))
      (%js-props-set! o (List map (fn (_ e) (if (eq? (first e) k) (pair k prop) e)) (%js-props o))))))

(def %js-own-remove!
  (fn (_ o k)
    (%js-props-set! o (List reject (fn (_ e) (eq? (first e) k)) (%js-props o)))))

; (javascript-define! O KEY VALUE FLAGS) -- O's own data property KEY, made or
; replaced: the internal define of the builtins and literals
(def javascript-define!
  (fn (_ o k v flags)
    (%js-own-put! o k (Vector of v flags))
    (when (eq? (javascript-class o) (lit Array)) (%js-array-grow! o k))
    v))

; (javascript-define-accessor! O KEY GET SET FLAGS)
(def javascript-define-accessor!
  (fn (_ o k get set flags)
    (%js-own-put! o k (Vector of get set flags))))

; --- arrays (9.4.2) ----------------------------------------------------------

(def %js-length-key (str->sym "length"))

(def javascript-array-length
  (fn (_ a) (javascript-prop-value (%js-own a %js-length-key))))

; Writing index KEY of array A past its length makes the length the index + 1
(def %js-array-grow!
  (fn (_ a k)
    (let ((i (javascript-array-index k)))
      (unless (null? i)
        (let ((lp (%js-own a %js-length-key)))
          (unless (null? lp)
            (when (int< (javascript-prop-value lp) (int+ i 1))
              (Vector set! 0 (int+ i 1) lp))))))))

; Array A's length set to N: the indices from N up go
(def javascript-array-set-length!
  (fn (_ a n)
    (%js-props-set! a
      (List reject (fn (_ e) (let ((i (javascript-array-index (first e)))) (if (null? i) #f (int< (int- n 1) i)))) (%js-props a)))
    (Vector set! 0 n (%js-own a %js-length-key))))

; --- keys of an object -------------------------------------------------------

; (javascript-own-keys O) -- [[OwnPropertyKeys]] (9.1.12): the integer keys
; ascending, then the other strings in the order they were made, then the
; symbols in theirs
(def javascript-own-keys
  (fn (_ o)
    (if (null? (%js-proto o)) ((javascript-proxy-method (lit ownKeys)) o)
    (let ((keys (List reverse (List map (fn (_ e) (first e)) (%js-props o)))))
      (let ((ints (List sort (fn (_ a b) (int< (javascript-array-index a) (javascript-array-index b)))
                    (List filter (fn (_ k) (not (null? (javascript-array-index k)))) keys)))
            (strs (List filter (fn (_ k) (if (javascript-symbol? k) #f (null? (javascript-array-index k)))) keys))
            (syms (List filter javascript-symbol? keys)))
        (List append ints (List append strs syms)))))))

; --- calls -------------------------------------------------------------------

; (javascript-call F THIS ARGS) -- [[Call]] (7.3.12), ARGS a list.  Each
; call ticks x/sys/collect, so a program's recursion collects as its loops do.
(def javascript-call
  (fn (_ f this args)
    (collect-tick!)
    (if (javascript-callable? f)
      ((javascript-call-slot f) this args)
      (javascript-throw-type "is not a function"))))

; The same for a call written in source: TEXT, the callee as written, names
; what is no function (12.3.4.3)
(def javascript-call-named
  (fn (_ f this args text)
    (collect-tick!)
    (if (javascript-callable? f)
      ((javascript-call-slot f) this args)
      (javascript-throw-type (Str8 append text " is not a function")))))

; (javascript-construct F ARGS NEW-TARGET) -- [[Construct]] (7.3.13)
(def javascript-construct
  (fn (_ f args nt)
    (collect-tick!)
    (if (javascript-constructor? f)
      ((javascript-construct-slot f) args nt)
      (javascript-throw-type "is not a constructor"))))

; --- [[Get]], [[Set]], [[HasProperty]], [[Delete]] on an object ---------------

; (javascript-object-get O KEY RECEIVER) -- OrdinaryGet (9.1.8)
(def javascript-object-get
  (fn (self o k receiver)
    (let ((p (%js-own o k)))
      (if (null? p)
        (let ((proto (%js-proto o)))
          (if (eq? proto javascript-null) javascript-undefined
            (if (null? proto) ((javascript-proxy-method (lit get)) o k receiver) (self proto k receiver))))
        (if (javascript-data? p) (javascript-prop-value p)
          (let ((g (javascript-prop-getter p)))
            (if (eq? g javascript-undefined) javascript-undefined (javascript-call g receiver ()))))))))

; The property KEY found on O or its prototypes, nil when none has it, or
; the first proxy reached, which is the one to ask
(def %js-find
  (fn (self o k)
    (let ((p (%js-own o k)))
      (if (null? p)
        (let ((proto (%js-proto o)))
          (if (eq? proto javascript-null) () (if (null? proto) o (self proto k))))
        p))))

; (javascript-object-set! O KEY V RECEIVER) -- OrdinarySet (9.1.9): #t when
; the value was set, #f when a property or the receiver refused it
(def javascript-object-set!
  (fn (_ o k v receiver)
    (let ((p (%js-find o k)))
      (match
        ((if (null? p) #f (javascript-object? p)) ((javascript-proxy-method (lit set)) p k v receiver))
        ((if (null? p) #t (javascript-data? p))
          (if (if (null? p) #f (not (javascript-prop-writable? p))) #f
            (if (not (javascript-object? receiver)) #f
              (let ((own (%js-own receiver k)))
                (match
                  ((null? (%js-proto receiver)) ((javascript-proxy-method (lit receive)) receiver k v))
                  ((null? own)
                    (if (javascript-extensible? receiver)
                      (do (javascript-define! receiver k v javascript-flags-all) #t)
                      #f))
                  ((not (javascript-data? own)) #f)
                  ((not (javascript-prop-writable? own)) #f)
                  ((if (eq? k %js-length-key) (eq? (javascript-class receiver) (lit Array)) #f)
                    (do (javascript-array-set-length! receiver v) #t))
                  (#t (do (Vector set! 0 v own)
                          (when (eq? (javascript-class receiver) (lit Array)) (%js-array-grow! receiver k))
                          #t)))))))
        (#t
          (let ((s (javascript-prop-setter p)))
            (if (eq? s javascript-undefined) #f
              (do (javascript-call s receiver (list v)) #t))))))))

; (javascript-object-has? O KEY) -- OrdinaryHasProperty (9.1.7)
(def javascript-object-has?
  (fn (_ o k)
    (let ((p (%js-find o k)))
      (if (null? p) #f
        (if (javascript-object? p) ((javascript-proxy-method (lit has)) p k) #t)))))

; (javascript-object-delete! O KEY) -- OrdinaryDelete (9.1.10)
(def javascript-object-delete!
  (fn (_ o k)
    (let ((p (%js-own o k)))
      (match
        ((null? p) (if (null? (%js-proto o)) ((javascript-proxy-method (lit deleteProperty)) o k) #t))
        ((javascript-prop-configurable? p) (do (%js-own-remove! o k) #t))
        (#t #f)))))

(provide javascript/object
  javascript-undefined javascript-null javascript-undefined? javascript-null? javascript-nullish?
  javascript-symbol? javascript-symbol-make javascript-symbol-description
  javascript-symbol-has-instance javascript-symbol-is-concat-spreadable javascript-symbol-iterator javascript-symbol-match
  javascript-symbol-replace javascript-symbol-search javascript-symbol-species javascript-symbol-split
  javascript-symbol-to-primitive javascript-symbol-to-string-tag javascript-symbol-unscopables
  javascript-object? javascript-object-make javascript-class javascript-proto javascript-proto-set!
  javascript-extensible? javascript-prevent-extensions! javascript-set-prototype!
  javascript-proxy-make javascript-proxy? javascript-proxy-target javascript-proxy-handler
  javascript-proxy-method javascript-proxy-method-set! javascript-array?
  javascript-call-slot javascript-call-slot-set! javascript-construct-slot javascript-construct-slot-set!
  javascript-internal javascript-internal-set! javascript-weak-entries javascript-weak-entries-set!
  javascript-callable? javascript-constructor?
  javascript-intrinsic javascript-intrinsic-set!
  javascript-throw-type javascript-throw-range javascript-throw-reference javascript-throw-syntax javascript-throw
  javascript-key-of-string javascript-key->string javascript-array-index
  javascript-flags-all javascript-data? javascript-prop-value javascript-prop-getter javascript-prop-setter
  javascript-prop-flags javascript-prop-flags-set! javascript-prop-writable? javascript-prop-enumerable? javascript-prop-configurable?
  javascript-own javascript-own-enumerable? javascript-define! javascript-define-accessor! javascript-own-keys
  javascript-array-length javascript-array-set-length!
  javascript-call javascript-call-named javascript-construct
  javascript-object-get javascript-object-set! javascript-object-has? javascript-object-delete!)
