; # x-javascript -- JavaScript on x-lang
;
; ## lib/javascript/regexp.x -- the RegExp constructor and its prototype
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; ECMA-262 6th edition: RegExp objects (21.2.3 to 21.2.6).  A RegExp holds
; in its internal slot
;
;   #(PATTERN SOURCE FLAGS)
;
; PATTERN javascript/pattern's compiled matcher, SOURCE the pattern's text,
; a String, and FLAGS the flags as given, an x string.  A literal's pattern
; is compiled once, with the script; each evaluation of the literal makes a
; new RegExp around it.

(module javascript/regexp)
(import x/type/list)
(import x/type/str)
(import x/type/vector)
(import x/core/doors int+ int- int< int= str-byte-len str->sym)
(import javascript/bytes javascript-byte-at)
(import javascript/string
  javascript-string? javascript-string-units javascript-string-of-units javascript-string-length javascript-string-slice
  javascript-string-unit javascript-string-concat javascript-string->utf8)
(import javascript/number javascript-int? javascript-num<)
(import javascript/object
  javascript-undefined javascript-undefined? javascript-null javascript-object? javascript-object-make javascript-class
  javascript-internal javascript-internal-set! javascript-callable? javascript-call javascript-construct-slot-set!
  javascript-symbol-match javascript-symbol-replace javascript-symbol-search javascript-symbol-split
  javascript-intrinsic-set! javascript-throw-type javascript-throw-syntax javascript-define! javascript-define-accessor!
  javascript-construct)
(import javascript/runtime
  javascript-get javascript-put! javascript-to-string javascript-to-integer javascript-to-uint32 javascript-to-key
  javascript-truthy? javascript-same-value?)
(import javascript/realm
  javascript-flags-method javascript-object-prototype javascript-global-object javascript-native javascript-method!
  javascript-array-of)
(import javascript/builtins javascript-species-getter! javascript-species-constructor javascript-substitution)
(import javascript/collections javascript-show)
(import javascript/pattern javascript-pattern-compile javascript-pattern-groups javascript-pattern-match)

(def %x-key (fn (_ s) (str->sym s)))
(def %x-arg (fn (self args i) (if (null? args) javascript-undefined (if (int= i 0) (first args) (self (rest args) (int- i 1))))))
(def %x-last-index (str->sym "lastIndex"))
(def %x-configurable 4)
(def %x-all 7)

(def %x-proto (javascript-object-make (lit Object) javascript-object-prototype))
(javascript-intrinsic-set! (lit RegExpPrototype) %x-proto)

; Is V a RegExp, an object with a pattern?
(def %x-regexp?
  (fn (_ v) (if (javascript-object? v) (if (eq? (javascript-class v) (lit RegExp)) (Vector vector? (javascript-internal v)) #f) #f)))

(def %x-pattern (fn (_ r) (Vector ref 0 (javascript-internal r))))
(def %x-source (fn (_ r) (Vector ref 1 (javascript-internal r))))
(def %x-flags (fn (_ r) (Vector ref 2 (javascript-internal r))))

; --- flags ---------------------------------------------------------------------------

; The flags in their order (21.2.5.3), each its letter and its property
(def %x-flag-names
  (list (pair "g" "global") (pair "i" "ignoreCase") (pair "m" "multiline") (pair "u" "unicode") (pair "y" "sticky")))

; Does x string FLAGS hold LETTER?
(def %x-has?
  (fn (_ flags letter)
    (let ((c (javascript-byte-at letter 0)) (n (str-byte-len flags)))
      (let ((go (fn (self i) (if (int< i n) (if (int= (javascript-byte-at flags i) c) #t (self (int+ i 1))) #f))))
        (go 0)))))

; Is String F flags: each of gimuy at most once?
(def javascript-regexp-flags?
  (fn (_ f)
    (if (not (str? f)) #f
      (let ((n (str-byte-len f)))
        (let ((go (fn (self i seen)
                    (if (int< i n)
                      (let ((c (Str8 sub i 1 f)))
                        (if (if (List any? (fn (_ e) (Str8 =? (first e) c)) %x-flag-names) (not (List includes? c seen)) #f)
                          (self (int+ i 1) (pair c seen))
                          #f))
                      #t))))
          (go 0 ()))))))

; --- making one ----------------------------------------------------------------------

; (javascript-regexp-compile SOURCE FLAGS) -- String SOURCE compiled under
; x string FLAGS, which are valid; a SyntaxError when it is no Pattern
(def javascript-regexp-compile
  (fn (_ source flags)
    (javascript-pattern-compile source (%x-has? flags "u") (%x-has? flags "i") (%x-has? flags "m")
      (Str8 append "Invalid regular expression: /" (javascript-string->utf8 source) "/" flags ": "))))

; RegExpAlloc (21.2.3.2.1) with PROTO, its slots filled
(def %x-make
  (fn (_ proto pattern source flags)
    (let ((o (javascript-object-make (lit RegExp) proto)))
      (javascript-define! o %x-last-index 0 1)
      (javascript-internal-set! o (Vector of pattern source flags))
      o)))

; (javascript-regexp-literal PATTERN SOURCE FLAGS) -- a RegExp literal's
; value (12.2.8.2), its PATTERN compiled with the script
(def javascript-regexp-literal
  (fn (_ pattern source flags) (%x-make %x-proto pattern source flags)))

; IsRegExp (7.2.8)
(def %x-is-regexp?
  (fn (_ v)
    (if (not (javascript-object? v)) #f
      (let ((m (javascript-get v javascript-symbol-match)))
        (if (javascript-undefined? m) (%x-regexp? v) (javascript-truthy? m))))))

(def %x-text (fn (_ v) (if (javascript-undefined? v) "" (javascript-to-string v))))

; RegExp (21.2.3.1) given ARGS, with new target NT, or nil when it is called
(def %x-regexp
  (fn (_ args nt)
    (let ((pattern (%x-arg args 0)) (flags (%x-arg args 1)))
      (let ((is-regexp (%x-is-regexp? pattern)))
        (if (if (null? nt) (if is-regexp (if (javascript-undefined? flags)
                                            (javascript-same-value? (javascript-get pattern (%x-key "constructor")) %x-constructor)
                                            #f) #f) #f)
          pattern
          (let ((pf (match
                      ((%x-regexp? pattern)
                       (pair (%x-source pattern) (if (javascript-undefined? flags) (%x-flags pattern) flags)))
                      (is-regexp
                       (pair (javascript-get pattern (%x-key "source"))
                         (if (javascript-undefined? flags) (javascript-get pattern (%x-key "flags")) flags)))
                      (#t (pair pattern flags)))))
            (let ((source (%x-text (first pf))) (f (%x-text (rest pf))))
              (unless (javascript-regexp-flags? f)
                (javascript-throw-syntax
                  (Str8 append "Invalid flags supplied to RegExp constructor '" (javascript-string->utf8 f) "'")))
              (let ((p (if (null? nt) %x-proto (javascript-get nt (%x-key "prototype")))))
                (%x-make (if (javascript-object? p) p %x-proto) (javascript-regexp-compile source f) source f)))))))))

(def %x-constructor (javascript-native "RegExp" 2 (fn (_ this args) (%x-regexp args ()))))
(javascript-construct-slot-set! %x-constructor (fn (_ args nt) (%x-regexp args nt)))
(javascript-define! %x-constructor (%x-key "prototype") %x-proto 0)
(javascript-define! %x-proto (%x-key "constructor") %x-constructor javascript-flags-method)
(javascript-define! javascript-global-object (%x-key "RegExp") %x-constructor javascript-flags-method)
(javascript-intrinsic-set! (lit RegExp) %x-constructor)
(javascript-species-getter! %x-constructor)

; --- exec ----------------------------------------------------------------------------

; ToLength (7.1.15) of V where only a value up to LIMIT counts: past LIMIT
; it is LIMIT + 1
(def %x-length-up-to
  (fn (_ v limit)
    (let ((n (javascript-to-integer v)))
      (match
        ((javascript-int? n) (if (int< n 0) 0 (if (int< limit n) (int+ limit 1) n)))
        ((javascript-num< n 0) 0)
        (#t (int+ limit 1))))))

; RegExpBuiltinExec (21.2.5.2.2)
(def %x-builtin-exec
  (fn (_ r s)
    (let ((len (javascript-string-length s)) (flags (%x-flags r)))
      (let ((start (%x-length-up-to (javascript-get r %x-last-index) len))
            (global (%x-has? flags "g")) (sticky (%x-has? flags "y")))
        (let ((go (fn (self i)
                    (if (int< len i)
                      (do (when (if global #t sticky) (javascript-put! r %x-last-index 0 #t)) javascript-null)
                      (let ((caps (javascript-pattern-match (%x-pattern r) s i)))
                        (match
                          ((not (null? caps))
                           (do
                             (when (if global #t sticky) (javascript-put! r %x-last-index (Vector ref 1 caps) #t))
                             (%x-result caps s (javascript-pattern-groups (%x-pattern r)))))
                          (sticky (do (javascript-put! r %x-last-index 0 #t) javascript-null))
                          (#t (self (int+ i 1)))))))))
          (go (if (if global #t sticky) start 0)))))))

; The match array of CAPS over S: the match, each group's text or
; undefined, and its index and input
(def %x-result
  (fn (_ caps s groups)
    (let ((a (javascript-array-of
               (List map
                 (fn (_ g)
                   (let ((from (Vector ref (int+ g g) caps)))
                     (if (int< from 0) javascript-undefined
                       (javascript-string-slice s from (Vector ref (int+ (int+ g g) 1) caps)))))
                 (List range 0 (int+ groups 1))))))
      (javascript-define! a (%x-key "index") (Vector ref 0 caps) %x-all)
      (javascript-define! a (%x-key "input") s %x-all)
      a)))

(def %x-incompatible
  (fn (_ method v) (javascript-throw-type (Str8 append "Method RegExp.prototype." method " called on incompatible receiver " (javascript-show v)))))

; RegExpExec (21.2.5.2.1): an exec of R's own, or the built-in one
(def %x-exec
  (fn (_ r s method)
    (let ((exec (javascript-get r (%x-key "exec"))))
      (if (javascript-callable? exec)
        (let ((result (javascript-call exec r (list s))))
          (unless (if (javascript-object? result) #t (eq? result javascript-null))
            (javascript-throw-type "RegExp exec method returned something other than an Object or null"))
          result)
        (if (%x-regexp? r) (%x-builtin-exec r s) (%x-incompatible method r))))))

(javascript-method! %x-proto "exec" 1
  (fn (_ this args)
    (unless (%x-regexp? this) (%x-incompatible "exec" this))
    (%x-builtin-exec this (javascript-to-string (%x-arg args 0)))))

(javascript-method! %x-proto "test" 1
  (fn (_ this args)
    (unless (javascript-object? this) (%x-incompatible "test" this))
    (not (eq? (%x-exec this (javascript-to-string (%x-arg args 0)) "test") javascript-null))))

; --- the String methods' symbols -------------------------------------------------------

(def %x-index (fn (_ i) (javascript-to-key i)))
(def %x-receiver (fn (_ this name) (unless (javascript-object? this) (%x-incompatible name this))))
(def %x-text-of (fn (_ v) (if (javascript-undefined? v) v (javascript-to-string v))))

; The count past a result's match: its length less one, never below 0
(def %x-captures-in
  (fn (_ result)
    (let ((n (javascript-to-integer (javascript-get result (%x-key "length")))))
      (if (if (javascript-int? n) (int< 1 n) #f) (int- n 1) 0))))

; AdvanceStringIndex (21.2.5.2.3): the unit after I of S, past a surrogate
; pair when UNICODE
(def %x-advance
  (fn (_ s i unicode)
    (let ((n (javascript-string-length s)))
      (if (if unicode (int< (int+ i 1) n) #f)
        (let ((hi (javascript-string-unit s i)) (lo (javascript-string-unit s (int+ i 1))))
          (if (if (int< 55295 hi) (if (int< hi 56320) (if (int< 56319 lo) (int< lo 57344) #f) #f) #f) (int+ i 2) (int+ i 1)))
        (int+ i 1)))))

; An empty match's step: lastIndex of R moved past the unit it stands at
(def %x-step!
  (fn (_ r s unicode)
    (javascript-put! r %x-last-index
      (%x-advance s (%x-length-up-to (javascript-get r %x-last-index) (javascript-string-length s)) unicode) #t)))

; The results of R's exec over S: the first only, or with GLOBAL each from
; lastIndex 0 on, an empty match stepping past its place
(def %x-results
  (fn (_ r s global name)
    (let ((unicode (if global (javascript-truthy? (javascript-get r (%x-key "unicode"))) #f)))
      (when global (javascript-put! r %x-last-index 0 #t))
      (let ((go (fn (self acc)
                  (let ((result (%x-exec r s name)))
                    (match
                      ((eq? result javascript-null) (List reverse acc))
                      ((not global) (list result))
                      (#t
                        (do
                          (when (int= 0 (javascript-string-length (javascript-to-string (javascript-get result (%x-index 0)))))
                            (%x-step! r s unicode))
                          (self (pair result acc)))))))))
        (go ())))))

; RegExp.prototype[Symbol.match] (21.2.5.6)
(javascript-define! %x-proto javascript-symbol-match
  (javascript-native "[Symbol.match]" 1
    (fn (_ this args)
      (%x-receiver this "@@match")
      (let ((s (javascript-to-string (%x-arg args 0))))
        (if (not (javascript-truthy? (javascript-get this (%x-key "global")))) (%x-exec this s "@@match")
          (let ((results (%x-results this s #t "@@match")))
            (if (null? results) javascript-null
              (javascript-array-of
                (List map (fn (_ r) (javascript-to-string (javascript-get r (%x-index 0)))) results))))))))
  javascript-flags-method)

; RegExp.prototype[Symbol.replace] (21.2.5.8): each result's match replaced
; by a function's answer or GetSubstitution of the replacement text
(javascript-define! %x-proto javascript-symbol-replace
  (javascript-native "[Symbol.replace]" 2
    (fn (_ this args)
      (%x-receiver this "@@replace")
      (let ((s (javascript-to-string (%x-arg args 0))) (value (%x-arg args 1)))
        (let ((len (javascript-string-length s)) (functional (javascript-callable? value)))
          (let ((value (if functional value (javascript-to-string value))))
            (let ((results (%x-results this s (javascript-truthy? (javascript-get this (%x-key "global"))) "@@replace")))
              (let ((go (fn (self rs next acc)
                          (if (null? rs)
                            (List fold (fn (_ text piece) (javascript-string-concat piece text))
                              (if (int< next len) (javascript-string-slice s next len) "") acc)
                            (let ((r (first rs)))
                              (let ((n (%x-captures-in r)) (matched (javascript-to-string (javascript-get r (%x-index 0)))))
                                (let ((at (%x-length-up-to (javascript-get r (%x-key "index")) len))
                                      (captures (List map (fn (_ k) (%x-text-of (javascript-get r (%x-index k)))) (List range 1 (int+ n 1)))))
                                  (let ((position (if (int< len at) len at)))
                                    (let ((text (if functional
                                                  (javascript-to-string
                                                    (javascript-call value javascript-undefined
                                                      (pair matched (List append captures (list position s)))))
                                                  (javascript-substitution matched s position captures value))))
                                      (if (int< position next) (self (rest rs) next acc)
                                        (self (rest rs) (int+ position (javascript-string-length matched))
                                          (pair text (pair (javascript-string-slice s next position) acc)))))))))))))
                (go results 0 ()))))))))
  javascript-flags-method)

; RegExp.prototype[Symbol.search] (21.2.5.9): the index of the first match
; from 0, lastIndex left as it was
(javascript-define! %x-proto javascript-symbol-search
  (javascript-native "[Symbol.search]" 1
    (fn (_ this args)
      (%x-receiver this "@@search")
      (let ((s (javascript-to-string (%x-arg args 0))) (previous (javascript-get this %x-last-index)))
        (unless (javascript-same-value? previous 0) (javascript-put! this %x-last-index 0 #t))
        (let ((result (%x-exec this s "@@search")))
          (unless (javascript-same-value? (javascript-get this %x-last-index) previous)
            (javascript-put! this %x-last-index previous #t))
          (if (eq? result javascript-null) -1 (javascript-get result (%x-key "index")))))))
  javascript-flags-method)

; RegExp.prototype[Symbol.split] (21.2.5.11): a sticky copy made by the
; species constructor tried at each unit; the pieces between its matches
; and their captures, at most LIMIT of them
(javascript-define! %x-proto javascript-symbol-split
  (javascript-native "[Symbol.split]" 2
    (fn (_ this args)
      (%x-receiver this "@@split")
      (let ((s (javascript-to-string (%x-arg args 0))) (limit (%x-arg args 1)))
        (let ((c (javascript-species-constructor this %x-constructor))
              (flags (javascript-to-string (javascript-get this (%x-key "flags")))))
          (let ((units (javascript-string-units flags)))
            (let ((unicode (List includes? 117 units))
                  (splitter (javascript-construct c
                              (list this (if (List includes? 121 units) flags (javascript-string-concat flags "y"))) c)))
              (let ((lim (if (javascript-undefined? limit) () (javascript-to-uint32 limit)))
                    (size (javascript-string-length s)))
                (let ((full? (fn (_ n) (if (null? lim) #f (int= n lim))))
                      (done (fn (_ acc) (javascript-array-of (List reverse acc)))))
                  (match
                    ((full? 0) (javascript-array-of ()))
                    ((int= size 0)
                     (javascript-array-of (if (eq? (%x-exec splitter s "@@split") javascript-null) (list s) ())))
                    (#t
                      (let ((go (fn (self p q acc n)
                                  (if (not (int< q size))
                                    (done (pair (javascript-string-slice s p size) acc))
                                    (do
                                      (javascript-put! splitter %x-last-index q #t)
                                      (let ((z (%x-exec splitter s "@@split")))
                                        (if (eq? z javascript-null) (self p (%x-advance s q unicode) acc n)
                                          (let ((e (let ((e (%x-length-up-to (javascript-get splitter %x-last-index) size))) (if (int< size e) size e))))
                                            (if (int= e p) (self p (%x-advance s q unicode) acc n)
                                              (let ((acc (pair (javascript-string-slice s p q) acc)) (n (int+ n 1)))
                                                (if (full? n) (done acc)
                                                  (let ((ncaps (%x-captures-in z)))
                                                    (let ((more (fn (me i acc n)
                                                                  (if (int< ncaps i) (self e e acc n)
                                                                    (let ((acc (pair (javascript-get z (%x-index i)) acc)) (n (int+ n 1)))
                                                                      (if (full? n) (done acc) (me (int+ i 1) acc n)))))))
                                                      (more 1 acc n))))))))))))))
                        (go 0 0 () 0))))))))))))
  javascript-flags-method)

; --- the accessors -------------------------------------------------------------------

; EscapeRegExpPattern (21.2.3.2.4): SOURCE as it can stand between slashes,
; a / out of a class escaped, a line terminator written as its escape
(def %x-escape-source
  (fn (_ source)
    (let ((go (fn (self us class? acc)
                (if (null? us) (javascript-string-of-units (List reverse acc))
                  (let ((u (first us)))
                    (match
                      ((int= u 92)
                       (if (null? (rest us)) (self () class? (pair u acc))
                         (self (rest (rest us)) class? (pair (first (rest us)) (pair u acc)))))
                      ((int= u 47) (self (rest us) class? (if class? (pair u acc) (pair 47 (pair 92 acc)))))
                      ((int= u 10) (self (rest us) class? (pair 110 (pair 92 acc))))
                      ((int= u 13) (self (rest us) class? (pair 114 (pair 92 acc))))
                      ((int= u 8232) (self (rest us) class? (List append (List reverse (javascript-string-units "\\u2028")) acc)))
                      ((int= u 8233) (self (rest us) class? (List append (List reverse (javascript-string-units "\\u2029")) acc)))
                      ((int= u 91) (self (rest us) #t (pair u acc)))
                      ((int= u 93) (self (rest us) #f (pair u acc)))
                      (#t (self (rest us) class? (pair u acc)))))))))
      (if (int= (javascript-string-length source) 0) "(?:)" (go (javascript-string-units source) #f ())))))

; A getter of the prototype's: on a RegExp, CALL of it; on the prototype
; itself, ON-PROTO; otherwise a TypeError
(def %x-getter!
  (fn (_ name on-proto call)
    (javascript-define-accessor! %x-proto (%x-key name)
      (javascript-native (Str8 append "get " name) 0
        (fn (_ this args)
          (match
            ((%x-regexp? this) (call this))
            ((eq? this %x-proto) on-proto)
            ((javascript-object? this)
             (javascript-throw-type (Str8 append "RegExp.prototype." name " getter called on non-RegExp object")))
            (#t (javascript-throw-type
                  (Str8 append "RegExp.prototype." name " getter called on non-object " (javascript-show this)))))))
      javascript-undefined %x-configurable)))

(List for-each
  (fn (_ e) (%x-getter! (rest e) javascript-undefined (fn (_ r) (%x-has? (%x-flags r) (first e)))))
  %x-flag-names)
(%x-getter! "source" "(?:)" (fn (_ r) (%x-escape-source (%x-source r))))

; get RegExp.prototype.flags (21.2.5.3): read from any object
(javascript-define-accessor! %x-proto (%x-key "flags")
  (javascript-native "get flags" 0
    (fn (_ this args)
      (unless (javascript-object? this)
        (javascript-throw-type (Str8 append "RegExp.prototype.flags getter called on non-object " (javascript-show this))))
      (Str8 join ""
        (List map first
          (List filter (fn (_ e) (javascript-truthy? (javascript-get this (%x-key (rest e))))) %x-flag-names)))))
  javascript-undefined %x-configurable)

(javascript-method! %x-proto "toString" 0
  (fn (_ this args)
    (unless (javascript-object? this) (%x-incompatible "toString" this))
    (javascript-string-of-units
      (List append (list 47)
        (List append (javascript-string-units (javascript-to-string (javascript-get this (%x-key "source"))))
          (pair 47 (javascript-string-units (javascript-to-string (javascript-get this (%x-key "flags"))))))))))

; (javascript-regexp-text R) -- RegExp R as node's inspect writes it: its
; escaped source and its flags in their order
(def javascript-regexp-text
  (fn (_ r)
    (if (not (%x-regexp? r)) ()
      (javascript-string->utf8
        (javascript-string-of-units
          (List append (list 47)
            (List append (javascript-string-units (%x-escape-source (%x-source r)))
              (pair 47 (javascript-string-units
                         (Str8 join "" (List filter (fn (_ c) (%x-has? (%x-flags r) c)) (List map first %x-flag-names))))))))))))

(provide javascript/regexp
  javascript-regexp-flags? javascript-regexp-compile javascript-regexp-literal javascript-regexp-text)
