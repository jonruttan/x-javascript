; # x-javascript -- JavaScript on x-lang
;
; ## lib/javascript/iterators.x -- Symbol and the built-in iterators
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; ECMA-262 6th edition: Symbol (19.4), %IteratorPrototype% (25.1.2), the
; Array iterators (22.1.5) and the String iterator (21.1.5), with the
; methods that make them and Array.from and Array.of.

(module javascript/iterators)
(import x/type/list)
(import x/type/str)
(import x/type/vector)
(import x/core/doors int+ int- int< int= str->sym)
(import javascript/string
  javascript-string? javascript-string-length javascript-string-unit javascript-string-slice javascript-string-concat
  javascript-string->utf8)
(import javascript/number javascript-int?)
(import javascript/object
  javascript-undefined javascript-undefined? javascript-nullish? javascript-object? javascript-object-make javascript-class
  javascript-internal javascript-internal-set! javascript-callable? javascript-call javascript-constructor? javascript-construct
  javascript-flags-all
  javascript-intrinsic javascript-intrinsic-set! javascript-throw-type javascript-define!
  javascript-symbol? javascript-symbol-make javascript-symbol-description
  javascript-symbol-has-instance javascript-symbol-is-concat-spreadable javascript-symbol-iterator javascript-symbol-match
  javascript-symbol-replace javascript-symbol-search javascript-symbol-species javascript-symbol-split
  javascript-symbol-to-primitive javascript-symbol-to-string-tag javascript-symbol-unscopables)
(import javascript/runtime javascript-get javascript-put! javascript-to-string javascript-to-object javascript-to-integer)
(import javascript/realm
  javascript-flags-method javascript-object-prototype javascript-global-object javascript-native javascript-method!
  javascript-array-of javascript-array-list)
(import javascript/iterate javascript-iterable-list javascript-iterator-result)
; after the constructors and prototypes these are defined on
(import javascript/builtins)

(def %t-key (fn (_ s) (str->sym s)))
(def %t-arg
  (fn (self args i) (if (null? args) javascript-undefined (if (int= i 0) (first args) (self (rest args) (int- i 1))))))

; A value that is not written, enumerated or configured; one configured only
(def %t-fixed 0)
(def %t-configurable 4)

; --- Symbol (19.4) -------------------------------------------------------------------

(def %t-symbol-proto (javascript-object-make (lit Object) javascript-object-prototype))
(javascript-intrinsic-set! (lit SymbolPrototype) %t-symbol-proto)

; Symbol(DESCRIPTION) makes one; new Symbol does not construct (19.4.1)
(def %t-symbol
  (javascript-native "Symbol" 0
    (fn (_ this args)
      (let ((d (%t-arg args 0)))
        (javascript-symbol-make (if (javascript-undefined? d) d (javascript-to-string d)))))))
(javascript-define! %t-symbol (%t-key "prototype") %t-symbol-proto %t-fixed)
(javascript-define! %t-symbol-proto (%t-key "constructor") %t-symbol javascript-flags-method)
(javascript-define! javascript-global-object (%t-key "Symbol") %t-symbol javascript-flags-method)
(javascript-intrinsic-set! (lit Symbol) %t-symbol)
; The well-known symbols (19.4.2)
(List for-each
  (fn (_ e) (javascript-define! %t-symbol (%t-key (first e)) (rest e) %t-fixed))
  (list (pair "hasInstance" javascript-symbol-has-instance) (pair "isConcatSpreadable" javascript-symbol-is-concat-spreadable)
        (pair "iterator" javascript-symbol-iterator) (pair "match" javascript-symbol-match)
        (pair "replace" javascript-symbol-replace) (pair "search" javascript-symbol-search)
        (pair "species" javascript-symbol-species) (pair "split" javascript-symbol-split)
        (pair "toPrimitive" javascript-symbol-to-primitive) (pair "toStringTag" javascript-symbol-to-string-tag)
        (pair "unscopables" javascript-symbol-unscopables)))
(javascript-define! %t-symbol-proto javascript-symbol-to-string-tag "Symbol" %t-configurable)

; The global registry (19.4.2.1): (KEY-TEXT . SYMBOL), newest first
(def %t-registry (Vector of ()))

(javascript-method! %t-symbol "for" 1
  (fn (_ this args)
    (let ((key (javascript-to-string (%t-arg args 0))))
      (let ((text (javascript-string->utf8 key)))
        (let ((hit (List find (fn (_ e) (str=? (first e) text)) (Vector ref 0 %t-registry))))
          (if (null? hit)
            (let ((s (javascript-symbol-make key)))
              (Vector set! 0 (pair (pair text s) (Vector ref 0 %t-registry)) %t-registry)
              s)
            (rest hit)))))))

(javascript-method! %t-symbol "keyFor" 1
  (fn (_ this args)
    (let ((s (%t-arg args 0)))
      (unless (javascript-symbol? s)
        (javascript-throw-type (Str8 append (javascript-string->utf8 (javascript-to-string s)) " is not a symbol")))
      (let ((hit (List find (fn (_ e) (eq? (rest e) s)) (Vector ref 0 %t-registry))))
        (if (null? hit) javascript-undefined (javascript-symbol-description s))))))

; thisSymbolValue (19.4.3)
(def %t-this-symbol
  (fn (_ this)
    (match
      ((javascript-symbol? this) this)
      ((if (javascript-object? this) (eq? (javascript-class this) (lit Symbol)) #f) (javascript-internal this))
      (#t (javascript-throw-type "Symbol.prototype method called on incompatible receiver")))))

(javascript-method! %t-symbol-proto "toString" 0
  (fn (_ this args)
    (let ((d (javascript-symbol-description (%t-this-symbol this))))
      (javascript-string-concat "Symbol(" (javascript-string-concat (if (javascript-undefined? d) "" d) ")")))))

(javascript-method! %t-symbol-proto "valueOf" 0 (fn (_ this args) (%t-this-symbol this)))

; Symbol.prototype[Symbol.toPrimitive] (19.4.3.4), whatever the hint
(javascript-define! %t-symbol-proto javascript-symbol-to-primitive
  (javascript-native "[Symbol.toPrimitive]" 1 (fn (_ this args) (%t-this-symbol this)))
  %t-configurable)

; --- %IteratorPrototype% (25.1.2) ------------------------------------------------------

(def %t-iterator-proto (javascript-object-make (lit Object) javascript-object-prototype))
(javascript-intrinsic-set! (lit IteratorPrototype) %t-iterator-proto)
(javascript-define! %t-iterator-proto javascript-symbol-iterator
  (javascript-native "[Symbol.iterator]" 0 (fn (_ this args) this)) javascript-flags-method)

; An iterator's state, #(KIND ...) in its internal slot; nil when THIS is
; not an iterator of KIND
(def %t-state
  (fn (_ this kind)
    (let ((state (if (javascript-object? this) (javascript-internal this) ())))
      (if (if (Vector vector? state) (eq? (Vector ref 0 state) kind) #f) state
        (javascript-throw-type "next method called on incompatible receiver")))))

; --- the Array iterators (22.1.5) ------------------------------------------------------

(def %t-array-iterator-proto (javascript-object-make (lit Object) %t-iterator-proto))
(javascript-intrinsic-set! (lit ArrayIteratorPrototype) %t-array-iterator-proto)
(javascript-define! %t-array-iterator-proto javascript-symbol-to-string-tag "Array Iterator" %t-configurable)

(def %t-length
  (fn (_ o)
    (let ((n (javascript-to-integer (javascript-get o (%t-key "length")))))
      (if (javascript-int? n) (if (int< n 0) 0 n) 0))))

; An iterator over O's elements: WHAT keys, values or entries.  Its state
; is #(array O INDEX WHAT), O nil once it is done.
(def %t-array-iterator
  (fn (_ o what)
    (let ((it (javascript-object-make (lit Object) %t-array-iterator-proto)))
      (javascript-internal-set! it (Vector of (lit array) o 0 what))
      it)))

(javascript-method! %t-array-iterator-proto "next" 0
  (fn (_ this args)
    (let ((state (%t-state this (lit array))))
      (let ((o (Vector ref 1 state)) (i (Vector ref 2 state)) (what (Vector ref 3 state)))
        (if (if (null? o) #t (not (int< i (%t-length o))))
          (do (Vector set! 1 () state)
              (javascript-iterator-result javascript-undefined #t))
          (do (Vector set! 2 (int+ i 1) state)
              (javascript-iterator-result
                (match
                  ((eq? what (lit keys)) i)
                  ((eq? what (lit values)) (javascript-get o (%t-key (Str8 str i))))
                  (#t (javascript-array-of (list i (javascript-get o (%t-key (Str8 str i)))))))
                #f)))))))

(def %t-array-proto (javascript-intrinsic (lit ArrayPrototype)))

; Array.prototype.values is also its Symbol.iterator, one function (22.1.3.30)
(def %t-values
  (javascript-native "values" 0 (fn (_ this args) (%t-array-iterator (javascript-to-object this) (lit values)))))
(javascript-define! %t-array-proto (%t-key "values") %t-values javascript-flags-method)
(javascript-define! %t-array-proto javascript-symbol-iterator %t-values javascript-flags-method)
(javascript-intrinsic-set! (lit ArrayValues) %t-values)

(javascript-method! %t-array-proto "keys" 0
  (fn (_ this args) (%t-array-iterator (javascript-to-object this) (lit keys))))
(javascript-method! %t-array-proto "entries" 0
  (fn (_ this args) (%t-array-iterator (javascript-to-object this) (lit entries))))

; --- the String iterator (21.1.5) ------------------------------------------------------

(def %t-string-iterator-proto (javascript-object-make (lit Object) %t-iterator-proto))
(javascript-define! %t-string-iterator-proto javascript-symbol-to-string-tag "String Iterator" %t-configurable)

; Its state is #(string S INDEX): a surrogate pair is one value
(javascript-method! %t-string-iterator-proto "next" 0
  (fn (_ this args)
    (let ((state (%t-state this (lit string))))
      (let ((s (Vector ref 1 state)) (i (Vector ref 2 state)))
        (if (not (int< i (javascript-string-length s)))
          (javascript-iterator-result javascript-undefined #t)
          (let ((u (javascript-string-unit s i)))
            (let ((paired (if (if (int< 55295 u) (int< u 56320) #f)
                           (if (int< (int+ i 1) (javascript-string-length s))
                             (let ((v (javascript-string-unit s (int+ i 1)))) (if (int< 56319 v) (int< v 57344) #f))
                             #f)
                           #f)))
              (let ((end (int+ i (if paired 2 1))))
                (Vector set! 2 end state)
                (javascript-iterator-result (javascript-string-slice s i end) #f)))))))))

(javascript-define! (javascript-intrinsic (lit StringPrototype)) javascript-symbol-iterator
  (javascript-native "[Symbol.iterator]" 0
    (fn (_ this args)
      (when (javascript-nullish? this)
        (javascript-throw-type "String.prototype[Symbol.iterator] called on null or undefined"))
      (let ((it (javascript-object-make (lit Object) %t-string-iterator-proto)))
        (javascript-internal-set! it (Vector of (lit string) (javascript-to-string this) 0))
        it)))
  javascript-flags-method)

; --- Array.from and Array.of (22.1.2) ------------------------------------------------------

(def %t-array (javascript-intrinsic (lit Array)))

; The values of an iterable, or of an array-like that is not one
(javascript-method! %t-array "from" 1
  (fn (_ this args)
    (let ((items (%t-arg args 0)) (f (%t-arg args 1)) (receiver (%t-arg args 2)))
      (when (javascript-nullish? items)
        (javascript-throw-type (Str8 append (javascript-string->utf8 (javascript-to-string items)) " is not iterable")))
      (unless (if (javascript-undefined? f) #t (javascript-callable? f))
        (javascript-throw-type (Str8 append (javascript-string->utf8 (javascript-to-string f)) " is not a function")))
      (let ((iterable (not (javascript-nullish? (javascript-get items javascript-symbol-iterator)))))
        (let ((found (if iterable (javascript-iterable-list items) (javascript-array-list (javascript-to-object items)))))
          (%t-array-from this (if iterable () (list (List length found)))
            (if (javascript-undefined? f) found
              (let ((go (fn (self vs i acc)
                          (if (null? vs) (List reverse acc)
                            (self (rest vs) (int+ i 1) (pair (javascript-call f receiver (list (first vs) i)) acc))))))
                (go found 0 ())))))))))

(javascript-method! %t-array "of" 0 (fn (_ this args) (%t-array-from this (list (List length args)) args)))

; What Array.from and Array.of make (22.1.2.1, 22.1.2.3): an Array, or C
; constructed with ARGS when C is another constructor, given the values VS
; and its length
(def %t-array-from
  (fn (_ c args vs)
    (if (if (eq? c %t-array) #t (not (javascript-constructor? c))) (javascript-array-of vs)
      (let ((a (javascript-construct c args c)))
        (List fold (fn (_ i v) (do (javascript-define! a (%t-key (Str8 str i)) v javascript-flags-all) (int+ i 1))) 0 vs)
        (javascript-put! a (%t-key "length") (List length vs) #t)
        a))))

(provide javascript/iterators)
