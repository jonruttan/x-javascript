; # x-javascript -- JavaScript on x-lang
;
; ## lib/javascript/lex.x -- source text to tokens
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; ECMA-262 6th edition, clause 11, read by the platform's Lexer.  Every byte
; of the text belongs to one token, blanks and comments included, so a
; token's offset is the sum of the lengths before it.  The parser needs the
; offsets for the one place the lexical grammar depends on the syntactic
; one: a `/` where an expression starts begins a regular expression
; (InputElementRegExp, 11.0), and the text from there is read again by
; the regular-expression rule.
;
; A token is #(TAG TEXT OFFSET NEWLINE-BEFORE): NEWLINE-BEFORE is #t when a
; line terminator, or a comment holding one, comes between it and the
; token before.  Automatic semicolon insertion (11.9) asks only that.
;
; Reserved words are names here: `if` is a property name after a dot
; (11.6.2), so the parser decides which names are keywords.

(module javascript/lex)
(import x/type/list)
(import x/type/str)
(import x/type/vector)
(import x/reader/lexer)
(import x/core/doors int+ int< int= str-byte-len)
(import javascript/bytes javascript-byte-at)

; IdentifierStart and IdentifierPart in ASCII; a byte past 127 starts or
; continues a name too, as the UTF-8 of a non-ASCII letter does.
(def %js-name-first (list (pair 97 122) (pair 65 90) 36 95 (pair 128 255)))
(def %js-name-rest (list (pair 97 122) (pair 65 90) (pair 48 57) 36 95 (pair 128 255)))

; WhiteSpace (11.2) and LineTerminator (11.3) in ASCII, as byte codes: tab,
; vertical tab, form feed and space; line feed and carriage return.
(def %js-blank (list 9 11 12 32))
(def %js-line-end (list 10 13))

; The punctuators of 11.7, ES2015's: no ** (ES2016), no ?. or ?? (ES2020).
(def %js-punctuators
  (list "{" "}" "(" ")" "[" "]" "." "..." ";" "," "<" ">" "<=" ">=" "==" "!=" "===" "!=="
        "+" "-" "*" "%" "++" "--" "<<" ">>" ">>>" "&" "|" "^" "!" "~" "&&" "||" "?" ":"
        "=" "+=" "-=" "*=" "%=" "<<=" ">>=" ">>>=" "&=" "|=" "^=" "=>" "/" "/="))

; A template's contexts (11.8.6): its text, where a backslash takes the next
; byte and ${ opens a substitution; a substitution, which a } closes and
; whose braces, strings and templates nest.
(def %js-template-contexts
  (list (list (lit tq) 96 92 (list (pair "${" (lit te))))
        (list (lit te) 125 () (list (pair "{" (lit te)) (pair "`" (lit tq)) (pair "\"" (lit dq)) (pair "'" (lit sq))))
        (list (lit dq) 34 92 ())
        (list (lit sq) 39 92 ())))

(def %js-lexer
  (Lexer make
    (list
      (Lexer run (lit ws) %js-blank %js-blank)
      (Lexer run (lit nl) %js-line-end %js-line-end)
      (Lexer until (lit lc) "//" "\n" (lit to-end))
      (Lexer until (lit bc) "/*" "*/")
      (Lexer nested (lit template) "`" (lit tq) %js-template-contexts)
      (Lexer quoted (lit string) 34 34 92)
      (Lexer quoted (lit string) 39 39 92)
      (Lexer number (lit number) ())
      (Lexer pattern (lit number) (list (list "." 1 1) (list "0123456789" 1 ())))
      (Lexer pattern (lit number) (list (list "0" 1 1) (list "xX" 1 1) (list "0123456789abcdefABCDEF" 1 ())))
      (Lexer pattern (lit number) (list (list "0" 1 1) (list "oO" 1 1) (list "01234567" 1 ())))
      (Lexer pattern (lit number) (list (list "0" 1 1) (list "bB" 1 1) (list "01" 1 ())))
      (Lexer run (lit name) %js-name-first %js-name-rest)
      (Lexer table (lit punct) %js-punctuators)
      (Lexer any (lit bad)))))

; A regular expression literal (11.8.5): / then a body, where a backslash
; takes the next byte and a class [...] may hold a /, then / and the flags.
(def %js-regex-lexer
  (Lexer make
    (list
      (Lexer nested (lit regex) "/" (lit re)
        (list (list (lit re) 47 92 (list (pair "[" (lit rc))))
              (list (lit rc) 93 92 ())))
      (Lexer run (lit flags) %js-name-rest %js-name-rest))))

; Does TEXT hold a line terminator?
(def %js-has-newline?
  (fn (_ text)
    (let ((n (str-byte-len text)))
      (let ((go (fn (self i)
                  (if (int< i n)
                    (let ((b (javascript-byte-at text i)))
                      (if (int= b 10) #t (if (int= b 13) #t (self (int+ i 1)))))
                    #f))))
        (go 0)))))

; The Lexer's tokens, each (TAG TEXT) or (TAG TEXT LABEL), as the parser's
; records, the blanks and comments folded into the next token's flag.
(def %js-records
  (fn (self toks offset nl acc)
    (if (null? toks) (List reverse acc)
      (let ((tag (first (first toks))) (text (first (rest (first toks)))))
        (let ((next (int+ offset (str-byte-len text))))
          (match
            ((eq? tag (lit ws)) (self (rest toks) next nl acc))
            ((eq? tag (lit lc)) (self (rest toks) next nl acc))
            ((eq? tag (lit nl)) (self (rest toks) next #t acc))
            ((eq? tag (lit bc)) (self (rest toks) next (if nl #t (%js-has-newline? text)) acc))
            (#t (self (rest toks) next #f (pair (Vector of tag text offset nl) acc)))))))))

; (javascript-lex SRC) -- SRC's tokens, a vector of records, the last an
; (eof "" LENGTH NL) record.
(def javascript-lex
  (fn (_ src)
    (javascript-lex-from src 0)))

; (javascript-lex-from SRC START) -- the tokens of SRC from byte START.
(def javascript-lex-from
  (fn (_ src start)
    (let ((n (str-byte-len src)))
      (let ((toks (if (int< start n) (%js-lexer read-span src start (- n start)) ())))
        (let ((recs (%js-records toks start #f ())))
          (Vector from-list (List append recs (list (Vector of (lit eof) "" n #t)))))))))

; The byte of SRC that ends the line holding byte START: a line feed or
; carriage return, or the length
(def %js-line-end-at
  (fn (_ src start)
    (let ((n (str-byte-len src)))
      (let ((go (fn (self i)
                  (if (int< i n)
                    (let ((b (javascript-byte-at src i))) (if (int= b 10) i (if (int= b 13) i (self (int+ i 1)))))
                    n))))
        (go start)))))

; The records of vector OLD from index K on, a list
(def %js-records-from
  (fn (_ old k)
    (let ((go (fn (self i acc) (if (int< i k) acc (self (- i 1) (pair (Vector ref i old) acc))))))
      (go (- (Vector length old) 1) ()))))

; RECS, new records to a bound of the source, followed by the records of
; vector OLD from index J on once one of RECS starts where an old one does
; with the same token: nil when none does.  The last of RECS may be cut by
; the bound, so it stands only when END? (the bound is the end).
(def %js-rejoin
  (fn (self recs old j end? acc)
    (if (null? recs) ()
      (if (if (null? (rest recs)) (not end?) #f) ()
        (let ((r (first recs)) (n (Vector length old)))
          (let ((k (let ((skip (fn (me k) (if (if (int< k n) (int< (Vector ref 2 (Vector ref k old)) (Vector ref 2 r)) #f) (me (int+ k 1)) k))))
                     (skip j))))
            (let ((o (if (int< k n) (Vector ref k old) ())))
              (if (if (null? o) #f
                    (if (int= (Vector ref 2 o) (Vector ref 2 r))
                      (if (eq? (Vector ref 0 o) (Vector ref 0 r))
                        (if (Str8 =? (Vector ref 1 o) (Vector ref 1 r)) (eq? (Vector ref 3 o) (Vector ref 3 r)) #f)
                        #f)
                      #f))
                (List append (List reverse acc) (%js-records-from old k))
                (self (rest recs) old k end? (pair r acc))))))))))

; (javascript-lex-again SRC START OLD J) -- the tokens of SRC from byte
; START, as javascript-lex-from gives them, where OLD, the tokens of an
; earlier lexing, are taken from index J on once the two agree: the source
; is read again a line at a time until they do
(def javascript-lex-again
  (fn (_ src start old j)
    (let ((n (str-byte-len src)))
      (let ((go (fn (self bound)
                  (let ((end? (int= bound n)))
                    (let ((recs (%js-records (if (int< start bound) (%js-lexer read-span src start (- bound start)) ()) start #f ())))
                      (let ((joined (%js-rejoin recs old j end? ())))
                        (match
                          ((not (null? joined)) (Vector from-list joined))
                          (end? (Vector from-list (List append recs (list (Vector of (lit eof) "" n #t)))))
                          (#t (self (%js-line-end-at src (int+ bound 1)))))))))))
        (go (%js-line-end-at src start))))))

; (javascript-regex-at SRC START) -- the regular expression literal at byte
; START of SRC, as (BODY FLAGS LENGTH): BODY its text between the slashes,
; FLAGS the letters after; nil when no literal starts there.  A literal
; holds no line terminator, so only its line is read.
(def javascript-regex-at
  (fn (_ src start)
    (let ((toks (%js-regex-lexer read-span src start (- (%js-line-end-at src start) start))))
      (if (if (null? toks) #t (not (eq? (first (first toks)) (lit regex)))) ()
        (let ((raw (first (rest (first toks))))
              (flags (if (if (null? (rest toks)) #f (eq? (first (first (rest toks))) (lit flags)))
                       (first (rest (first (rest toks))))
                       "")))
          (list (Str8 sub 1 (- (str-byte-len raw) 2) raw) flags
                (int+ (str-byte-len raw) (str-byte-len flags))))))))

(provide javascript/lex javascript-lex javascript-lex-from javascript-lex-again javascript-regex-at)
