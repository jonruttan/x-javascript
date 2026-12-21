; # x-javascript -- JavaScript on x-lang
;
; ## lib/javascript/pattern.x -- regular expression patterns
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; ECMA-262 6th edition: the Pattern grammar (21.2.1) with the web
; extensions of Annex B.1.4 when the u flag is off, and the matcher
; semantics (21.2.2).  A pattern is read into a tree, and the tree made
; into matchers once, when the pattern is compiled.
;
; ## THE TREE
;
;     (chr C)                 the character C, canonicalized under i
;     (any)                   any character but a line terminator
;     (cls NEG RANGES)        a class: RANGES a list of (LO . HI)
;     (seq NODES)             (alt NODES)
;     (grp N NODE)            capture group N around NODE
;     (bref N)                a backreference to group N
;     (bol) (eol)             ^ and $
;     (wb NEG)                \b, or \B when NEG
;     (look NEG NODE)         (?= NODE), or (?! NODE) when NEG
;     (rep MIN MAX GREEDY NODE G1 G2)
;                             NODE repeated; MAX -1 is no bound; groups G1
;                             to G2 are inside NODE, reset each time round
;
; ## THE MATCHERS
;
; A matcher is (m CTX I CAPS K), continuation passing as 21.2.2 is written:
; it matches at unit I of the subject and calls K with the index after it
; and the captures, answering K's answer, or #f.  CTX is #(S N UNICODE?), the
; subject, its length in units and whether a character is a code point.
; CAPS is a vector of 2(G+1) unit indices, a group's start and end, -1
; where it has none; a matcher that sets a group copies the vector, so a
; failed branch leaves no capture behind.  A repeat of one character counts
; its run in a loop and backs off from the end.
;
; Case folding under i is ASCII's, as String.prototype.toUpperCase is here.

(module javascript/pattern)
(import x/type/list)
(import x/type/str)
(import x/type/vector)
(import x/core/doors int+ int- int< int= int& int* int/ int<<)
(import javascript/bytes javascript-byte-at)
(import javascript/object javascript-throw-syntax)
(import javascript/string javascript-string-units javascript-string-length javascript-string-unit javascript-string->utf8)

; The code of a one-character x string
(def %ch (fn (_ s) (javascript-byte-at s 0)))

; The largest code point, and the bound a {n,m} count is held to (V8's
; RegExpTree::kInfinity, kMaxInt)
(def %pt-max-cp 1114111)
(def %pt-max-count 2147483647)

; --- characters ------------------------------------------------------------------------

(def %pt-high? (fn (_ u) (if (int< 55295 u) (int< u 56320) #f)))
(def %pt-low? (fn (_ u) (if (int< 56319 u) (int< u 57344) #f)))
(def %pt-pair (fn (_ hi lo) (int+ 65536 (int+ (int<< (int- hi 55296) 10) (int- lo 56320)))))

; LineTerminator (11.3)
(def %pt-line-terminator?
  (fn (_ c) (match ((int= c 10) #t) ((int= c 13) #t) ((int= c 8232) #t) ((int= c 8233) #t) (#t #f))))

(def %pt-lower? (fn (_ c) (if (int< 96 c) (int< c 123) #f)))
(def %pt-upper? (fn (_ c) (if (int< 64 c) (int< c 91) #f)))

; Canonicalize (21.2.2.8.2)
(def %pt-canon (fn (_ c) (if (%pt-lower? c) (int- c 32) c)))

; The letter's other case, or C
(def %pt-other-case
  (fn (_ c) (match ((%pt-lower? c) (int- c 32)) ((%pt-upper? c) (int+ c 32)) (#t c))))

; IsWordChar (21.2.2.6.2)
(def %pt-word?
  (fn (_ c)
    (match ((%pt-lower? c) #t) ((%pt-upper? c) #t) ((int= c 95) #t) (#t (if (int< 47 c) (int< c 58) #f)))))

; --- the class escapes (21.2.2.12) ------------------------------------------------------

(def %pt-digits (list (pair 48 57)))
(def %pt-words (list (pair 48 57) (pair 65 90) (pair 95 95) (pair 97 122)))
; WhiteSpace (11.2) and LineTerminator (11.3), the Zs code points those of
; Unicode 8.0, which ES2015 names
(def %pt-spaces
  (list (pair 9 13) (pair 32 32) (pair 160 160) (pair 5760 5760) (pair 8192 8202) (pair 8232 8233)
        (pair 8239 8239) (pair 8287 8287) (pair 12288 12288) (pair 65279 65279)))

; The code points outside sorted, disjoint RANGES
(def %pt-complement
  (fn (_ ranges)
    (let ((go (fn (self rs from acc)
                (if (null? rs)
                  (List reverse (if (int< %pt-max-cp from) acc (pair (pair from %pt-max-cp) acc)))
                  (let ((r (first rs)))
                    (self (rest rs) (int+ (rest r) 1)
                      (if (int< from (first r)) (pair (pair from (int- (first r) 1)) acc) acc)))))))
      (go ranges 0 ()))))

; The ranges of class escape C, nil when C names none
(def %pt-class-escape
  (fn (_ c)
    (match
      ((int= c (%ch "d")) %pt-digits)
      ((int= c (%ch "D")) (%pt-complement %pt-digits))
      ((int= c (%ch "s")) %pt-spaces)
      ((int= c (%ch "S")) (%pt-complement %pt-spaces))
      ((int= c (%ch "w")) %pt-words)
      ((int= c (%ch "W")) (%pt-complement %pt-words))
      (#t ()))))

; --- the reader ------------------------------------------------------------------------
;
; ST is #(CHARS POS COUNT TOTAL UNICODE? IGNORE? PREFIX): the pattern's
; characters, a vector; where the reader is; the groups opened so far; the
; groups in the whole pattern; the flags; and the start of an error's text.

(def %pt-chars (fn (_ st) (Vector ref 0 st)))
(def %pt-pos (fn (_ st) (Vector ref 1 st)))
(def %pt-pos-set! (fn (_ st p) (Vector set! 1 p st)))
(def %pt-count (fn (_ st) (Vector ref 2 st)))
(def %pt-total (fn (_ st) (Vector ref 3 st)))
(def %pt-unicode? (fn (_ st) (Vector ref 4 st)))
(def %pt-ignore? (fn (_ st) (Vector ref 5 st)))

(def %pt-fail (fn (_ st message) (javascript-throw-syntax (Str8 append (Vector ref 6 st) message))))

; The character K places on, -1 past the end
(def %pt-peek-at
  (fn (_ st k)
    (let ((p (int+ (%pt-pos st) k)) (cs (%pt-chars st)))
      (if (int< p (Vector length cs)) (Vector ref p cs) -1))))
(def %pt-peek (fn (_ st) (%pt-peek-at st 0)))
(def %pt-end? (fn (_ st) (int= (%pt-peek st) -1)))
(def %pt-skip! (fn (_ st n) (%pt-pos-set! st (int+ (%pt-pos st) n))))
(def %pt-next! (fn (_ st) (let ((c (%pt-peek st))) (%pt-skip! st 1) c)))
(def %pt-is? (fn (_ st s) (int= (%pt-peek st) (%ch s))))
(def %pt-is-at? (fn (_ st k s) (int= (%pt-peek-at st k) (%ch s))))

(def %pt-digit? (fn (_ c) (if (int< 47 c) (int< c 58) #f)))
(def %pt-octal? (fn (_ c) (if (int< 47 c) (int< c 56) #f)))
(def %pt-hex
  (fn (_ c)
    (match
      ((%pt-digit? c) (int- c 48))
      ((if (int< 96 c) (int< c 103) #f) (int- c 87))
      ((if (int< 64 c) (int< c 71) #f) (int- c 55))
      (#t -1))))

; The characters of String SOURCE: its units, or under u its code points
(def %pt-read-chars
  (fn (_ source unicode)
    (let ((us (javascript-string-units source)))
      (if (not unicode) (Vector from-list us)
        (let ((go (fn (self us acc)
                    (match
                      ((null? us) (Vector from-list (List reverse acc)))
                      ((if (%pt-high? (first us)) (if (pair? (rest us)) (%pt-low? (first (rest us))) #f) #f)
                       (self (rest (rest us)) (pair (%pt-pair (first us) (first (rest us))) acc)))
                      (#t (self (rest us) (pair (first us) acc)))))))
          (go us ()))))))

; The capturing groups in CHARS: each ( not escaped, not in a class and not
; followed by ?
(def %pt-count-groups
  (fn (_ cs)
    (let ((n (Vector length cs)))
      (let ((go (fn (self i class? acc)
                  (if (int< i n)
                    (let ((c (Vector ref i cs)))
                      (match
                        ((int= c 92) (self (int+ i 2) class? acc))
                        (class? (self (int+ i 1) (not (int= c 93)) acc))
                        ((int= c 91) (self (int+ i 1) #t acc))
                        ((if (int= c 40) (not (if (int< (int+ i 1) n) (int= (Vector ref (int+ i 1) cs) 63) #f)) #f)
                         (self (int+ i 1) #f (int+ acc 1)))
                        (#t (self (int+ i 1) #f acc))))
                    acc))))
        (go 0 #f 0)))))

; The digits at the reader as a number, capped at the count bound
(def %pt-decimal!
  (fn (_ st)
    (let ((go (fn (self n)
                (if (%pt-digit? (%pt-peek st))
                  (let ((d (int- (%pt-next! st) 48)))
                    (self (if (int< (int/ (int- %pt-max-count d) 10) n) %pt-max-count (int+ (int* n 10) d))))
                  n))))
      (go 0))))

; Up to COUNT hex digits as a number, or -1 when fewer than COUNT are there
(def %pt-hex-digits!
  (fn (_ st count)
    (let ((go (fn (self i n)
                (if (int= i count) (do (%pt-skip! st count) n)
                  (let ((h (%pt-hex (%pt-peek-at st i))))
                    (if (int< h 0) -1 (self (int+ i 1) (int+ (int* n 16) h))))))))
      (go 0 0))))

; A legacy octal escape (B.1.2): up to three octal digits, at most 0377
(def %pt-octal!
  (fn (_ st)
    (let ((a (int- (%pt-next! st) 48)))
      (if (not (%pt-octal? (%pt-peek st))) a
        (let ((b (int+ (int* a 8) (int- (%pt-next! st) 48))))
          (if (if (int< a 4) (%pt-octal? (%pt-peek st)) #f)
            (int+ (int* b 8) (int- (%pt-next! st) 48))
            b))))))

; SyntaxCharacter (21.2.1) and /, the identity escapes under u
(def %pt-syntax-char?
  (fn (_ c) (List any? (fn (_ s) (int= c (%ch s))) (list "^" "$" "\\" "." "*" "+" "?" "(" ")" "[" "]" "{" "}" "|" "/"))))

; \u after the backslash and the u: the code unit or, under u, a surrogate
; pair or \u{...} as one code point; -1 when it is none
(def %pt-unicode-escape!
  (fn (_ st)
    (if (if (%pt-unicode? st) (%pt-is? st "{") #f)
      (let ((save (%pt-pos st)))
        (%pt-skip! st 1)
        (if (int< (%pt-hex (%pt-peek st)) 0) (do (%pt-pos-set! st save) -1)
          (let ((go (fn (self n)
                      (let ((h (%pt-hex (%pt-peek st))))
                        (if (int< h 0) n
                          (do (%pt-skip! st 1) (self (if (int< %pt-max-cp n) n (int+ (int* n 16) h)))))))))
            (let ((n (go 0)))
              (if (if (%pt-is? st "}") (not (int< %pt-max-cp n)) #f) (do (%pt-skip! st 1) n)
                (do (%pt-pos-set! st save) -1))))))
      (let ((u (%pt-hex-digits! st 4)))
        (if (if (%pt-unicode? st) (%pt-high? u) #f)
          (if (if (%pt-is? st "\\") (%pt-is-at? st 1 "u") #f)
            (let ((save (%pt-pos st)))
              (%pt-skip! st 2)
              (let ((lo (%pt-hex-digits! st 4)))
                (if (%pt-low? lo) (%pt-pair u lo) (do (%pt-pos-set! st save) u))))
            u)
          u)))))

; CharacterEscape (21.2.1, B.1.4) after the backslash, C read: its code
; point.  IN-CLASS? lets \c take a digit or _ (B.1.4 ClassControlLetter).
(def %pt-character-escape!
  (fn (_ st c in-class?)
    (match
      ((int= c (%ch "f")) 12) ((int= c (%ch "n")) 10) ((int= c (%ch "r")) 13)
      ((int= c (%ch "t")) 9) ((int= c (%ch "v")) 11)
      ((int= c (%ch "c"))
       (let ((l (%pt-peek st)))
         (if (if (%pt-lower? l) #t (if (%pt-upper? l) #t
               (if in-class? (if (not (%pt-unicode? st)) (if (%pt-digit? l) #t (int= l 95)) #f) #f)))
           (int& (%pt-next! st) 31)
           (if (%pt-unicode? st) (%pt-fail st "Invalid Unicode escape")
             ; \c stands for itself: the backslash, the c read again
             (do (%pt-skip! st -1) 92)))))
      ((int= c (%ch "x"))
       (let ((v (%pt-hex-digits! st 2)))
         (if (int< v 0) (if (%pt-unicode? st) (%pt-fail st "Invalid escape") c) v)))
      ((int= c (%ch "u"))
       (let ((v (%pt-unicode-escape! st)))
         (if (int< v 0) (if (%pt-unicode? st) (%pt-fail st "Invalid Unicode escape") c) v)))
      ((%pt-unicode? st)
       (if (if (%pt-syntax-char? c) #t (if in-class? (int= c 45) #f)) c (%pt-fail st "Invalid escape")))
      (#t c))))

(def %pt-chr (fn (_ st c) (list (lit chr) (if (%pt-ignore? st) (%pt-canon c) c))))

; --- the grammar ----------------------------------------------------------------------

(def %pt-disjunction ())

; ClassAtom (21.2.1): (char . C), or (set . RANGES) for a class escape
(def %pt-class-atom!
  (fn (_ st)
    (let ((c (%pt-next! st)))
      (if (not (int= c 92)) (pair (lit char) c)
        (let ((e (%pt-next! st)))
          (match
            ((int= e -1) (%pt-fail st "\\ at end of pattern"))
            ((int= e (%ch "b")) (pair (lit char) 8))
            ((not (null? (%pt-class-escape e))) (pair (lit set) (%pt-class-escape e)))
            ((%pt-digit? e)
             (match
               ((%pt-unicode? st)
                (if (if (int= e 48) (not (%pt-digit? (%pt-peek st))) #f) (pair (lit char) 0)
                  (%pt-fail st "Invalid class escape")))
               ((%pt-octal? e) (do (%pt-skip! st -1) (pair (lit char) (%pt-octal! st))))
               (#t (pair (lit char) e))))
            (#t (pair (lit char) (%pt-character-escape! st e #t)))))))))

(def %pt-atom-ranges
  (fn (_ a) (if (eq? (first a) (lit set)) (rest a) (list (pair (rest a) (rest a))))))

; CharacterClass (21.2.1, B.1.4) after the [
(def %pt-class!
  (fn (_ st)
    (let ((neg (if (%pt-is? st "^") (do (%pt-skip! st 1) #t) #f)))
      (let ((go (fn (self acc)
                  (match
                    ((%pt-end? st) (%pt-fail st "Unterminated character class"))
                    ((%pt-is? st "]") (do (%pt-skip! st 1) acc))
                    (#t
                     (let ((a (%pt-class-atom! st)))
                       (if (if (%pt-is? st "-") (not (if (%pt-is-at? st 1 "]") #t (int= (%pt-peek-at st 1) -1))) #f)
                         (do
                           (%pt-skip! st 1)
                           (let ((b (%pt-class-atom! st)))
                             (match
                               ((if (eq? (first a) (lit set)) #t (eq? (first b) (lit set)))
                                (if (%pt-unicode? st) (%pt-fail st "Invalid character class")
                                  (self (List append (%pt-atom-ranges b) (pair (pair 45 45) (List append (%pt-atom-ranges a) acc))))))
                               ((int< (rest b) (rest a)) (%pt-fail st "Range out of order in character class"))
                               (#t (self (pair (pair (rest a) (rest b)) acc))))))
                         (self (List append (%pt-atom-ranges a) acc)))))))))
        (list (lit cls) neg (go ()))))))

; The {n}, {n,} or {n,m} at the reader as (MIN . MAX), the reader past it;
; nil, the reader where it was, when there is none
(def %pt-braces!
  (fn (_ st)
    (let ((save (%pt-pos st)))
      (%pt-skip! st 1)
      (if (not (%pt-digit? (%pt-peek st))) (do (%pt-pos-set! st save) ())
        (let ((lo (%pt-decimal! st)))
          (match
            ((%pt-is? st "}") (do (%pt-skip! st 1) (pair lo lo)))
            ((%pt-is? st ",")
             (do (%pt-skip! st 1)
                 (if (%pt-is? st "}") (do (%pt-skip! st 1) (pair lo -1))
                   (if (not (%pt-digit? (%pt-peek st))) (do (%pt-pos-set! st save) ())
                     (let ((hi (%pt-decimal! st)))
                       (if (%pt-is? st "}") (do (%pt-skip! st 1) (pair lo hi))
                         (do (%pt-pos-set! st save) ())))))))
            (#t (do (%pt-pos-set! st save) ()))))))))

; Is a quantifier at the reader?
(def %pt-quantifier-next?
  (fn (_ st)
    (match
      ((if (%pt-is? st "*") #t (if (%pt-is? st "+") #t (%pt-is? st "?"))) #t)
      ((%pt-is? st "{")
       (let ((save (%pt-pos st)))
         (let ((b (%pt-braces! st))) (%pt-pos-set! st save) (not (null? b)))))
      (#t #f))))

; Quantifier (21.2.1) after an atom: the atom NODE repeated, groups G1 to the
; count inside it; NODE itself when no quantifier follows
(def %pt-quantified!
  (fn (_ st node g1)
    (let ((range (match
                   ((%pt-is? st "*") (do (%pt-skip! st 1) (pair 0 -1)))
                   ((%pt-is? st "+") (do (%pt-skip! st 1) (pair 1 -1)))
                   ((%pt-is? st "?") (do (%pt-skip! st 1) (pair 0 1)))
                   ((%pt-is? st "{")
                    (let ((b (%pt-braces! st)))
                      (if (if (null? b) (%pt-unicode? st) #f) (%pt-fail st "Incomplete quantifier") b)))
                   (#t ()))))
      (if (null? range) node
        (do
          (when (if (int< (rest range) 0) #f (int< (rest range) (first range)))
            (%pt-fail st "numbers out of order in {} quantifier"))
          (let ((greedy (if (%pt-is? st "?") (do (%pt-skip! st 1) #f) #t)))
            (list (lit rep) (first range) (rest range) greedy node g1 (%pt-count st))))))))

; A group's body and its )
(def %pt-group-body!
  (fn (_ st)
    (let ((x (%pt-disjunction st)))
      (if (%pt-is? st ")") (do (%pt-skip! st 1) x) (%pt-fail st "Unterminated group")))))

; AtomEscape (21.2.1, B.1.4) after the backslash
(def %pt-atom-escape!
  (fn (_ st)
    (let ((c (%pt-next! st)))
      (match
        ((int= c -1) (%pt-fail st "\\ at end of pattern"))
        ((not (null? (%pt-class-escape c))) (list (lit cls) #f (%pt-class-escape c)))
        ((if (%pt-digit? c) (not (int= c 48)) #f)
         (let ((save (%pt-pos st)))
           (%pt-skip! st -1)
           (let ((n (%pt-decimal! st)))
             (match
               ((not (int< (%pt-total st) n)) (list (lit bref) n))
               ((%pt-unicode? st) (%pt-fail st "Invalid escape"))
               ((%pt-octal? c) (do (%pt-pos-set! st (int- save 1)) (%pt-chr st (%pt-octal! st))))
               (#t (do (%pt-pos-set! st save) (%pt-chr st c)))))))
        ((int= c 48)
         (if (%pt-digit? (%pt-peek st))
           (if (%pt-unicode? st) (%pt-fail st "Invalid decimal escape")
             (do (%pt-skip! st -1) (%pt-chr st (%pt-octal! st))))
           (%pt-chr st 0)))
        (#t (%pt-chr st (%pt-character-escape! st c #f)))))))

; Atom (21.2.1, B.1.4)
(def %pt-atom!
  (fn (_ st)
    (let ((c (%pt-next! st)))
      (match
        ((int= c (%ch ".")) (list (lit any)))
        ((int= c (%ch "("))
         (if (%pt-is? st "?")
           (if (%pt-is-at? st 1 ":") (do (%pt-skip! st 2) (%pt-group-body! st)) (%pt-fail st "Invalid group"))
           (let ((n (int+ (%pt-count st) 1)))
             (Vector set! 2 n st)
             (list (lit grp) n (%pt-group-body! st)))))
        ((int= c (%ch "[")) (%pt-class! st))
        ((int= c 92) (%pt-atom-escape! st))
        ((if (%pt-unicode? st) (if (int= c (%ch "]")) #t (if (int= c (%ch "{")) #t (int= c (%ch "}")))) #f)
         (%pt-fail st "Lone quantifier brackets"))
        (#t (%pt-chr st c))))))

; Term (21.2.1, B.1.4)
(def %pt-term!
  (fn (_ st)
    (match
      ((%pt-is? st "^") (do (%pt-skip! st 1) (list (lit bol))))
      ((%pt-is? st "$") (do (%pt-skip! st 1) (list (lit eol))))
      ((if (%pt-is? st "\\") (%pt-is-at? st 1 "b") #f) (do (%pt-skip! st 2) (list (lit wb) #f)))
      ((if (%pt-is? st "\\") (%pt-is-at? st 1 "B") #f) (do (%pt-skip! st 2) (list (lit wb) #t)))
      ((if (%pt-is? st "(") (if (%pt-is-at? st 1 "?") (if (%pt-is-at? st 2 "=") #t (%pt-is-at? st 2 "!")) #f) #f)
       (let ((neg (%pt-is-at? st 2 "!")) (g1 (int+ (%pt-count st) 1)))
         (%pt-skip! st 3)
         (let ((node (list (lit look) neg (%pt-group-body! st))))
           (if (%pt-unicode? st)
             (if (%pt-quantifier-next? st) (%pt-fail st "Invalid quantifier") node)
             (%pt-quantified! st node g1)))))
      ((%pt-quantifier-next? st) (%pt-fail st "Nothing to repeat"))
      (#t
       (let ((g1 (int+ (%pt-count st) 1)))
         (%pt-quantified! st (%pt-atom! st) g1))))))

; Alternative (21.2.1): terms up to a |, a ) or the end
(def %pt-alternative!
  (fn (_ st)
    (let ((go (fn (self acc)
                (if (if (%pt-end? st) #t (if (%pt-is? st "|") #t (%pt-is? st ")")))
                  (List reverse acc)
                  (self (pair (%pt-term! st) acc))))))
      (let ((terms (go ())))
        (if (if (pair? terms) (null? (rest terms)) #f) (first terms) (list (lit seq) terms))))))

(set! %pt-disjunction
  (fn (_ st)
    (let ((go (fn (self acc)
                (if (%pt-is? st "|") (do (%pt-skip! st 1) (self (pair (%pt-alternative! st) acc)))
                  (List reverse acc)))))
      (let ((alts (go (list (%pt-alternative! st)))))
        (if (null? (rest alts)) (first alts) (list (lit alt) alts))))))

; --- the matchers ---------------------------------------------------------------------

(def %m-subject (fn (_ ctx) (Vector ref 0 ctx)))
(def %m-length (fn (_ ctx) (Vector ref 1 ctx)))
(def %m-unit (fn (_ ctx i) (javascript-string-unit (Vector ref 0 ctx) i)))

; The character at I as (C . NEXT), nil at the end
(def %m-read
  (fn (_ ctx i)
    (let ((n (%m-length ctx)))
      (if (int< i n)
        (let ((u (%m-unit ctx i)))
          (if (if (Vector ref 2 ctx) (if (%pt-high? u) (int< (int+ i 1) n) #f) #f)
            (let ((lo (%m-unit ctx (int+ i 1))))
              (if (%pt-low? lo) (pair (%pt-pair u lo) (int+ i 2)) (pair u (int+ i 1))))
            (pair u (int+ i 1))))
        ()))))

(def %m-in?
  (fn (_ ranges c) (List any? (fn (_ r) (if (int< c (first r)) #f (not (int< (rest r) c)))) ranges)))

; The test of a one-character NODE, under I? case-blind
(def %m-test
  (fn (_ node i?)
    (let ((kind (first node)))
      (match
        ((eq? kind (lit chr))
         (let ((c (first (rest node))))
           (if i? (fn (_ x) (int= (%pt-canon x) c)) (fn (_ x) (int= x c)))))
        ((eq? kind (lit any)) (fn (_ x) (not (%pt-line-terminator? x))))
        (#t
         (let ((neg (first (rest node))) (ranges (first (rest (rest node)))))
           (let ((in (if i? (fn (_ x) (if (%m-in? ranges x) #t (%m-in? ranges (%pt-other-case x))))
                       (fn (_ x) (%m-in? ranges x)))))
             (if neg (fn (_ x) (not (in x))) in))))))))

(def %m-single? (fn (_ node) (List includes? (first node) (list (lit chr) (lit any) (lit cls)))))

; CAPS with group G given START and END
(def %m-capture
  (fn (_ caps g start end)
    (let ((v (Vector map (fn (_ x) x) caps)))
      (Vector set! (int* 2 g) start v)
      (Vector set! (int+ (int* 2 g) 1) end v)
      v)))

; CAPS with groups G1 to G2 unset (21.2.2.5.1 RepeatMatcher, step 4)
(def %m-reset
  (fn (_ caps g1 g2)
    (if (int< g2 g1) caps
      (let ((v (Vector map (fn (_ x) x) caps)))
        (List for-each
          (fn (_ g) (Vector set! (int* 2 g) -1 v) (Vector set! (int+ (int* 2 g) 1) -1 v))
          (List range g1 (int+ g2 1)))
        v))))

(def %m-dec (fn (_ n) (if (int< n 0) n (int- n 1))))

; A repeat of the one-character TEST: the run counted, then backed off
(def %m-repeat-single
  (fn (_ test lo hi greedy)
    (fn (_ ctx i caps k)
      (if greedy
        ; the ends after each character, the furthest first
        (let ((run (fn (self j count ends)
                     (let ((r (if (if (int< hi 0) #t (int< count hi)) (%m-read ctx j) ())))
                       (if (if (null? r) #f (test (first r))) (self (rest r) (int+ count 1) (pair (rest r) ends))
                         (pair count ends))))))
          (let ((found (run i 0 (list i))))
            (let ((back (fn (self count ends)
                          (if (int< count lo) #f
                            (let ((answer (k (first ends) caps)))
                              (if answer answer (self (int- count 1) (rest ends))))))))
              (back (first found) (rest found)))))
        (let ((step (fn (self j count)
                      (let ((answer (if (int< count lo) #f (k j caps))))
                        (if answer answer
                          (if (if (int< hi 0) #f (not (int< count hi))) #f
                            (let ((r (%m-read ctx j)))
                              (if (if (null? r) #f (test (first r))) (self (rest r) (int+ count 1)) #f))))))))
          (step i 0))))))

; RepeatMatcher (21.2.2.5.1)
(def %m-repeat
  (fn (_ m lo hi greedy g1 g2)
    (let ((rep (fn (self ctx lo hi i caps k)
                 (if (int= hi 0) (k i caps)
                   (let ((d (fn (_ j caps2)
                              (if (if (int= lo 0) (int= j i) #f) #f
                                (self ctx (if (int= lo 0) 0 (int- lo 1)) (%m-dec hi) j caps2 k))))
                         (cleared (%m-reset caps g1 g2)))
                     (match
                       ((int< 0 lo) (m ctx i cleared d))
                       (greedy (let ((answer (m ctx i cleared d))) (if answer answer (k i caps))))
                       (#t (let ((answer (k i caps))) (if answer answer (m ctx i cleared d))))))))))
      (fn (_ ctx i caps k) (rep ctx lo hi i caps k)))))

(def %m-compile ())

(def %m-seq
  (fn (_ ms)
    (if (null? ms) (fn (_ ctx i caps k) (k i caps))
      (let ((m (first ms)) (more (%m-seq (rest ms))))
        (if (null? (rest ms)) m
          (fn (_ ctx i caps k) (m ctx i caps (fn (_ j caps2) (more ctx j caps2 k)))))))))

(def %m-alt
  (fn (_ ms)
    (fn (_ ctx i caps k)
      (let ((go (fn (self ms) (if (null? ms) #f (let ((answer ((first ms) ctx i caps k))) (if answer answer (self (rest ms))))))))
        (go ms)))))

(def %m-word-at?
  (fn (_ ctx i) (if (int< i 0) #f (if (int< i (%m-length ctx)) (%pt-word? (%m-unit ctx i)) #f))))

; BackreferenceMatcher (21.2.2.9.1)
(def %m-backref
  (fn (_ g i?)
    (fn (_ ctx i caps k)
      (let ((s (Vector ref (int* 2 g) caps)) (e (Vector ref (int+ (int* 2 g) 1) caps)))
        (if (int< s 0) (k i caps)
          (let ((len (int- e s)))
            (if (int< (%m-length ctx) (int+ i len)) #f
              (let ((same (fn (self j)
                            (if (int= j len) #t
                              (let ((a (%m-unit ctx (int+ s j))) (b (%m-unit ctx (int+ i j))))
                                (if (if i? (int= (%pt-canon a) (%pt-canon b)) (int= a b)) (self (int+ j 1)) #f))))))
                (if (same 0) (k (int+ i len) caps) #f)))))))))

(set! %m-compile
  (fn (self node flags)
    (let ((kind (first node)) (i? (first (rest flags))) (multiline (first (rest (rest flags)))))
      (match
        ((%m-single? node)
         (let ((test (%m-test node i?)))
           (fn (_ ctx i caps k)
             (let ((r (%m-read ctx i)))
               (if (if (null? r) #f (test (first r))) (k (rest r) caps) #f)))))
        ((eq? kind (lit seq)) (%m-seq (List map (fn (_ n) (self n flags)) (first (rest node)))))
        ((eq? kind (lit alt)) (%m-alt (List map (fn (_ n) (self n flags)) (first (rest node)))))
        ((eq? kind (lit grp))
         (let ((g (first (rest node))) (m (self (first (rest (rest node))) flags)))
           (fn (_ ctx i caps k) (m ctx i caps (fn (_ j caps2) (k j (%m-capture caps2 g i j)))))))
        ((eq? kind (lit bref)) (%m-backref (first (rest node)) i?))
        ((eq? kind (lit bol))
         (fn (_ ctx i caps k)
           (if (if (int= i 0) #t (if multiline (%pt-line-terminator? (%m-unit ctx (int- i 1))) #f)) (k i caps) #f)))
        ((eq? kind (lit eol))
         (fn (_ ctx i caps k)
           (if (if (int= i (%m-length ctx)) #t (if multiline (%pt-line-terminator? (%m-unit ctx i)) #f)) (k i caps) #f)))
        ((eq? kind (lit wb))
         (let ((neg (first (rest node))))
           (fn (_ ctx i caps k)
             (let ((edge (not (eq? (%m-word-at? ctx (int- i 1)) (%m-word-at? ctx i)))))
               (if (if neg (not edge) edge) (k i caps) #f)))))
        ((eq? kind (lit look))
         (let ((neg (first (rest node))) (m (self (first (rest (rest node))) flags)))
           (fn (_ ctx i caps k)
             (let ((r (m ctx i caps (fn (_ j caps2) caps2))))
               (if neg (if r #f (k i caps)) (if r (k i r) #f))))))
        (#t
         (let ((args (rest node)))
           (let ((lo (first args)) (hi (first (rest args))) (greedy (first (rest (rest args))))
                 (x (first (rest (rest (rest args))))))
             (if (%m-single? x) (%m-repeat-single (%m-test x i?) lo hi greedy)
               (%m-repeat (self x flags) lo hi greedy
                 (first (rest (rest (rest (rest args))))) (first (rest (rest (rest (rest (rest args))))))))))))))))

; --- the door -------------------------------------------------------------------------

; (javascript-pattern-compile SOURCE UNICODE IGNORE MULTILINE PREFIX) -- the
; pattern in String SOURCE, as #(MATCHER GROUPS UNICODE): a SyntaxError,
; its text PREFIX and what is wrong, when SOURCE is not a Pattern
(def javascript-pattern-compile
  (fn (_ source unicode ignore multiline prefix)
    (let ((cs (%pt-read-chars source unicode)))
      (let ((st (Vector of cs 0 0 (%pt-count-groups cs) unicode ignore prefix)))
        (let ((tree (%pt-disjunction st)))
          (unless (%pt-end? st) (%pt-fail st "Unmatched ')'"))
          (Vector of (%m-compile tree (list unicode ignore multiline)) (%pt-count st) unicode))))))

(def javascript-pattern-groups (fn (_ p) (Vector ref 1 p)))

; (javascript-pattern-match P S I) -- pattern P matched in String S at unit
; I: the captures, a vector of each group's start and end with group 0 the
; match, -1 where a group has none; nil when it does not match there
(def javascript-pattern-match
  (fn (_ p s i)
    (let ((ctx (Vector of s (javascript-string-length s) (Vector ref 2 p)))
          (caps (Vector make (int* 2 (int+ (Vector ref 1 p) 1)) -1)))
      (let ((r ((Vector ref 0 p) ctx i caps (fn (_ j caps2) (%m-capture caps2 0 i j)))))
        (if r r ())))))

(provide javascript/pattern javascript-pattern-compile javascript-pattern-groups javascript-pattern-match)
