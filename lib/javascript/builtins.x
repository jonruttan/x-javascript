; # x-javascript -- JavaScript on x-lang
;
; ## lib/javascript/builtins.x -- the standard built-in objects
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; Clauses 18 to 21, a part at a time: the global object's values and
; functions, Object, Function, Boolean, the Error constructors, Number,
; Math, String and Array.  Each built-in is an x function of THIS and the
; argument list, made a function object by javascript-native.

(module javascript/builtins)
(import x/type/list)
(import x/type/str)
(import x/type/vector)
(import x/num/float Float float-of float-split libm-fn f-add f-sub f-mul f-div f-eq f-lt)
(import x/core/doors int+ int- int* int< int= int& int<< int>> str->sym)
(import javascript/string
  javascript-string? javascript-string-of-units javascript-string-of-utf8 javascript-string-units javascript-string-length
  javascript-string-unit javascript-string-slice javascript-string-concat javascript-string<? javascript-string->utf8)
(import javascript/number
  javascript-int? javascript-number? javascript-canon javascript-nan javascript-nan? javascript-infinity
  javascript-minus-infinity javascript-minus-zero javascript-finite? javascript-minus-zero? javascript-add javascript-mul
  javascript-negate javascript-number->string javascript-num< javascript-num=
  javascript-rounded-digits javascript-precise-digits javascript-shortest-digits javascript-radix-string)
(import javascript/object
  javascript-undefined javascript-null javascript-undefined? javascript-nullish? javascript-object? javascript-symbol-to-string-tag
  javascript-symbol? javascript-symbol-has-instance javascript-symbol-is-concat-spreadable javascript-symbol-match
  javascript-symbol-replace javascript-symbol-search javascript-symbol-species javascript-symbol-split
  javascript-symbol-unscopables
  javascript-object-make javascript-class javascript-proto javascript-proto-set! javascript-internal javascript-internal-set!
  javascript-call-slot-set! javascript-construct-slot javascript-construct-slot-set! javascript-callable? javascript-constructor?
  javascript-intrinsic javascript-intrinsic-set! javascript-throw-type javascript-throw-range javascript-key->string
  javascript-flags-all javascript-data? javascript-prop-value javascript-prop-getter javascript-prop-setter javascript-prop-flags
  javascript-prop-enumerable? javascript-prop-writable? javascript-prop-configurable? javascript-prop-flags-set!
  javascript-own javascript-own-enumerable? javascript-define! javascript-define-accessor! javascript-own-keys
  javascript-proxy? javascript-proxy-target javascript-proxy-method javascript-array?
  javascript-extensible? javascript-prevent-extensions! javascript-set-prototype! javascript-array-set-length!
  javascript-call javascript-construct javascript-object-has? javascript-object-delete!)
(import javascript/runtime
  javascript-boolean? javascript-truthy? javascript-to-number javascript-to-string javascript-to-object javascript-to-key
  javascript-to-integer javascript-to-int32 javascript-to-uint32 javascript-string->number javascript-get javascript-put! javascript-strict-equal?
  javascript-same-value? javascript-string-object-own! javascript-throw-not-callable
  javascript-key->text javascript-show javascript-refusal javascript-get-method javascript-ordinary-has-instance)
(import javascript/realm
  javascript-flags-method javascript-object-prototype javascript-function-prototype javascript-global-object
  javascript-object-new javascript-native javascript-method! javascript-array-prototype javascript-array-of javascript-array-list)

(def %b-key (fn (_ s) (str->sym s)))
(def %b-arg (fn (self args i) (if (null? args) javascript-undefined (if (int= i 0) (first args) (self (rest args) (int- i 1))))))
(def %b-max (fn (_ a b) (if (int< a b) b a)))
(def %b-min (fn (_ a b) (if (int< a b) a b)))
(def %b-bit? (fn (_ flags bit) (not (int= 0 (int& flags bit)))))

; A constructor NAME with PROTO as its prototype: CALL when called, MAKE
; when constructed, the two wired to each other
(def %b-constructor
  (fn (_ name length proto call make)
    (let ((f (javascript-native name length call)))
      (unless (null? make) (javascript-construct-slot-set! f make))
      (javascript-define! f (%b-key "prototype") proto 0)
      (javascript-define! proto (%b-key "constructor") f javascript-flags-method)
      (javascript-define! javascript-global-object (%b-key name) f javascript-flags-method)
      (javascript-intrinsic-set! (str->sym name) f)
      f)))

; The prototype a constructor's new target gives the object it makes
(def %b-proto-from
  (fn (_ nt fallback)
    (let ((p (javascript-get nt (%b-key "prototype"))))
      (if (javascript-object? p) p fallback))))

; --- the global object's values (18.1) and functions (18.2) ---------------------

(javascript-define! javascript-global-object (%b-key "NaN") javascript-nan 0)
(javascript-define! javascript-global-object (%b-key "Infinity") javascript-infinity 0)
(javascript-define! javascript-global-object (%b-key "undefined") javascript-undefined 0)

(javascript-method! javascript-global-object "isNaN" 1
  (fn (_ this args) (javascript-nan? (javascript-to-number (%b-arg args 0)))))
(javascript-method! javascript-global-object "isFinite" 1
  (fn (_ this args) (javascript-finite? (javascript-to-number (%b-arg args 0)))))

; parseInt (18.2.5)
(def %b-digit
  (fn (_ u) (match ((if (int< 47 u) (int< u 58) #f) (int- u 48))
                   ((if (int< 64 u) (int< u 91) #f) (int- u 55))
                   ((if (int< 96 u) (int< u 123) #f) (int- u 87))
                   (#t 99))))
(def %b-blank? (fn (_ u) (List includes? u (list 9 10 11 12 13 32 160 5760 8232 8233 8239 8287 12288 65279))))

(javascript-method! javascript-global-object "parseInt" 2
  (fn (_ this args)
    (let ((us (List drop-while %b-blank? (javascript-string-units (javascript-to-string (%b-arg args 0)))))
          (r0 (javascript-to-integer (%b-arg args 1))))
      (let ((neg (if (pair? us) (int= (first us) 45) #f)))
        (let ((us (if (if (pair? us) (if (int= (first us) 45) #t (int= (first us) 43)) #f) (rest us) us)))
          (let ((hex (if (if (pair? us) (if (pair? (rest us)) (if (int= (first us) 48) (List includes? (first (rest us)) (list 120 88)) #f) #f) #f)
                       (if (int= r0 0) #t (int= r0 16)) #f)))
            (let ((radix (if hex 16 (if (int= r0 0) 10 r0)))
                  (us (if hex (rest (rest us)) us)))
              (if (if (int< radix 2) #t (int< 36 radix)) javascript-nan
                (let ((digits (List take-while (fn (_ u) (int< (%b-digit u) radix)) us)))
                  (if (null? digits) javascript-nan
                    (let ((v (List fold (fn (_ acc u) (javascript-add (javascript-mul acc radix) (%b-digit u))) 0 digits)))
                      (if neg (javascript-negate v) v))))))))))))

(javascript-method! javascript-global-object "parseFloat" 1
  (fn (_ this args)
    (let ((us (List drop-while %b-blank? (javascript-string-units (javascript-to-string (%b-arg args 0))))))
      ; the longest prefix that is a StrDecimalLiteral
      (let ((best (List fold
                    (fn (_ acc n)
                      (let ((v (javascript-string->number (javascript-string-of-units (List take n us)))))
                        (if (javascript-nan? v) acc v)))
                    javascript-nan (List range 1 (int+ (List length us) 1)))))
        best))))

; --- Object (19.1) -------------------------------------------------------------------

(def %b-object-proto javascript-object-prototype)

(def %b-object
  (%b-constructor "Object" 1 %b-object-proto
    (fn (_ this args)
      (let ((v (%b-arg args 0)))
        (if (javascript-nullish? v) (javascript-object-new) (javascript-to-object v))))
    (fn (_ args nt)
      (let ((v (%b-arg args 0)))
        (if (javascript-nullish? v) (javascript-object-make (lit Object) (%b-proto-from nt %b-object-proto)) (javascript-to-object v))))))

(javascript-method! %b-object-proto "hasOwnProperty" 1
  (fn (_ this args)
    (let ((k (javascript-to-key (%b-arg args 0))))
      (not (null? (javascript-own (javascript-to-object this) k))))))

(javascript-method! %b-object-proto "isPrototypeOf" 1
  (fn (_ this args)
    (let ((v (%b-arg args 0)))
      (if (not (javascript-object? v)) #f
        (let ((o (javascript-to-object this)))
          (let ((go (fn (self p) (match ((eq? p javascript-null) #f) ((eq? p o) #t) (#t (self (javascript-proto p)))))))
            (go (javascript-proto v))))))))

(javascript-method! %b-object-proto "propertyIsEnumerable" 1
  (fn (_ this args)
    (let ((p (javascript-own (javascript-to-object this) (javascript-to-key (%b-arg args 0)))))
      (if (null? p) #f (javascript-prop-enumerable? p)))))

(javascript-method! %b-object-proto "valueOf" 0 (fn (_ this args) (javascript-to-object this)))

; Object.prototype.toString (19.1.3.6), the builtin tags of ES2015
(javascript-method! %b-object-proto "toString" 0
  (fn (_ this args)
    (match
      ((eq? this javascript-undefined) "[object Undefined]")
      ((eq? this javascript-null) "[object Null]")
      (#t (let ((o (javascript-to-object this)))
            (let ((class (javascript-class o))
                  (array (javascript-array? o))
                  ; a String under Symbol.toStringTag is the tag
                  (tag (javascript-get o javascript-symbol-to-string-tag)))
              (Str8 append "[object "
                (match ((javascript-string? tag) (javascript-string->utf8 tag))
                       (array "Array") ((javascript-callable? o) "Function")
                       ((eq? class (lit Error)) "Error") ((eq? class (lit Boolean)) "Boolean")
                       ((eq? class (lit Number)) "Number") ((eq? class (lit String)) "String")
                       ((eq? class (lit Arguments)) "Arguments") ((eq? class (lit Date)) "Date")
                       ((eq? class (lit RegExp)) "RegExp") (#t "Object"))
                "]")))))))

(javascript-method! %b-object-proto "toLocaleString" 0
  (fn (_ this args) (javascript-call (javascript-get this (%b-key "toString")) this ())))

(javascript-method! %b-object "getPrototypeOf" 1
  (fn (_ this args) (javascript-proto (javascript-to-object (%b-arg args 0)))))

(def %b-check-proto
  (fn (_ p)
    (unless (if (javascript-object? p) #t (eq? p javascript-null))
      (javascript-throw-type (Str8 append "Object prototype may only be an Object or null: " (javascript-show p))))))

(javascript-method! %b-object "setPrototypeOf" 2
  (fn (_ this args)
    (let ((o (%b-arg args 0)) (p (%b-arg args 1)))
      (when (javascript-nullish? o) (javascript-throw-type "Object.setPrototypeOf called on null or undefined"))
      (%b-check-proto p)
      (when (javascript-object? o)
        (unless (javascript-set-prototype! o p)
          (javascript-throw-type
            (javascript-refusal o "setPrototypeOf" (%b-key "undefined")
              (if (javascript-extensible? o) "Cyclic __proto__ value" (Str8 append (javascript-show o) " is not extensible"))))))
      o)))

; The own enumerable String keys of O, as Strings
(def %b-enumerable-names
  (fn (_ o)
    (List map javascript-key->string
      (List filter (fn (_ k) (if (symbol? k) (javascript-own-enumerable? o k) #f)) (javascript-own-keys o)))))

(javascript-method! %b-object "keys" 1
  (fn (_ this args) (javascript-array-of (%b-enumerable-names (javascript-to-object (%b-arg args 0))))))

(javascript-method! %b-object "getOwnPropertyNames" 1
  (fn (_ this args)
    (let ((o (javascript-to-object (%b-arg args 0))))
      (javascript-array-of (List map javascript-key->string (List filter symbol? (javascript-own-keys o)))))))

; A Property Descriptor (6.2.4) is its fields, each nil when absent:
; #(VALUE WRITABLE GET SET ENUMERABLE CONFIGURABLE)
(def %b-value (fn (_ d) (Vector ref 0 d)))
(def %b-writable (fn (_ d) (Vector ref 1 d)))
(def %b-get (fn (_ d) (Vector ref 2 d)))
(def %b-set (fn (_ d) (Vector ref 3 d)))
(def %b-enumerable (fn (_ d) (Vector ref 4 d)))
(def %b-configurable (fn (_ d) (Vector ref 5 d)))
(def %b-data-fields? (fn (_ d) (if (null? (%b-value d)) (not (null? (%b-writable d))) #t)))
(def %b-accessor-fields? (fn (_ d) (if (null? (%b-get d)) (not (null? (%b-set d))) #t)))

; ToPropertyDescriptor (6.2.4.5)
(def javascript-to-descriptor
  (fn (_ desc)
    (unless (javascript-object? desc)
      (javascript-throw-type (Str8 append "Property description must be an object: " (javascript-show desc))))
    (let ((d (Vector of () () () () () ())))
      (let ((field (fn (_ name i of)
                     (let ((key (%b-key name)))
                       (when (javascript-object-has? desc key) (Vector set! i (of (javascript-get desc key)) d)))))
            (as-is (fn (_ v) v))
            (function (fn (_ what)
                        (fn (_ v)
                          (unless (if (javascript-undefined? v) #t (javascript-callable? v))
                            (javascript-throw-type (Str8 append what " must be a function: " (javascript-show v))))
                          v))))
        (field "enumerable" 4 javascript-truthy?)
        (field "configurable" 5 javascript-truthy?)
        (field "value" 0 as-is)
        (field "writable" 1 javascript-truthy?)
        (field "get" 2 (function "Getter"))
        (field "set" 3 (function "Setter"))
        (when (if (%b-data-fields? d) (%b-accessor-fields? d) #f)
          (javascript-throw-type
            (Str8 append "Invalid property descriptor. Cannot both specify accessors and a value or writable attribute, "
              (javascript-show desc))))
        d))))

; The descriptor of PROP, a property as javascript-own answers one
(def javascript-prop-descriptor
  (fn (_ p)
    (let ((flags (javascript-prop-flags p)))
      (if (javascript-data? p)
        (Vector of (javascript-prop-value p) (%b-bit? flags 1) () () (%b-bit? flags 2) (%b-bit? flags 4))
        (Vector of () () (javascript-prop-getter p) (javascript-prop-setter p) (%b-bit? flags 2) (%b-bit? flags 4))))))

; The property D makes where OLD was, or where there was none when OLD is
; nil: a field D leaves out is OLD's when OLD is of D's kind, else the
; default (6.2.4.6)
(def javascript-descriptor-prop
  (fn (_ d old)
    (let ((or-else (fn (_ v default) (if (null? v) default v)))
          (bit (fn (_ v b) (if (null? v) (if (null? old) 0 (int& (javascript-prop-flags old) b)) (if v b 0)))))
      (let ((flags (int+ (bit (%b-enumerable d) 2) (bit (%b-configurable d) 4)))
            (old-data (if (null? old) #f (javascript-data? old))))
        (if (if (%b-accessor-fields? d) #t (if (%b-data-fields? d) #f (if (null? old) #f (not old-data))))
          (let ((kept (if (null? old) #f (not old-data))))
            (Vector of
              (or-else (%b-get d) (if kept (javascript-prop-getter old) javascript-undefined))
              (or-else (%b-set d) (if kept (javascript-prop-setter old) javascript-undefined))
              flags))
          (Vector of
            (or-else (%b-value d) (if old-data (javascript-prop-value old) javascript-undefined))
            (int+ (if (if (null? (%b-writable d)) (not old-data) #f) 0 (bit (%b-writable d) 1)) flags)))))))

; ValidateAndApplyPropertyDescriptor's test (9.1.6.3): may D be applied to
; OLD, or added, when OLD is nil, to an object EXTENSIBLE or not?
(def javascript-descriptor-fits?
  (fn (_ extensible d old)
    (match
      ((null? old) extensible)
      ((javascript-prop-configurable? old) #t)
      ((eq? (%b-configurable d) #t) #f)
      ((if (null? (%b-enumerable d)) #f (not (eq? (%b-enumerable d) (javascript-prop-enumerable? old)))) #f)
      ((%b-data-fields? d)
        (match
          ((not (javascript-data? old)) #f)
          ((javascript-prop-writable? old) #t)
          ((eq? (%b-writable d) #t) #f)
          (#t (if (null? (%b-value d)) #t (javascript-same-value? (%b-value d) (javascript-prop-value old))))))
      ((%b-accessor-fields? d)
        (if (javascript-data? old) #f
          (if (if (null? (%b-get d)) #t (eq? (%b-get d) (javascript-prop-getter old)))
            (if (null? (%b-set d)) #t (eq? (%b-set d) (javascript-prop-setter old)))
            #f)))
      (#t #t))))

; An array's length defined by D (9.4.2.4): #f when it is refused
(def %b-define-length!
  (fn (_ a d)
    (let ((old (javascript-own a (%b-key "length"))) (v (%b-value d)))
      (let ((n (if (null? v) (javascript-prop-value old) (javascript-to-uint32 v))))
        (unless (if (null? v) #t (javascript-num= n (javascript-to-number v)))
          (javascript-throw-range "Invalid array length"))
        (unless (null? v) (Vector set! 0 n d))
        (if (javascript-descriptor-fits? #t d old)
          (do (javascript-array-set-length! a n)
              (javascript-prop-flags-set! old (javascript-prop-flags (javascript-descriptor-prop d old)))
              #t)
          #f)))))

; (javascript-define-own! O KEY D) -- [[DefineOwnProperty]] (9.1.6): #t when
; D was applied, #f when O refused it
(def javascript-define-own!
  (fn (_ o k d)
    (match
      ((javascript-proxy? o) ((javascript-proxy-method (lit defineProperty)) o k d))
      ((if (eq? (javascript-class o) (lit Array)) (eq? k (%b-key "length")) #f) (%b-define-length! o d))
      (#t
        (let ((old (javascript-own o k)))
          (if (javascript-descriptor-fits? (javascript-extensible? o) d old)
            (let ((p (javascript-descriptor-prop d old)))
              (if (javascript-data? p)
                (javascript-define! o k (javascript-prop-value p) (javascript-prop-flags p))
                (javascript-define-accessor! o k (javascript-prop-getter p) (javascript-prop-setter p) (javascript-prop-flags p)))
              #t)
            #f))))))

; The TypeError when O refuses to have its own KEY defined
(def %b-throw-refused
  (fn (_ o k)
    (let ((name (javascript-string->utf8 (javascript-key->text k)))
          (at (fn (self o) (if (javascript-proxy? o) (self (javascript-proxy-target o)) o))))
      (javascript-throw-type
        (javascript-refusal o "defineProperty" k
          (if (null? (javascript-own (at o) k))
            (Str8 append "Cannot define property " name ", object is not extensible")
            (Str8 append "Cannot redefine property: " name)))))))

; O's own KEY defined as the descriptor object DESC says: #t when it is;
; when O refuses it, a TypeError if STRICT, else #f
(def javascript-define-property!
  (fn (_ o k desc strict)
    (if (javascript-define-own! o k (javascript-to-descriptor desc)) #t
      (if strict (%b-throw-refused o k) #f))))

; (javascript-create-data! O KEY V) -- CreateDataPropertyOrThrow (7.3.6)
(def javascript-create-data!
  (fn (_ o k v)
    (if (javascript-proxy? o)
      (unless (javascript-define-own! o k (Vector of v #t () () #t #t)) (%b-throw-refused o k))
      (javascript-define! o k v javascript-flags-all))))

(javascript-method! %b-object "defineProperty" 3
  (fn (_ this args)
    (let ((o (%b-arg args 0)))
      (unless (javascript-object? o) (javascript-throw-type "Object.defineProperty called on non-object"))
      (javascript-define-property! o (javascript-to-key (%b-arg args 1)) (%b-arg args 2) #t)
      o)))

; FromPropertyDescriptor (6.2.4.4): an object with the fields D has
(def javascript-from-descriptor
  (fn (_ d)
    (let ((o (javascript-object-new)))
      (List fold
        (fn (_ i name)
          (let ((v (Vector ref i d)))
            (unless (null? v) (javascript-define! o (%b-key name) v javascript-flags-all))
            (int+ i 1)))
        0 (list "value" "writable" "get" "set" "enumerable" "configurable"))
      o)))

; The descriptor object of O's own KEY: undefined when it has none
(def javascript-descriptor-of
  (fn (_ o k)
    (let ((p (javascript-own o k)))
      (if (null? p) javascript-undefined (javascript-from-descriptor (javascript-prop-descriptor p))))))

(javascript-method! %b-object "getOwnPropertyDescriptor" 2
  (fn (_ this args)
    (javascript-descriptor-of (javascript-to-object (%b-arg args 0)) (javascript-to-key (%b-arg args 1)))))

(javascript-method! %b-object "create" 2
  (fn (_ this args)
    (let ((p (%b-arg args 0)))
      (%b-check-proto p)
      (let ((o (javascript-object-make (lit Object) p)))
        (let ((props (%b-arg args 1)))
          (unless (javascript-undefined? props) (%b-define-properties! o props)))
        o))))

; ObjectDefineProperties (19.1.2.3.1): each enumerable own descriptor of
; PROPS read, then each defined on O
(def %b-define-properties!
  (fn (_ o props)
    (let ((ps (javascript-to-object props)))
      (let ((descs (List reverse
                     (List fold
                       (fn (_ acc k)
                         (if (javascript-own-enumerable? ps k) (pair (pair k (javascript-to-descriptor (javascript-get ps k))) acc) acc))
                       () (javascript-own-keys ps)))))
        (List for-each (fn (_ d) 
          (unless (javascript-define-own! o (first d) (rest d)) (%b-throw-refused o (first d)))) descs)))))

(javascript-method! %b-object "defineProperties" 2
  (fn (_ this args)
    (let ((o (%b-arg args 0)))
      (unless (javascript-object? o) (javascript-throw-type "Object.defineProperties called on non-object"))
      (%b-define-properties! o (%b-arg args 1))
      o)))

(javascript-method! %b-object "getOwnPropertySymbols" 1
  (fn (_ this args)
    (javascript-array-of (List filter javascript-symbol? (javascript-own-keys (javascript-to-object (%b-arg args 0)))))))

(javascript-method! %b-object "is" 2
  (fn (_ this args) (javascript-same-value? (%b-arg args 0) (%b-arg args 1))))

; Object.assign (19.1.2.1): each source's enumerable own properties, in key
; order, read with Get and written with a Set that throws
(javascript-method! %b-object "assign" 2
  (fn (_ this args)
    (let ((to (javascript-to-object (%b-arg args 0))))
      (List for-each
        (fn (_ source)
          (unless (javascript-nullish? source)
            (let ((from (javascript-to-object source)))
              (List for-each
                (fn (_ k)
                  (when (javascript-own-enumerable? from k)
                    (javascript-put! to k (javascript-get from k) #t)))
                (javascript-own-keys from)))))
        (if (null? args) () (rest args)))
      to)))

(def %b-prevent-extensions!
  (fn (_ o)
    (unless (javascript-prevent-extensions! o)
      (javascript-throw-type "'preventExtensions' on proxy: trap returned falsish"))))

(javascript-method! %b-object "preventExtensions" 1
  (fn (_ this args) (let ((o (%b-arg args 0))) (when (javascript-object? o) (%b-prevent-extensions! o)) o)))
(javascript-method! %b-object "isExtensible" 1
  (fn (_ this args) (let ((o (%b-arg args 0))) (if (javascript-object? o) (javascript-extensible? o) #f))))

; SetIntegrityLevel (7.3.14): O made non-extensible, each own property
; non-configurable and, when FROZEN, each data property read-only
(def %b-integrity!
  (fn (_ o frozen)
    (when (javascript-object? o)
      (%b-prevent-extensions! o)
      (List for-each
        (fn (_ k)
          (if (javascript-proxy? o)
            (let ((p (if frozen (javascript-own o k) ())))
              (unless (if frozen (null? p) #f)
                (unless (javascript-define-own! o k
                          (Vector of () (if (if frozen (javascript-data? p) #f) #f ()) () () () #f))
                  (%b-throw-refused o k))))
            (let ((p (javascript-own o k)))
              (javascript-prop-flags-set! p
                (int& (javascript-prop-flags p) (if (if frozen (javascript-data? p) #f) 2 3))))))
        (javascript-own-keys o)))
    o))

; TestIntegrityLevel (7.3.15)
(def %b-integrity?
  (fn (_ o frozen)
    (if (not (javascript-object? o)) #t
      (if (javascript-extensible? o) #f
        (List all?
          (fn (_ k)
            (let ((p (javascript-own o k)))
              (if (if (null? p) #f (javascript-prop-configurable? p)) #f
                (if (if frozen (if (null? p) #f (javascript-data? p)) #f) (not (javascript-prop-writable? p)) #t))))
          (javascript-own-keys o))))))

(javascript-method! %b-object "freeze" 1 (fn (_ this args) (%b-integrity! (%b-arg args 0) #t)))
(javascript-method! %b-object "seal" 1 (fn (_ this args) (%b-integrity! (%b-arg args 0) #f)))
(javascript-method! %b-object "isFrozen" 1 (fn (_ this args) (%b-integrity? (%b-arg args 0) #t)))
(javascript-method! %b-object "isSealed" 1 (fn (_ this args) (%b-integrity? (%b-arg args 0) #f)))

; --- Function (19.2) ---------------------------------------------------------------

(def %b-function-proto javascript-function-prototype)
(%b-constructor "Function" 1 %b-function-proto
  (fn (_ this args) (javascript-throw-type "Function: making code from text is not implemented yet"))
  (fn (_ args nt) (javascript-throw-type "Function: making code from text is not implemented yet")))
(javascript-define! %b-function-proto (%b-key "length") 0 4)
(javascript-define! %b-function-proto (%b-key "name") "" 4)

(javascript-method! %b-function-proto "call" 1
  (fn (_ this args)
    (javascript-call this (%b-arg args 0) (if (null? args) () (rest args)))))

; CreateListFromArrayLike (7.3.17)
(def %b-list-from-array-like
  (fn (_ v)
    (if (javascript-nullish? v) ()
      (if (javascript-object? v) (javascript-array-list v)
        (javascript-throw-type "CreateListFromArrayLike called on non-object")))))

(javascript-method! %b-function-proto "apply" 2
  (fn (_ this args)
    (unless (javascript-callable? this) (javascript-throw-type "Function.prototype.apply was called on a non-function"))
    (javascript-call this (%b-arg args 0) (%b-list-from-array-like (%b-arg args 1)))))

; bind (19.2.3.2): a bound function exotic object (9.4.1)
(javascript-method! %b-function-proto "bind" 1
  (fn (_ this args)
    (unless (javascript-callable? this) (javascript-throw-type "Bind must be called on a function"))
    (let ((target this) (bound-this (%b-arg args 0)) (bound-args (if (null? args) () (rest args))))
      (let ((f (javascript-object-make (lit Function) (javascript-proto target))))
        (javascript-call-slot-set! f (fn (_ this args) (javascript-call target bound-this (List append bound-args args))))
        (when (javascript-constructor? target)
          (javascript-construct-slot-set! f
            (fn (_ args nt) (javascript-construct target (List append bound-args args) (if (eq? nt f) target nt)))))
        (javascript-internal-set! f (pair (lit bound) target))
        (let ((len (if (null? (javascript-own target (%b-key "length"))) 0 (javascript-get target (%b-key "length")))))
          (javascript-define! f (%b-key "length")
            (if (javascript-int? len) (let ((n (int- len (List length bound-args)))) (if (int< n 0) 0 n)) 0) 4))
        (let ((name (javascript-get target (%b-key "name"))))
          (javascript-define! f (%b-key "name") (javascript-string-concat "bound " (if (javascript-string? name) name "")) 4))
        f))))

(javascript-method! %b-function-proto "toString" 0
  (fn (_ this args)
    (unless (javascript-callable? this) (javascript-throw-type "Function.prototype.toString requires that 'this' be a Function"))
    (let ((name (if (javascript-proxy? this) "" (javascript-get this (%b-key "name")))))
      (javascript-string-concat "function "
        (javascript-string-concat (if (javascript-string? name) name "") "() { [native code] }")))))

; Function.prototype[Symbol.hasInstance] (19.2.3.6): what instanceof asks
; of a function, fixed
(javascript-define! %b-function-proto javascript-symbol-has-instance
  (javascript-native "[Symbol.hasInstance]" 1
    (fn (_ this args) (javascript-ordinary-has-instance this (%b-arg args 0))))
  0)

; A constructor's get [Symbol.species] (21.2.4.2, 22.1.2.5, 23.1.2.2,
; 23.2.2.2): the constructor it is read from
(def javascript-species-getter!
  (fn (_ c)
    (javascript-define-accessor! c javascript-symbol-species
      (javascript-native "get [Symbol.species]" 0 (fn (_ this args) this))
      javascript-undefined 4)))

; (javascript-species-constructor O DEFAULT) -- SpeciesConstructor (7.3.20):
; the constructor O's constructor names under Symbol.species, DEFAULT when
; there is none
(def javascript-species-constructor
  (fn (_ o default)
    (let ((c (javascript-get o (%b-key "constructor"))))
      (match
        ((javascript-undefined? c) default)
        ((not (javascript-object? c)) (javascript-throw-type "The .constructor property is not an object"))
        (#t
          (let ((s (javascript-get c javascript-symbol-species)))
            (match
              ((javascript-nullish? s) default)
              ((javascript-constructor? s) s)
              (#t (javascript-throw-type "object.constructor[Symbol.species] is not a constructor")))))))))

; --- Boolean (19.3) ----------------------------------------------------------------

(def %b-boolean-proto (javascript-object-make (lit Boolean) %b-object-proto))
(javascript-internal-set! %b-boolean-proto #f)
(javascript-intrinsic-set! (lit BooleanPrototype) %b-boolean-proto)
(%b-constructor "Boolean" 1 %b-boolean-proto
  (fn (_ this args) (javascript-truthy? (%b-arg args 0)))
  (fn (_ args nt)
    (let ((o (javascript-object-make (lit Boolean) (%b-proto-from nt %b-boolean-proto))))
      (javascript-internal-set! o (javascript-truthy? (%b-arg args 0)))
      o)))

; thisBooleanValue (19.3.3)
(def %b-this-boolean
  (fn (_ this)
    (match
      ((javascript-boolean? this) this)
      ((if (javascript-object? this) (eq? (javascript-class this) (lit Boolean)) #f) (javascript-internal this))
      (#t (javascript-throw-type "Boolean.prototype method called on incompatible receiver")))))

(javascript-method! %b-boolean-proto "toString" 0 (fn (_ this args) (if (%b-this-boolean this) "true" "false")))
(javascript-method! %b-boolean-proto "valueOf" 0 (fn (_ this args) (%b-this-boolean this)))

; --- the Error constructors (19.5) ---------------------------------------------------

(def %b-error-proto (javascript-object-make (lit Object) %b-object-proto))

; An Error constructor NAME, its prototype's prototype PARENT
(def %b-error-kind
  (fn (_ name parent-proto parent-ctor)
    (let ((proto (if (null? parent-proto) %b-error-proto (javascript-object-make (lit Object) parent-proto))))
      (javascript-define! proto (%b-key "name") (javascript-string-of-utf8 name) javascript-flags-method)
      (javascript-define! proto (%b-key "message") "" javascript-flags-method)
      (let ((make (fn (_ args nt)
                    (let ((o (javascript-object-make (lit Error) (%b-proto-from nt proto))))
                      (let ((m (%b-arg args 0)))
                        (unless (javascript-undefined? m)
                          (javascript-define! o (%b-key "message") (javascript-to-string m) javascript-flags-method)))
                      o))))
        (let ((f (%b-constructor name 1 proto (fn (self this args) (make args (javascript-intrinsic (str->sym name)))) make)))
          (unless (null? parent-ctor) (javascript-proto-set! f parent-ctor))
          (javascript-intrinsic-set! (str->sym (Str8 append name "Prototype")) proto)
          f)))))

(def %b-error (%b-error-kind "Error" () ()))
(List for-each (fn (_ n) (%b-error-kind n %b-error-proto %b-error))
  (list "TypeError" "RangeError" "ReferenceError" "SyntaxError" "EvalError" "URIError"))

; Error.prototype.toString (19.5.3.4)
(javascript-method! %b-error-proto "toString" 0
  (fn (_ this args)
    (unless (javascript-object? this) (javascript-throw-type "Error.prototype.toString called on non-object"))
    (let ((name (javascript-get this (%b-key "name"))) (msg (javascript-get this (%b-key "message"))))
      (let ((n (if (javascript-undefined? name) "Error" (javascript-to-string name)))
            (m (if (javascript-undefined? msg) "" (javascript-to-string msg))))
        (match
          ((int= (javascript-string-length n) 0) m)
          ((int= (javascript-string-length m) 0) n)
          (#t (javascript-string-concat n (javascript-string-concat ": " m))))))))

; --- Number (20.1) -------------------------------------------------------------------

(def %b-number-proto (javascript-object-make (lit Number) %b-object-proto))
(javascript-internal-set! %b-number-proto 0)
(javascript-intrinsic-set! (lit NumberPrototype) %b-number-proto)
(def %b-number
  (%b-constructor "Number" 1 %b-number-proto
    (fn (_ this args) (if (null? args) 0 (javascript-to-number (first args))))
    (fn (_ args nt)
      (let ((o (javascript-object-make (lit Number) (%b-proto-from nt %b-number-proto))))
        (javascript-internal-set! o (if (null? args) 0 (javascript-to-number (first args))))
        o))))

; thisNumberValue (20.1.3) for the method NAME
(def %b-this-number
  (fn (_ name this)
    (match
      ((javascript-number? this) this)
      ((if (javascript-object? this) (eq? (javascript-class this) (lit Number)) #f) (javascript-internal this))
      (#t (javascript-throw-type (Str8 append "Number.prototype." name " requires that 'this' be a Number"))))))

(javascript-method! %b-number-proto "valueOf" 0 (fn (_ this args) (%b-this-number "valueOf" this)))

; A format method's digit count: an integer from LO to 100, V8's bound, or
; the RangeError that names the method as V8 does
(def %b-digit-count
  (fn (_ v lo text)
    (let ((f (javascript-to-integer v)))
      (unless (if (javascript-int? f) (if (int< f lo) #f (int< f 101)) #f)
        (javascript-throw-range (Str8 append text " must be between " (Str8 str lo) " and 100")))
      f)))

; A format of a finite X: FORMAT of its magnitude, a minus sign before it
; when X is negative
(def %b-signed
  (fn (_ x format)
    (if (javascript-num< x 0) (Str8 append "-" (format (javascript-negate x))) (format x))))

(def %b-infinite-text (fn (_ x) (if (javascript-num< x 0) "-Infinity" "Infinity")))

; The digits DS with a point before the last F of them
(def %b-point
  (fn (_ ds f)
    (if (int= f 0) ds
      (let ((ds (if (int< f (Str8 length ds)) ds (Str8 append (%b-zeros (int- (int+ f 1) (Str8 length ds))) ds))))
        (let ((k (Str8 length ds)))
          (Str8 append (Str8 sub 0 (int- k f) ds) "." (Str8 sub (int- k f) f ds)))))))

(def %b-zeros (fn (_ n) (Str8 repeat n "0")))

; D.DDDe+N, the digits DS and the exponent E as toExponential writes them
(def %b-exponential
  (fn (_ ds e)
    (Str8 append (Str8 sub 0 1 ds)
      (if (int< 1 (Str8 length ds)) (Str8 append "." (Str8 sub 1 (int- (Str8 length ds) 1) ds)) "")
      (if (int< e 0) "e-" "e+") (Str8 str (if (int< e 0) (int- 0 e) e)))))

; toFixed (20.1.3.3): at 10^21 and past it, ToString
(def %b-fixed-limit (Float pow (float-of 10) (float-of 21)))
(javascript-method! %b-number-proto "toFixed" 1
  (fn (_ this args)
    (let ((x (%b-this-number "toFixed" this)))
      (let ((f (%b-digit-count (%b-arg args 0) 0 "toFixed() digits argument")))
        (match
          ((javascript-nan? x) "NaN")
          ((not (javascript-num< (if (javascript-num< x 0) (javascript-negate x) x) %b-fixed-limit)) (javascript-number->string x))
          (#t (%b-signed x (fn (_ x) (%b-point (javascript-rounded-digits x f) f)))))))))

; toExponential (20.1.3.2)
(javascript-method! %b-number-proto "toExponential" 1
  (fn (_ this args)
    (let ((x (%b-this-number "toExponential" this)) (fd (%b-arg args 0)))
      (let ((f (javascript-to-integer fd)))
        (match
          ((javascript-nan? x) "NaN")
          ((not (javascript-finite? x)) (%b-infinite-text x))
          (#t (let ((f (%b-digit-count f 0 "toExponential() argument")))
                (%b-signed x
                  (fn (_ x)
                    (let ((d (match
                               ((javascript-strict-equal? x 0) (pair (%b-zeros (int+ f 1)) 0))
                               ((javascript-undefined? fd) (javascript-shortest-digits x))
                               (#t (javascript-precise-digits x (int+ f 1))))))
                      (%b-exponential (first d) (rest d))))))))))))

; toPrecision (20.1.3.5): exponential when the exponent is below -6 or not
; below the precision
(javascript-method! %b-number-proto "toPrecision" 1
  (fn (_ this args)
    (let ((x (%b-this-number "toPrecision" this)) (pv (%b-arg args 0)))
      (if (javascript-undefined? pv) (javascript-number->string x)
        (let ((p (javascript-to-integer pv)))
          (match
            ((javascript-nan? x) "NaN")
            ((not (javascript-finite? x)) (%b-infinite-text x))
            (#t (let ((p (%b-digit-count p 1 "toPrecision() argument")))
                  (%b-signed x
                    (fn (_ x)
                      (let ((d (if (javascript-strict-equal? x 0) (pair (%b-zeros p) 0) (javascript-precise-digits x p))))
                        (let ((ds (first d)) (e (rest d)))
                          (match
                            ((if (int< e -6) #t (not (int< e p))) (%b-exponential ds e))
                            ((int< e 0) (Str8 append "0." (%b-zeros (int- -1 e)) ds))
                            (#t (%b-point ds (int- (int- p 1) e))))))))))))))))

; toString (20.1.3.6): RADIX from 2 to 36, 10 when undefined
(javascript-method! %b-number-proto "toString" 1
  (fn (_ this args)
    (let ((x (%b-this-number "toString" this)) (rv (%b-arg args 0)))
      (let ((r (if (javascript-undefined? rv) 10 (javascript-to-integer rv))))
        (unless (if (javascript-int? r) (if (int< r 2) #f (int< r 37)) #f)
          (javascript-throw-range "toString() radix argument must be between 2 and 36"))
        (if (if (int= r 10) #t (not (javascript-finite? x))) (javascript-number->string x)
          (if (javascript-strict-equal? x 0) "0"
            (%b-signed x (fn (_ x) (javascript-radix-string x r)))))))))

(javascript-define! %b-number (%b-key "NaN") javascript-nan 0)
(javascript-define! %b-number (%b-key "POSITIVE_INFINITY") javascript-infinity 0)
(javascript-define! %b-number (%b-key "NEGATIVE_INFINITY") javascript-minus-infinity 0)
; 2^53 - 1 is exact in a double; canon makes it an int on a 64-bit word
(def %b-safe-max (javascript-canon (f-sub (Float pow (float-of 2) (float-of 53)) (float-of 1))))
(javascript-define! %b-number (%b-key "MAX_SAFE_INTEGER") %b-safe-max 0)
(javascript-define! %b-number (%b-key "MIN_SAFE_INTEGER") (javascript-negate %b-safe-max) 0)
(javascript-method! %b-number "isNaN" 1 (fn (_ this args) (javascript-nan? (%b-arg args 0))))
(javascript-method! %b-number "isFinite" 1
  (fn (_ this args) (let ((v (%b-arg args 0))) (if (javascript-number? v) (javascript-finite? v) #f))))
(def %b-integer?
  (fn (_ v)
    (if (javascript-int? v) #t
      (if (javascript-number? v) (if (javascript-finite? v) (f-eq v (Float trunc v)) #f) #f))))
(javascript-method! %b-number "isInteger" 1 (fn (_ this args) (%b-integer? (%b-arg args 0))))
(javascript-method! %b-number "isSafeInteger" 1
  (fn (_ this args)
    (let ((v (%b-arg args 0)))
      (if (%b-integer? v) (not (javascript-num< %b-safe-max (if (javascript-num< v 0) (javascript-negate v) v))) #f))))

; EPSILON (20.1.2.1), MAX_VALUE (20.1.2.6) and MIN_VALUE (20.1.2.9): 2^-52,
; (2 - 2^-52) x 2^1023 and 2^-1074
(def %b-two-to (fn (_ n) (Float pow (float-of 2) (float-of n))))
(javascript-define! %b-number (%b-key "EPSILON") (%b-two-to -52) 0)
(javascript-define! %b-number (%b-key "MAX_VALUE") (f-mul (f-sub (float-of 2) (%b-two-to -52)) (%b-two-to 1023)) 0)
(javascript-define! %b-number (%b-key "MIN_VALUE") (%b-two-to -1074) 0)

; Number.parseInt and Number.parseFloat (20.1.2.12, .13) are the global ones
(List for-each
  (fn (_ name)
    (javascript-define! %b-number (%b-key name) (javascript-get javascript-global-object (%b-key name)) javascript-flags-method))
  (list "parseInt" "parseFloat"))

; --- Math (20.2) ---------------------------------------------------------------------

(def %b-math (javascript-object-make (lit Math) %b-object-proto))
(javascript-define! javascript-global-object (%b-key "Math") %b-math javascript-flags-method)
(javascript-define! %b-math javascript-symbol-to-string-tag "Math" 4)
(javascript-define! %b-math (%b-key "PI") (Float pi) 0)
(javascript-define! %b-math (%b-key "E") (Float e) 0)
; the other value properties (20.2.1), each the double nearest its constant
(List for-each
  (fn (_ entry) (javascript-define! %b-math (%b-key (first entry)) (float-of (rest entry)) 0))
  (list (pair "LN10" "2.302585092994046") (pair "LN2" "0.6931471805599453")
        (pair "LOG10E" "0.4342944819032518") (pair "LOG2E" "1.4426950408889634")
        (pair "SQRT1_2" "0.7071067811865476") (pair "SQRT2" "1.4142135623730951")))

(def %b-math-float
  (fn (_ name f)
    (javascript-method! %b-math name 1
      (fn (_ this args)
        (let ((n (javascript-to-number (%b-arg args 0))))
          (javascript-canon (f (if (javascript-int? n) (float-of n) n))))))))

(%b-math-float "floor" (fn (_ x) (Float floor x)))
(%b-math-float "ceil" (fn (_ x) (Float ceil x)))
(%b-math-float "sqrt" (fn (_ x) (Float sqrt x)))
(%b-math-float "trunc" (fn (_ x) (Float trunc x)))
(%b-math-float "sin" (fn (_ x) (Float sin x)))
(%b-math-float "cos" (fn (_ x) (Float cos x)))
(%b-math-float "exp" (fn (_ x) (Float exp x)))
(%b-math-float "log" (fn (_ x) (Float log x)))
(%b-math-float "tan" (fn (_ x) (Float tan x)))
(%b-math-float "asin" (fn (_ x) (Float asin x)))
(%b-math-float "acos" (fn (_ x) (Float acos x)))
(%b-math-float "atan" (fn (_ x) (Float atan x)))
(%b-math-float "log2" (fn (_ x) (Float log2 x)))
(%b-math-float "log10" (fn (_ x) (Float log10 x)))

; A function of libm that x/num/float binds none of, through its libm-fn
; door.  The stub is made at the first call: one made at load is a cost to
; every program, and few call these.
(def %b-libm
  (fn (_ name)
    (let ((made ()))
      (fn (_ x)
        (when (null? made) (set! made (libm-fn (lit %b-libm-stub) "d->d" name)))
        (made x)))))

(List for-each
  (fn (_ name) (%b-math-float name (%b-libm name)))
  (list "cbrt" "log1p" "expm1" "sinh" "cosh" "tanh" "asinh" "acosh" "atanh"))

(def %b-float (fn (_ n) (if (javascript-int? n) (float-of n) n)))

(javascript-method! %b-math "atan2" 2
  (fn (_ this args)
    (let ((y (javascript-to-number (%b-arg args 0))) (x (javascript-to-number (%b-arg args 1))))
      (javascript-canon (Float atan2 (%b-float y) (%b-float x))))))

; Math.sign (20.2.2.29): NaN and either zero are themselves
(javascript-method! %b-math "sign" 1
  (fn (_ this args)
    (let ((n (javascript-to-number (%b-arg args 0))))
      (match
        ((javascript-int? n) (if (int< n 0) -1 (if (int= n 0) 0 1)))
        ((javascript-nan? n) n)
        ((f-eq n (float-of 0)) n)
        (#t (if (f-lt n (float-of 0)) -1 1))))))

; Math.hypot (20.2.2.18): an infinity among the arguments wins over a NaN.
; The sum is V8's: each argument over the largest, squared and added with
; Kahan's compensation, so the result is the same double on every libm.
(javascript-method! %b-math "hypot" 2
  (fn (_ this args)
    (let ((ns (List map (fn (_ a) (Float abs (%b-float (javascript-to-number a)))) args)))
      (match
        ((List any? (fn (_ n) (f-eq n javascript-infinity)) ns) javascript-infinity)
        ((List any? javascript-nan? ns) javascript-nan)
        (#t
          (let ((largest (List fold (fn (_ acc n) (if (f-lt acc n) n acc)) (float-of 0) ns)))
            (if (f-eq largest (float-of 0)) 0
              (javascript-canon
                (f-mul largest
                  (Float sqrt
                    (first
                      (List fold
                        (fn (_ acc n)
                          (let ((summand (f-sub (f-mul (f-div n largest) (f-div n largest)) (rest acc))))
                            (let ((sum (f-add (first acc) summand)))
                              (pair sum (f-sub (f-sub sum (first acc)) summand)))))
                        (pair (float-of 0) (float-of 0)) ns)))))))))))))

; Math.fround (20.2.2.17): the nearest single, as a double.  A single's
; grain at binary exponent e is 2^(e-23), and 2^-149 below the normal
; range; adding 2^(grain+52) puts the sum where a double's own grain is
; that one, so the add rounds, ties to even, and the subtract is exact.
(javascript-method! %b-math "fround" 1
  (fn (_ this args)
    (let ((n (javascript-to-number (%b-arg args 0))))
      (if (if (javascript-nan? n) #t (not (javascript-finite? n))) n
        (let ((f (%b-float n)))
          (if (f-eq f (float-of 0)) n
            (let ((e (int- (first (rest (float-split (first f)))) 1023)) (negative (f-lt f (float-of 0))))
              (let ((r (if (int< 127 e) javascript-infinity
                         (let ((c (%b-two-to (int+ 52 (if (int< e -126) -149 (int- e 23))))))
                           (f-sub (f-add (Float abs f) c) c)))))
                (let ((r (if (f-lt r (%b-two-to 128)) r javascript-infinity)))
                  (javascript-canon (if negative (f-mul r (float-of -1)) r)))))))))))

; Math.clz32 (20.2.2.11)
(javascript-method! %b-math "clz32" 1
  (fn (_ this args)
    ((fn (self u zeros) (if (int= u 0) zeros (self (int>> u 1) (int- zeros 1))))
     (javascript-to-uint32 (%b-arg args 0)) 32)))

; Math.imul (20.2.2.19): the product's low 32 bits, by halves so that no
; partial product passes 2^48
(javascript-method! %b-math "imul" 2
  (fn (_ this args)
    (let ((a (javascript-to-uint32 (%b-arg args 0))) (b (javascript-to-uint32 (%b-arg args 1))))
      (let ((al (int& a 65535)) (ah (int>> a 16)) (bl (int& b 65535)) (bh (int>> b 16)))
        (javascript-to-int32
          (int+ (int* al bl) (int<< (int& (int+ (int* ah bl) (int* al bh)) 65535) 16)))))))

; Math.random (20.2.2.27): x/num/random's software generator, seeded once
; from the kernel's
(def %b-random
  (let ((source ()))
    (fn (_)
      (import x/num/random)
      (when (null? source) (set! source (Random sw (int+ 1 ((Random hw) int 2147483646)))))
      (source float))))
(javascript-method! %b-math "random" 0 (fn (_ this args) (javascript-canon (%b-random))))

(javascript-method! %b-math "abs" 1
  (fn (_ this args)
    (let ((n (javascript-to-number (%b-arg args 0))))
      (if (javascript-int? n) (if (int< n 0) (int- 0 n) n) (javascript-canon (Float abs n))))))

; Math.round (20.2.2.28): the nearest integer, a half rounding up
(javascript-method! %b-math "round" 1
  (fn (_ this args)
    (let ((n (javascript-to-number (%b-arg args 0))))
      (if (javascript-int? n) n
        (if (javascript-finite? n)
          (let ((r (Float floor (f-add n (f-div (float-of 1) (float-of 2))))))
            (if (if (f-eq r (float-of 0)) (f-lt n (float-of 0)) #f) javascript-minus-zero (javascript-canon r)))
          n)))))

(def %b-extreme
  (fn (_ name start better)
    (javascript-method! %b-math name 2
      (fn (_ this args)
        (let ((ns (List map javascript-to-number args)))
          (List fold (fn (_ acc n) (if (if (javascript-nan? acc) #t (javascript-nan? n)) javascript-nan (if (better n acc) n acc))) start ns))))))

(%b-extreme "max" javascript-minus-infinity
  (fn (_ n acc) (if (javascript-num< acc n) #t (if (javascript-minus-zero? acc) (if (javascript-int? n) (int= n 0) #f) #f))))
(%b-extreme "min" javascript-infinity
  (fn (_ n acc) (if (javascript-num< n acc) #t (if (javascript-minus-zero? n) (if (javascript-int? acc) (int= acc 0) #f) #f))))

(javascript-method! %b-math "pow" 2
  (fn (_ this args)
    (let ((b (javascript-to-number (%b-arg args 0))) (e (javascript-to-number (%b-arg args 1))))
      (javascript-canon (Float pow (if (javascript-int? b) (float-of b) b) (if (javascript-int? e) (float-of e) e))))))

; --- String (21.1) -------------------------------------------------------------------

(def %b-string-proto (javascript-object-make (lit String) %b-object-proto))
(javascript-internal-set! %b-string-proto "")
(javascript-define! %b-string-proto (%b-key "length") 0 0)
(javascript-intrinsic-set! (lit StringPrototype) %b-string-proto)
(def %b-string
  (%b-constructor "String" 1 %b-string-proto
    ; String(symbol) is its descriptive string, where ToString would throw (21.1.1.1)
    (fn (_ this args)
      (if (null? args) ""
        (if (javascript-symbol? (first args)) (javascript-key->text (first args)) (javascript-to-string (first args)))))
    (fn (_ args nt)
      (let ((s (if (null? args) "" (javascript-to-string (first args)))))
        (let ((o (javascript-object-make (lit String) (%b-proto-from nt %b-string-proto))))
          (javascript-internal-set! o s)
          (javascript-string-object-own! o s)
          o)))))

; A generic String.prototype method NAME (21.1.3): its receiver first made
; to pass RequireObjectCoercible, the TypeError naming the method as V8 does
(def %b-string-method!
  (fn (_ name length call)
    (javascript-method! %b-string-proto name length
      (fn (_ this args)
        (when (javascript-nullish? this)
          (javascript-throw-type (Str8 append "String.prototype." name " called on null or undefined")))
        (call this args)))))

; thisStringValue (21.1.3)

(def %b-string-value
  (fn (_ this)
    (match
      ((javascript-string? this) this)
      ((if (javascript-object? this) (eq? (javascript-class this) (lit String)) #f) (javascript-internal this))
      (#t (javascript-throw-type "String.prototype.toString requires that 'this' be a String")))))

(javascript-method! %b-string-proto "toString" 0 (fn (_ this args) (%b-string-value this)))
(javascript-method! %b-string-proto "valueOf" 0 (fn (_ this args) (%b-string-value this)))

(javascript-method! %b-string "fromCharCode" 1
  (fn (_ this args) (javascript-string-of-units (List map (fn (_ a) (int& (javascript-to-int32 a) 65535)) args))))

; A position argument clamped into 0..LEN
(def %b-clamp (fn (_ v len) (let ((i (javascript-to-integer v))) (if (javascript-int? i) (if (int< i 0) 0 (if (int< len i) len i)) (if (javascript-num< i 0) 0 len)))))

(%b-string-method! "charAt" 1
  (fn (_ this args)
    (let ((s (javascript-to-string this)) (i (javascript-to-integer (%b-arg args 0))))
      (if (if (javascript-int? i) (if (int< i 0) #f (int< i (javascript-string-length s))) #f)
        (javascript-string-slice s i (int+ i 1)) ""))))

(%b-string-method! "charCodeAt" 1
  (fn (_ this args)
    (let ((s (javascript-to-string this)) (i (javascript-to-integer (%b-arg args 0))))
      (if (if (javascript-int? i) (if (int< i 0) #f (int< i (javascript-string-length s))) #f)
        (javascript-string-unit s i) javascript-nan))))

; Whether NEEDLE's units are HAY's from index I, which leaves room for them
(def %b-at?
  (fn (_ hay needle i)
    (List all? (fn (_ k) (int= (javascript-string-unit hay (int+ i k)) (javascript-string-unit needle k)))
      (List range 0 (javascript-string-length needle)))))

; The first index at or past FROM where NEEDLE's units start in HAY's, nil when none
(def %b-index-of
  (fn (_ hay needle from)
    (let ((h (javascript-string-length hay)) (n (javascript-string-length needle)))
      (let ((go (fn (self i) (if (int< (int- h n) i) () (if (%b-at? hay needle i) i (self (int+ i 1)))))))
        (go from)))))

(%b-string-method! "indexOf" 1
  (fn (_ this args)
    (let ((s (javascript-to-string this)) (needle (javascript-to-string (%b-arg args 0))))
      (let ((r (%b-index-of s needle (%b-clamp (%b-arg args 1) (javascript-string-length s)))))
        (if (null? r) -1 r)))))

; lastIndexOf (21.1.3.9): the last start at or before the position, a NaN
; position meaning the end
(%b-string-method! "lastIndexOf" 1
  (fn (_ this args)
    (let ((s (javascript-to-string this)) (needle (javascript-to-string (%b-arg args 0))))
      (let ((h (javascript-string-length s)) (n (javascript-string-length needle))
            (pos (javascript-to-number (%b-arg args 1))))
        (let ((start (%b-min (if (javascript-nan? pos) h (%b-clamp pos h)) (int- h n))))
          (let ((go (fn (self i) (if (int< i 0) -1 (if (%b-at? s needle i) i (self (int- i 1)))))))
            (go start)))))))

(%b-string-method! "slice" 2
  (fn (_ this args)
    (let ((s (javascript-to-string this)))
      (let ((len (javascript-string-length s)))
        (let ((from (%b-relative (%b-arg args 0) len 0)) (to (%b-relative (%b-arg args 1) len len)))
          (if (int< from to) (javascript-string-slice s from to) ""))))))

(%b-string-method! "substring" 2
  (fn (_ this args)
    (let ((s (javascript-to-string this)))
      (let ((len (javascript-string-length s)))
        (let ((a (%b-clamp (%b-arg args 0) len))
              (b (if (javascript-undefined? (%b-arg args 1)) len (%b-clamp (%b-arg args 1) len))))
          (javascript-string-slice s (%b-min a b) (%b-max a b)))))))

(def %b-case-map
  (fn (_ name lo hi delta)
    (%b-string-method! name 0
      (fn (_ this args)
        (javascript-string-of-units
          (List map (fn (_ u) (if (if (int< (int- lo 1) u) (int< u (int+ hi 1)) #f) (int+ u delta) u))
            (javascript-string-units (javascript-to-string this))))))))
(%b-case-map "toUpperCase" 97 122 -32)
(%b-case-map "toLowerCase" 65 90 32)

(%b-string-method! "trim" 0
  (fn (_ this args)
    (let ((us (javascript-string-units (javascript-to-string this))))
      (javascript-string-of-units (List reverse (List drop-while %b-blank? (List reverse (List drop-while %b-blank? us))))))))

; The method under the well-known symbol KEY of a pattern argument that is
; neither undefined nor null, nil when it has none (21.1.3.11, .14, .15, .17)
(def %b-pattern-method
  (fn (_ pattern key) (if (javascript-nullish? pattern) () (javascript-get-method pattern key))))

; String.prototype.split (21.1.3.17): a separator with Symbol.split splits;
; else the pieces between the separator's occurrences, at most LIMIT of them
(%b-string-method! "split" 2
  (fn (_ this args)
    (let ((sep (%b-arg args 0)) (limit (%b-arg args 1)))
      (let ((splitter (%b-pattern-method sep javascript-symbol-split)))
        (if (not (null? splitter)) (javascript-call splitter sep (list this limit))
          (let ((s (javascript-to-string this))
                (lim (if (javascript-undefined? limit) () (javascript-to-uint32 limit))))
            (let ((pieces
                    (if (javascript-undefined? sep) (list s)
                      (let ((sep (javascript-to-string sep)))
                        (let ((n (javascript-string-length s)) (m (javascript-string-length sep)))
                          (if (int= m 0)
                            (List map (fn (_ i) (javascript-string-slice s i (int+ i 1))) (List range 0 n))
                            (let ((go (fn (self from acc)
                                        (let ((at (%b-index-of s sep from)))
                                          (if (null? at) (List reverse (pair (javascript-string-slice s from n) acc))
                                            (self (int+ at m) (pair (javascript-string-slice s from at) acc)))))))
                              (go 0 ()))))))))
              (javascript-array-of
                (if (if (null? lim) #f (int< lim (List length pieces))) (List take lim pieces) pieces)))))))))

; The decimal digit unit U's value, nil when it is none
(def %b-decimal (fn (_ u) (if (if (int< 47 u) (int< u 58) #f) (int- u 48) ())))

; (javascript-substitution MATCHED S POSITION CAPTURES REPLACEMENT) --
; GetSubstitution (21.1.3.14.1): REPLACEMENT with $$, $&, $`, $' and $n
; or $nn replaced, CAPTURES a list of each group's text or undefined.  A
; $nn past the captures is read as $n then a digit, as V8 does; anything
; else after $ is kept.
(def javascript-substitution
  (fn (_ matched s position captures replacement)
    (let ((us (javascript-string-units replacement))
          (tail (int+ position (javascript-string-length matched)))
          (m (List length captures)))
      (let ((capture (fn (_ n) (let ((c (List ref (int- n 1) captures))) (if (javascript-undefined? c) () (javascript-string-units c))))))
        (let ((go (fn (self xs acc)
                    (match
                      ((null? xs) (List reverse acc))
                      ((if (int= (first xs) 36) (pair? (rest xs)) #f)
                        (let ((c (first (rest xs))) (after (rest (rest xs))))
                          (let ((d1 (%b-decimal c)) (d2 (if (pair? after) (%b-decimal (first after)) ())))
                            (let ((two (if (if (null? d1) #f (not (null? d2))) (int+ (int* 10 d1) d2) 0)))
                              (match
                                ((int= c 36) (self after (pair 36 acc)))
                                ((int= c 38) (self after (List append (List reverse (javascript-string-units matched)) acc)))
                                ((int= c 96) (self after (List append (List reverse (javascript-string-units (javascript-string-slice s 0 position))) acc)))
                                ((int= c 39) (self after (List append (List reverse (javascript-string-units (javascript-string-slice s tail (javascript-string-length s)))) acc)))
                                ((if (int< 0 two) (not (int< m two)) #f) (self (rest after) (List append (List reverse (capture two)) acc)))
                                ((if (null? d1) #f (if (int< 0 d1) (not (int< m d1)) #f)) (self after (List append (List reverse (capture d1)) acc)))
                                (#t (self (rest xs) (pair 36 acc))))))))
                      (#t (self (rest xs) (pair (first xs) acc)))))))
          (javascript-string-of-units (go us ())))))))

; String.prototype.replace (21.1.3.14): a pattern with Symbol.replace
; replaces; else the first occurrence of the pattern's text, by a function's
; answer or a replacement text
(%b-string-method! "replace" 2
  (fn (_ this args)
    (let ((pattern (%b-arg args 0)) (replace-value (%b-arg args 1)))
      (let ((replacer (%b-pattern-method pattern javascript-symbol-replace)))
        (if (not (null? replacer)) (javascript-call replacer pattern (list this replace-value))
          (let ((s (javascript-to-string this)) (search (javascript-to-string pattern)))
            (let ((callable (javascript-callable? replace-value)))
              (let ((replace-value (if callable replace-value (javascript-to-string replace-value))))
                (let ((at (%b-index-of s search 0)))
                  (if (null? at) s
                    (let ((text (if callable (javascript-to-string (javascript-call replace-value javascript-undefined (list search at s)))
                                  (javascript-substitution search s at () replace-value))))
                      (javascript-string-concat (javascript-string-slice s 0 at)
                        (javascript-string-concat text
                          (javascript-string-slice s (int+ at (javascript-string-length search)) (javascript-string-length s)))))))))))))))

; String.prototype.match and search (21.1.3.11, 21.1.3.15): a pattern with
; the method asks it; anything else is made a RegExp (RegExpCreate), whose
; method is asked
(List for-each
  (fn (_ e)
    (%b-string-method! (first e) 1
      (fn (_ this args)
        (let ((pattern (%b-arg args 0)))
          (let ((m (%b-pattern-method pattern (rest e))))
            (if (not (null? m)) (javascript-call m pattern (list this))
              (let ((s (javascript-to-string this)))
                (let ((rx (let ((c (javascript-intrinsic (lit RegExp)))) (javascript-construct c (list pattern javascript-undefined) c))))
                  (javascript-call (javascript-get rx (rest e)) rx (list s))))))))))
  (list (pair "match" javascript-symbol-match) (pair "search" javascript-symbol-search)))

(%b-string-method! "concat" 1
  (fn (_ this args)
    (List fold (fn (_ acc a) (javascript-string-concat acc (javascript-to-string a))) (javascript-to-string this) args)))

; codePointAt (21.1.3.3): the code point at a unit, a surrogate pair read as one
(%b-string-method! "codePointAt" 1
  (fn (_ this args)
    (let ((s (javascript-to-string this)) (i (javascript-to-integer (%b-arg args 0))))
      (let ((n (javascript-string-length s)))
        (if (if (javascript-int? i) (if (int< i 0) #f (int< i n)) #f)
          (let ((hi (javascript-string-unit s i)))
            (let ((lo (if (int< (int+ i 1) n) (javascript-string-unit s (int+ i 1)) 0)))
              (if (if (int< 55295 hi) (int< hi 56320) #f)
                (if (if (int< 56319 lo) (int< lo 57344) #f)
                  (int+ (int+ (int* (int- hi 55296) 1024) (int- lo 56320)) 65536)
                  hi)
                hi)))
          javascript-undefined)))))

; The search text of startsWith, endsWith and includes (21.1.3.7): a
; TypeError when it is a RegExp by IsRegExp (7.2.8)
(def %b-search-string
  (fn (_ name v)
    (when (if (javascript-object? v)
            (let ((m (javascript-get v javascript-symbol-match)))
              (if (javascript-undefined? m) (eq? (javascript-class v) (lit RegExp)) (javascript-truthy? m)))
            #f)
      (javascript-throw-type (Str8 append "First argument to String.prototype." name " must not be a regular expression")))
    (javascript-to-string v)))

(%b-string-method! "startsWith" 1
  (fn (_ this args)
    (let ((s (javascript-to-string this)) (needle (%b-search-string "startsWith" (%b-arg args 0))))
      (let ((start (%b-clamp (%b-arg args 1) (javascript-string-length s))))
        (if (int< (javascript-string-length s) (int+ start (javascript-string-length needle))) #f
          (%b-at? s needle start))))))

(%b-string-method! "endsWith" 1
  (fn (_ this args)
    (let ((s (javascript-to-string this)) (needle (%b-search-string "endsWith" (%b-arg args 0))))
      (let ((len (javascript-string-length s)))
        (let ((end (if (javascript-undefined? (%b-arg args 1)) len (%b-clamp (%b-arg args 1) len))))
          (let ((start (int- end (javascript-string-length needle))))
            (if (int< start 0) #f (%b-at? s needle start))))))))

(%b-string-method! "includes" 1
  (fn (_ this args)
    (let ((s (javascript-to-string this)) (needle (%b-search-string "includes" (%b-arg args 0))))
      (not (null? (%b-index-of s needle (%b-clamp (%b-arg args 1) (javascript-string-length s))))))))

; repeat (21.1.3.13)
(%b-string-method! "repeat" 1
  (fn (_ this args)
    (let ((s (javascript-to-string this)) (n (javascript-to-integer (%b-arg args 0))))
      (unless (if (javascript-int? n) (not (int< n 0)) #f)
        (javascript-throw-range (Str8 append "Invalid count value: " (javascript-string->utf8 (javascript-to-string n)))))
      (List fold (fn (_ acc i) (javascript-string-concat acc s)) "" (List range 0 n)))))

; substr (B.2.3.1): LENGTH units from a start that counts back from the end
; when negative
(%b-string-method! "substr" 2
  (fn (_ this args)
    (let ((s (javascript-to-string this)))
      (let ((len (javascript-string-length s)))
        (let ((start (%b-relative (javascript-to-integer (%b-arg args 0)) len 0))
              (count (if (javascript-undefined? (%b-arg args 1)) len (%b-clamp (%b-arg args 1) len))))
          (let ((end (%b-min len (int+ start count))))
            (if (int< start end) (javascript-string-slice s start end) "")))))))

; String.fromCodePoint (21.1.2.2)
(javascript-method! %b-string "fromCodePoint" 1
  (fn (_ this args)
    (javascript-string-of-units
      (List fold
        (fn (_ acc a)
          (let ((n (javascript-to-number a)))
            (unless (if (javascript-int? n) (if (int< n 0) #f (int< n 1114112)) #f)
              (javascript-throw-range (Str8 append "Invalid code point " (javascript-string->utf8 (javascript-to-string n)))))
            (List append acc
              (if (int< n 65536) (list n)
                (let ((c (int- n 65536)))
                  (list (int+ 55296 (int>> c 10)) (int+ 56320 (int& c 1023))))))))
        () args))))

; String.raw (21.1.2.4): the raw strings of a template object with the
; substitutions between them
(javascript-method! %b-string "raw" 1
  (fn (_ this args)
    (let ((raw (javascript-to-object (javascript-get (javascript-to-object (%b-arg args 0)) (%b-key "raw")))))
      (let ((n (%b-length raw)) (subs (if (null? args) () (rest args))))
        (let ((go (fn (self i subs acc)
                    (let ((acc (javascript-string-concat acc (javascript-to-string (javascript-get raw (%b-index-key i))))))
                      (if (int< (int+ i 1) n)
                        (self (int+ i 1) (if (null? subs) () (rest subs))
                          (if (null? subs) acc (javascript-string-concat acc (javascript-to-string (first subs)))))
                        acc)))))
          (if (int< 0 n) (go 0 subs "") ""))))))

; --- Array (22.1) --------------------------------------------------------------------

(def %b-array-proto javascript-array-prototype)
; Array (22.1.1): one Number argument is a length, which ToUint32 must keep
(def %b-array-make
  (fn (_ args)
    (if (if (pair? args) (if (null? (rest args)) (javascript-number? (first args)) #f) #f)
      (let ((n (first args)))
        (unless (javascript-strict-equal? (javascript-to-uint32 n) n) (javascript-throw-range "Invalid array length"))
        (let ((a (javascript-array-of ()))) (javascript-array-set-length! a n) a))
      (javascript-array-of args))))

(def %b-array
  (%b-constructor "Array" 1 %b-array-proto
    (fn (_ this args) (%b-array-make args))
    (fn (_ args nt) (let ((a (%b-array-make args))) (javascript-proto-set! a (%b-proto-from nt %b-array-proto)) a))))

(javascript-method! %b-array "isArray" 1
  (fn (_ this args) (javascript-array? (%b-arg args 0))))

(javascript-species-getter! %b-array)

; ArraySpeciesCreate (9.4.2.3): what an array method that makes an array
; makes, of length N: an Array, unless O is an array whose constructor's
; Symbol.species names another constructor
(def %b-species-create
  (fn (_ o n)
    (let ((c (if (javascript-array? o) (javascript-get o (%b-key "constructor")) javascript-undefined)))
      (let ((c (if (javascript-object? c)
                 (let ((s (javascript-get c javascript-symbol-species))) (if (eq? s javascript-null) javascript-undefined s))
                 c)))
        (match
          ((if (javascript-undefined? c) #t (eq? c %b-array)) (%b-array-make (list n)))
          ((not (javascript-constructor? c)) (javascript-throw-type "object.constructor[Symbol.species] is not a constructor"))
          (#t (javascript-construct c (list n) c)))))))

; CreateDataPropertyOrThrow of an array method's result
(def %b-create! (fn (_ a i v) (javascript-create-data! a (%b-index-key i) v)))

(def %b-length (fn (_ o) (let ((n (javascript-to-integer (javascript-get o (%b-key "length"))))) (if (javascript-int? n) (if (int< n 0) 0 n) 0))))
(def %b-index-key (fn (_ i) (str->sym (Str8 str i))))

; A relative index V of a length LEN (22.1.3): from the end when negative,
; clamped to 0 and LEN, D when V is undefined
(def %b-relative
  (fn (_ v len d)
    (if (javascript-undefined? v) d
      (let ((i (javascript-to-integer v)))
        (if (javascript-int? i) (if (int< i 0) (%b-max 0 (int+ len i)) (%b-min i len))
          (if (javascript-num< i 0) 0 len))))))

(javascript-method! %b-array-proto "push" 1
  (fn (_ this args)
    (let ((o (javascript-to-object this)))
      (let ((n (List fold (fn (_ i v) (do (javascript-put! o (%b-index-key i) v #t) (int+ i 1))) (%b-length o) args)))
        (javascript-put! o (%b-key "length") n #t)
        n))))

(javascript-method! %b-array-proto "pop" 0
  (fn (_ this args)
    (let ((o (javascript-to-object this)))
      (let ((n (%b-length o)))
        (if (int= n 0) (do (javascript-put! o (%b-key "length") 0 #t) javascript-undefined)
          (let ((v (javascript-get o (%b-index-key (int- n 1)))))
            (javascript-object-delete! o (%b-index-key (int- n 1)))
            (javascript-put! o (%b-key "length") (int- n 1) #t)
            v))))))

; The elements of O, holes as undefined, as Array.prototype's methods read them
(def %b-elements (fn (_ o) (List map (fn (_ i) (javascript-get o (%b-index-key i))) (List range 0 (%b-length o)))))

(javascript-method! %b-array-proto "join" 1
  (fn (_ this args)
    (let ((o (javascript-to-object this)) (sep (%b-arg args 0)))
      (let ((sep (if (javascript-undefined? sep) "," (javascript-to-string sep))))
        (let ((parts (List map (fn (_ v) (if (javascript-nullish? v) "" (javascript-to-string v))) (%b-elements o))))
          (if (null? parts) ""
            (List fold (fn (_ acc p) (javascript-string-concat acc (javascript-string-concat sep p))) (first parts) (rest parts))))))))

(javascript-method! %b-array-proto "toString" 0
  (fn (_ this args)
    (let ((o (javascript-to-object this)))
      (let ((j (javascript-get o (%b-key "join"))))
        (if (javascript-callable? j) (javascript-call j o ())
          (javascript-call (javascript-get %b-object-proto (%b-key "toString")) o ()))))))

(javascript-method! %b-array-proto "indexOf" 1
  (fn (_ this args)
    (let ((o (javascript-to-object this)) (x (%b-arg args 0)))
      (let ((n (%b-length o)))
        (let ((go (fn (self i)
                    (if (int< i n)
                      (let ((k (%b-index-key i)))
                        (if (if (javascript-object-has? o k) (javascript-strict-equal? (javascript-get o k) x) #f) i (self (int+ i 1))))
                      -1))))
          (go (%b-relative (%b-arg args 1) n 0)))))))

; lastIndexOf (22.1.3.14): from fromIndex, or the last index, down
(javascript-method! %b-array-proto "lastIndexOf" 1
  (fn (_ this args)
    (let ((o (javascript-to-object this)) (x (%b-arg args 0)))
      (let ((n (%b-length o)))
        (let ((from (if (pair? (rest args))
                      (let ((i (javascript-to-integer (first (rest args)))))
                        (if (javascript-int? i) (if (int< i 0) (int+ n i) (%b-min i (int- n 1)))
                          (if (javascript-num< i 0) -1 (int- n 1))))
                      (int- n 1))))
          (let ((go (fn (self i)
                      (if (int< i 0) -1
                        (let ((k (%b-index-key i)))
                          (if (if (javascript-object-has? o k) (javascript-strict-equal? (javascript-get o k) x) #f) i (self (int- i 1))))))))
            (go from)))))))

; The callback argument F, a TypeError when it cannot be called
(def %b-callback (fn (_ f) (if (javascript-callable? f) f (javascript-throw-not-callable f))))

; The callback on each element of THIS that is there, with its index and
; the object; STEP sees the index, the element and what the callback answered
(def %b-each
  (fn (_ this args step)
    (let ((o (javascript-to-object this)) (f (%b-callback (%b-arg args 0))) (t (%b-arg args 1)))
      (let ((n (%b-length o)))
        (List for-each
          (fn (_ i)
            (let ((k (%b-index-key i)))
              (when (javascript-object-has? o k)
                (let ((v (javascript-get o k)))
                  (step i v (javascript-call f t (list v i o)))))))
          (List range 0 n))))))

(javascript-method! %b-array-proto "forEach" 1
  (fn (_ this args) (%b-each this args (fn (_ i v r) ())) javascript-undefined))

(javascript-method! %b-array-proto "map" 1
  (fn (_ this args)
    (let ((o (javascript-to-object this)))
      (let ((out (%b-species-create o (%b-length o))))
        (%b-each this args (fn (_ i v r) (%b-create! out i r)))
        out))))

(javascript-method! %b-array-proto "filter" 1
  (fn (_ this args)
    (let ((out (%b-species-create (javascript-to-object this) 0)) (to 0))
      (%b-each this args (fn (_ i v r) (when (javascript-truthy? r) (%b-create! out to v) (set! to (int+ to 1)))))
      out)))

(javascript-method! %b-array-proto "some" 1
  (fn (_ this args)
    (let ((hit #f))
      (%b-each this args (fn (_ i v r) (when (javascript-truthy? r) (set! hit #t))))
      hit)))

(javascript-method! %b-array-proto "every" 1
  (fn (_ this args)
    (let ((ok #t))
      (%b-each this args (fn (_ i v r) (unless (javascript-truthy? r) (set! ok #f))))
      ok)))

; reduce (22.1.3.18) and reduceRight (22.1.3.19): F folded over the indices
; that are there, in the order ORDER puts them
(def %b-reduce
  (fn (_ this args order)
    (let ((o (javascript-to-object this)) (f (%b-callback (%b-arg args 0))))
      (let ((present (order (List filter (fn (_ i) (javascript-object-has? o (%b-index-key i))) (List range 0 (%b-length o))))))
        (let ((start (if (pair? (rest args)) (first (rest args))
                       (if (null? present) (javascript-throw-type "Reduce of empty array with no initial value")
                         (javascript-get o (%b-index-key (first present))))))
              (from (if (pair? (rest args)) present (rest present))))
          (List fold (fn (_ acc i) (javascript-call f javascript-undefined (list acc (javascript-get o (%b-index-key i)) i o))) start from))))))

(javascript-method! %b-array-proto "reduce" 1 (fn (_ this args) (%b-reduce this args (fn (_ is) is))))
(javascript-method! %b-array-proto "reduceRight" 1 (fn (_ this args) (%b-reduce this args (fn (_ is) (List reverse is)))))

; find (22.1.3.8) and findIndex (22.1.3.9): the first index, holes included,
; whose element the predicate holds for, nil when none
(def %b-find
  (fn (_ this args)
    (let ((o (javascript-to-object this)) (f (%b-callback (%b-arg args 0))) (t (%b-arg args 1)))
      (let ((n (%b-length o)))
        (let ((go (fn (self i)
                    (if (int< i n)
                      (let ((v (javascript-get o (%b-index-key i))))
                        (if (javascript-truthy? (javascript-call f t (list v i o))) (pair i v) (self (int+ i 1))))
                      ()))))
          (go 0))))))

(javascript-method! %b-array-proto "find" 1
  (fn (_ this args) (let ((hit (%b-find this args))) (if (null? hit) javascript-undefined (rest hit)))))
(javascript-method! %b-array-proto "findIndex" 1
  (fn (_ this args) (let ((hit (%b-find this args))) (if (null? hit) -1 (first hit)))))

; fill (22.1.3.6)
(javascript-method! %b-array-proto "fill" 1
  (fn (_ this args)
    (let ((o (javascript-to-object this)))
      (let ((n (%b-length o)) (v (%b-arg args 0)))
        (let ((from (%b-relative (%b-arg args 1) n 0)) (to (%b-relative (%b-arg args 2) n n)))
          (when (int< from to)
            (List for-each (fn (_ i) (javascript-put! o (%b-index-key i) v #t)) (List range from to)))
          o)))))

; copyWithin (22.1.3.3): the elements from start to end copied to target,
; back to front when the two overlap that way; a hole copies as a delete
(javascript-method! %b-array-proto "copyWithin" 2
  (fn (_ this args)
    (let ((o (javascript-to-object this)))
      (let ((n (%b-length o)))
        (let ((to (%b-relative (%b-arg args 0) n 0))
              (from (%b-relative (%b-arg args 1) n 0))
              (end (%b-relative (%b-arg args 2) n n)))
          (let ((count (%b-min (int- end from) (int- n to))))
            (when (int< 0 count)
              (let ((steps (List range 0 count)))
                (List for-each
                  (fn (_ s)
                    (let ((fk (%b-index-key (int+ from s))) (tk (%b-index-key (int+ to s))))
                      (if (javascript-object-has? o fk)
                        (javascript-put! o tk (javascript-get o fk) #t)
                        (%b-delete! o tk))))
                  (if (if (int< from to) (int< to (int+ from count)) #f) (List reverse steps) steps))))
            o))))))

; DeletePropertyOrThrow (7.3.10)
(def %b-delete!
  (fn (_ o k)
    (unless (javascript-object-delete! o k)
      (javascript-throw-type (Str8 append "Cannot delete property '" (javascript-string->utf8 (javascript-key->text k)) "' of "
        (javascript-string->utf8 (javascript-call (javascript-get %b-object-proto (%b-key "toString")) o ())))))))

; splice (22.1.3.25)
(javascript-method! %b-array-proto "splice" 2
  (fn (_ this args)
    (let ((o (javascript-to-object this)))
      (let ((n (%b-length o)))
        (let ((start (%b-relative (if (null? args) javascript-undefined (first args)) n 0))
              (items (if (if (pair? args) (pair? (rest args)) #f) (rest (rest args)) ())))
          (let ((dc (match ((null? args) 0)
                           ((null? (rest args)) (int- n start))
                           (#t (let ((d (javascript-to-integer (first (rest args)))))
                                 (if (javascript-int? d) (%b-max 0 (%b-min d (int- n start)))
                                   (if (javascript-num< d 0) 0 (int- n start)))))))
                (ic (List length items)))
            (let ((out (%b-species-create o dc)))
              (List for-each
                (fn (_ i)
                  (let ((k (%b-index-key (int+ start i))))
                    (when (javascript-object-has? o k) (%b-create! out i (javascript-get o k)))))
                (List range 0 dc))
              (javascript-put! out (%b-key "length") dc #t)
              ; the elements after the deleted ones moved to follow the items
              (let ((move (fn (_ k)
                            (let ((fk (%b-index-key (int+ k dc))) (tk (%b-index-key (int+ k ic))))
                              (if (javascript-object-has? o fk) (javascript-put! o tk (javascript-get o fk) #t) (%b-delete! o tk))))))
                (match
                  ((int< ic dc)
                    (do (List for-each move (List range start (int- n dc)))
                        (List for-each (fn (_ k) (%b-delete! o (%b-index-key k))) (List reverse (List range (int+ (int- n dc) ic) n)))))
                  ((int< dc ic)
                    (List for-each move (List reverse (List range start (int- n dc)))))
                  (#t ())))
              (List fold (fn (_ i v) (do (javascript-put! o (%b-index-key i) v #t) (int+ i 1))) start items)
              (javascript-put! o (%b-key "length") (int+ (int- n dc) ic) #t)
              out)))))))

(javascript-method! %b-array-proto "slice" 2
  (fn (_ this args)
    (let ((o (javascript-to-object this)))
      (let ((len (%b-length o)))
        (let ((from (%b-relative (%b-arg args 0) len 0)) (to (%b-relative (%b-arg args 1) len len)))
          (let ((count (if (int< from to) (int- to from) 0)))
            (let ((out (%b-species-create o count)))
              ; the elements that are there, holes left holes
              (List for-each
                (fn (_ i)
                  (let ((k (%b-index-key i)))
                    (when (javascript-object-has? o k) (%b-create! out (int- i from) (javascript-get o k)))))
                (if (int< from to) (List range from to) ()))
              (javascript-put! out (%b-key "length") count #t)
              out)))))))

; IsConcatSpreadable (22.1.3.1.1): Symbol.isConcatSpreadable when it says,
; else whether V is an array
(def %b-spreadable?
  (fn (_ v)
    (if (not (javascript-object? v)) #f
      (let ((s (javascript-get v javascript-symbol-is-concat-spreadable)))
        (if (javascript-undefined? s) (javascript-array? v) (javascript-truthy? s))))))

(javascript-method! %b-array-proto "concat" 1
  (fn (_ this args)
    (let ((o (javascript-to-object this)))
      (let ((out (%b-species-create o 0)))
        (let ((n (List fold
                   (fn (_ n e)
                     (if (%b-spreadable? e)
                       (List fold
                         (fn (_ n i)
                           (let ((k (%b-index-key i)))
                             (when (javascript-object-has? e k) (%b-create! out n (javascript-get e k)))
                             (int+ n 1)))
                         n (List range 0 (%b-length e)))
                       (do (%b-create! out n e) (int+ n 1))))
                   0 (pair o args))))
          (javascript-put! out (%b-key "length") n #t)
          out)))))

; Array.prototype[Symbol.unscopables] (22.1.3.31): the names a with
; statement leaves out
(javascript-define! %b-array-proto javascript-symbol-unscopables
  (let ((u (javascript-object-make (lit Object) javascript-null)))
    (List for-each (fn (_ name) (javascript-define! u (%b-key name) #t javascript-flags-all))
      (list "copyWithin" "entries" "fill" "find" "findIndex" "keys" "values"))
    u)
  4)

(javascript-method! %b-array-proto "reverse" 0
  (fn (_ this args)
    (let ((o (javascript-to-object this)))
      (let ((vs (List reverse (%b-elements o))))
        (List fold (fn (_ i v) (do (javascript-put! o (%b-index-key i) v #t) (int+ i 1))) 0 vs)
        o))))

(javascript-method! %b-array-proto "shift" 0
  (fn (_ this args)
    (let ((o (javascript-to-object this)))
      (let ((vs (%b-elements o)))
        (if (null? vs) (do (javascript-put! o (%b-key "length") 0 #t) javascript-undefined)
          (do (List fold (fn (_ i v) (do (javascript-put! o (%b-index-key i) v #t) (int+ i 1))) 0 (rest vs))
              (javascript-object-delete! o (%b-index-key (int- (List length vs) 1)))
              (javascript-put! o (%b-key "length") (int- (List length vs) 1) #t)
              (first vs)))))))

(javascript-method! %b-array-proto "unshift" 1
  (fn (_ this args)
    (let ((o (javascript-to-object this)))
      (let ((vs (List append args (%b-elements o))))
        (List fold (fn (_ i v) (do (javascript-put! o (%b-index-key i) v #t) (int+ i 1))) 0 vs)
        (javascript-put! o (%b-key "length") (List length vs) #t)
        (List length vs)))))

; sort (22.1.3.24): undefined last, then by the comparator or by String order
(javascript-method! %b-array-proto "sort" 1
  (fn (_ this args)
    (let ((o (javascript-to-object this)) (cmp (%b-arg args 0)))
      (let ((vs (%b-elements o)))
        (let ((defined (List filter (fn (_ v) (not (javascript-undefined? v))) vs))
              (undefs (List filter javascript-undefined? vs)))
          (let ((less (if (javascript-undefined? cmp)
                        (fn (_ a b) (javascript-string<? (javascript-to-string a) (javascript-to-string b)))
                        (fn (_ a b) (javascript-num< (javascript-to-number (javascript-call cmp javascript-undefined (list a b))) 0)))))
            (List fold (fn (_ i v) (do (javascript-put! o (%b-index-key i) v #t) (int+ i 1))) 0
              (List append (List sort less defined) undefs))
            o))))))

(provide javascript/builtins
  javascript-species-getter! javascript-species-constructor javascript-substitution javascript-define-property!
  javascript-descriptor-of javascript-to-descriptor javascript-from-descriptor javascript-prop-descriptor
  javascript-descriptor-prop javascript-descriptor-fits? javascript-define-own! javascript-create-data!)
