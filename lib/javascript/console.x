; # x-javascript -- JavaScript on x-lang
;
; ## lib/javascript/console.x -- console.log and the text it writes
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; ECMA-262 has no console; its programs print with node's, so this is
; node's: util.format for the arguments, util.inspect with its defaults for
; the values that are not strings (depth 2, 80 columns, compact 3, no
; colour).  A line's length is counted in UTF-16 units, as node counts it.
;
; Errors here carry no stack, so an Error prints as node prints one
; without a stack trace: [Error: message].

(module javascript/console)
(import x/type/list)
(import x/type/str)
(import x/type/vector)
(import x/num/float Float float-of f-add f-sub f-mul f-div f-lt)
(import x/sys/file)
(import x/sys/stream)
(import x/core/doors int+ int- int* int/ int% int< int= int& int>> str-byte-len str->sym)
(import javascript/bytes javascript-byte-at)
(import javascript/string
  javascript-string? javascript-string-units javascript-string-of-units javascript-string-length javascript-string->utf8)
(import javascript/number javascript-number? javascript-minus-zero? javascript-number->string)
(import javascript/object
  javascript-undefined javascript-undefined? javascript-null? javascript-object? javascript-symbol? javascript-symbol-to-string-tag
  javascript-symbol-description javascript-class javascript-proto javascript-internal javascript-callable?
  javascript-own javascript-own-keys javascript-data? javascript-prop-value javascript-prop-getter javascript-prop-setter
  javascript-prop-enumerable? javascript-array-index javascript-key->string javascript-define! javascript-call
  javascript-throw-type javascript-proxy? javascript-proxy-target javascript-proxy-handler)
(import javascript/runtime javascript-get javascript-to-string javascript-to-number javascript-to-integer javascript-instanceof)
(import javascript/realm javascript-global-object javascript-object-new javascript-method! javascript-flags-method javascript-class-constructor?)
(import javascript/collections javascript-collection javascript-collection-entries javascript-collection-iterator
  javascript-weak-collection)
(import javascript/promise javascript-promise)
(import javascript/regexp javascript-regexp-text)

(def %i-key (fn (_ s) (str->sym s)))
(def %i-key-constructor (str->sym "constructor"))
(def %i-key-name (str->sym "name"))
(def %i-key-message (str->sym "message"))
(def %i-key-stack (str->sym "stack"))
(def %i-key-length (str->sym "length"))
(def %i-key-proto (str->sym "__proto__"))

(def %i-break-length 80)
(def %i-max-array-length 100)
(def %i-compact 3)

; --- text ----------------------------------------------------------------------------

; The UTF-16 length of UTF-8 TEXT
(def %i-width
  (fn (_ text)
    (let ((n (str-byte-len text)))
      (let ((go (fn (self i acc)
                  (if (int< i n)
                    (let ((b (javascript-byte-at text i)))
                      (self (int+ i 1) (match ((int= (int& b 192) 128) acc) ((int< 239 b) (int+ acc 2)) (#t (int+ acc 1)))))
                    acc))))
        (go 0 0)))))

(def %i-spaces (fn (_ n) (if (int< n 1) "" (Str8 repeat n " "))))
(def %i-pad-start (fn (_ s n) (Str8 append (%i-spaces (int- n (%i-width s))) s)))
(def %i-pad-end (fn (_ s n) (Str8 append s (%i-spaces (int- n (%i-width s))))))
(def %i-has-newline? (fn (_ s) (Str8 includes? "\n" s)))
(def %i-plural (fn (_ n) (if (int= n 1) "" "s")))

(def %i-hex-digits "0123456789ABCDEF")
(def %i-hex-lower "0123456789abcdef")

; N as COUNT hex digits taken from ALPHABET
(def %i-hex
  (fn (self n count alphabet)
    (if (int< count 1) ""
      (Str8 append (self (int>> n 4) (int- count 1) alphabet) (Str8 sub (int& n 15) 1 alphabet)))))

; --- primitives (util.inspect's formatPrimitive) -----------------------------------

; What node's strEscape writes for the unit U, which it escapes
(def %i-meta
  (fn (_ u)
    (match
      ((int= u 8) "\\b") ((int= u 9) "\\t") ((int= u 10) "\\n") ((int= u 12) "\\f") ((int= u 13) "\\r")
      ((int= u 39) "\\'") ((int= u 92) "\\\\")
      (#t (Str8 append "\\x" (%i-hex u 2 %i-hex-digits))))))

(def %i-surrogate? (fn (_ u lo hi) (if (int< (int- lo 1) u) (int< u (int+ hi 1)) #f)))

; Has US the units of ${?
(def %i-dollar-brace?
  (fn (self us)
    (if (if (pair? us) (pair? (rest us)) #f)
      (if (if (int= (first us) 36) (int= (first (rest us)) 123) #f) #t (self (rest us)))
      #f)))

; The JS string S quoted as node quotes it: ' unless S holds one, then " if
; S holds none, then ` if S holds neither ` nor ${
(def %i-quote
  (fn (_ s)
    (let ((us (javascript-string-units s)))
      (let ((q (if (List includes? 39 us)
                 (if (not (List includes? 34 us)) 34
                   (if (if (List includes? 96 us) #f (not (%i-dollar-brace? us))) 96 39))
                 39)))
        (let ((go (fn (self xs acc)
                    (if (null? xs) (List reverse acc)
                      (let ((u (first xs)))
                        (match
                          ((if (int= u q) (int= q 39) (if (int= u 92) #t (if (int< u 32) #t (if (int< 126 u) (int< u 160) #f))))
                           (self (rest xs) (List append (List reverse (javascript-string-units (%i-meta u))) acc)))
                          ((if (%i-surrogate? u 55296 56319) (if (pair? (rest xs)) (%i-surrogate? (first (rest xs)) 56320 57343) #f) #f)
                           (self (rest (rest xs)) (pair (first (rest xs)) (pair u acc))))
                          ((%i-surrogate? u 55296 57343)
                           (self (rest xs) (List append (List reverse (javascript-string-units (Str8 append "\\u" (%i-hex u 4 %i-hex-lower)))) acc)))
                          (#t (self (rest xs) (pair u acc)))))))))
          (let ((mark (bytes->str (list q))))
            (Str8 append mark (javascript-string->utf8 (javascript-string-of-units (go us ()))) mark)))))))

; The pieces of S, each up to and with a newline
(def %i-lines
  (fn (_ s)
    (let ((us (javascript-string-units s)))
      (let ((go (fn (self xs line acc)
                  (match
                    ((null? xs) (List reverse (if (null? line) acc (pair (javascript-string-of-units (List reverse line)) acc))))
                    ((int= (first xs) 10) (self (rest xs) () (pair (javascript-string-of-units (List reverse (pair 10 line))) acc)))
                    (#t (self (rest xs) (pair (first xs) line) acc))))))
        (go us () ())))))

(def %i-number (fn (_ n) (if (javascript-minus-zero? n) "-0" (javascript-number->string n))))

(def %i-symbol
  (fn (_ s)
    (let ((d (javascript-symbol-description s)))
      (Str8 append "Symbol(" (if (javascript-undefined? d) "" (javascript-string->utf8 d)) ")"))))

(def %i-primitive
  (fn (_ ctx v)
    (match
      ((javascript-string? v)
       (let ((len (javascript-string-length v)))
         ; a long string is shown a line at a time, joined by +
         (if (if (int< 16 len) (int< (int- (int- %i-break-length (%i-indent ctx)) 4) len) #f)
           (Str8 join (Str8 append " +\n" (%i-spaces (int+ (%i-indent ctx) 2))) (List map %i-quote (%i-lines v)))
           (%i-quote v))))
      ((javascript-number? v) (%i-number v))
      ((eq? v #t) "true")
      ((eq? v #f) "false")
      ((javascript-undefined? v) "undefined")
      ((javascript-null? v) "null")
      ((javascript-symbol? v) (%i-symbol v))
      (#t "[unknown]"))))

; --- the context: what is being shown, and where ------------------------------------

; #(SEEN CIRCULAR INDENT DEPTH CURRENT-DEPTH): the objects being shown,
; the ones met again with their reference numbers, the indentation, the
; deepest level shown and the level last entered
(def %i-context (fn (_ depth) (Vector of () () 0 depth 0)))
(def %i-seen (fn (_ ctx) (Vector ref 0 ctx)))
(def %i-circular (fn (_ ctx) (Vector ref 1 ctx)))
(def %i-indent (fn (_ ctx) (Vector ref 2 ctx)))
(def %i-depth (fn (_ ctx) (Vector ref 3 ctx)))
(def %i-indent-by! (fn (_ ctx n) (Vector set! 2 (int+ (%i-indent ctx) n) ctx)))

(def %i-assq (fn (self o l) (match ((null? l) ()) ((eq? (first (first l)) o) (first l)) (#t (self o (rest l))))))
(def %i-memq? (fn (self o l) (match ((null? l) #f) ((eq? (first l) o) #t) (#t (self o (rest l))))))

; O's reference number, given one when first met again
(def %i-reference!
  (fn (_ ctx o)
    (let ((e (%i-assq o (%i-circular ctx))))
      (if (pair? e) (rest e)
        (let ((n (int+ (List length (%i-circular ctx)) 1)))
          (Vector set! 1 (pair (pair o n) (%i-circular ctx)) ctx)
          n)))))

; --- objects (formatValue, formatRaw) ------------------------------------------------

(def %i-identifier?
  (fn (_ s)
    (let ((us (javascript-string-units s)))
      (let ((start? (fn (_ u) (if (%i-surrogate? u 97 122) #t (if (%i-surrogate? u 65 90) #t (int= u 95)))))
            (part? (fn (_ u) (if (%i-surrogate? u 97 122) #t (if (%i-surrogate? u 65 90) #t (if (%i-surrogate? u 48 57) #t (int= u 95)))))))
        (if (null? us) #f (if (start? (first us)) (List all? part? (rest us)) #f))))))

; getConstructorName: the name of the first constructor up O's chain that O
; is an instance of; nil past a null prototype
(def %i-constructor-name
  (fn (self ctx o level)
    (let ((go (fn (go p first-proto)
                (if (javascript-null? p)
                  (if (javascript-null? first-proto) ()
                    (let ((res (%i-class-name o)))
                      (if (int< (%i-depth ctx) level) (Str8 append res " <Complex prototype>")
                        (let ((up (self ctx first-proto (int+ level 1))))
                          (Str8 append res " <" (if (null? up) (%i-value (%i-context -1) first-proto 0) up) ">")))))
                  (let ((d (javascript-own p %i-key-constructor)))
                    (let ((c (if (null? d) () (if (javascript-data? d) (javascript-prop-value d) ()))))
                      (let ((name (if (if (null? c) #f (javascript-callable? c)) (javascript-get c %i-key-name) ())))
                        (if (if (javascript-string? name) (if (pair? (javascript-string-units name)) (%i-instance? o c) #f) #f)
                          (javascript-string->utf8 name)
                          (let ((up (javascript-proto p)))
                            (go up (if (null? first-proto) up first-proto)))))))))))
      (go o ()))))

(def %i-instance? (fn (_ o c) (guard (_ #f) (javascript-instanceof o c))))

(def %i-class-name
  (fn (_ o)
    (let ((c (javascript-class o)))
      (match ((eq? c (lit Array)) "Array") ((javascript-callable? o) "Function") ((eq? c (lit Error)) "Error") (#t "Object")))))

; getPrefix: TAG, when it is not the name already shown, after it
(def %i-prefix
  (fn (_ constructor tag fallback size)
    (if (null? constructor)
      (Str8 append "[" fallback size ": null prototype] "
        (if (if (Str8 =? tag "") #f (not (Str8 =? tag fallback))) (Str8 append "[" tag "] ") ""))
      (Str8 append constructor size
        (if (if (Str8 =? tag "") #f (not (Str8 =? tag constructor))) (Str8 append " [" tag "]") "")
        " "))))

; O's Symbol.toStringTag when it is a String, unless it is an own
; enumerable property, which is shown with the others
(def %i-tag
  (fn (_ o)
    (let ((t (javascript-get o javascript-symbol-to-string-tag)))
      (if (javascript-string? t)
        (let ((own (javascript-own o javascript-symbol-to-string-tag)))
          (if (if (null? own) #f (javascript-prop-enumerable? own)) "" (javascript-string->utf8 t)))
        ""))))

; The keys shown: O's own enumerable keys, the indices of an array or a
; String object left out
(def %i-keys
  (fn (_ o skip-indices)
    (List filter
      (fn (_ k)
        (if (if skip-indices (not (null? (javascript-array-index k))) #f) #f
          (javascript-prop-enumerable? (javascript-own o k))))
      (javascript-own-keys o))))

(def %i-array-like? (fn (_ o) (let ((c (javascript-class o))) (if (eq? c (lit Array)) #t (eq? c (lit Arguments))))))

(def %i-value
  (fn (self ctx v level)
    (match
      ((not (javascript-object? v)) (%i-primitive ctx v))
      ; formatProxy: the target shown, no trap asked
      ((javascript-proxy? v)
        (if (null? (javascript-proxy-handler v)) "<Revoked Proxy>"
          (Str8 append "Proxy(" (self ctx (javascript-proxy-target v) level) ")")))
      (#t (%i-object ctx v level)))))

(def %i-object
  (fn (_ ctx o level)
    (if (%i-memq? o (%i-seen ctx)) (Str8 append "[Circular *" (Str8 str (%i-reference! ctx o)) "]")
      (let ((constructor (%i-constructor-name ctx o level))
            (class (javascript-class o)))
        (let ((array? (%i-array-like? o)))
          ; a String object's units are in its text, not its keys
          (let ((keys (%i-keys o (if array? #t (eq? class (lit String))))))
            (match
              (array?
               (let ((len (%i-length o)))
                 (let ((open (if (eq? class (lit Arguments)) "[Arguments] ["
                               (Str8 append (if (if (not (null? constructor)) (Str8 =? constructor "Array") #f) ""
                                              (%i-prefix constructor "" "Array" (Str8 append "(" (Str8 str len) ")")))
                                            "["))))
                   (if (if (int= len 0) (null? keys) #f) (Str8 append open "]")
                     (%i-raw ctx o level "" open "]" keys (lit array) constructor "")))))
              ((javascript-callable? o)
               (let ((base (if (javascript-class-constructor? o) (%i-class-base o constructor) (%i-function-base o constructor))))
                 (if (null? keys) base (%i-raw ctx o level base "{" "}" keys (lit object) constructor ""))))
              ((eq? class (lit Error))
               (let ((keys (%i-error-keys o keys)))
                 (let ((base (%i-error ctx o constructor)))
                   (if (null? keys) base (%i-raw ctx o level base "{" "}" keys (lit object) constructor "")))))
              ((List any? (fn (_ c) (eq? c class)) (list (lit Number) (lit String) (lit Boolean)))
               (let ((type (symbol->str class)))
                 (let ((base (Str8 append "[" type
                               (if (if (not (null? constructor)) (Str8 =? constructor type) #f) ""
                                 (if (null? constructor) " (null prototype)" (Str8 append " (" constructor ")")))
                               ": " (%i-primitive (%i-context 0) (javascript-internal o)) "]")))
                   (if (null? keys) base (%i-raw ctx o level base "{" "}" keys (lit object) constructor "")))))
              ; formatRegExp
              ((not (null? (javascript-regexp-text o)))
               (let ((base (javascript-regexp-text o)))
                 (if (null? keys) base (%i-raw ctx o level base "{" "}" keys (lit object) constructor ""))))
              ; formatMap and formatSet
              ((not (null? (javascript-collection o)))
               (let ((c (javascript-collection o)) (tag (%i-tag o)))
                 (let ((kind (first c)) (size (first (rest c))))
                   (let ((open (Str8 append (%i-prefix constructor tag (if (eq? kind (lit map)) "Map" "Set")
                                              (Str8 append "(" (Str8 str size) ")"))
                                 "{")))
                     (if (if (int= size 0) (null? keys) #f) (Str8 append open "}")
                       (%i-raw ctx o level "" open "}" keys kind constructor tag))))))
              ; formatWeakCollection: what a weak one holds is not shown
              ((not (null? (javascript-weak-collection o)))
               (Str8 append (%i-prefix constructor (%i-tag o) (javascript-weak-collection o) "") "{ <items unknown> }"))
              ; formatIterator, under getIteratorBraces
              ((not (null? (javascript-collection-iterator o)))
               (let ((view (javascript-collection-iterator o)) (tag (%i-tag o)))
                 (let ((type (Str8 append (first view) " Iterator")))
                   (let ((name (if (Str8 =? tag type) tag (Str8 append (if (Str8 =? tag "") "" (Str8 append tag "] [")) type))))
                     (let ((name (if (first (rest view)) (Str8 append (Str8 sub 0 (int- (str-byte-len name) 9) name) " Entries") name)))
                       (%i-raw ctx o level "" (Str8 append "[" name "] {") "}" keys (lit iterator) constructor tag))))))
              ; formatPromise
              ((not (null? (javascript-promise o)))
               (let ((tag (%i-tag o)))
                 (%i-raw ctx o level "" (Str8 append (%i-prefix constructor tag "Promise" "") "{") "}" keys (lit promise) constructor tag)))
              (#t
               (let ((tag (%i-tag o)))
                 (let ((open (if (if (if (not (null? constructor)) (Str8 =? constructor "Object") #f) (Str8 =? tag "") #f) "{"
                               (Str8 append (%i-prefix constructor tag "Object" "") "{"))))
                   (if (null? keys) (Str8 append open "}")
                     (%i-raw ctx o level "" open "}" keys (lit object) constructor tag)))))))))))))

(def %i-length
  (fn (_ o)
    (let ((n (javascript-to-integer (javascript-get o %i-key-length))))
      (if (javascript-number? n) (if (int< n 0) 0 n) 0))))

; The entries inside the braces, then the braces about them.  KIND says
; which come before O's properties: array, map, set, iterator or object.
(def %i-raw
  (fn (_ ctx o level base open close keys kind constructor tag)
    (if (int< (%i-depth ctx) level)
      (let ((p (%i-prefix constructor tag
                 (match ((eq? kind (lit array)) "Array") ((eq? kind (lit map)) "Map") ((eq? kind (lit set)) "Set")
                        ((eq? kind (lit promise)) "Promise") (#t "Object"))
                 "")))
        (let ((name (Str8 sub 0 (int- (str-byte-len p) 1) p)))
          (if (null? constructor) name (Str8 append "[" name "]"))))
      (let ((level (int+ level 1)))
        (Vector set! 0 (pair o (%i-seen ctx)) ctx)
        (Vector set! 4 level ctx)
        (let ((entries (List append (%i-extras ctx o level kind)
                         (List map (fn (_ k) (%i-property ctx o level k #f)) keys))))
          (Vector set! 0 (rest (%i-seen ctx)) ctx)
          (let ((ref (%i-assq o (%i-circular ctx))))
            (let ((base (if (null? ref) base
                          (let ((r (Str8 append "<ref *" (Str8 str (rest ref)) ">")))
                            (if (Str8 =? base "") r (Str8 append r " " base))))))
              (%i-reduce ctx entries base open close (eq? kind (lit array)) level o))))))))

; What a KIND of object shows before its properties
(def %i-extras
  (fn (_ ctx o level kind)
    (match
      ((eq? kind (lit array)) (%i-array-entries ctx o level))
      ((eq? kind (lit map))
        (%i-indented ctx (javascript-collection-entries o)
          (fn (_ e) (Str8 append (%i-value ctx (first e) level) " => " (%i-value ctx (rest e) level)))))
      ((eq? kind (lit set))
        (%i-indented ctx (javascript-collection-entries o) (fn (_ e) (%i-value ctx (first e) level))))
      ((eq? kind (lit iterator))
        (let ((view (javascript-collection-iterator o)))
          (%i-indented ctx (List ref 2 view)
            (if (first (rest view))
              ; formatMapIterInner: each entry an array of two
              (fn (_ e) (%i-reduce ctx (list (%i-value ctx (first e) level) (%i-value ctx (rest e) level)) "" "[" "]" #t level ()))
              (fn (_ v) (%i-value ctx v level))))))
      ((eq? kind (lit promise))
        (let ((p (javascript-promise o)))
          (match
            ((eq? (first p) (lit pending)) (list "<pending>"))
            ((eq? (first p) (lit rejected)) (list (Str8 append "<rejected> " (%i-value ctx (first (rest p)) level))))
            (#t (list (%i-value ctx (first (rest p)) level))))))
      (#t ()))))

; F of each of the first 100 of XS, two deeper in, then how many more
(def %i-indented
  (fn (_ ctx xs f)
    (%i-indent-by! ctx 2)
    (let ((shown (List map f (List take (if (int< (List length xs) %i-max-array-length) (List length xs) %i-max-array-length) xs))))
      (%i-indent-by! ctx -2)
      (let ((remaining (int- (List length xs) %i-max-array-length)))
        (if (int< 0 remaining)
          (List append shown (list (Str8 append "... " (Str8 str remaining) " more item" (%i-plural remaining))))
          shown)))))

; formatProperty
(def %i-property
  (fn (_ ctx o level k array?)
    (let ((p (javascript-own o k)))
      (let ((str (if (javascript-data? p)
                   (do (%i-indent-by! ctx 2)
                       (let ((s (%i-value ctx (javascript-prop-value p) level)))
                         (%i-indent-by! ctx -2)
                         s))
                   (let ((g (not (javascript-undefined? (javascript-prop-getter p))))
                         (s (not (javascript-undefined? (javascript-prop-setter p)))))
                     (match ((if g s #f) "[Getter/Setter]") (g "[Getter]") (s "[Setter]") (#t "undefined"))))))
        (if array? str
          (Str8 append
            (match
              ((javascript-symbol? k) (%i-symbol k))
              ((eq? k %i-key-proto) "['__proto__']")
              (#t (let ((name (javascript-key->string k)))
                    (if (%i-identifier? name) (javascript-string->utf8 name) (%i-quote name)))))
            ": " str))))))

; formatArray, holes counted into runs: at most 100 entries, then how many more
(def %i-array-entries
  (fn (_ ctx o level)
    (let ((len (%i-length o)))
      (let ((most (if (int< len %i-max-array-length) len %i-max-array-length)))
        (let ((has? (fn (_ i) (not (null? (javascript-own o (str->sym (Str8 str i))))))))
          (let ((go (fn (self i count acc)
                      (if (if (int< i len) (int< count most) #f)
                        (if (has? i)
                          (self (int+ i 1) (int+ count 1) (pair (%i-property ctx o level (str->sym (Str8 str i)) #t) acc))
                          (let ((j ((fn (skip j) (if (if (int< j len) (not (has? j)) #f) (skip (int+ j 1)) j)) i)))
                            (self j (int+ count 1)
                              (pair (Str8 append "<" (Str8 str (int- j i)) " empty item" (%i-plural (int- j i)) ">") acc))))
                        (let ((remaining (int- len i)))
                          (List reverse
                            (if (int< 0 remaining)
                              (pair (Str8 append "... " (Str8 str remaining) " more item" (%i-plural remaining)) acc)
                              acc)))))))
            (go 0 0 ())))))))

; reduceToSingleString
(def %i-reduce
  (fn (_ ctx entries base open close array? level o)
    (let ((count (List length entries)))
      (let ((output (if (if array? (int< 6 count) #f) (%i-group ctx entries o) entries)))
        (let ((single
                (if (if (int< (int- (Vector ref 4 ctx) level) %i-compact) (int= count (List length output)) #f)
                  (let ((start (int+ (int+ (List length output) (%i-indent ctx)) (int+ (%i-width open) (int+ (%i-width base) 10)))))
                    (if (%i-below-break? output start base)
                      (let ((joined (Str8 join ", " output)))
                        (if (%i-has-newline? joined) ()
                          (Str8 append (if (Str8 =? base "") "" (Str8 append base " ")) open " " joined " " close)))
                      ()))
                  ())))
          (if (null? single)
            (let ((indentation (Str8 append "\n" (%i-spaces (%i-indent ctx)))))
              (Str8 append (if (Str8 =? base "") "" (Str8 append base " ")) open indentation "  "
                (Str8 join (Str8 append "," indentation "  ") output) indentation close))
            single))))))

(def %i-below-break?
  (fn (_ output start base)
    (let ((total (int+ (List length output) start)))
      (if (int< %i-break-length (int+ total (List length output))) #f
        (if (int< %i-break-length (List fold (fn (_ acc s) (int+ acc (%i-width s))) total output)) #f
          (if (Str8 =? base "") #t (not (%i-has-newline? base))))))))

; groupArrayElements: short entries set in columns
(def %i-group
  (fn (_ ctx output o)
    (let ((count (List length output)))
      (let ((n (if (int< %i-max-array-length count) (int- count 1) count)))
        (let ((lens (List map %i-width (List take n output))))
          (let ((total (List fold (fn (_ acc l) (int+ acc (int+ l 2))) 0 lens))
                (most (List fold (fn (_ acc l) (if (int< acc l) l acc)) 0 lens)))
            (let ((actual (int+ most 2)))
              (if (if (int< (int+ (int* actual 3) (%i-indent ctx)) %i-break-length)
                    (if (f-lt (f-mul (float-of 5) (float-of actual)) (float-of total)) #t (int< most 7)) #f)
                (let ((bias (Float sqrt (f-sub (float-of actual) (f-div (float-of total) (float-of count))))))
                  (let ((biased (let ((b (f-sub (f-sub (float-of actual) (float-of 3)) bias))) (if (f-lt b (float-of 1)) (float-of 1) b))))
                    (let ((columns (List fold (fn (_ acc c) (if (int< c acc) c acc))
                                     (%i-round (f-div (Float sqrt (f-mul (f-div (float-of 5) (float-of 2)) (f-mul biased (float-of n)))) biased))
                                     (list (int/ (int- %i-break-length (%i-indent ctx)) actual) (int* %i-compact 4) 15))))
                      (if (int< columns 2) output
                        (%i-columns output lens n columns o)))))
                output))))))))

; Math.round, a half rounding up
(def %i-round (fn (_ x) (Float ->int (Float floor (f-add x (f-div (float-of 1) (float-of 2)))))))

; The entries set COLUMNS to a row: each column as wide as its widest
; entry and a separator; numbers set flush right, as all of O's are
(def %i-columns
  (fn (_ output lens n columns o)
    (let ((widths (List map
                    (fn (_ c) (int+ 2 (List fold (fn (_ acc j) (let ((l (List ref j lens))) (if (int< acc l) l acc))) 0
                                        (List filter (fn (_ j) (int= 0 (int% (int- j c) columns))) (List range c n)))))
                    (List range 0 columns)))
          (numbers? (List all? (fn (_ i) (javascript-number? (javascript-get o (str->sym (Str8 str i))))) (List range 0 (List length output)))))
      (let ((rows (fn (self i acc)
                    (if (int< i n)
                      (let ((end (if (int< (int+ i columns) n) (int+ i columns) n)))
                        (let ((row (List fold
                                     (fn (_ s j)
                                       (let ((w (List ref (int- j i) widths)) (e (List ref j output)))
                                         (Str8 append s
                                           (if (int< j (int- end 1))
                                             (if numbers? (%i-pad-start (Str8 append e ", ") w) (%i-pad-end (Str8 append e ", ") w))
                                             (if numbers? (%i-pad-start e (int- w 2)) e)))))
                                     "" (List range i end))))
                          (self end (pair row acc))))
                      (List reverse acc)))))
        (List append (rows 0 ()) (if (int< n (List length output)) (list (List ref n output)) ()))))))

; getClassBase: a class as [class NAME], with the class it extends
(def %i-class-base
  (fn (_ f constructor)
    (let ((name (javascript-get f %i-key-name)) (parent (javascript-proto f)))
      (Str8 append "[class "
        (if (if (javascript-string? name) (null? (javascript-string-units name)) #f) "(anonymous)"
          (javascript-string->utf8 (javascript-to-string name)))
        (if (if (null? constructor) #t (Str8 =? constructor "Function")) "" (Str8 append " [" constructor "]"))
        (if (javascript-null? parent) " extends [null prototype]"
          (let ((super-name (javascript-get parent %i-key-name)))
            (if (if (javascript-string? super-name) (not (null? (javascript-string-units super-name))) #f)
              (Str8 append " extends " (javascript-string->utf8 super-name))
              "")))
        "]"))))

; getFunctionBase
(def %i-function-base
  (fn (_ f constructor)
    (let ((name (javascript-get f %i-key-name))
          ; a generator function's internal slot says so (javascript/generator)
          (type (if (eq? (javascript-internal f) (lit generator)) "GeneratorFunction" "Function")))
      (Str8 append "[" type
        (if (null? constructor) " (null prototype)" "")
        (if (if (javascript-string? name) (null? (javascript-string-units name)) #f) " (anonymous)"
          (Str8 append ": " (javascript-string->utf8 (javascript-to-string name))))
        "]"
        (if (if (null? constructor) #t (Str8 =? constructor type)) "" (Str8 append " " constructor))))))

; removeDuplicateErrorKeys: name, message and stack left out when the
; text shown holds them
(def %i-error-keys
  (fn (_ e keys)
    (let ((stack (%i-error-stack e)))
      (List filter
        (fn (_ k)
          (if (List any? (fn (_ x) (eq? x k)) (list %i-key-name %i-key-message %i-key-stack))
            (let ((v (javascript-get e k)))
              (not (if (javascript-string? v) (Str8 includes? (javascript-string->utf8 v) stack) #f)))
            #t))
        keys))))

(def %i-error-stack
  (fn (_ e)
    (let ((stack (javascript-get e %i-key-stack)))
      (if (if (javascript-undefined? stack) #f (if (javascript-string? stack) (not (null? (javascript-string-units stack))) #t))
        (javascript-string->utf8 (javascript-to-string stack))
        (let ((name (javascript-get e %i-key-name)) (msg (javascript-get e %i-key-message)))
          (let ((n (if (javascript-undefined? name) "Error" (javascript-string->utf8 (javascript-to-string name))))
                (m (if (javascript-undefined? msg) "" (javascript-string->utf8 (javascript-to-string msg)))))
            (match ((Str8 =? n "") m) ((Str8 =? m "") n) (#t (Str8 append n ": " m)))))))))

; formatError with improveStack: the constructor's name shown when it is not
; the error's name, the text bracketed as it has no stack trace
(def %i-error
  (fn (_ ctx e constructor)
    (let ((name (let ((v (javascript-get e %i-key-name)))
                  (if (if (javascript-undefined? v) #t (javascript-null? v)) "Error" (javascript-string->utf8 (javascript-to-string v)))))
          (stack (%i-error-stack e)))
      (let ((len (str-byte-len name)))
        (let ((stack (if (if (not (null? constructor))
                             (if (Str8 ends? "Error" name)
                               (if (Str8 starts? name stack)
                                 (if (int= (str-byte-len stack) len) #t
                                   (let ((c (javascript-byte-at stack len))) (if (int= c 58) #t (int= c 10))))
                                 #f)
                               #f)
                             #f)
                       (if (Str8 =? name constructor) stack
                         (if (Str8 includes? name constructor)
                           (Str8 append constructor (Str8 sub len (int- (str-byte-len stack) len) stack))
                           (Str8 append constructor " [" name "]" (Str8 sub len (int- (str-byte-len stack) len) stack))))
                       stack)))
          (let ((stack (if (Str8 includes? "\n    at" stack) stack (Str8 append "[" stack "]"))))
            (if (int= (%i-indent ctx) 0) stack
              (Str8 join (Str8 append "\n" (%i-spaces (%i-indent ctx))) (Str8 split "\n" stack)))))))))

; (javascript-inspect V) -- util.inspect(V), as UTF-8 text
(def javascript-inspect (fn (_ v) (%i-value (%i-context 2) v 0)))

; --- util.format -------------------------------------------------------------------------

; The names of the global object's constructors when the console was made:
; node's builtInObjects, a vector of one list
(def %i-builtins (Vector of ()))

; hasBuiltInToString
(def %i-builtin-to-string?
  (fn (_ o)
    (if (not (javascript-callable? (javascript-get o (%i-key "toString")))) #t
      (if (not (null? (javascript-own o (%i-key "toString")))) #f
        (let ((owner ((fn (self p) (if (javascript-null? p) p (if (null? (javascript-own p (%i-key "toString"))) (self (javascript-proto p)) p)))
                      (javascript-proto o))))
          (if (javascript-null? owner) #t
            (let ((d (javascript-own owner %i-key-constructor)))
              (if (if (null? d) #t (not (javascript-data? d))) #f
                (let ((c (javascript-prop-value d)))
                  (if (javascript-callable? c)
                    (let ((name (javascript-get c %i-key-name)))
                      (if (javascript-string? name) (List includes? (javascript-string->utf8 name) (Vector ref 0 %i-builtins)) #f))
                    #f))))))))))

(def %i-global-call
  (fn (_ name v) (javascript-call (javascript-get javascript-global-object (%i-key name)) javascript-undefined (list v))))

; What %s, %d, %i, %f, %j, %o, %O and %c make of V; nil for no directive
(def %i-directive
  (fn (_ c v)
    (match
      ((int= c 115)
       (match
         ((javascript-number? v) (%i-number v))
         ((javascript-symbol? v) (%i-symbol v))
         ((if (javascript-object? v) (if (javascript-callable? v) #f (%i-builtin-to-string? v)) #f) (%i-value (%i-context 0) v 0))
         (#t (javascript-string->utf8 (javascript-to-string v)))))
      ((int= c 100) (if (javascript-symbol? v) "NaN" (%i-number (javascript-to-number v))))
      ((int= c 105) (if (javascript-symbol? v) "NaN" (%i-number (%i-global-call "parseInt" v))))
      ((int= c 102) (if (javascript-symbol? v) "NaN" (%i-number (%i-global-call "parseFloat" v))))
      ((int= c 106) (javascript-throw-type "console: %j needs JSON, which is not implemented yet"))
      ((int= c 79) (%i-value (%i-context 2) v 0))
      ((int= c 111) (%i-value (%i-context 4) v 0))
      ((int= c 99) "")
      (#t ()))))

; The directives in F, a UTF-8 text, given ARGS: (TEXT ARGS-LEFT), TEXT
; nil when F held no directive
(def %i-format-directives
  (fn (_ f args)
    (let ((n (str-byte-len f)))
      (let ((go (fn (self i last args acc)
                  (if (int< i (int- n 1))
                    (if (int= (javascript-byte-at f i) 37)
                      (let ((j (int+ i 1)))
                        (let ((c (javascript-byte-at f j)))
                          (if (pair? args)
                            (if (int= c 37)
                              (self (int+ j 1) (int+ j 1) args (pair (Str8 sub last (int- j last) f) acc))
                              (let ((s (%i-directive c (first args))))
                                (if (null? s) (self (int+ j 1) last args acc)
                                  (self (int+ j 1) (int+ j 1) (rest args) (pair s (pair (Str8 sub last (int- i last) f) acc))))))
                            (if (int= c 37)
                              (self (int+ j 1) (int+ j 1) args (pair (Str8 sub last (int- j last) f) acc))
                              (self (int+ j 1) last args acc)))))
                      (self (int+ i 1) last args acc))
                    (if (int= last 0) (list () args)
                      (list (Str8 join "" (List reverse (pair (Str8 sub last (int- n last) f) acc))) args))))))
        (go 0 0 args ())))))

; (javascript-format ARGS) -- util.format(...ARGS), as UTF-8 text
(def javascript-format
  (fn (_ args)
    (let ((shown (fn (_ v) (if (javascript-string? v) (javascript-string->utf8 v) (javascript-inspect v)))))
      (if (null? args) ""
        (if (if (javascript-string? (first args)) (pair? (rest args)) #f)
          (let ((r (%i-format-directives (javascript-string->utf8 (first args)) (rest args))))
            (if (null? (first r)) (Str8 join " " (List map shown args))
              (Str8 join " " (pair (first r) (List map shown (first (rest r)))))))
          (Str8 join " " (List map shown args)))))))

; --- the console object ----------------------------------------------------------------

; Descriptors 1 and 2 are the streams the session is on: the top of the output
; stack and of the error stack, which a caller may have pushed a descriptor on.
(def %i-write
  (fn (_ fd text)
    (File write (if (int= fd 1) (Stream output-fd) (Stream error-fd)) text (str-byte-len text))))

(def %i-console (javascript-object-new))
(javascript-define! javascript-global-object (%i-key "console") %i-console javascript-flags-method)

(List for-each
  (fn (_ e)
    (javascript-method! %i-console (first e) 0
      (fn (_ this args) (%i-write (rest e) (Str8 append (javascript-format args) "\n")) javascript-undefined)))
  (list (pair "log" 1) (pair "info" 1) (pair "debug" 1) (pair "error" 2) (pair "warn" 2)))

; builtInObjects: the global names of /^[A-Z][a-zA-Z0-9]+$/
(Vector set! 0
  (List filter (fn (_ s) (if (int< 1 (str-byte-len s)) (%i-surrogate? (javascript-byte-at s 0) 65 90) #f))
    (List map (fn (_ k) (javascript-string->utf8 (javascript-key->string k)))
      (List filter symbol? (javascript-own-keys javascript-global-object))))
  %i-builtins)

(provide javascript/console javascript-inspect javascript-format)
