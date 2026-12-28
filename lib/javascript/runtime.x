; # x-javascript -- JavaScript on x-lang
;
; ## lib/javascript/runtime.x -- what the operators and conversions mean
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; The abstract operations of clause 7 (ToPrimitive, ToNumber, ToString,
; ToObject, ToPropertyKey, the equality comparisons) and the operators of
; clause 12 that the compiled code calls by name.  Property access on any
; value is here too: a primitive's properties are its wrapper prototype's.

(module javascript/runtime)
(import x/type/list)
(import x/type/str)
(import x/type/vector)
(import x/type/err)
(import x/num/float Float float-of f-eq f-mod)
(import x/core/doors int+ int- int* int< int= int& int| int^ int<< int>> str-byte-len str->sym)
(import javascript/bytes javascript-byte-at)
(import javascript/string
  javascript-string? javascript-string-of-utf8 javascript-string-units javascript-string-length
  javascript-string-unit javascript-string-slice javascript-string-concat javascript-string=? javascript-string<?
  javascript-string-of-units javascript-string->utf8)
(import javascript/number
  javascript-int? javascript-number? javascript-canon javascript-nan javascript-nan? javascript-minus-zero?
  javascript-infinity javascript-minus-infinity javascript-finite?
  javascript-add javascript-sub javascript-mul javascript-div javascript-mod javascript-negate
  javascript-num< javascript-num= javascript-number->string javascript-decimal-value)
(import javascript/object
  javascript-undefined javascript-null javascript-nullish? javascript-symbol? javascript-symbol-description
  javascript-object? javascript-object-make javascript-class javascript-proto javascript-internal javascript-internal-set!
  javascript-callable? javascript-intrinsic javascript-call javascript-construct
  javascript-proxy? javascript-proxy-target javascript-proxy-handler
  javascript-throw-type javascript-throw-reference javascript-throw
  javascript-key-of-string javascript-key->string javascript-array-index
  javascript-object-get javascript-object-set! javascript-object-has? javascript-object-delete!
  javascript-define! javascript-flags-all javascript-symbol-has-instance javascript-symbol-to-primitive)

; --- type tests and typeof ---------------------------------------------------

(def javascript-boolean? (fn (_ x) (if (eq? x #t) #t (eq? x #f))))

; typeof (12.5.6)
(def javascript-typeof
  (fn (_ v)
    (match
      ((eq? v javascript-undefined) "undefined")
      ((eq? v javascript-null) "object")
      ((javascript-boolean? v) "boolean")
      ((javascript-number? v) "number")
      ((javascript-string? v) "string")
      ((javascript-symbol? v) "symbol")
      ((javascript-callable? v) "function")
      (#t "object"))))

; ToBoolean (7.1.2)
(def javascript-truthy?
  (fn (_ v)
    (match
      ((eq? v #t) #t)
      ((eq? v #f) #f)
      ((javascript-nullish? v) #f)
      ((javascript-int? v) (not (int= v 0)))
      ((javascript-number? v) (not (if (javascript-nan? v) #t (f-eq v (float-of 0)))))
      ((str? v) (int< 0 (str-byte-len v)))
      ((javascript-string? v) #t)
      (#t #t))))

; --- property keys -----------------------------------------------------------

; ToPropertyKey (7.1.14), of a primitive or an object
(def javascript-to-key ())

(def %js-key
  (fn (_ v)
    (match
      ((javascript-symbol? v) v)
      ((str? v) (str->sym v))
      ((javascript-string? v) (javascript-key-of-string v))
      ((javascript-int? v) (if (int< v 0) (str->sym (javascript-number->string v)) (str->sym (javascript-number->string v))))
      (#t (javascript-to-key v)))))

; --- conversions -------------------------------------------------------------

(def javascript-to-string ())
(def javascript-get ())

(def %js-key-valueOf (str->sym "valueOf"))
(def %js-key-toString (str->sym "toString"))
(def %js-key-length (str->sym "length"))
(def %js-key-prototype (str->sym "prototype"))
(def %js-key-constructor (str->sym "constructor"))
(def %js-key-name (str->sym "name"))
(def %js-key-message (str->sym "message"))

; OrdinaryToPrimitive (7.1.1.1): the methods in HINT's order, the first
; that answers a primitive
(def %js-ordinary-to-primitive
  (fn (_ o hint)
    (let ((try (fn (self names)
                 (if (null? names) (javascript-throw-type "Cannot convert object to primitive value")
                   (let ((m (javascript-object-get o (first names) o)))
                     (if (javascript-callable? m)
                       (let ((r (javascript-call m o ())))
                         (if (javascript-object? r) (self (rest names)) r))
                       (self (rest names))))))))
      (try (if (eq? hint (lit string)) (list %js-key-toString %js-key-valueOf) (list %js-key-valueOf %js-key-toString))))))

(def javascript-ordinary-to-primitive %js-ordinary-to-primitive)

; The TypeError for calling V, which cannot be called, named as V8 names
; it: its type, then a primitive's value
(def javascript-throw-not-callable
  (fn (_ v)
    (javascript-throw-type
      (Str8 append (javascript-typeof v)
        (match
          ((javascript-string? v) (Str8 append " \"" (javascript-string->utf8 v) "\""))
          ((if (javascript-number? v) #t (javascript-boolean? v)) (Str8 append " " (javascript-string->utf8 (javascript-to-string v))))
          ((eq? v javascript-null) " null")
          (#t ""))
        " is not a function"))))

; GetMethod (7.3.9): V's property KEY, nil when it is undefined or null, a
; TypeError when it is something that cannot be called
(def javascript-get-method
  (fn (_ v k)
    (let ((m (javascript-get v k)))
      (match
        ((javascript-nullish? m) ())
        ((javascript-callable? m) m)
        (#t (javascript-throw-not-callable m))))))

; ToPrimitive (7.1.1), HINT 'string, 'number or 'default: an object's
; Symbol.toPrimitive method, given the hint's name, before its valueOf and
; toString
(def javascript-to-primitive
  (fn (_ v hint)
    (if (javascript-object? v)
      (let ((exotic (javascript-get-method v javascript-symbol-to-primitive)))
        (if (null? exotic) (%js-ordinary-to-primitive v hint)
          (let ((r (javascript-call exotic v (list (symbol->str hint)))))
            (if (javascript-object? r) (javascript-throw-type "Cannot convert object to primitive value") r))))
      v)))

; The Number a String's text spells (7.1.3.1): blanks around it ignored,
; NaN where it is no StringNumericLiteral
(def %js-blank? (fn (_ u) (List includes? u (list 9 10 11 12 13 32 160 5760 8232 8233 8239 8287 12288 65279))))

(def javascript-string->number
  (fn (_ s)
    (let ((us (javascript-string-units s)))
      (let ((trimmed (List reverse (List drop-while %js-blank? (List reverse (List drop-while %js-blank? us))))))
        (if (null? trimmed) 0
          (if (List any? (fn (_ u) (int< 127 u)) trimmed) javascript-nan
            (let ((t (bytes->str trimmed)))
              (match
                ((str=? t "Infinity") javascript-infinity)
                ((str=? t "+Infinity") javascript-infinity)
                ((str=? t "-Infinity") javascript-minus-infinity)
                (#t (%js-numeric-text t))))))))))

(def %js-digits? (fn (_ s from chars)
                   (let ((n (str-byte-len s)))
                     (if (int< from n)
                       (List all? (fn (_ i) (Str8 includes? (bytes->str (list (javascript-byte-at s i))) chars)) (List range from n))
                       #f))))

(def %js-radix-text
  (fn (_ s radix)
    (List fold (fn (_ acc i)
                 (let ((b (javascript-byte-at s i)))
                   (javascript-add (javascript-mul acc radix)
                     (match ((int< b 58) (int- b 48)) ((int< b 71) (int- b 55)) (#t (int- b 87))))))
      0 (List range 2 (str-byte-len s)))))

; A trimmed ASCII text as StrNumericLiteral reads it
(def %js-numeric-text
  (fn (_ t)
    (let ((n (str-byte-len t)))
      (let ((b1 (if (int< 1 n) (javascript-byte-at t 1) 0)))
        (match
          ((if (int= (javascript-byte-at t 0) 48) (if (int= b1 120) #t (int= b1 88)) #f)
            (if (%js-digits? t 2 "0123456789abcdefABCDEF") (%js-radix-text t 16) javascript-nan))
          ((if (int= (javascript-byte-at t 0) 48) (if (int= b1 111) #t (int= b1 79)) #f)
            (if (%js-digits? t 2 "01234567") (%js-radix-text t 8) javascript-nan))
          ((if (int= (javascript-byte-at t 0) 48) (if (int= b1 98) #t (int= b1 66)) #f)
            (if (%js-digits? t 2 "01") (%js-radix-text t 2) javascript-nan))
          (#t
            (let ((sign (javascript-byte-at t 0)))
              (let ((body (if (if (int= sign 43) #t (int= sign 45)) (Str8 sub 1 (int- n 1) t) t)))
                (if (%js-decimal-text? body)
                  (let ((v (javascript-decimal-value body)))
                    (if (int= sign 45) (javascript-negate v) v))
                  javascript-nan)))))))))

; Is S a StrUnsignedDecimalLiteral: digits, a point, digits, an exponent?
(def %js-decimal-text?
  (fn (_ s)
    (let ((n (str-byte-len s)))
      (let ((digit? (fn (_ i) (if (int< i n) (let ((b (javascript-byte-at s i))) (if (int< 47 b) (int< b 58) #f)) #f))))
        (let ((digits (fn (self i) (if (digit? i) (self (int+ i 1)) i))))
          (let ((a (digits 0)))
            (let ((b (if (if (int< a n) (int= (javascript-byte-at s a) 46) #f) (digits (int+ a 1)) a)))
              ; some digit before or after the point
              (if (if (int= a 0) (int< b 2) #f) #f
                (if (int= b n) #t
                  (let ((e (javascript-byte-at s b)))
                    (if (if (int= e 101) #t (int= e 69))
                      (let ((c (int+ b 1)))
                        (let ((c2 (if (if (int< c n) (let ((sg (javascript-byte-at s c))) (if (int= sg 43) #t (int= sg 45))) #f) (int+ c 1) c)))
                          (let ((d (digits c2))) (if (int< c2 d) (int= d n) #f))))
                      #f)))))))))))

; ToNumber (7.1.3)
(def javascript-to-number
  (fn (self v)
    (match
      ((javascript-number? v) v)
      ((eq? v javascript-undefined) javascript-nan)
      ((eq? v javascript-null) 0)
      ((eq? v #t) 1)
      ((eq? v #f) 0)
      ((javascript-string? v) (javascript-string->number v))
      ((javascript-symbol? v) (javascript-throw-type "Cannot convert a Symbol value to a number"))
      (#t (self (javascript-to-primitive v (lit number)))))))

; ToString (7.1.12), a String
(set! javascript-to-string
  (fn (self v)
    (match
      ((javascript-string? v) v)
      ((javascript-number? v) (javascript-number->string v))
      ((eq? v javascript-undefined) "undefined")
      ((eq? v javascript-null) "null")
      ((eq? v #t) "true")
      ((eq? v #f) "false")
      ((javascript-symbol? v) (javascript-throw-type "Cannot convert a Symbol value to a string"))
      (#t (self (javascript-to-primitive v (lit string)))))))

(set! javascript-to-key
  (fn (_ v)
    (let ((p (javascript-to-primitive v (lit string))))
      (if (javascript-symbol? p) p (%js-key (javascript-to-string p))))))

(def javascript-to-property-key %js-key)

; ToObject (7.1.13)
(def javascript-to-object
  (fn (_ v)
    (match
      ((javascript-object? v) v)
      ((javascript-nullish? v) (javascript-throw-type "Cannot convert undefined or null to object"))
      (#t (let ((proto (javascript-intrinsic
                         (match ((javascript-boolean? v) (lit BooleanPrototype))
                                ((javascript-number? v) (lit NumberPrototype))
                                ((javascript-string? v) (lit StringPrototype))
                                (#t (lit SymbolPrototype))))))
            (let ((o (javascript-object-make
                       (match ((javascript-boolean? v) (lit Boolean)) ((javascript-number? v) (lit Number))
                              ((javascript-string? v) (lit String)) (#t (lit Symbol)))
                       proto)))
              (javascript-internal-set! o v)
              (when (javascript-string? v) (javascript-string-object-own! o v))
              o))))))

; A String exotic object's own properties (9.4.3): each index of S an
; enumerable, read-only unit, and its length
(def javascript-string-object-own!
  (fn (_ o s)
    (let ((n (javascript-string-length s)))
      (List for-each
        (fn (_ i) (javascript-define! o (str->sym (Str8 str i)) (javascript-string-slice s i (int+ i 1)) 2))
        (List range 0 n))
      (javascript-define! o %js-key-length n 0))))

; ToInteger (7.1.4)
(def javascript-to-integer
  (fn (_ v)
    (let ((n (javascript-to-number v)))
      (match
        ((javascript-int? n) n)
        ((javascript-nan? n) 0)
        ((not (javascript-finite? n)) n)
        (#t (javascript-canon (Float trunc n)))))))

; ToUint32 and ToInt32 (7.1.6, 7.1.5)
(def %js-two32 (int<< 1 32))
(def javascript-to-uint32
  (fn (_ v)
    (let ((n (javascript-to-number v)))
      (let ((i (match
                 ((javascript-int? n) n)
                 ((if (javascript-nan? n) #t (not (javascript-finite? n))) 0)
                 ; a double's integer part modulo 2^32, by fmod: exact
                 (#t (Float ->int (f-mod (Float trunc n) (float-of %js-two32)))))))
        (let ((m (int& i (int- %js-two32 1))))
          m)))))

(def javascript-to-int32
  (fn (_ v)
    (let ((m (javascript-to-uint32 v)))
      (if (int< m (int<< 1 31)) m (int- m %js-two32)))))

; --- property access ---------------------------------------------------------

; The object a primitive's properties are found on
(def %js-proto-of-primitive
  (fn (_ v)
    (javascript-intrinsic
      (match ((javascript-boolean? v) (lit BooleanPrototype))
             ((javascript-number? v) (lit NumberPrototype))
             ((javascript-string? v) (lit StringPrototype))
             (#t (lit SymbolPrototype))))))

; (javascript-get V KEY) -- GetV (7.3.2): V's property KEY, V any value
(set! javascript-get
  (fn (_ v k)
    (match
      ((javascript-object? v) (javascript-object-get v k v))
      ((javascript-nullish? v)
        (javascript-throw-type (Str8 append "Cannot read property '" (javascript-string->utf8 (javascript-key->text k)) "' of " (javascript-to-string v))))
      ((javascript-string? v)
        (if (eq? k %js-key-length) (javascript-string-length v)
          (let ((i (javascript-array-index k)))
            (if (if (null? i) #f (int< i (javascript-string-length v)))
              (javascript-string-slice v i (int+ i 1))
              (javascript-object-get (%js-proto-of-primitive v) k v)))))
      (#t (javascript-object-get (%js-proto-of-primitive v) k v)))))

; A key's text, for messages
(def javascript-key->text
  (fn (_ k)
    (if (javascript-symbol? k)
      (let ((d (javascript-symbol-description k)))
        (javascript-string-concat "Symbol(" (javascript-string-concat (if (eq? d javascript-undefined) "" d) ")")))
      (javascript-key->string k))))

; (javascript-show V) -- what V is called in a TypeError about it
(def javascript-show
  (fn (_ v)
    (match
      ((javascript-symbol? v)
        (let ((d (javascript-symbol-description v)))
          (Str8 append "Symbol(" (if (eq? d javascript-undefined) "" (javascript-string->utf8 d)) ")")))
      ((javascript-object? v)
        (let ((c (guard (_ javascript-undefined) (javascript-get v (javascript-key-of-string "constructor")))))
          (let ((name (if (javascript-callable? c) (javascript-get c (javascript-key-of-string "name")) javascript-undefined)))
            (Str8 append "#<"
              (if (if (javascript-string? name) (pair? (javascript-string-units name)) #f) (javascript-string->utf8 name) "Object")
              ">"))))
      (#t (javascript-string->utf8 (javascript-to-string v))))))

; Does the proxy O, or one it stands for, have a trap for KEY?
(def %js-traps?
  (fn (self o k)
    (if (not (javascript-proxy? o)) #f
      (let ((h (javascript-proxy-handler o)))
        (match
          ((null? h) #f)
          ((javascript-proxy? h) #t)
          ((javascript-nullish? (javascript-object-get h k h)) (self (javascript-proxy-target o) k))
          (#t #t))))))

; (javascript-refusal O TRAP KEY MESSAGE) -- the text of the TypeError when O
; refused an operation: the trap's own when it was one that answered false
(def javascript-refusal
  (fn (_ o trap k message)
    (if (%js-traps? o (javascript-key-of-string trap))
      (Str8 append "'" trap "' on proxy: trap returned falsish for property '" (javascript-string->utf8 (javascript-key->text k)) "'")
      message)))

; (javascript-put! V KEY X STRICT?) -- PutValue on a property reference
; (6.2.3.2): a TypeError in strict code when the set is refused
(def javascript-put!
  (fn (_ v k x strict)
    (match
      ((javascript-object? v)
        (do (unless (javascript-object-set! v k x v)
          (when strict
            (javascript-throw-type
              (javascript-refusal v "set" k
                (Str8 append "Cannot assign to read only property '" (javascript-string->utf8 (javascript-key->text k)) "' of object")))))
        x))
      ((javascript-nullish? v)
        (javascript-throw-type (Str8 append "Cannot set property '" (javascript-string->utf8 (javascript-key->text k)) "' of " (javascript-to-string v))))
      (#t
        (do (unless (javascript-object-set! (%js-proto-of-primitive v) k x v)
          (when strict (javascript-throw-type "Cannot create property on primitive")))
        x)))))

; delete V[KEY] (12.5.4)
(def javascript-delete!
  (fn (_ v k strict)
    (let ((o (javascript-to-object v)))
      (let ((ok (javascript-object-delete! o k)))
        (if (if strict (not ok) #f)
          (javascript-throw-type
            (javascript-refusal o "deleteProperty" k
              (Str8 append "Cannot delete property '" (javascript-string->utf8 (javascript-key->text k)) "'")))
          ok)))))

; KEY in O (12.9.3)
(def javascript-in
  (fn (_ k o)
    (if (javascript-object? o) (javascript-object-has? o (javascript-to-key k))
      (javascript-throw-type "Cannot use 'in' operator to search for a key in a primitive"))))

; V instanceof F (12.9.4): F's Symbol.hasInstance method, when it has one,
; decides; else F must be callable
(def javascript-instanceof
  (fn (_ v f)
    (if (not (javascript-object? f))
      (javascript-throw-type "Right-hand side of 'instanceof' is not an object")
      (let ((handler (javascript-get-method f javascript-symbol-has-instance)))
        (match
          ((not (null? handler)) (javascript-truthy? (javascript-call handler f (list v))))
          ((javascript-callable? f) (javascript-ordinary-has-instance f v))
          (#t (javascript-throw-type "Right-hand side of 'instanceof' is not callable")))))))

; OrdinaryHasInstance (7.3.19): is F's prototype property up V's chain?
(def javascript-ordinary-has-instance
  (fn (_ f v)
    (if (not (javascript-callable? f)) #f
      (let ((target (javascript-internal f)))
        (if (if (pair? target) (eq? (first target) (lit bound)) #f)
          (javascript-instanceof v (rest target))
          (if (not (javascript-object? v)) #f
            (let ((proto (javascript-get f %js-key-prototype)))
              (if (not (javascript-object? proto))
                (javascript-throw-type "Function has non-object prototype in instanceof check")
                (let ((go (fn (self o)
                            (let ((p (javascript-proto o)))
                              (match ((eq? p javascript-null) #f) ((eq? p proto) #t) (#t (self p)))))))
                  (go v))))))))))

; --- equality (7.2.12, 7.2.13) -----------------------------------------------

; Strict Equality Comparison: ===
(def javascript-strict-equal?
  (fn (_ a b)
    (match
      ((javascript-number? a) (if (javascript-number? b) (javascript-num= a b) #f))
      ((javascript-string? a) (if (javascript-string? b) (javascript-string=? a b) #f))
      (#t (eq? a b)))))

; Abstract Equality Comparison: ==
(def javascript-loose-equal?
  (fn (self a b)
    (match
      ((if (javascript-number? a) (javascript-number? b) #f) (javascript-num= a b))
      ((if (javascript-string? a) (javascript-string? b) #f) (javascript-string=? a b))
      ((javascript-nullish? a) (javascript-nullish? b))
      ((javascript-nullish? b) #f)
      ((if (javascript-number? a) (javascript-string? b) #f) (self a (javascript-to-number b)))
      ((if (javascript-string? a) (javascript-number? b) #f) (self (javascript-to-number a) b))
      ((javascript-boolean? a) (self (javascript-to-number a) b))
      ((javascript-boolean? b) (self a (javascript-to-number b)))
      ((if (javascript-object? b) (not (javascript-object? a)) #f)
        (if (javascript-object? a) #f (self a (javascript-to-primitive b (lit default)))))
      ((if (javascript-object? a) (not (javascript-object? b)) #f) (self (javascript-to-primitive a (lit default)) b))
      (#t (eq? a b)))))

; SameValue (7.2.9): === but NaN is itself and -0 is not 0
(def javascript-same-value?
  (fn (_ a b)
    (match
      ((if (javascript-number? a) (javascript-number? b) #f)
        (match
          ((javascript-nan? a) (javascript-nan? b))
          ((javascript-minus-zero? a) (javascript-minus-zero? b))
          ((javascript-minus-zero? b) #f)
          (#t (javascript-num= a b))))
      (#t (javascript-strict-equal? a b)))))

; --- the operators -----------------------------------------------------------

; + (12.7.3.1)
(def javascript-plus
  (fn (_ a b)
    (if (if (javascript-int? a) (javascript-int? b) #f) (javascript-add a b)
      (let ((pa (javascript-to-primitive a (lit default))) (pb (javascript-to-primitive b (lit default))))
        (if (if (javascript-string? pa) #t (javascript-string? pb))
          (javascript-string-concat (javascript-to-string pa) (javascript-to-string pb))
          (javascript-add (javascript-to-number pa) (javascript-to-number pb)))))))

(def javascript-minus (fn (_ a b) (javascript-sub (javascript-to-number a) (javascript-to-number b))))
(def javascript-times (fn (_ a b) (javascript-mul (javascript-to-number a) (javascript-to-number b))))
(def javascript-divide (fn (_ a b) (javascript-div (javascript-to-number a) (javascript-to-number b))))
(def javascript-remainder (fn (_ a b) (javascript-mod (javascript-to-number a) (javascript-to-number b))))
(def javascript-unary-minus (fn (_ a) (javascript-negate (javascript-to-number a))))
(def javascript-unary-plus (fn (_ a) (javascript-to-number a)))

(def javascript-bit-and (fn (_ a b) (int& (javascript-to-int32 a) (javascript-to-int32 b))))
(def javascript-bit-or (fn (_ a b) (javascript-to-int32 (int| (javascript-to-uint32 a) (javascript-to-uint32 b)))))
(def javascript-bit-xor (fn (_ a b) (javascript-to-int32 (int^ (javascript-to-uint32 a) (javascript-to-uint32 b)))))
(def javascript-bit-not (fn (_ a) (int- -1 (javascript-to-int32 a))))
(def javascript-shl
  (fn (_ a b) (javascript-to-int32 (int<< (javascript-to-uint32 a) (int& (javascript-to-uint32 b) 31)))))
(def javascript-sar
  (fn (_ a b) (int>> (javascript-to-int32 a) (int& (javascript-to-uint32 b) 31))))
(def javascript-shr
  (fn (_ a b) (int>> (javascript-to-uint32 a) (int& (javascript-to-uint32 b) 31))))

; Abstract Relational Comparison (7.2.11): #t, #f, or nil for undefined
; X < Y on the primitives, converted in the order LEFT-FIRST? says
(def %js-compare-primitives
  (fn (_ px py)
    (if (if (javascript-string? px) (javascript-string? py) #f)
      (javascript-string<? px py)
      (javascript-num< (javascript-to-number px) (javascript-to-number py)))))

(def %js-compare
  (fn (_ x y left-first)
    (if left-first
      (let ((px (javascript-to-primitive x (lit number))))
        (%js-compare-primitives px (javascript-to-primitive y (lit number))))
      (let ((py (javascript-to-primitive y (lit number))))
        (%js-compare-primitives (javascript-to-primitive x (lit number)) py)))))

(def javascript-less?
  (fn (_ a b)
    (if (if (javascript-int? a) (javascript-int? b) #f) (int< a b)
      (eq? (%js-compare a b #t) #t))))
(def javascript-greater?
  (fn (_ a b)
    (if (if (javascript-int? a) (javascript-int? b) #f) (int< b a)
      (eq? (%js-compare b a #f) #t))))
(def javascript-less-equal?
  (fn (_ a b)
    (if (if (javascript-int? a) (javascript-int? b) #f) (not (int< b a))
      (eq? (%js-compare b a #f) #f))))
(def javascript-greater-equal?
  (fn (_ a b)
    (if (if (javascript-int? a) (javascript-int? b) #f) (not (int< a b))
      (eq? (%js-compare a b #t) #f))))

; --- errors as values --------------------------------------------------------

; The Error object of x error E, for a catch: a thrown value is itself, a
; kind becomes an object of the constructor it names, and an error of x's
; own an Error whose message is x's
(def javascript-error-value
  (fn (_ e)
    (let ((label (guard (_ ()) (Err label e))))
      (match
        ((eq? label (lit js-throw)) (e data))
        (#t
          (let ((ctor (javascript-intrinsic
                        (match ((eq? label (lit js-type)) (lit TypeError))
                               ((eq? label (lit js-range)) (lit RangeError))
                               ((eq? label (lit js-reference)) (lit ReferenceError))
                               ((eq? label (lit js-syntax)) (lit SyntaxError))
                               (#t (lit Error))))))
            (let ((text (guard (_ "error") (let ((m (Err text e))) (if (str? m) m (Str8 str m))))))
              (javascript-construct ctor (list (javascript-string-of-utf8 text)) ctor))))))))

(provide javascript/runtime
  javascript-boolean? javascript-typeof javascript-truthy?
  javascript-to-primitive javascript-ordinary-to-primitive javascript-to-number javascript-to-string javascript-to-object javascript-string-object-own! javascript-to-key
  javascript-to-property-key javascript-to-integer javascript-to-uint32 javascript-to-int32 javascript-string->number
  javascript-get javascript-get-method javascript-throw-not-callable javascript-put! javascript-delete! javascript-in
  javascript-instanceof javascript-ordinary-has-instance javascript-key->text javascript-show javascript-refusal
  javascript-strict-equal? javascript-loose-equal? javascript-same-value?
  javascript-plus javascript-minus javascript-times javascript-divide javascript-remainder
  javascript-unary-minus javascript-unary-plus
  javascript-bit-and javascript-bit-or javascript-bit-xor javascript-bit-not javascript-shl javascript-sar javascript-shr
  javascript-less? javascript-greater? javascript-less-equal? javascript-greater-equal?
  javascript-error-value)
