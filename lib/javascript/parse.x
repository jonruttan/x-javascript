; # x-javascript -- JavaScript on x-lang
;
; ## lib/javascript/parse.x -- tokens to a syntax tree
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; Recursive descent over the token vector, the grammar of ECMA-262 6th
; edition, clauses 12 to 15.  The tree is lists, each headed by its kind:
;
;   expressions  (num V) (str S) (template COOKED EXPRS RAW) (regex BODY FLAGS)
;                (id NAME) (this) (null) (true) (false) (array ELEMS)
;                (object PROPS) (function FN) (unary OP E) (update OP PREFIX? E)
;                (binary OP A B) (logical OP A B) (cond T A B) (assign OP T V)
;                (seq A B) (call F ARGS) (new F ARGS) (dot E NAME) (index E K)
;                (spread E) (hole)
;   statements   (var KIND DECLS) (fundecl FN) (expr E) (block STMTS) (empty)
;                (if C T E) (while C B) (do B C) (for INIT TEST STEP B)
;                (for-in KIND TARGET E B) (for-of KIND TARGET E B)
;                (return E) (break LABEL) (continue LABEL) (throw E)
;                (try BLOCK PARAM HANDLER FINALIZER) (switch E CASES)
;                (labeled LABEL S) (debugger)
;   a function   #(NAME PARAMS BODY ARROW? STRICT?), each param (param
;                TARGET DEFAULT) or (rest TARGET)
;
; NAME, OP and LABEL are x strings; S and the cooked template parts are
; Strings (javascript/string).  A syntax error raises the label js-syntax,
; its data the byte offset.
;
; The parser's state is #(TOKENS INDEX SOURCE STRICT? FLAGS INPUT): FLAGS a
; list of what the code is inside (function, loop, switch) for break,
; continue and return.  INPUT is nil for a text, whose tokens are the vector
; TOKENS; for a source on the reader's input it is the lexer's state of it
; (javascript/lex), the tokens are asked for as the parse goes, and TOKENS,
; INDEX and SOURCE are nil.  A token's place is a byte offset in a text, and
; (LINE . COLUMN) on the input.

(module javascript/parse)
(import x/type/list)
(import x/type/str)
(import x/type/vector)
(import x/type/dict)
(import x/type/err)
(import x/core/doors int+ int- int< int= int& int| int<< int>> str-byte-len str-byte-sub)
(import x/sys/collect collect-tick!)
(import javascript/bytes javascript-byte-at)
(import javascript/lex javascript-lex javascript-lex-from javascript-lex-again javascript-regex-at
  javascript-with-input javascript-input-make javascript-input-at javascript-input-advance! javascript-input-regex!)
(import javascript/string javascript-string-of-units javascript-string-of-utf8 javascript-string-units)
(import javascript/number javascript-literal-value)

; --- the state ---------------------------------------------------------------

(def %p-make (fn (_ toks src strict) (Vector of toks 0 src strict () ())))
(def %p-make-input (fn (_ strict) (Vector of () () () strict () (javascript-input-make))))
(def %p-input (fn (_ p) (Vector ref 5 p)))
(def %p-toks (fn (_ p) (Vector ref 0 p)))
(def %p-i (fn (_ p) (Vector ref 1 p)))
(def %p-src (fn (_ p) (Vector ref 2 p)))
(def %p-strict? (fn (_ p) (Vector ref 3 p)))
(def %p-flags (fn (_ p) (Vector ref 4 p)))

; The token K ahead, the end's record past the end
(def %p-at
  (fn (_ p k)
    (if (null? (%p-input p))
      (let ((toks (%p-toks p)))
        (let ((j (int+ (%p-i p) k)) (n (Vector length toks)))
          (Vector ref (if (int< j n) j (int- n 1)) toks)))
      (javascript-input-at (%p-input p) k))))

(def %p-peek (fn (_ p) (%p-at p 0)))
(def %t-tag (fn (_ t) (Vector ref 0 t)))
(def %t-text (fn (_ t) (Vector ref 1 t)))
(def %t-offset (fn (_ t) (Vector ref 2 t)))
(def %t-nl? (fn (_ t) (Vector ref 3 t)))

; Each token taken ticks x/sys/collect, as a pass of a compiled loop does:
; the parse of a Script makes some 14,000 objects a token (measured), which
; x keeps until something collects
(def %p-advance!
  (fn (_ p)
    (collect-tick!)
    (if (null? (%p-input p))
      (let ((t (%p-peek p)))
        (unless (eq? (%t-tag t) (lit eof)) (Vector set! 1 (int+ (%p-i p) 1) p))
        t)
      (javascript-input-advance! (%p-input p)))))

(def %p-fail
  (fn (_ p message)
    (Err raise (lit js-syntax) message (%t-offset (%p-peek p)))))

(def %p-unexpected
  (fn (_ p)
    (let ((t (%p-peek p)))
      (%p-fail p (if (eq? (%t-tag t) (lit eof)) "Unexpected end of input"
                   (Str8 append "Unexpected token " (%t-text t)))))))

(def %t-punct? (fn (_ t s) (if (eq? (%t-tag t) (lit punct)) (str=? (%t-text t) s) #f)))
(def %t-name? (fn (_ t s) (if (eq? (%t-tag t) (lit name)) (str=? (%t-text t) s) #f)))
(def %p-punct? (fn (_ p s) (%t-punct? (%p-peek p) s)))
(def %p-name? (fn (_ p s) (%t-name? (%p-peek p) s)))

(def %p-eat-punct! (fn (_ p s) (if (%p-punct? p s) (do (%p-advance! p) #t) #f)))
(def %p-eat-name! (fn (_ p s) (if (%p-name? p s) (do (%p-advance! p) #t) #f)))

(def %p-expect!
  (fn (_ p s)
    (if (%p-punct? p s) (%p-advance! p) (%p-unexpected p))))

(def %p-expect-name!
  (fn (_ p s)
    (if (%p-name? p s) (%p-advance! p) (%p-unexpected p))))

(def %p-with-flag
  (fn (_ p flag thunk)
    (let ((saved (%p-flags p)))
      (Vector set! 4 (pair flag saved) p)
      (let ((r (thunk)))
        (Vector set! 4 saved p)
        r))))

; Automatic semicolon insertion (11.9.1): a ; is taken, or one is inserted
; before a }, at the end, or before a token on a new line
(def %p-semicolon!
  (fn (_ p)
    (let ((t (%p-peek p)))
      (match
        ((%t-punct? t ";") (%p-advance! p))
        ((%t-punct? t "}") ())
        ((eq? (%t-tag t) (lit eof)) ())
        ((%t-nl? t) ())
        (#t (%p-unexpected p))))))

; --- names -------------------------------------------------------------------

; The reserved words of 11.6.2, and those reserved in strict code
(def %js-reserved
  (list "break" "case" "catch" "class" "const" "continue" "debugger" "default" "delete" "do"
        "else" "export" "extends" "finally" "for" "function" "if" "import" "in" "instanceof"
        "new" "return" "super" "switch" "this" "throw" "try" "typeof" "var" "void" "while"
        "with" "enum" "null" "true" "false"))
(def %js-strict-reserved
  (list "implements" "interface" "let" "package" "private" "protected" "public" "static" "yield"))

; The texts of WORDS as a Dict, each found by one lookup
(def %js-word-set
  (fn (_ words) (let ((d (Dict make))) (List for-each (fn (_ w) (d set! w #t)) words) d)))
(def %js-reserved-set (%js-word-set %js-reserved))
(def %js-strict-reserved-set (%js-word-set %js-strict-reserved))

; Is the innermost function a generator's body?  Its flag stands just
; inside the function's own
(def %p-in-generator?
  (fn (_ p)
    (eq? (List find (fn (_ f) (if (eq? f (lit function)) #t (eq? f (lit generator)))) (%p-flags p)) (lit generator))))

; yield is reserved in a generator's body as in strict code (14.4.1)
(def %p-reserved?
  (fn (_ p s)
    (match
      ((%js-reserved-set has? s) #t)
      ((%p-strict? p) (%js-strict-reserved-set has? s))
      (#t (if (str=? s "yield") (%p-in-generator? p) #f)))))

; An IdentifierReference or BindingIdentifier: a name no reserved word spells
(def %p-identifier!
  (fn (_ p)
    (let ((t (%p-peek p)))
      (if (if (eq? (%t-tag t) (lit name)) (not (%p-reserved? p (%t-text t))) #f)
        (%t-text (%p-advance! p))
        (%p-unexpected p)))))

(def %p-identifier-next?
  (fn (_ p)
    (let ((t (%p-peek p)))
      (if (eq? (%t-tag t) (lit name)) (not (%p-reserved? p (%t-text t))) #f))))

; --- literals ----------------------------------------------------------------

(def %js-hex-value
  (fn (_ b) (match ((int< b 58) (int- b 48)) ((int< b 71) (int- b 55)) (#t (int- b 87)))))

(def %js-hex-digit?
  (fn (_ b) (if (if (int< 47 b) (int< b 58) #f) #t
              (if (if (int< 64 b) (int< b 71) #f) #t (if (int< 96 b) (int< b 103) #f)))))

; The code point of the hex digits of S from I to J
(def %js-hex-run
  (fn (self s i j acc)
    (if (int< i j) (self s (int+ i 1) j (int+ (int<< acc 4) (%js-hex-value (javascript-byte-at s i)))) acc)))

; Code point CP's code units, onto ACC reversed
(def %js-push-cp
  (fn (_ cp acc)
    (if (int< cp 65536) (pair cp acc)
      (let ((v (int- cp 65536)))
        (pair (int| 56320 (int& v 1023)) (pair (int| 55296 (int>> v 10)) acc))))))

; (javascript-cook TEXT START END) -- the String the escapes of TEXT from
; START to END spell (11.8.4.2): the body of a string literal or of a
; template's piece.  Raw bytes past 127 are UTF-8.
(def javascript-cook
  (fn (_ text start end)
    (let ((go (fn (self i acc)
                (if (int< i end)
                  (let ((b (javascript-byte-at text i)))
                    (if (int= b 92)
                      (let ((c (javascript-byte-at text (int+ i 1))))
                        (match
                          ((int= c 110) (self (int+ i 2) (pair 10 acc)))
                          ((int= c 116) (self (int+ i 2) (pair 9 acc)))
                          ((int= c 114) (self (int+ i 2) (pair 13 acc)))
                          ((int= c 98) (self (int+ i 2) (pair 8 acc)))
                          ((int= c 102) (self (int+ i 2) (pair 12 acc)))
                          ((int= c 118) (self (int+ i 2) (pair 11 acc)))
                          ((int= c 120) (self (int+ i 4) (pair (%js-hex-run text (int+ i 2) (int+ i 4) 0) acc)))
                          ((int= c 117)
                            (if (int= (javascript-byte-at text (int+ i 2)) 123)
                              (let ((close (let ((f (fn (self j) (if (int= (javascript-byte-at text j) 125) j (self (int+ j 1)))))) (f (int+ i 3)))))
                                (self (int+ close 1) (%js-push-cp (%js-hex-run text (int+ i 3) close 0) acc)))
                              (self (int+ i 6) (pair (%js-hex-run text (int+ i 2) (int+ i 6) 0) acc))))
                          ; a line continuation is nothing
                          ((int= c 13) (self (if (int= (javascript-byte-at text (int+ i 2)) 10) (int+ i 3) (int+ i 2)) acc))
                          ((int= c 10) (self (int+ i 2) acc))
                          ; \0 not before a digit; a legacy octal escape (B.1.2) otherwise
                          ((if (int< 47 c) (int< c 56) #f)
                            (let ((octal (fn (self j v k)
                                           (if (if (int< k 3) (if (int< j end) (let ((d (javascript-byte-at text j))) (if (int< 47 d) (int< d 56) #f)) #f) #f)
                                             (let ((nv (int+ (int<< v 3) (int- (javascript-byte-at text j) 48))))
                                               (if (int< nv 256) (self (int+ j 1) nv (int+ k 1)) (pair j v)))
                                             (pair j v)))))
                              (let ((r (octal (int+ i 1) 0 0)))
                                (self (first r) (pair (rest r) acc)))))
                          ((int< c 128) (self (int+ i 2) (pair c acc)))
                          (#t (let ((units (javascript-string-units (javascript-string-of-utf8 (str-byte-sub text (int+ i 1) (%js-utf8-len c))))))
                                (self (int+ (int+ i 1) (%js-utf8-len c)) (List append (List reverse units) acc))))))
                      (if (int< b 128) (self (int+ i 1) (pair b acc))
                        (let ((units (javascript-string-units (javascript-string-of-utf8 (str-byte-sub text i (%js-utf8-len b))))))
                          (self (int+ i (%js-utf8-len b)) (List append (List reverse units) acc))))))
                  (javascript-string-of-units (List reverse acc))))))
      (go start ()))))

(def %js-utf8-len
  (fn (_ b) (match ((int< b 128) 1) ((int< b 224) 2) ((int< b 240) 3) (#t 4))))

; A template token's raw text split at its substitutions: (PIECES . SOURCES),
; PIECES the text between (start . end) offsets into TEXT, SOURCES each
; substitution's source text
(def %js-template-split
  (fn (_ text)
    (let ((n (int- (str-byte-len text) 1)))
      ; past the substitution whose body starts at I: braces, strings and
      ; templates nest inside it
      (let ((close-of
              (fn (self i depth)
                (let ((b (javascript-byte-at text i)))
                  (match
                    ((int= b 125) (if (int= depth 0) i (self (int+ i 1) (int- depth 1))))
                    ((int= b 123) (self (int+ i 1) (int+ depth 1)))
                    ((if (int= b 34) #t (if (int= b 39) #t (int= b 96)))
                      (let ((skip (fn (self j) (let ((c (javascript-byte-at text j)))
                                                 (match ((int= c 92) (self (int+ j 2))) ((int= c b) (int+ j 1)) (#t (self (int+ j 1))))))))
                        (self (skip (int+ i 1)) depth)))
                    (#t (self (int+ i 1) depth)))))))
        (let ((go (fn (self i start pieces sources)
                    (match
                      ((int< n (int+ i 1)) (pair (List reverse (pair (pair start i) pieces)) (List reverse sources)))
                      ((int= (javascript-byte-at text i) 92) (self (int+ i 2) start pieces sources))
                      ((if (int= (javascript-byte-at text i) 36) (int= (javascript-byte-at text (int+ i 1)) 123) #f)
                        (let ((close (close-of (int+ i 2) 0)))
                          (self (int+ close 1) (int+ close 1) (pair (pair start i) pieces)
                            (pair (str-byte-sub text (int+ i 2) (int- close (int+ i 2))) sources))))
                      (#t (self (int+ i 1) start pieces sources))))))
          (go 1 1 () ()))))))

; --- expressions -------------------------------------------------------------

(def %p-expression ())
(def %p-assignment ())
(def %p-statement ())
(def %p-function-rest ())
(def %p-block-body ())
(def %p-params ())
(def %p-function-body ())
(def javascript-parse-expression ())

; A template piece's raw String (11.8.6.1): TEXT from START to END as
; written, but a CR LF or a lone CR is a LF
(def %js-template-raw
  (fn (_ text start end)
    (let ((go (fn (self i from acc)
                (match
                  ((not (int< i end)) (Str8 append acc (str-byte-sub text from (int- i from))))
                  ((int= (javascript-byte-at text i) 13)
                    (let ((next (if (if (int< (int+ i 1) end) (int= (javascript-byte-at text (int+ i 1)) 10) #f) (int+ i 2) (int+ i 1))))
                      (self next next (Str8 append acc (str-byte-sub text from (int- i from)) "\n"))))
                  (#t (self (int+ i 1) from acc))))))
      (javascript-string-of-utf8 (go start start "")))))

(def %p-template
  (fn (_ p t)
    (let ((text (%t-text t)))
      (let ((split (%js-template-split text)))
        (list (lit template)
          (List map (fn (_ se) (javascript-cook text (first se) (rest se))) (first split))
          ; a substitution is parsed where the template stands: in a generator, yield is one
          (List map (fn (_ src) (%p-parse-inner src (%p-strict? p) (%p-flags p))) (rest split))
          (List map (fn (_ se) (%js-template-raw text (first se) (rest se))) (first split)))))))

; A regular expression where an expression starts: the text from the / is
; read again by the literal's own rule, and the tokens after it lexed anew
; until they agree with the old ones.  On the reader's input the text read
; from the / on is put back past the literal and read again
; (javascript-input-regex!).
(def %p-regex
  (fn (_ p t)
    (if (null? (%p-input p))
      (let ((r (javascript-regex-at (%p-src p) (%t-offset t))))
        (if (null? r) (%p-fail p "Invalid regular expression: missing /")
          (do
            (Vector set! 0 (javascript-lex-again (%p-src p) (int+ (%t-offset t) (first (rest (rest r)))) (%p-toks p) (%p-i p)) p)
            (Vector set! 1 0 p)
            (list (lit regex) (javascript-string-of-utf8 (first r)) (first (rest r))))))
      (let ((r (javascript-input-regex! (%p-input p))))
        (if (null? r) (%p-fail p "Invalid regular expression: missing /")
          (list (lit regex) (javascript-string-of-utf8 (first r)) (first (rest r))))))))

; Arguments: ( AssignmentExpression or ...spread, comma-separated )
(def %p-arguments
  (fn (_ p)
    (%p-expect! p "(")
    (let ((go (fn (self acc)
                (if (%p-eat-punct! p ")") (List reverse acc)
                  (let ((a (if (%p-eat-punct! p "...") (list (lit spread) (%p-assignment p #t)) (%p-assignment p #t))))
                    (unless (%p-punct? p ")") (%p-expect! p ","))
                    (self (pair a acc)))))))
      (go ()))))

(def %p-array
  (fn (_ p)
    (let ((go (fn (self acc)
                (match
                  ((%p-eat-punct! p "]") (List reverse acc))
                  ((%p-eat-punct! p ",") (self (pair (list (lit hole)) acc)))
                  (#t (let ((e (if (%p-eat-punct! p "...") (list (lit spread) (%p-assignment p #t)) (%p-assignment p #t))))
                        (unless (%p-punct? p "]") (%p-expect! p ","))
                        (self (pair e acc))))))))
      (list (lit array) (go ())))))

; A property name (12.2.6): (key STRING) or (computed EXPRESSION)
(def %p-property-name
  (fn (_ p)
    (let ((t (%p-peek p)))
      (match
        ((eq? (%t-tag t) (lit name)) (do (%p-advance! p) (list (lit key) (%t-text t))))
        ((eq? (%t-tag t) (lit string))
          (do (%p-advance! p)
              (list (lit key) (javascript-cook (%t-text t) 1 (int- (str-byte-len (%t-text t)) 1)))))
        ((eq? (%t-tag t) (lit number))
          (do (%p-advance! p)
              (list (lit key-number) (javascript-literal-value (%t-text t) (not (%p-strict? p))))))
        ((%t-punct? t "[")
          (do (%p-advance! p)
              (let ((e (%p-assignment p #t))) (%p-expect! p "]") (list (lit computed) e))))
        (#t (%p-unexpected p))))))

; A method's parameters and body, after its name
(def %p-method
  (fn (_ p name)
    (list (lit function) (%p-function-rest p name #f #f))))

; A generator method's, after its * and name
(def %p-generator-method
  (fn (_ p)
    (list (lit function) (%p-function-rest p () #f #t))))

(def %p-object
  (fn (_ p)
    (let ((prop
            (fn (_)
              (let ((t (%p-peek p)) (t1 (%p-at p 1)))
                (match
                  ; get x() {} and set x(v) {}, but not get: 1 or get() {}
                  ((if (if (%t-name? t "get") #t (%t-name? t "set"))
                     (not (if (%t-punct? t1 ":") #t (if (%t-punct? t1 "(") #t (if (%t-punct? t1 ",") #t (%t-punct? t1 "}")))))
                     #f)
                    (do (%p-advance! p)
                        (let ((key (%p-property-name p)))
                          (list (if (%t-name? t "get") (lit get) (lit set)) key (%p-method p ())))))
                  ((%t-punct? t "*")
                    (do (%p-advance! p)
                        (let ((key (%p-property-name p)))
                          (list (lit init) key (%p-generator-method p)))))
                  (#t
                    (let ((key (%p-property-name p)))
                      (match
                        ((%p-eat-punct! p ":") (list (lit init) key (%p-assignment p #t)))
                        ; a method's name is its key's, given by the compiler, and no binding in its body
                        ((%p-punct? p "(") (list (lit init) key (%p-method p ())))
                        ; shorthand: { a } and { a = 1 } (the latter only in a pattern)
                        ((eq? (first key) (lit key))
                          (if (eq? (%t-tag t) (lit name))
                            ; { a = 1 } stands only where a pattern does
                            (if (%p-eat-punct! p "=")
                              (list (lit init) key (list (lit cover-default) (list (lit id) (first (rest key))) (%p-assignment p #t)))
                              (list (lit init) key (list (lit id) (first (rest key)))))
                            (%p-unexpected p)))
                        (#t (%p-unexpected p)))))))))
         ) (let ((go (fn (self acc)
                (if (%p-eat-punct! p "}") (List reverse acc)
                  (let ((pr (prop)))
                    (unless (%p-punct? p "}") (%p-expect! p ","))
                    (self (pair pr acc)))))))
      (list (lit object) (go ()))))))

; Does the ( at the current token close on a ) followed by =>?
(def %p-arrow-ahead?
  (fn (_ p)
    (let ((go (fn (self k depth)
                (let ((t (%p-at p k)))
                  (match
                    ((eq? (%t-tag t) (lit eof)) #f)
                    ((if (%t-punct? t "(") #t (if (%t-punct? t "[") #t (%t-punct? t "{"))) (self (int+ k 1) (int+ depth 1)))
                    ((if (%t-punct? t ")") #t (if (%t-punct? t "]") #t (%t-punct? t "}")))
                      (if (int= depth 1)
                        (let ((n (%p-at p (int+ k 1)))) (if (%t-punct? n "=>") (not (%t-nl? n)) #f))
                        (self (int+ k 1) (int- depth 1))))
                    (#t (self (int+ k 1) depth)))))))
      (go 0 0))))

(def %p-primary
  (fn (_ p)
    (let ((t (%p-peek p)))
      (let ((tag (%t-tag t)) (text (%t-text t)))
        (match
          ((eq? tag (lit number))
            (do (%p-advance! p)
                (let ((v (javascript-literal-value text (not (%p-strict? p)))))
                  (if (null? v) (%p-fail p "Octal literals are not allowed in strict mode.") (list (lit num) v)))))
          ((eq? tag (lit string))
            (do (%p-advance! p)
                (list (lit str) (javascript-cook text 1 (int- (str-byte-len text) 1)))))
          ((eq? tag (lit template)) (do (%p-advance! p) (%p-template p t)))
          ((eq? tag (lit name))
            (match
              ((str=? text "this") (do (%p-advance! p) (list (lit this))))
              ((str=? text "null") (do (%p-advance! p) (list (lit null))))
              ((str=? text "true") (do (%p-advance! p) (list (lit true))))
              ((str=? text "false") (do (%p-advance! p) (list (lit false))))
              ((str=? text "super") (do (%p-advance! p) (list (lit super))))
              ((str=? text "class") (do (%p-advance! p) (pair (lit class) (%p-class p))))
              ((str=? text "function")
                (do (%p-advance! p)
                    (let ((gen (%p-eat-punct! p "*")))
                      ; a generator expression's own name is a binding of its body, yield reserved there
                      (let ((name (if (if gen (%p-name? p "yield") #f) (%p-unexpected p)
                                    (if (%p-identifier-next? p) (%p-identifier! p) ()))))
                        (list (lit function) (%p-function-rest p name #f gen))))))
              (#t (list (lit id) (%p-identifier! p)))))
          ((%t-punct? t "(")
            (do (%p-advance! p)
                (let ((e (%p-expression p #t))) (%p-expect! p ")") (list (lit paren) e))))
          ((%t-punct? t "[") (do (%p-advance! p) (%p-array p)))
          ((%t-punct? t "{") (do (%p-advance! p) (%p-object p)))
          ((if (%t-punct? t "/") #t (%t-punct? t "/=")) (%p-regex p t))
          (#t (%p-unexpected p)))))))

; Member suffixes: .name [expr], and with CALLS? (args)
(def %p-suffixes
  (fn (self p e calls)
    (match
      ((%p-eat-punct! p ".")
        (let ((t (%p-peek p)))
          (if (eq? (%t-tag t) (lit name))
            (do (%p-advance! p) (self p (list (lit dot) e (%t-text t)) calls))
            (%p-unexpected p))))
      ((%p-eat-punct! p "[")
        (let ((k (%p-expression p #t))) (%p-expect! p "]") (self p (list (lit index) e k) calls)))
      ((if calls (%p-punct? p "(") #f)
        (self p (list (lit call) e (%p-arguments p)) calls))
      ((eq? (%t-tag (%p-peek p)) (lit template))
        (let ((t (%p-advance! p))) (self p (list (lit tagged) e (%p-template p t)) calls)))
      (#t e))))

; new F(args), F a member expression; new F with no arguments; new.target
; (12.3.8), only in a function an arrow is not
(def %p-new
  (fn (self p)
    (%p-expect-name! p "new")
    (if (%p-eat-punct! p ".")
      (do (unless (%p-name? p "target") (%p-unexpected p))
          (unless (%p-new-target-allowed? (%p-flags p)) (%p-fail p "new.target expression is not allowed here"))
          (%p-advance! p)
          (list (lit new-target)))
    (let ((callee (if (%p-name? p "new") (self p) (%p-suffixes p (%p-primary p) #f))))
      (list (lit new) callee (if (%p-punct? p "(") (%p-arguments p) ()))))))

; Whether FLAGS hold a function an arrow is not: an arrow's body is
; flagged function then arrow
(def %p-new-target-allowed?
  (fn (self flags)
    (match
      ((null? flags) #f)
      ((eq? (first flags) (lit function))
        (if (if (null? (rest flags)) #f (eq? (first (rest flags)) (lit arrow))) (self (rest (rest flags))) #t))
      (#t (self (rest flags))))))

(def %p-lhs
  (fn (_ p)
    (%p-suffixes p (if (%p-name? p "new") (%p-new p) (%p-primary p)) #t)))

(def %p-target?
  (fn (_ e) (List includes? (first e) (list (lit id) (lit dot) (lit index)))))

(def %p-postfix
  (fn (_ p)
    (let ((e (%p-lhs p)))
      (let ((t (%p-peek p)))
        (if (if (if (%t-punct? t "++") #t (%t-punct? t "--")) (not (%t-nl? t)) #f)
          (do (unless (%p-target? e) (%p-fail p "Invalid left-hand side expression in postfix operation"))
              (%p-advance! p)
              (list (lit update) (%t-text t) #f e))
          e)))))

(def %p-unary
  (fn (self p)
    (let ((t (%p-peek p)))
      (match
        ((if (%t-punct? t "++") #t (%t-punct? t "--"))
          (do (%p-advance! p)
              (let ((e (self p)))
                (unless (%p-target? e) (%p-fail p "Invalid left-hand side expression in prefix operation"))
                (list (lit update) (%t-text t) #t e))))
        ((if (%t-punct? t "!") #t (if (%t-punct? t "~") #t (if (%t-punct? t "+") #t (%t-punct? t "-"))))
          (do (%p-advance! p) (list (lit unary) (%t-text t) (self p))))
        ((if (%t-name? t "typeof") #t (if (%t-name? t "void") #t (%t-name? t "delete")))
          (do (%p-advance! p)
              (let ((e (self p)))
                (when (if (%p-strict? p) (if (%t-name? t "delete") (eq? (first e) (lit id)) #f) #f)
                  (%p-fail p "Delete of an unqualified identifier in strict mode."))
                (list (lit unary) (%t-text t) e))))
        (#t (%p-postfix p))))))

; The binary operators of 12.6 to 12.12 by precedence, lowest first
(def %js-binary-levels
  (list (list "||") (list "&&") (list "|") (list "^") (list "&")
        (list "==" "!=" "===" "!==")
        (list "<" ">" "<=" ">=" "instanceof" "in")
        (list "<<" ">>" ">>>")
        (list "+" "-")
        (list "*" "/" "%")))

; Each binary operator's precedence, its level in %js-binary-levels from 1
(def %js-binary-precedence
  (let ((d (Dict make)))
    (let ((go (fn (self levels n)
                (unless (null? levels)
                  (List for-each (fn (_ op) (d set! op n)) (first levels))
                  (self (rest levels) (int+ n 1))))))
      (go %js-binary-levels 1)
      d)))

; The precedence of the binary operator at the current token, 0 when none
; stands there; `in` only where IN?
(def %p-binary-precedence
  (fn (_ p in)
    (let ((t (%p-peek p)))
      (let ((text (%t-text t)) (tag (%t-tag t)))
        (if (if (eq? tag (lit punct)) #t
              (if (eq? tag (lit name)) (if (str=? text "instanceof") #t (if in (str=? text "in") #f)) #f))
          (let ((n (%js-binary-precedence get text))) (if (null? n) 0 n))
          0)))))

; The binary operators from precedence LEAST up (12.6 to 12.12), by
; precedence climbing: one operand, then each operator of LEAST or higher
; with its right side read past its own level, so each associates left
(def %p-binary
  (fn (self p least in)
    (let ((go (fn (loop left)
                (let ((n (%p-binary-precedence p in)))
                  (if (int< n least) left
                    (let ((op (%t-text (%p-advance! p))))
                      (loop (list (if (if (str=? op "||") #t (str=? op "&&")) (lit logical) (lit binary))
                                  op left (self p (int+ n 1) in)))))))))
      (go (%p-unary p)))))

(def %p-conditional
  (fn (_ p in)
    (let ((c (%p-binary p 1 in)))
      (if (%p-eat-punct! p "?")
        (let ((a (%p-assignment p #t)))
          (%p-expect! p ":")
          (list (lit cond) c a (%p-assignment p in)))
        c))))

; An array or object literal read where an assignment's target stands, as
; the pattern it covers (12.14.5): the targets names, properties or
; patterns again
(def %p-to-pattern
  (fn (self p e)
    (let ((kind (first e)))
      (match
        ((List includes? kind (list (lit id) (lit dot) (lit index))) e)
        ((eq? kind (lit paren))
          (if (List includes? (first (first (rest e))) (list (lit id) (lit dot) (lit index)))
            (first (rest e))
            (%p-fail p "Invalid destructuring assignment target")))
        ((eq? kind (lit array))
          (list (lit array-pattern)
            (List map
              (fn (_ x)
                (match
                  ((eq? (first x) (lit hole)) x)
                  ((eq? (first x) (lit spread)) (list (lit rest) (self p (first (rest x)))))
                  ((if (eq? (first x) (lit assign)) (str=? (first (rest x)) "=") #f)
                    (list (lit elem) (self p (first (rest (rest x)))) (first (rest (rest (rest x))))))
                  (#t (list (lit elem) (self p x) ()))))
              (first (rest e)))))
        ((eq? kind (lit object))
          (list (lit object-pattern)
            (List map
              (fn (_ x)
                (let ((v (first (rest (rest x)))))
                  (match
                    ((not (eq? (first x) (lit init))) (%p-fail p "Invalid destructuring assignment target"))
                    ((eq? (first v) (lit cover-default))
                      (list (lit prop) (first (rest x)) (first (rest v)) (first (rest (rest v)))))
                    ((if (eq? (first v) (lit assign)) (str=? (first (rest v)) "=") #f)
                      (list (lit prop) (first (rest x)) (self p (first (rest (rest v)))) (first (rest (rest (rest v))))))
                    (#t (list (lit prop) (first (rest x)) (self p v) ())))))
              (first (rest e)))))
        (#t (%p-fail p "Invalid destructuring assignment target"))))))

(def %js-assign-ops (%js-word-set (list "=" "+=" "-=" "*=" "/=" "%=" "<<=" ">>=" ">>>=" "&=" "|=" "^=")))

; An arrow function's body: a block, or an expression it returns
(def %p-arrow-body
  (fn (_ p params in)
    (%p-expect! p "=>")
    (if (%p-punct? p "{")
      (list (lit function) (%p-with-flag p (lit arrow) (fn (_) (%p-function-body p () params #t #f))))
      (list (lit function)
        (Vector of () params (list (list (lit return) (%p-with-flag p (lit arrow) (fn (_) (%p-with-flag p (lit function) (fn (_) (%p-assignment p in))))))) #t (%p-strict? p) #f)))))

; yield, yield EXPR or yield* EXPR (14.4): EXPR left out before a token
; that cannot start one or after a line break
(def %p-yield
  (fn (_ p in)
    (%p-advance! p)
    (let ((t (%p-peek p)))
      (match
        ((if (%t-punct? t "*") (not (%t-nl? t)) #f)
          (do (%p-advance! p) (list (lit yield) #t (%p-assignment p in))))
        ((if (%t-nl? t) #t
           (if (eq? (%t-tag t) (lit eof)) #t
             (if (eq? (%t-tag t) (lit punct))
               (List any? (fn (_ s) (str=? s (%t-text t))) (list ")" "]" "}" "," ";" ":" "?" "=>"))
               (%t-name? t "in"))))
          (list (lit yield) #f ()))
        (#t (list (lit yield) #f (%p-assignment p in)))))))

(set! %p-assignment
  (fn (_ p in)
    (let ((t (%p-peek p)) (t1 (%p-at p 1)))
      (match
        ((if (%t-name? t "yield") (%p-in-generator? p) #f) (%p-yield p in))
        ; x => ...
        ((if (%p-identifier-next? p) (if (%t-punct? t1 "=>") (not (%t-nl? t1)) #f) #f)
          (let ((name (%p-identifier! p)))
            (%p-arrow-body p (list (list (lit param) (list (lit id) name) ())) in)))
        ; ( ... ) => ...
        ((if (%t-punct? t "(") (%p-arrow-ahead? p) #f)
          (do (%p-advance! p)
              (let ((params (%p-params p)))
                (%p-arrow-body p params in))))
        (#t
          (let ((left (%p-conditional p in)))
            (let ((op (let ((t (%p-peek p))) (if (if (eq? (%t-tag t) (lit punct)) (%js-assign-ops has? (%t-text t)) #f) (%t-text t) ()))))
              (if (null? op) left
                (if (if (str=? op "=") (if (eq? (first left) (lit array)) #t (eq? (first left) (lit object))) #f)
                  (let ((pattern (%p-to-pattern p left)))
                    (%p-advance! p)
                    (list (lit assign) op pattern (%p-assignment p in)))
                (do (unless (%p-target? left) (%p-fail p "Invalid left-hand side in assignment"))
                    (%p-advance! p)
                    (list (lit assign) op left (%p-assignment p in))))))))))))

(set! %p-expression
  (fn (_ p in)
    (let ((go (fn (self e) (if (%p-eat-punct! p ",") (self (list (lit seq) e (%p-assignment p in))) e))))
      (go (%p-assignment p in)))))

; --- functions ---------------------------------------------------------------

; A binding target (13.3.3): a name, or a pattern of them.  An array
; pattern is (array-pattern ELEMENTS), each (hole), (elem TARGET DEFAULT) or
; (rest TARGET); an object pattern (object-pattern PROPERTIES), each
; (prop KEY TARGET DEFAULT).  DEFAULT is nil for none.
(def %p-binding-target
  (fn (self p)
    (match
      ((%p-eat-punct! p "[")
        (let ((go (fn (loop acc)
                    (match
                      ((%p-eat-punct! p "]") (List reverse acc))
                      ((%p-eat-punct! p ",") (loop (pair (list (lit hole)) acc)))
                      ((%p-eat-punct! p "...")
                        (let ((target (self p)))
                          (%p-expect! p "]")
                          (List reverse (pair (list (lit rest) target) acc))))
                      (#t (let ((target (self p)))
                            (let ((default (if (%p-eat-punct! p "=") (%p-assignment p #t) ())))
                              (unless (%p-punct? p "]") (%p-expect! p ","))
                              (loop (pair (list (lit elem) target default) acc)))))))))
          (list (lit array-pattern) (go ()))))
      ((%p-eat-punct! p "{")
        (let ((go (fn (loop acc)
                    (if (%p-eat-punct! p "}") (List reverse acc)
                      (let ((t (%p-peek p)))
                        (let ((key (%p-property-name p)))
                          (let ((target (match
                                          ((%p-eat-punct! p ":") (self p))
                                          ((if (eq? (first key) (lit key)) (if (eq? (%t-tag t) (lit name)) (not (%p-reserved? p (%t-text t))) #f) #f)
                                            (list (lit id) (first (rest key))))
                                          (#t (%p-unexpected p)))))
                            (let ((default (if (%p-eat-punct! p "=") (%p-assignment p #t) ())))
                              (unless (%p-punct? p "}") (%p-expect! p ","))
                              (loop (pair (list (lit prop) key target default) acc))))))))))
          (list (lit object-pattern) (go ()))))
      (#t (list (lit id) (%p-identifier! p))))))

; Formal parameters after the (, through the )
(set! %p-params
  (fn (_ p)
    (let ((go (fn (self acc)
                (match
                  ((%p-eat-punct! p ")") (List reverse acc))
                  ((%p-eat-punct! p "...")
                    (let ((target (%p-binding-target p)))
                      (%p-expect! p ")")
                      (List reverse (pair (list (lit rest) target) acc))))
                  (#t (let ((target (%p-binding-target p)))
                        (let ((default (if (%p-eat-punct! p "=") (%p-assignment p #t) ())))
                          (unless (%p-punct? p ")") (%p-expect! p ","))
                          (self (pair (list (lit param) target default) acc)))))))))
      (go ()))))

; Does a function body's directive prologue (14.1.1) say "use strict"?
(def %p-use-strict?
  (fn (_ p)
    (let ((go (fn (self k)
                (let ((t (%p-at p k)))
                  (if (eq? (%t-tag t) (lit string))
                    (let ((n (%p-at p (int+ k 1))))
                      (if (if (%t-punct? n ";") #t (if (%t-punct? n "}") #t (if (eq? (%t-tag n) (lit eof)) #t (%t-nl? n))))
                        (if (if (str=? (%t-text t) "'use strict'") #t (str=? (%t-text t) "\"use strict\"")) #t
                          (self (if (%t-punct? n ";") (int+ k 2) (int+ k 1))))
                        #f))
                    #f)))))
      (go 0))))

; { body } of a function named NAME with PARAMS, as a function record
(set! %p-function-body
  (fn (_ p name params arrow gen)
    (%p-expect! p "{")
    (let ((saved (%p-strict? p)))
      (when (%p-use-strict? p) (Vector set! 3 #t p))
      (let ((strict (%p-strict? p)))
        (let ((body (%p-with-flag p (lit function)
                      (fn (_) (if gen (%p-with-flag p (lit generator) (fn (_) (%p-block-body p))) (%p-block-body p))))))
          (Vector set! 3 saved p)
          (Vector of name params body arrow strict gen))))))

; ( params ) { body } of a function: a default in the parameters is the
; function's code, as its body is
(set! %p-function-rest
  (fn (_ p name arrow gen)
    (%p-expect! p "(")
    (let ((params (%p-with-flag p (lit function) (fn (_) (%p-params p)))))
      (%p-function-body p name params arrow gen))))

; A class after its keyword (14.5): (NAME HERITAGE MEMBERS), NAME and
; HERITAGE nil for none, each member (KIND STATIC? KEY FUNCTION), KIND
; constructor, method, get or set.  A class's code is strict.
(def %p-class
  (fn (_ p)
    (let ((saved (%p-strict? p)))
      (Vector set! 3 #t p)
      (let ((name (if (if (%p-identifier-next? p) (not (%p-name? p "extends")) #f) (%p-identifier! p) ())))
        (let ((heritage (if (%p-eat-name! p "extends") (%p-lhs p) ())))
          (%p-expect! p "{")
          (let ((member
                  (fn (_)
                    (let ((static (if (%p-name? p "static") (if (%t-punct? (%p-at p 1) "(") #f (do (%p-advance! p) #t)) #f)))
                      (let ((t (%p-peek p)) (t1 (%p-at p 1)))
                        (match
                          ((%t-punct? t "*")
                            (do (%p-advance! p)
                                (let ((key (%p-property-name p)))
                                  (list (lit method) static key (first (rest (%p-generator-method p)))))))
                          ((if (if (%t-name? t "get") #t (%t-name? t "set")) (not (%t-punct? t1 "(")) #f)
                            (do (%p-advance! p)
                                (let ((key (%p-property-name p)))
                                  (list (if (%t-name? t "get") (lit get) (lit set)) static key (first (rest (%p-method p ())))))))
                          (#t
                            (let ((key (%p-property-name p)))
                              (list (if (if static #f (if (eq? (first key) (lit key)) (if (str? (first (rest key))) (str=? (first (rest key)) "constructor") #f) #f))
                                      (lit constructor) (lit method))
                                    static key (first (rest (%p-method p ()))))))))))))
            (let ((go (fn (self acc)
                        (match
                          ((%p-eat-punct! p "}") (List reverse acc))
                          ((%p-eat-punct! p ";") (self acc))
                          (#t (self (pair (member) acc)))))))
              (let ((members (go ())))
                (Vector set! 3 saved p)
                (when (int< 1 (List length (List filter (fn (_ m) (eq? (first m) (lit constructor))) members)))
                  (%p-fail p "A class may only have one constructor"))
                (list name heritage members)))))))))

; --- statements --------------------------------------------------------------

; Statements up to a } (taken) or the end
(set! %p-block-body
  (fn (_ p)
    (let ((go (fn (self acc)
                (if (if (%p-punct? p "}") #t (eq? (%t-tag (%p-peek p)) (lit eof)))
                  (do (%p-expect! p "}") (List reverse acc))
                  (self (pair (%p-statement p) acc))))))
      (go ()))))

; var, let or const declarations, without the ;
(def %p-declarations
  (fn (_ p kind in)
    (let ((go (fn (self acc)
                (let ((target (%p-binding-target p)))
                  (let ((init (if (%p-eat-punct! p "=") (%p-assignment p in) ())))
                    ; a pattern is given a value where it is declared, a for-in head's apart
                    (when (if (null? init) (if in (not (eq? (first target) (lit id))) #f) #f)
                      (%p-fail p "Missing initializer in destructuring declaration"))
                    (let ((acc (pair (list target init) acc)))
                      (if (%p-eat-punct! p ",") (self acc) (List reverse acc))))))))
      (list (lit var) kind (go ())))))

(def %p-let-ahead?
  (fn (_ p)
    (if (%p-name? p "let")
      (let ((n (%p-at p 1))) (if (eq? (%t-tag n) (lit name)) #t (if (%t-punct? n "[") #t (%t-punct? n "{"))))
      #f)))

(def %p-in-loop? (fn (_ p) (List includes? (lit loop) (List take-while (fn (_ f) (not (eq? f (lit function)))) (%p-flags p)))))
(def %p-in-breakable? (fn (_ p) (List any? (fn (_ f) (if (eq? f (lit loop)) #t (eq? f (lit switch)))) (List take-while (fn (_ f) (not (eq? f (lit function)))) (%p-flags p)))))
(def %p-in-function? (fn (_ p) (List includes? (lit function) (%p-flags p))))

; The label after break or continue, nil when none
(def %p-jump-label
  (fn (_ p)
    (let ((t (%p-peek p)))
      (if (if (eq? (%t-tag t) (lit name)) (not (%t-nl? t)) #f)
        (let ((l (%p-identifier! p)))
          (unless (List any? (fn (_ f) (if (pair? f) (str=? (first (rest f)) l) #f)) (%p-flags p))
            (%p-fail p (Str8 append "Undefined label '" l "'")))
          l)
        ()))))

(def %p-for
  (fn (_ p)
    (%p-expect! p "(")
    (let ((head
            (match
              ((%p-punct? p ";") ())
              ((if (%p-name? p "var") #t (if (%p-let-ahead? p) #t (%p-name? p "const")))
                (let ((kind (%t-text (%p-advance! p))))
                  (%p-declarations p kind #f)))
              (#t (list (lit expr) (%p-expression p #f))))))
      (let ((loop-body (fn (_) (%p-with-flag p (lit loop) (fn (_) (%p-statement p))))))
        (match
          ((if (pair? head) (if (%p-name? p "in") #t (%p-name? p "of")) #f)
            (let ((of (%p-name? p "of")))
              (%p-advance! p)
              (let ((kind (if (eq? (first head) (lit var)) (first (rest head)) ()))
                    (target (if (eq? (first head) (lit var))
                              (first (first (first (rest (rest head)))))
                              ; an array or object literal there is the pattern it covers
                              (if (if (eq? (first (first (rest head))) (lit array)) #t (eq? (first (first (rest head))) (lit object)))
                                (%p-to-pattern p (first (rest head)))
                                (first (rest head))))))
                (unless (if (eq? (first head) (lit var)) #t
                          (if (%p-target? target) #t (if (eq? (first target) (lit array-pattern)) #t (eq? (first target) (lit object-pattern)))))
                  (%p-fail p "Invalid left-hand side in for-loop"))
                (let ((e (if of (%p-assignment p #t) (%p-expression p #t))))
                  (%p-expect! p ")")
                  (list (if of (lit for-of) (lit for-in)) kind target e (loop-body))))))
          (#t
            (do (%p-expect! p ";")
            (let ((test (if (%p-punct? p ";") () (%p-expression p #t))))
              (%p-expect! p ";")
              (let ((step (if (%p-punct? p ")") () (%p-expression p #t))))
                (%p-expect! p ")")
                (list (lit for) head test step (loop-body)))))))))))

(def %p-switch
  (fn (_ p)
    (%p-expect! p "(")
    (let ((d (%p-expression p #t)))
      (%p-expect! p ")")
      (%p-expect! p "{")
      (let ((case-body
              (fn (self acc)
                (if (if (%p-punct? p "}") #t (if (%p-name? p "case") #t (%p-name? p "default")))
                  (List reverse acc)
                  (self (pair (%p-statement p) acc)))))
           ) (let ((go (fn (self acc defaulted)
                  (match
                    ((%p-eat-punct! p "}") (List reverse acc))
                    ((%p-eat-name! p "case")
                      (let ((test (%p-expression p #t)))
                        (%p-expect! p ":")
                        (self (pair (list test (%p-with-flag p (lit switch) (fn (_) (case-body ())))) acc) defaulted)))
                    ((%p-eat-name! p "default")
                      (do (when defaulted (%p-fail p "More than one default clause in switch statement"))
                          (%p-expect! p ":")
                          (self (pair (list (lit default) (%p-with-flag p (lit switch) (fn (_) (case-body ())))) acc) #t)))
                    (#t (%p-unexpected p))))))
        (list (lit switch) d (go () #f)))))))

; (try BLOCK PARAMETER HANDLER FINALIZER) (13.15): PARAMETER nil when there is
; no catch, HANDLER and FINALIZER statement lists, nil when empty as well
(def %p-try
  (fn (_ p)
    (%p-expect! p "{")
    (let ((block (%p-block-body p)))
      (let ((handler
              (if (%p-eat-name! p "catch")
                (do (%p-expect! p "(")
                    (let ((param (%p-binding-target p)))
                      (%p-expect! p ")")
                      (%p-expect! p "{")
                      (pair param (%p-block-body p))))
                ())))
        (when (if (null? handler) (not (%p-name? p "finally")) #f) (%p-fail p "Missing catch or finally after try"))
        (let ((finalizer (if (%p-eat-name! p "finally") (do (%p-expect! p "{") (%p-block-body p)) ())))
          (list (lit try) block
            (if (null? handler) () (first handler))
            (if (null? handler) () (rest handler))
            finalizer))))))

(set! %p-statement
  (fn (_ p)
    (let ((t (%p-peek p)))
      (let ((text (%t-text t)))
        (match
          ((%t-punct? t "{") (do (%p-advance! p) (list (lit block) (%p-block-body p))))
          ((%t-punct? t ";") (do (%p-advance! p) (list (lit empty))))
          ((not (eq? (%t-tag t) (lit name)))
            (let ((e (%p-expression p #t))) (%p-semicolon! p) (list (lit expr) e)))
          ((if (str=? text "var") #t (if (%p-let-ahead? p) #t (str=? text "const")))
            (do (%p-advance! p)
                (let ((d (%p-declarations p text #t)))
                  (when (str=? text "const")
                    (when (List any? (fn (_ d) (null? (first (rest d)))) (first (rest (rest d))))
                      (%p-fail p "Missing initializer in const declaration")))
                  (%p-semicolon! p)
                  d)))
          ((str=? text "function")
            (do (%p-advance! p)
                (let ((gen (%p-eat-punct! p "*")))
                  (let ((name (%p-identifier! p)))
                    (list (lit fundecl) (%p-function-rest p name #f gen))))))
          ((str=? text "if")
            (do (%p-advance! p)
                (%p-expect! p "(")
                (let ((c (%p-expression p #t)))
                  (%p-expect! p ")")
                  (let ((then (%p-statement p)))
                    (list (lit if) c then (if (%p-eat-name! p "else") (%p-statement p) ()))))))
          ((str=? text "while")
            (do (%p-advance! p)
                (%p-expect! p "(")
                (let ((c (%p-expression p #t)))
                  (%p-expect! p ")")
                  (list (lit while) c (%p-with-flag p (lit loop) (fn (_) (%p-statement p)))))))
          ((str=? text "do")
            (do (%p-advance! p)
                (let ((body (%p-with-flag p (lit loop) (fn (_) (%p-statement p)))))
                  (%p-expect-name! p "while")
                  (%p-expect! p "(")
                  (let ((c (%p-expression p #t)))
                    (%p-expect! p ")")
                    ; 11.9.1: a ; is inserted after a do-while's ) whatever follows
                    (%p-eat-punct! p ";")
                    (list (lit do) body c)))))
          ((str=? text "for") (do (%p-advance! p) (%p-for p)))
          ((str=? text "return")
            (do (unless (%p-in-function? p) (%p-fail p "Illegal return statement"))
                (%p-advance! p)
                (let ((n (%p-peek p)))
                  (let ((e (if (if (%t-punct? n ";") #t (if (%t-punct? n "}") #t (if (eq? (%t-tag n) (lit eof)) #t (%t-nl? n)))) ()
                             (%p-expression p #t))))
                    (%p-semicolon! p)
                    (list (lit return) e)))))
          ((if (str=? text "break") #t (str=? text "continue"))
            (do (%p-advance! p)
                (let ((label (%p-jump-label p)))
                  (when (null? label)
                    (unless (if (str=? text "break") (%p-in-breakable? p) (%p-in-loop? p))
                      (%p-fail p (if (str=? text "break") "Illegal break statement" "Illegal continue statement: no surrounding iteration statement"))))
                  (%p-semicolon! p)
                  (list (if (str=? text "break") (lit break) (lit continue)) label))))
          ((str=? text "throw")
            (do (%p-advance! p)
                (when (%t-nl? (%p-peek p)) (%p-fail p "Illegal newline after throw"))
                (let ((e (%p-expression p #t))) (%p-semicolon! p) (list (lit throw) e))))
          ((str=? text "try") (do (%p-advance! p) (%p-try p)))
          ((str=? text "switch") (do (%p-advance! p) (%p-switch p)))
          ((str=? text "debugger") (do (%p-advance! p) (%p-semicolon! p) (list (lit debugger))))
          ((str=? text "class")
            (do (%p-advance! p)
                (let ((k (%p-class p)))
                  (when (null? (first k)) (%p-unexpected p))
                  (pair (lit classdecl) k))))
          ((str=? text "with") (%p-fail p (if (%p-strict? p) "Strict mode code may not include a with statement" "with statements are not implemented yet")))
          ; label: statement
          ((if (%t-punct? (%p-at p 1) ":") (%p-identifier-next? p) #f)
            (let ((l (%p-identifier! p)))
              (%p-advance! p)
              (list (lit labeled) l (%p-with-flag p (list (lit label) l) (fn (_) (%p-statement p))))))
          (#t (let ((e (%p-expression p #t))) (%p-semicolon! p) (list (lit expr) e))))))))

; --- entry points ------------------------------------------------------------

; (javascript-parse SRC STRICT?) -- a Script's statements, and whether its
; directive prologue made it strict: (STRICT? . STATEMENTS)
(def javascript-parse
  (fn (_ src strict)
    (let ((p (%p-make (javascript-lex src) src strict)))
      (when (%p-use-strict? p) (Vector set! 3 #t p))
      (let ((go (fn (self acc)
                  (if (eq? (%t-tag (%p-peek p)) (lit eof)) (List reverse acc)
                    (self (pair (%p-statement p) acc))))))
        (let ((body (go ())))
          (pair (%p-strict? p) body))))))

; (javascript-parse-input STRICT?) -- a Script's statements as
; javascript-parse answers them, the Script the source the reader's input is
; on, to its end or its closing fence.  The tokens are taken off the input
; as the parse reaches them; no text of the source is held.
(def javascript-parse-input
  (fn (_ strict)
    (javascript-with-input
      (fn (_)
        (let ((p (%p-make-input strict)))
          (when (%p-use-strict? p) (Vector set! 3 #t p))
          (let ((go (fn (self acc)
                      (if (eq? (%t-tag (%p-peek p)) (lit eof)) (List reverse acc)
                        (self (pair (%p-statement p) acc))))))
            (let ((body (go ())))
              (pair (%p-strict? p) body))))))))

; (javascript-parse-expression SRC STRICT?) -- one Expression, all of SRC
; SRC, an expression and nothing more, parsed with the context FLAGS
(def %p-parse-inner
  (fn (_ src strict flags)
    (let ((p (%p-make (javascript-lex src) src strict)))
      (Vector set! 4 flags p)
      (let ((e (%p-expression p #t)))
        (unless (eq? (%t-tag (%p-peek p)) (lit eof)) (%p-unexpected p))
        e))))

(set! javascript-parse-expression
  (fn (_ src strict) (%p-parse-inner src strict ())))

(provide javascript/parse javascript-parse javascript-parse-input javascript-parse-expression javascript-cook)
