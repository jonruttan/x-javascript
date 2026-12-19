; # x-javascript -- JavaScript on x-lang
;
; ## lib/javascript/collections.x -- Map, Set, WeakMap and WeakSet
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; ECMA-262 6th edition: Map (23.1), Set (23.2) and their iterators.  A Map
; or Set holds its state in its internal slot:
;
;   #(KIND TABLE IDS HEAD END SIZE)
;
; KIND is map or set.  The entries are cells #(KEY VALUE PREV NEXT LIVE?)
; linked in the order they were added, from the cell HEAD, which holds
; none, to the cell END, which holds none yet: adding an entry fills END
; and links a fresh one after it.  A removed entry is unlinked but keeps
; its NEXT, so an iterator on it goes on to the entries after it, those
; added later among them.
;
; TABLE, a Dict, finds an entry by its key's contents; IDS, a Dict, finds
; one by its key's address when the key is an object or a Symbol, which are
; the same key only when they are the same value (SameValueZero, 7.2.10).
; A keyed value is held by its cell, so its address is not reused while
; the entry is there.
;
; WeakMap (23.3) and WeakSet (23.4) hold no entries.  A WeakMap's or
; WeakSet's state is #(KIND), its identity a table; each key object lists
; the tables it is in with the value in each, so that an entry is let go
; with its key, and a table no key reaches is let go however many keys it
; was given.

(module javascript/collections)
(import x/type/list)
(import x/type/str)
(import x/type/vector)
(import x/type/dict)
(import x/num/float float? float-split)
(import x/core/doors int+ str->sym obj->ptr ptr->int)
(import javascript/string javascript-string? javascript-string-units javascript-string->utf8)
(import javascript/number javascript-int? javascript-nan? javascript-minus-zero?)
(import javascript/object
  javascript-undefined javascript-nullish? javascript-object? javascript-object-make
  javascript-internal javascript-internal-set! javascript-callable? javascript-call javascript-construct-slot-set!
  javascript-weak-entries javascript-weak-entries-set!
  javascript-symbol? javascript-symbol-description javascript-symbol-iterator javascript-symbol-to-string-tag
  javascript-intrinsic javascript-intrinsic-set! javascript-throw-type javascript-define! javascript-define-accessor!)
(import javascript/runtime javascript-get javascript-to-string)
(import javascript/realm
  javascript-flags-method javascript-object-prototype javascript-global-object javascript-native javascript-method!
  javascript-array-of)
(import javascript/builtins javascript-species-getter!)
(import javascript/iterate javascript-get-iterator javascript-iterator-step javascript-iterator-close javascript-iterator-result)
; after %IteratorPrototype%
(import javascript/iterators)

(def %k-key (fn (_ s) (str->sym s)))
(def %k-arg (fn (_ args) (if (null? args) javascript-undefined (first args))))
(def %k-arg2 (fn (_ args) (if (null? args) javascript-undefined (%k-arg (rest args)))))
(def %k-configurable 4)

; --- keys (SameValueZero) --------------------------------------------------------------

; The leading bytes that keep the content keys of each kind of value apart:
; an x-string String's bytes are 1 to 127, never one of these
(def %k-ustr (bytes->str (list 192)))
(def %k-float (bytes->str (list 193)))
(def %k-other (bytes->str (list 194)))

(def %k-identity? (fn (_ v) (if (javascript-object? v) #t (javascript-symbol? v))))

(def %k-numbers (fn (_ ns) (Str8 join "," (List map (fn (_ n) (Str8 str n)) ns))))

; The Dict key of a value that is not an object or a Symbol
(def %k-content
  (fn (_ v)
    (match
      ((str? v) v)
      ((javascript-int? v) v)
      ((javascript-string? v) (Str8 append %k-ustr (%k-numbers (javascript-string-units v))))
      ((javascript-nan? v) (Str8 append %k-float "NaN"))
      ((javascript-minus-zero? v) 0)
      ((float? v)
        (let ((parts (float-split (first v))))
          (Str8 append %k-float (if (first parts) "-" "+") (%k-numbers (rest parts)))))
      ((eq? v #t) (Str8 append %k-other "true"))
      ((eq? v #f) (Str8 append %k-other "false"))
      ((eq? v javascript-undefined) (Str8 append %k-other "undefined"))
      (#t (Str8 append %k-other "null")))))

; (DICT . KEY): where an entry of V is found
(def %k-place
  (fn (_ state v)
    (if (%k-identity? v)
      (pair (Vector ref 2 state) (ptr->int (obj->ptr v)))
      (pair (Vector ref 1 state) (%k-content v)))))

; --- the entries -------------------------------------------------------------------------

(def %k-cell (fn (_ prev) (Vector of () () prev () #f)))
(def %k-cell-key (fn (_ c) (Vector ref 0 c)))
(def %k-cell-value (fn (_ c) (Vector ref 1 c)))

(def %k-state-make
  (fn (_ kind)
    (let ((head (%k-cell ())))
      (let ((end (%k-cell head)))
        (Vector set! 3 end head)
        (Vector of kind (Dict make) (Dict make) head end 0)))))

(def %k-size (fn (_ state) (Vector ref 5 state)))
(def %k-size-by! (fn (_ state n) (Vector set! 5 (int+ (Vector ref 5 state) n) state)))

; The cell of key K, nil when there is none
(def %k-find
  (fn (_ state k)
    (let ((p (%k-place state k)))
      ((first p) get (rest p)))))

; Key K given value V: in place, or as the newest entry.  -0 is kept as +0.
(def %k-put!
  (fn (_ state k v)
    (let ((k (if (javascript-minus-zero? k) 0 k)))
      (let ((p (%k-place state k)))
        (let ((cell ((first p) get (rest p))))
          (if (null? cell)
            (let ((end (Vector ref 4 state)))
              (Vector set! 0 k end)
              (Vector set! 1 v end)
              (Vector set! 3 (%k-cell end) end)
              (Vector set! 4 #t end)
              (Vector set! 4 (Vector ref 3 end) state)
              (%k-size-by! state 1)
              ((first p) set! (rest p) end))
            (Vector set! 1 v cell)))))))

; A cell's entry gone: what it held let go
(def %k-drop! (fn (_ c) (Vector set! 4 #f c) (Vector set! 0 () c) (Vector set! 1 () c)))

; Key K's entry removed: #t when there was one
(def %k-remove!
  (fn (_ state k)
    (let ((p (%k-place state k)))
      (let ((cell ((first p) get (rest p))))
        (if (null? cell) #f
          (let ((prev (Vector ref 2 cell)) (next (Vector ref 3 cell)))
            (Vector set! 3 next prev)
            (Vector set! 2 prev next)
            (%k-drop! cell)
            ((first p) del! (rest p))
            (%k-size-by! state -1)
            #t))))))

(def %k-clear!
  (fn (_ state)
    (let ((head (Vector ref 3 state)) (end (Vector ref 4 state)))
      (let ((go (fn (self c)
                  (unless (same? c end)
                    (let ((next (Vector ref 3 c)))
                      (%k-drop! c)
                      (self next))))))
        (go (Vector ref 3 head)))
      (Vector set! 3 end head)
      (Vector set! 2 head end)
      (Vector set! 1 (Dict make) state)
      (Vector set! 2 (Dict make) state)
      (Vector set! 5 0 state))))

; The entry after cell C, removed ones passed over; nil past the last
(def %k-after
  (fn (self c)
    (let ((n (Vector ref 3 c)))
      (match
        ((null? (Vector ref 3 n)) ())
        ((Vector ref 4 n) n)
        (#t (self n))))))

; The cells from the one after C on, as a list
(def %k-cells-after
  (fn (_ c)
    (let ((go (fn (self c acc)
                (let ((n (%k-after c)))
                  (if (null? n) (List reverse acc) (self n (pair n acc)))))))
      (go c ()))))

; F called with each entry's cell, entries added on the way among them
(def %k-each
  (fn (_ state f)
    (let ((go (fn (self c)
                (let ((n (%k-after c)))
                  (unless (null? n) (f n) (self n))))))
      (go (Vector ref 3 state)))))

; --- receivers ------------------------------------------------------------------------------

; (javascript-show V) -- what V is called in a TypeError about it
(def javascript-show
  (fn (_ v)
    (match
      ((javascript-symbol? v)
        (let ((d (javascript-symbol-description v)))
          (Str8 append "Symbol(" (if (eq? d javascript-undefined) "" (javascript-string->utf8 d)) ")")))
      ((javascript-object? v)
        (let ((c (guard (_ javascript-undefined) (javascript-get v (%k-key "constructor")))))
          (let ((name (if (javascript-callable? c) (javascript-get c (%k-key "name")) javascript-undefined)))
            (Str8 append "#<"
              (if (if (javascript-string? name) (pair? (javascript-string-units name)) #f) (javascript-string->utf8 name) "Object")
              ">"))))
      (#t (javascript-string->utf8 (javascript-to-string v))))))

; The state of THIS, a KIND; a TypeError naming METHOD when it is none
(def %k-state-of
  (fn (_ this kind method)
    (let ((s (if (javascript-object? this) (javascript-internal this) ())))
      (if (if (Vector vector? s) (eq? (Vector ref 0 s) kind) #f) s
        (javascript-throw-type (Str8 append "Method " method " called on incompatible receiver " (javascript-show this)))))))

; --- the iterators (23.1.5, 23.2.5) ---------------------------------------------------------

; An iterator's state: #(ITERATOR-KIND CELL WHAT), CELL the cell it gave
; last, nil once it is done; WHAT keys, values or entries
(def %k-iterator-proto
  (fn (_ type kind)
    (let ((proto (javascript-object-make (lit Object) (javascript-intrinsic (lit IteratorPrototype))))
          (method (Str8 append type " Iterator.prototype.next")))
      (javascript-method! proto "next" 0
        (fn (_ this args)
          (let ((it (%k-state-of this kind method)))
            (let ((c (Vector ref 1 it)))
              (let ((n (if (null? c) () (%k-after c))))
                (if (null? n)
                  (do (Vector set! 1 () it) (javascript-iterator-result javascript-undefined #t))
                  (do (Vector set! 1 n it)
                      (javascript-iterator-result (%k-what (Vector ref 2 it) n) #f))))))))
      (javascript-define! proto javascript-symbol-to-string-tag (Str8 append type " Iterator") %k-configurable)
      proto)))

(def %k-what
  (fn (_ what c)
    (match
      ((eq? what (lit keys)) (%k-cell-key c))
      ((eq? what (lit values)) (%k-cell-value c))
      (#t (javascript-array-of (list (%k-cell-key c) (%k-cell-value c)))))))

(def %k-map-iterator-proto (%k-iterator-proto "Map" (lit map-iterator)))
(def %k-set-iterator-proto (%k-iterator-proto "Set" (lit set-iterator)))

(def %k-iterator
  (fn (_ state what)
    (let ((map? (eq? (Vector ref 0 state) (lit map))))
      (let ((it (javascript-object-make (lit Object) (if map? %k-map-iterator-proto %k-set-iterator-proto))))
        (javascript-internal-set! it (Vector of (if map? (lit map-iterator) (lit set-iterator)) (Vector ref 3 state) what))
        it))))

; --- the constructors (23.1.1, 23.2.1) -------------------------------------------------------

; A constructor NAME of KIND objects, its prototype PROTO, each one's state
; made by STATE; ADDER the method the iterable's values are given to, ENTRY?
; whether each is a [key, value]
(def %k-constructor
  (fn (_ name kind proto state adder entry?)
    (let ((f (javascript-native name 0
               (fn (_ this args) (javascript-throw-type (Str8 append "Constructor " name " requires 'new'"))))))
      (javascript-construct-slot-set! f
        (fn (_ args nt)
          (let ((p (javascript-get nt (%k-key "prototype"))))
            (let ((o (javascript-object-make kind (if (javascript-object? p) p proto))))
              (javascript-internal-set! o (state))
              (let ((iterable (%k-arg args)))
                (unless (javascript-nullish? iterable)
                  (%k-fill! o iterable adder entry? name)))
              o))))
      (javascript-define! f (%k-key "prototype") proto 0)
      (javascript-define! proto (%k-key "constructor") f javascript-flags-method)
      (javascript-define! javascript-global-object (%k-key name) f javascript-flags-method)
      (javascript-intrinsic-set! (str->sym name) f)
      f)))

; Each value of ITERABLE given to O's ADDER; the iterator closed when that
; throws
(def %k-fill!
  (fn (_ o iterable adder entry? name)
    (let ((add (javascript-get o (%k-key adder))))
      (unless (javascript-callable? add)
        (javascript-throw-type
          (Str8 append "'" (javascript-show add) "' returned for property '" adder "' of object '#<" name ">' is not a function")))
      (let ((record (javascript-get-iterator iterable)))
        (let ((go (fn (self)
                    (let ((step (javascript-iterator-step record)))
                      (unless (null? step)
                        (guard (e (do (guard (_ ()) (javascript-iterator-close record)) (error e)))
                          (let ((v (first step)))
                            (if entry?
                              (do (unless (javascript-object? v)
                                    (javascript-throw-type (Str8 append "Iterator value " (javascript-show v) " is not an entry object")))
                                  (javascript-call add o (list (javascript-get v (%k-key "0")) (javascript-get v (%k-key "1")))))
                              (javascript-call add o (list v)))))
                        (self))))))
          (go))))))

(def %k-size-getter!
  (fn (_ proto kind method)
    (javascript-define-accessor! proto (%k-key "size")
      (javascript-native "get size" 0 (fn (_ this args) (%k-size (%k-state-of this kind method))))
      javascript-undefined %k-configurable)))

; --- Map (23.1) --------------------------------------------------------------------------------

(def %k-map-proto (javascript-object-make (lit Object) javascript-object-prototype))
(javascript-intrinsic-set! (lit MapPrototype) %k-map-proto)
(javascript-species-getter! (%k-constructor "Map" (lit Map) %k-map-proto (fn (_) (%k-state-make (lit map))) "set" #t))

(def %k-map (fn (_ this method) (%k-state-of this (lit map) (Str8 append "Map.prototype." method))))

(javascript-method! %k-map-proto "get" 1
  (fn (_ this args)
    (let ((c (%k-find (%k-map this "get") (%k-arg args))))
      (if (null? c) javascript-undefined (%k-cell-value c)))))
(javascript-method! %k-map-proto "set" 2
  (fn (_ this args) (%k-put! (%k-map this "set") (%k-arg args) (%k-arg2 args)) this))
(javascript-method! %k-map-proto "has" 1
  (fn (_ this args) (not (null? (%k-find (%k-map this "has") (%k-arg args))))))
(javascript-method! %k-map-proto "delete" 1
  (fn (_ this args) (%k-remove! (%k-map this "delete") (%k-arg args))))
(javascript-method! %k-map-proto "clear" 0
  (fn (_ this args) (%k-clear! (%k-map this "clear")) javascript-undefined))
(def %k-map-entries
  (javascript-native "entries" 0 (fn (_ this args) (%k-iterator (%k-map this "entries") (lit entries)))))
(javascript-define! %k-map-proto (%k-key "entries") %k-map-entries javascript-flags-method)
(javascript-method! %k-map-proto "forEach" 1
  (fn (_ this args)
    (let ((state (%k-map this "forEach")) (f (%k-arg args)) (t (%k-arg2 args)))
      (unless (javascript-callable? f)
        (javascript-throw-type (Str8 append (javascript-show f) " is not a function")))
      (%k-each state (fn (_ c) (javascript-call f t (list (%k-cell-value c) (%k-cell-key c) this))))
      javascript-undefined)))
(javascript-method! %k-map-proto "keys" 0
  (fn (_ this args) (%k-iterator (%k-map this "keys") (lit keys))))
(%k-size-getter! %k-map-proto (lit map) "get Map.prototype.size")
(javascript-method! %k-map-proto "values" 0
  (fn (_ this args) (%k-iterator (%k-map this "values") (lit values))))
(javascript-define! %k-map-proto javascript-symbol-iterator %k-map-entries javascript-flags-method)
(javascript-define! %k-map-proto javascript-symbol-to-string-tag "Map" %k-configurable)

; --- Set (23.2) --------------------------------------------------------------------------------

(def %k-set-proto (javascript-object-make (lit Object) javascript-object-prototype))
(javascript-intrinsic-set! (lit SetPrototype) %k-set-proto)
(javascript-species-getter! (%k-constructor "Set" (lit Set) %k-set-proto (fn (_) (%k-state-make (lit set))) "add" #f))

(def %k-set (fn (_ this method) (%k-state-of this (lit set) (Str8 append "Set.prototype." method))))

(javascript-method! %k-set-proto "has" 1
  (fn (_ this args) (not (null? (%k-find (%k-set this "has") (%k-arg args))))))
(javascript-method! %k-set-proto "add" 1
  (fn (_ this args)
    ; a value of -0 is kept as +0 (23.2.3.1)
    (let ((v (%k-arg args)))
      (let ((v (if (javascript-minus-zero? v) 0 v)))
        (%k-put! (%k-set this "add") v v)))
    this))
(javascript-method! %k-set-proto "delete" 1
  (fn (_ this args) (%k-remove! (%k-set this "delete") (%k-arg args))))
(javascript-method! %k-set-proto "clear" 0
  (fn (_ this args) (%k-clear! (%k-set this "clear")) javascript-undefined))
(javascript-method! %k-set-proto "entries" 0
  (fn (_ this args) (%k-iterator (%k-set this "entries") (lit entries))))
(javascript-method! %k-set-proto "forEach" 1
  (fn (_ this args)
    (let ((state (%k-set this "forEach")) (f (%k-arg args)) (t (%k-arg2 args)))
      (unless (javascript-callable? f)
        (javascript-throw-type (Str8 append (javascript-show f) " is not a function")))
      (%k-each state (fn (_ c) (javascript-call f t (list (%k-cell-key c) (%k-cell-key c) this))))
      javascript-undefined)))
(%k-size-getter! %k-set-proto (lit set) "get Set.prototype.size")
; Set.prototype.keys is values, and so is its Symbol.iterator (23.2.3.8)
(def %k-set-values
  (javascript-native "values" 0 (fn (_ this args) (%k-iterator (%k-set this "values") (lit values)))))
(javascript-define! %k-set-proto (%k-key "values") %k-set-values javascript-flags-method)
(javascript-define! %k-set-proto (%k-key "keys") %k-set-values javascript-flags-method)
(javascript-define! %k-set-proto javascript-symbol-iterator %k-set-values javascript-flags-method)
(javascript-define! %k-set-proto javascript-symbol-to-string-tag "Set" %k-configurable)

; --- WeakMap (23.3) and WeakSet (23.4) ----------------------------------------------------------

; KEY's entry in TABLE, (TABLE . VALUE), nil when there is none
(def %k-weak-entry
  (fn (_ table key)
    (if (javascript-object? key) (List find (fn (_ e) (same? (first e) table)) (javascript-weak-entries key)) ())))

(def %k-weak-key!
  (fn (_ key text)
    (unless (javascript-object? key) (javascript-throw-type (Str8 append "Invalid value used " text)))))

(def %k-weak-others
  (fn (_ table key) (List filter (fn (_ e) (not (same? (first e) table))) (javascript-weak-entries key))))

(def %k-weak-put!
  (fn (_ table key v)
    (javascript-weak-entries-set! key (pair (pair table v) (%k-weak-others table key)))))

(def %k-weak-remove!
  (fn (_ table key)
    (if (null? (%k-weak-entry table key)) #f
      (do (javascript-weak-entries-set! key (%k-weak-others table key)) #t))))

(def %k-weak-proto!
  (fn (_ name kind adder entry?)
    (let ((proto (javascript-object-make (lit Object) javascript-object-prototype)))
      (%k-constructor name (str->sym name) proto (fn (_) (Vector of kind)) adder entry?)
      (javascript-define! proto javascript-symbol-to-string-tag name %k-configurable)
      proto)))

(def %k-weak-map-proto (%k-weak-proto! "WeakMap" (lit weak-map) "set" #t))
(def %k-weak-map (fn (_ this method) (%k-state-of this (lit weak-map) (Str8 append "WeakMap.prototype." method))))

(javascript-method! %k-weak-map-proto "get" 1
  (fn (_ this args)
    (let ((e (%k-weak-entry (%k-weak-map this "get") (%k-arg args)))) (if (null? e) javascript-undefined (rest e)))))
(javascript-method! %k-weak-map-proto "set" 2
  (fn (_ this args)
    (let ((table (%k-weak-map this "set")) (key (%k-arg args)))
      (%k-weak-key! key "as weak map key")
      (%k-weak-put! table key (%k-arg2 args))
      this)))
(javascript-method! %k-weak-map-proto "has" 1
  (fn (_ this args) (not (null? (%k-weak-entry (%k-weak-map this "has") (%k-arg args))))))
(javascript-method! %k-weak-map-proto "delete" 1
  (fn (_ this args) (%k-weak-remove! (%k-weak-map this "delete") (%k-arg args))))

(def %k-weak-set-proto (%k-weak-proto! "WeakSet" (lit weak-set) "add" #f))
(def %k-weak-set (fn (_ this method) (%k-state-of this (lit weak-set) (Str8 append "WeakSet.prototype." method))))

(javascript-method! %k-weak-set-proto "add" 1
  (fn (_ this args)
    (let ((table (%k-weak-set this "add")) (key (%k-arg args)))
      (%k-weak-key! key "in weak set")
      (%k-weak-put! table key #t)
      this)))
(javascript-method! %k-weak-set-proto "has" 1
  (fn (_ this args) (not (null? (%k-weak-entry (%k-weak-set this "has") (%k-arg args))))))
(javascript-method! %k-weak-set-proto "delete" 1
  (fn (_ this args) (%k-weak-remove! (%k-weak-set this "delete") (%k-arg args))))

; (javascript-weak-collection O) -- "WeakMap" or "WeakSet" when O is one,
; else nil
(def javascript-weak-collection
  (fn (_ o)
    (let ((s (if (javascript-object? o) (javascript-internal o) ())))
      (match
        ((not (Vector vector? s)) ())
        ((eq? (Vector ref 0 s) (lit weak-map)) "WeakMap")
        ((eq? (Vector ref 0 s) (lit weak-set)) "WeakSet")
        (#t ())))))

; --- what console shows ------------------------------------------------------------------------

(def %k-collection-state
  (fn (_ o)
    (let ((s (if (javascript-object? o) (javascript-internal o) ())))
      (if (if (Vector vector? s) (if (eq? (Vector ref 0 s) (lit map)) #t (eq? (Vector ref 0 s) (lit set))) #f) s ()))))

; (javascript-collection O) -- nil unless O is a Map or a Set; else
; (KIND SIZE), KIND map or set
(def javascript-collection
  (fn (_ o)
    (let ((s (%k-collection-state o)))
      (if (null? s) () (list (Vector ref 0 s) (%k-size s))))))

; (javascript-collection-entries O) -- a Map's or Set's (KEY . VALUE)s in order
(def javascript-collection-entries
  (fn (_ o)
    (List map (fn (_ c) (pair (%k-cell-key c) (%k-cell-value c)))
      (%k-cells-after (Vector ref 3 (%k-collection-state o))))))

; (javascript-collection-iterator O) -- nil unless O is a Map or Set
; iterator; else (TYPE KEY-VALUE? VALUES): TYPE "Map" or "Set", VALUES what
; it has yet to give, each a (KEY . VALUE) when KEY-VALUE?, not taken from it
(def javascript-collection-iterator
  (fn (_ o)
    (let ((s (if (javascript-object? o) (javascript-internal o) ())))
      (if (if (Vector vector? s) (if (eq? (Vector ref 0 s) (lit map-iterator)) #t (eq? (Vector ref 0 s) (lit set-iterator))) #f)
        (let ((map? (eq? (Vector ref 0 s) (lit map-iterator))) (what (Vector ref 2 s)) (c (Vector ref 1 s)))
          (let ((cells (if (null? c) () (%k-cells-after c))))
            (list (if map? "Map" "Set") (eq? what (lit entries))
              (List map
                (fn (_ c)
                  (match
                    ((eq? what (lit entries)) (pair (%k-cell-key c) (%k-cell-value c)))
                    ((eq? what (lit keys)) (%k-cell-key c))
                    (#t (%k-cell-value c))))
                cells))))
        ()))))

(provide javascript/collections
  javascript-show javascript-collection javascript-collection-entries javascript-collection-iterator
  javascript-weak-collection)
