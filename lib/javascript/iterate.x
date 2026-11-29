; # x-javascript -- JavaScript on x-lang
;
; ## lib/javascript/iterate.x -- the iteration protocol
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; ECMA-262 6th edition, 7.4 and 25.1.  An iterable answers an iterator from
; its Symbol.iterator method; an iterator's next answers a result object,
; done or holding a value.  Here an iterator in use is the record
; (ITERATOR . NEXT), its next method read once.

(module javascript/iterate)
(import x/type/list)
(import x/type/str)
(import x/core/doors int+ int- int< int= str->sym)
(import javascript/string javascript-string->utf8)
(import javascript/object
  javascript-undefined javascript-nullish? javascript-object? javascript-callable? javascript-call
  javascript-symbol? javascript-symbol-iterator javascript-throw-type javascript-define! javascript-flags-all)
(import javascript/runtime javascript-get javascript-to-string javascript-truthy?)
(import javascript/realm javascript-object-new)

(def %it-key-next (str->sym "next"))
(def %it-key-done (str->sym "done"))
(def %it-key-value (str->sym "value"))
(def %it-key-return (str->sym "return"))

; What V is called where it cannot be iterated
(def %it-show
  (fn (_ v)
    (match
      ((javascript-callable? v) "function")
      ((javascript-object? v) "object")
      ((javascript-symbol? v) "symbol")
      (#t (javascript-string->utf8 (javascript-to-string v))))))

; (javascript-get-iterator V) -- GetIterator (7.4.1): V's iterator, as a record
(def javascript-get-iterator
  (fn (_ v)
    (let ((method (if (javascript-nullish? v) javascript-undefined (javascript-get v javascript-symbol-iterator))))
      (unless (javascript-callable? method)
        (javascript-throw-type (Str8 append (%it-show v) " is not iterable")))
      (let ((iterator (javascript-call method v ())))
        (unless (javascript-object? iterator)
          (javascript-throw-type "Result of the Symbol.iterator method is not an object"))
        (pair iterator (javascript-get iterator %it-key-next))))))

; (javascript-iterator-step RECORD) -- IteratorStep (7.4.5): nil when the
; iterator is done, the list of its value otherwise
(def javascript-iterator-step
  (fn (_ record)
    (let ((result (javascript-call (rest record) (first record) ())))
      (unless (javascript-object? result)
        (javascript-throw-type (Str8 append "Iterator result " (%it-show result) " is not an object")))
      (if (javascript-truthy? (javascript-get result %it-key-done)) ()
        (list (javascript-get result %it-key-value))))))

; (javascript-iterator-close RECORD) -- IteratorClose (7.4.6): the iterator
; told, through its return method when it has one, that no more is wanted
(def javascript-iterator-close
  (fn (_ record)
    (let ((method (javascript-get (first record) %it-key-return)))
      (unless (javascript-nullish? method)
        (javascript-call method (first record) ())))))

; (javascript-iterable-list V) -- every value V's iterator gives, as a list
(def javascript-iterable-list
  (fn (_ v)
    (let ((record (javascript-get-iterator v)))
      (let ((go (fn (self acc)
                  (let ((step (javascript-iterator-step record)))
                    (if (null? step) (List reverse acc) (self (pair (first step) acc)))))))
        (go ())))))

; (javascript-iterable-take V N) -- the first N values, fewer when it is
; done sooner; an iterator not seen done is closed
(def javascript-iterable-take
  (fn (_ v n)
    (let ((record (javascript-get-iterator v)))
      (let ((go (fn (self k acc)
                  (if (int= k 0)
                    (do (javascript-iterator-close record) (List reverse acc))
                    (let ((step (javascript-iterator-step record)))
                      (if (null? step) (List reverse acc) (self (int- k 1) (pair (first step) acc))))))))
        (go n ())))))

; (javascript-iterator-result VALUE DONE?) -- CreateIterResultObject (7.4.7)
(def javascript-iterator-result
  (fn (_ value done)
    (let ((o (javascript-object-new)))
      (javascript-define! o %it-key-value value javascript-flags-all)
      (javascript-define! o %it-key-done done javascript-flags-all)
      o)))

(provide javascript/iterate
  javascript-get-iterator javascript-iterator-step javascript-iterator-close
  javascript-iterable-list javascript-iterable-take javascript-iterator-result)
