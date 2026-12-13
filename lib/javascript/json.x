; # x-javascript -- JavaScript on x-lang
;
; ## lib/javascript/json.x -- the JSON object
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; ECMA-262 6th edition: JSON.parse (24.3.1) and JSON.stringify (24.3.2).
; Text is read and written as UTF-16 code units.  A parse error is the
; SyntaxError V8 throws for the same text, its message naming the position,
; line and column, or quoting the text about an unexpected character.
; stringify writes a lone surrogate as an escape (ECMA-262 10th edition,
; 24.5.2.2), as node does.

(module javascript/json)
(import x/type/list)
(import x/type/str)
(import x/type/vector)
(import x/core/doors int+ int- int* int< int= int& int>> str->sym)
(import javascript/string
  javascript-string? javascript-string-of-units javascript-string-units javascript-string-length
  javascript-string-unit javascript-string-slice javascript-string=? javascript-string->utf8)
(import javascript/number javascript-number? javascript-finite? javascript-num<)
(import javascript/object
  javascript-undefined javascript-null javascript-object? javascript-object-make javascript-class javascript-internal
  javascript-callable? javascript-call javascript-throw-type javascript-throw-syntax javascript-symbol-to-string-tag
  javascript-key-of-string javascript-key->string javascript-own javascript-own-keys javascript-prop-enumerable?
  javascript-define! javascript-object-delete! javascript-flags-all)
(import javascript/runtime javascript-get javascript-to-string javascript-to-number javascript-to-integer javascript-string->number)
(import javascript/realm
  javascript-flags-method javascript-object-prototype javascript-global-object javascript-object-new javascript-method!
  javascript-array-of)

(def %j-key (fn (_ s) (str->sym s)))
(def %j-arg (fn (_ args) (if (null? args) javascript-undefined (first args))))
(def %j-arg2 (fn (_ args) (if (null? args) javascript-undefined (%j-arg (rest args)))))
(def %j-arg3 (fn (_ args) (if (null? args) javascript-undefined (%j-arg2 (rest args)))))
(def %j-key-length (str->sym "length"))

(def %j-array? (fn (_ v) (if (javascript-object? v) (eq? (javascript-class v) (lit Array)) #f)))

(def %j-length (fn (_ o) (javascript-to-integer (javascript-get o %j-key-length))))

; O's own enumerable String keys, each (KEY . NAME), NAME the String
(def %j-names
  (fn (_ o)
    (List map (fn (_ k) (pair k (javascript-key->string k)))
      (List filter (fn (_ k) (if (symbol? k) (javascript-prop-enumerable? (javascript-own o k)) #f)) (javascript-own-keys o)))))

; The key and the name of index I
(def %j-index (fn (_ i) (let ((s (Str8 str i))) (pair (%j-key s) s))))

; --- parse: the reader ------------------------------------------------------------------------

; The reader's state: #(TEXT LENGTH POSITION)
(def %j-at
  (fn (_ st)
    (let ((i (Vector ref 2 st)))
      (if (int< i (Vector ref 1 st)) (javascript-string-unit (Vector ref 0 st) i) -1))))

(def %j-advance! (fn (_ st) (Vector set! 2 (int+ (Vector ref 2 st) 1) st)))

(def %j-digit? (fn (_ c) (if (int< 47 c) (int< c 58) #f)))

(def %j-skip-space!
  (fn (self st)
    (let ((c (%j-at st)))
      (when (match ((int= c 32) #t) ((int= c 9) #t) ((int= c 10) #t) (#t (int= c 13)))
        (%j-advance! st)
        (self st)))))

; The text of the units of TEXT from START up to END, as UTF-8
(def %j-text (fn (_ text start end) (javascript-string->utf8 (javascript-string-slice text start end))))

; A SyntaxError: MESSAGE, then the reader's position, its line and its column
(def %j-fail-at
  (fn (_ st message)
    (let ((pos (Vector ref 2 st)) (text (Vector ref 0 st)))
      (let ((go (fn (self i line start)
                  (if (int< i pos)
                    (if (int= (javascript-string-unit text i) 10) (self (int+ i 1) (int+ line 1) (int+ i 1)) (self (int+ i 1) line start))
                    (javascript-throw-syntax
                      (Str8 append message " at position " (Str8 str pos)
                        " (line " (Str8 str line) " column " (Str8 str (int+ (int- pos start) 1)) ")"))))))
        (go 0 1 0)))))

; A SyntaxError: WHAT in JSON, at the reader's position
(def %j-fail (fn (_ st what) (%j-fail-at st (Str8 append what " in JSON"))))

; The texts V8 names whole when one of them is the text parsed
(def %j-special (list "[object Object]" "undefined" "Infinity" "NaN"))

; The context V8 quotes about an unexpected character: the whole text when it
; is shorter than 21 units, else 10 units either side of POS
(def %j-context-span 10)

; A SyntaxError for the character at the reader's position, or for the end
(def %j-unexpected
  (fn (_ st)
    (let ((text (Vector ref 0 st)) (len (Vector ref 1 st)) (pos (Vector ref 2 st)))
      (if (int= pos len)
        (javascript-throw-syntax "Unexpected end of JSON input")
        (let ((whole (javascript-string->utf8 text)) (n %j-context-span))
          (if (List any? (fn (_ s) (str=? s whole)) %j-special)
            (javascript-throw-syntax (Str8 append "\"" whole "\" is not valid JSON"))
            (javascript-throw-syntax
              (Str8 append "Unexpected token '" (%j-text text pos (int+ pos 1)) "', "
                (match
                  ((int< len (int+ (int+ n n) 1)) (Str8 append "\"" whole "\""))
                  ((int< pos n) (Str8 append "\"" (%j-text text 0 (int+ pos n)) "\"..."))
                  ((int< pos (int- len n)) (Str8 append "...\"" (%j-text text (int- pos n) (int+ pos n)) "\"..."))
                  (#t (Str8 append "...\"" (%j-text text (int- pos n) len) "\"")))
                " is not valid JSON"))))))))

; --- parse: the grammar (24.3.1.1) -------------------------------------------------------------

(def %j-value
  (fn (_ st)
    (%j-skip-space! st)
    (let ((c (%j-at st)))
      (match
        ((int= c 34) (%j-string st))
        ((int= c 123) (%j-object st))
        ((int= c 91) (%j-array st))
        ((if (int= c 45) #t (%j-digit? c)) (%j-number st))
        ((int= c 116) (%j-literal st "true" #t))
        ((int= c 102) (%j-literal st "false" #f))
        ((int= c 110) (%j-literal st "null" javascript-null))
        (#t (%j-unexpected st))))))

(def %j-literal
  (fn (_ st word value)
    (List for-each
      (fn (_ b) (if (int= (%j-at st) b) (%j-advance! st) (%j-unexpected st)))
      (javascript-string-units word))
    value))

(def %j-digits! (fn (self st) (when (%j-digit? (%j-at st)) (%j-advance! st) (self st))))

(def %j-number
  (fn (_ st)
    (let ((start (Vector ref 2 st)))
      (when (int= (%j-at st) 45)
        (%j-advance! st)
        (unless (%j-digit? (%j-at st)) (%j-fail st "No number after minus sign")))
      (if (int= (%j-at st) 48)
        (do (%j-advance! st)
            (when (%j-digit? (%j-at st)) (%j-fail st "Unexpected number")))
        (%j-digits! st))
      (when (int= (%j-at st) 46)
        (%j-advance! st)
        (unless (%j-digit? (%j-at st)) (%j-fail st "Unterminated fractional number"))
        (%j-digits! st))
      (when (if (int= (%j-at st) 101) #t (int= (%j-at st) 69))
        (%j-advance! st)
        (when (if (int= (%j-at st) 43) #t (int= (%j-at st) 45)) (%j-advance! st))
        (unless (%j-digit? (%j-at st)) (%j-fail st "Exponent part is missing a number"))
        (%j-digits! st))
      (javascript-string->number (javascript-string-slice (Vector ref 0 st) start (Vector ref 2 st))))))

(def %j-hex-value
  (fn (_ c)
    (match
      ((%j-digit? c) (int- c 48))
      ((if (int< 64 c) (int< c 71) #f) (int- c 55))
      ((if (int< 96 c) (int< c 103) #f) (int- c 87))
      (#t -1))))

; The unit \uXXXX names, the reader on its first X
(def %j-unicode-escape
  (fn (_ st)
    (List fold
      (fn (_ acc i)
        (let ((h (%j-hex-value (%j-at st))))
          (when (int< h 0) (%j-fail st "Bad Unicode escape"))
          (%j-advance! st)
          (int+ (int* acc 16) h)))
      0 (List range 0 4))))

; The unit a one-character escape names, -1 when it names none
(def %j-escape-unit
  (fn (_ c)
    (match
      ((int= c 34) 34) ((int= c 92) 92) ((int= c 47) 47)
      ((int= c 98) 8) ((int= c 102) 12) ((int= c 110) 10) ((int= c 114) 13) ((int= c 116) 9)
      (#t -1))))

(def %j-string
  (fn (_ st)
    (%j-advance! st)
    (let ((go (fn (self acc)
                (let ((c (%j-at st)))
                  (match
                    ((int= c -1) (%j-fail st "Unterminated string"))
                    ((int= c 34) (do (%j-advance! st) (javascript-string-of-units (List reverse acc))))
                    ((int= c 92)
                      (do (%j-advance! st)
                          (let ((e (%j-at st)))
                            (match
                              ((int= e -1) (javascript-throw-syntax "Unexpected end of JSON input"))
                              ((int= e 117) (do (%j-advance! st) (self (pair (%j-unicode-escape st) acc))))
                              ((int< (%j-escape-unit e) 0) (%j-fail st "Bad escaped character"))
                              (#t (do (%j-advance! st) (self (pair (%j-escape-unit e) acc))))))))
                    ((int< c 32) (%j-fail st "Bad control character in string literal"))
                    (#t (do (%j-advance! st) (self (pair c acc)))))))))
      (go ()))))

(def %j-object
  (fn (_ st)
    (%j-advance! st)
    (%j-skip-space! st)
    (let ((o (javascript-object-new)))
      (match
        ((int= (%j-at st) 125) (do (%j-advance! st) o))
        ((not (int= (%j-at st) 34)) (%j-fail st "Expected property name or '}'"))
        (#t
          (let ((go (fn (self)
                      (let ((name (%j-string st)))
                        (%j-skip-space! st)
                        (unless (int= (%j-at st) 58) (%j-fail st "Expected ':' after property name"))
                        (%j-advance! st)
                        (javascript-define! o (javascript-key-of-string name) (%j-value st) javascript-flags-all)
                        (%j-skip-space! st)
                        (match
                          ((int= (%j-at st) 44)
                            (do (%j-advance! st)
                                (%j-skip-space! st)
                                (unless (int= (%j-at st) 34) (%j-fail st "Expected double-quoted property name"))
                                (self)))
                          ((int= (%j-at st) 125) (do (%j-advance! st) o))
                          (#t (%j-fail st "Expected ',' or '}' after property value")))))))
            (go)))))))

(def %j-array
  (fn (_ st)
    (%j-advance! st)
    (%j-skip-space! st)
    (if (int= (%j-at st) 93)
      (do (%j-advance! st) (javascript-array-of ()))
      (let ((go (fn (self acc)
                  (let ((acc (pair (%j-value st) acc)))
                    (%j-skip-space! st)
                    (match
                      ((int= (%j-at st) 44) (do (%j-advance! st) (self acc)))
                      ((int= (%j-at st) 93) (do (%j-advance! st) (javascript-array-of (List reverse acc))))
                      (#t (%j-fail st "Expected ',' or ']' after array element")))))))
        (go ())))))

; InternalizeJSONProperty (24.3.1.1): HOLDER's KEY, named NAME, its own
; properties revived first, given to REVIVER
(def %j-internalize
  (fn (self reviver holder key name)
    (let ((v (javascript-get holder key)))
      (when (javascript-object? v)
        (List for-each
          (fn (_ kn)
            (let ((nv (self reviver v (first kn) (rest kn))))
              (if (eq? nv javascript-undefined)
                (javascript-object-delete! v (first kn))
                (javascript-define! v (first kn) nv javascript-flags-all))))
          (if (%j-array? v) (List map %j-index (List range 0 (%j-length v))) (%j-names v))))
      (javascript-call reviver holder (list name v)))))

(def %j-parse
  (fn (_ text reviver)
    (let ((text (javascript-to-string text)))
      (let ((st (Vector of text (javascript-string-length text) 0)))
        (let ((v (%j-value st)))
          (%j-skip-space! st)
          (unless (int= (%j-at st) -1) (%j-fail-at st "Unexpected non-whitespace character after JSON"))
          (if (javascript-callable? reviver)
            (let ((root (javascript-object-new)))
              (javascript-define! root (%j-key "") v javascript-flags-all)
              (%j-internalize reviver root (%j-key "") ""))
            v))))))

; --- stringify (24.3.2) ------------------------------------------------------------------------

; The writer's state: #(REPLACER PROPERTIES GAP STACK INDENT).  REPLACER
; is a function or undefined; PROPERTIES nil or the (KEY . NAME)s a
; replacer array gave; GAP and INDENT lists of units; STACK the objects
; being written, newest first, each (OBJECT . VIA), VIA how its holder
; reached it.  Each writer answers a list of units, #f for undefined.

(def %j-units (fn (_ s) (javascript-string-units s)))

(def %j-hex-digit (fn (_ d) (if (int< d 10) (int+ d 48) (int+ d 87))))

(def %j-high? (fn (_ u) (if (int< 55295 u) (int< u 56320) #f)))
(def %j-low? (fn (_ u) (if (int< 56319 u) (int< u 57344) #f)))

; ACC, newest first, with the unit U as it is written
(def %j-escape-onto
  (fn (_ u lone? acc)
    (let ((short (match
                   ((int= u 8) 98) ((int= u 9) 116) ((int= u 10) 110) ((int= u 12) 102) ((int= u 13) 114)
                   ((int= u 34) 34) ((int= u 92) 92) (#t -1))))
      (match
        ((not (int< short 0)) (pair short (pair 92 acc)))
        ((if (int< u 32) #t lone?)
          (List fold (fn (_ a shift) (pair (%j-hex-digit (int& (int>> u shift) 15)) a))
            (pair 117 (pair 92 acc)) (list 12 8 4 0)))
        (#t (pair u acc))))))

; QuoteJSONString (24.3.2.2)
(def %j-quote
  (fn (_ s)
    (let ((n (javascript-string-length s)))
      (let ((at (fn (_ i) (if (if (int< -1 i) (int< i n) #f) (javascript-string-unit s i) -1))))
        (let ((go (fn (self i acc)
                    (if (int= i n) (List reverse (pair 34 acc))
                      (let ((u (at i)))
                        (let ((lone? (match ((%j-high? u) (not (%j-low? (at (int+ i 1)))))
                                            ((%j-low? u) (not (%j-high? (at (int- i 1)))))
                                            (#t #f))))
                          (self (int+ i 1) (%j-escape-onto u lone? acc))))))))
          (go 0 (list 34)))))))

; PARTS joined by the units SEP
(def %j-join
  (fn (_ parts sep)
    (List fold (fn (_ acc p) (if (null? acc) p (List append acc (List append sep p)))) () parts)))

; The name V8 gives OBJECT's constructor in a TypeError
(def %j-constructor-name
  (fn (_ o)
    (let ((c (guard (_ javascript-undefined) (javascript-get o (%j-key "constructor")))))
      (let ((name (if (javascript-callable? c) (javascript-get c (%j-key "name")) javascript-undefined)))
        (if (if (javascript-string? name) (int< 0 (javascript-string-length name)) #f) (javascript-string->utf8 name) "Object")))))

; The TypeError for V reached again by VIA, the objects of STACK between
(def %j-circular
  (fn (_ v via stack)
    (let ((path (List drop-while (fn (_ e) (not (eq? (first e) v))) (List reverse stack))))
      (javascript-throw-type
        (Str8 append "Converting circular structure to JSON\n    --> starting at object with constructor '"
          (%j-constructor-name v) "'"
          (Str8 join ""
            (List map (fn (_ e) (Str8 append "\n    |     " (rest e) " -> object with constructor '" (%j-constructor-name (first e)) "'"))
              (rest path)))
          "\n    --- " via " closes the circle")))))

; V's object or array, under the stack's watch
(def %j-enter
  (fn (_ st v via write)
    (let ((stack (Vector ref 3 st)) (stepback (Vector ref 4 st)))
      (when (List any? (fn (_ e) (eq? (first e) v)) stack) (%j-circular v via stack))
      (Vector set! 3 (pair (pair v via) stack) st)
      (Vector set! 4 (List append stepback (Vector ref 2 st)) st)
      (let ((out (write)))
        (Vector set! 3 stack st)
        (Vector set! 4 stepback st)
        out))))

; PARTS between OPEN and CLOSE, each on a line of its own when there is a gap
(def %j-wrap
  (fn (_ st open close parts)
    (if (null? parts) (list open close)
      (let ((gap (Vector ref 2 st)) (indent (Vector ref 4 st)))
        (if (null? gap)
          (pair open (List append (%j-join parts (list 44)) (list close)))
          (let ((stepback (List drop (List length gap) indent)))
            (pair open
              (pair 10
                (List append indent
                  (List append (%j-join parts (pair 44 (pair 10 indent)))
                    (pair 10 (List append stepback (list close)))))))))))))

; SerializeJSONProperty (24.3.2.1): HOLDER's KEY, named NAME, reached by VIA
(def %j-property
  (fn (_ st holder key name via)
    (let ((v (javascript-get holder key)))
      (let ((v (if (javascript-object? v)
                 (let ((to-json (javascript-get v (%j-key "toJSON"))))
                   (if (javascript-callable? to-json) (javascript-call to-json v (list name)) v))
                 v)))
        (let ((v (if (javascript-callable? (Vector ref 0 st)) (javascript-call (Vector ref 0 st) holder (list name v)) v)))
          (let ((v (if (javascript-object? v)
                     (let ((c (javascript-class v)))
                       (match
                         ((eq? c (lit Number)) (javascript-to-number v))
                         ((eq? c (lit String)) (javascript-to-string v))
                         ((eq? c (lit Boolean)) (javascript-internal v))
                         (#t v)))
                     v)))
            (match
              ((eq? v javascript-null) (%j-units "null"))
              ((eq? v #t) (%j-units "true"))
              ((eq? v #f) (%j-units "false"))
              ((javascript-string? v) (%j-quote v))
              ((javascript-number? v) (%j-units (if (javascript-finite? v) (javascript-to-string v) "null")))
              ((if (javascript-object? v) (not (javascript-callable? v)) #f)
                (%j-enter st v via (fn (_) (if (%j-array? v) (%j-write-array st v) (%j-write-object st v)))))
              (#t #f))))))))

; SerializeJSONObject (24.3.2.3)
(def %j-write-object
  (fn (_ st o)
    (let ((keys (if (null? (Vector ref 1 st)) (%j-names o) (Vector ref 1 st)))
          (colon (if (null? (Vector ref 2 st)) (list 58) (list 58 32))))
      (%j-wrap st 123 125
        (List filter (fn (_ p) p)
          (List map
            (fn (_ kn)
              (let ((s (%j-property st o (first kn) (rest kn)
                         (Str8 append "property '" (javascript-string->utf8 (rest kn)) "'"))))
                (if s (List append (%j-quote (rest kn)) (List append colon s)) #f)))
            keys))))))

; SerializeJSONArray (24.3.2.4)
(def %j-write-array
  (fn (_ st a)
    (%j-wrap st 91 93
      (List map
        (fn (_ i)
          (let ((kn (%j-index i)))
            (let ((s (%j-property st a (first kn) (rest kn) (Str8 append "index " (rest kn)))))
              (if s s (%j-units "null")))))
        (List range 0 (%j-length a))))))

; The (KEY . NAME)s of a replacer array, each once, in its order
(def %j-property-list
  (fn (_ r)
    (List fold
      (fn (_ acc i)
        (let ((v (javascript-get r (first (%j-index i)))))
          (let ((item (match
                        ((javascript-string? v) v)
                        ((javascript-number? v) (javascript-to-string v))
                        ((if (javascript-object? v) (List includes? (javascript-class v) (list (lit String) (lit Number))) #f)
                          (javascript-to-string v))
                        (#t javascript-undefined))))
            (if (if (eq? item javascript-undefined) #t (List any? (fn (_ kn) (javascript-string=? (rest kn) item)) acc)) acc
              (List append acc (list (pair (javascript-key-of-string item) item)))))))
      () (List range 0 (%j-length r)))))

; The gap SPACE asks for, a list of units: up to ten spaces, or the first
; ten units of a String
(def %j-max-gap 10)

(def %j-gap
  (fn (_ space)
    (let ((space (if (javascript-object? space)
                   (let ((c (javascript-class space)))
                     (match ((eq? c (lit Number)) (javascript-to-number space))
                            ((eq? c (lit String)) (javascript-to-string space))
                            (#t space)))
                   space)))
      (match
        ((javascript-number? space)
          (let ((n (javascript-to-integer space)))
            (List map (fn (_ i) 32) (List filter (fn (_ i) (javascript-num< i n)) (List range 0 %j-max-gap)))))
        ((javascript-string? space)
          (List take (List min (list %j-max-gap (javascript-string-length space))) (javascript-string-units space)))
        (#t ())))))

(def %j-stringify
  (fn (_ value replacer space)
    (let ((st (Vector of (if (javascript-callable? replacer) replacer javascript-undefined)
                         (if (%j-array? replacer) (%j-property-list replacer) ())
                         (%j-gap space) () ())))
      (let ((wrapper (javascript-object-new)))
        (javascript-define! wrapper (%j-key "") value javascript-flags-all)
        (let ((out (%j-property st wrapper (%j-key "") "" "")))
          (if out (javascript-string-of-units out) javascript-undefined))))))

; --- the JSON object (24.3) --------------------------------------------------------------------

(def %j-json (javascript-object-make (lit JSON) javascript-object-prototype))
(javascript-define! javascript-global-object (%j-key "JSON") %j-json javascript-flags-method)
(javascript-define! %j-json javascript-symbol-to-string-tag "JSON" 4)
(javascript-method! %j-json "parse" 2 (fn (_ this args) (%j-parse (%j-arg args) (%j-arg2 args))))
(javascript-method! %j-json "stringify" 3
  (fn (_ this args) (%j-stringify (%j-arg args) (%j-arg2 args) (%j-arg3 args))))

(provide javascript/json)
