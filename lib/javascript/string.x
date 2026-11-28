; # x-javascript -- JavaScript on x-lang
;
; ## lib/javascript/string.x -- the String type's values
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; A String value is a sequence of 16-bit code units (6.1.4): "\u{1F600}"
; has length 2, a lone surrogate is a value, and so is "\0".  It is carried
; one of two ways, and which one is a fact of the units, never a choice:
;
;   * an x string, when every unit is 1 to 127: its bytes are the units,
;     so length, indexing, concatenation and comparison are the platform's
;     byte doors;
;   * a USTR, a vector of the units, for every other value.
;
; One value has one carrier, so two strings are equal exactly when their
; carriers are the same kind and their units are equal, and a property key
; made of a string is the same key however the string was built.

(module javascript/string)
(import x/type/list)
(import x/type/str)
(import x/type/vector)
(import x/codec/utf8 utf8-cp-at utf8-width utf8-encode)
(import x/core/doors int+ int- int< int= int& int| int>> int<< str-byte-len str-byte-sub str-append str->sym type-make type-make-instance type? obj-ref)
(import javascript/bytes javascript-byte-at)

(def %js-ustr-t (type-make "JS-USTR" (list (pair (lit write) (fn (_ self) (display "#<ustr>"))))))

(def javascript-ustr? (fn (_ x) (type? x %js-ustr-t)))

; The units vector of a ustr
(def %js-ustr-units (fn (_ s) (first s)))

(def javascript-string? (fn (_ x) (if (str? x) #t (type? x %js-ustr-t))))

; Can unit U ride in an x string?
(def %js-plain-unit? (fn (_ u) (if (int< 0 u) (int< u 128) #f)))

; (javascript-string-of-units UNITS) -- the string of a list of code units
(def javascript-string-of-units
  (fn (_ units)
    (if (List all? %js-plain-unit? units)
      (bytes->str units)
      (type-make-instance %js-ustr-t (Vector from-list units)))))

; The code units of x string S read as UTF-8: a code point past U+FFFF is a
; surrogate pair
(def %js-utf8-units
  (fn (_ s)
    (let ((n (str-byte-len s)))
      (let ((go (fn (self i acc)
                  (if (int< i n)
                    (let ((cp (utf8-cp-at s i)))
                      (self (int+ i (utf8-width s i))
                        (if (int< cp 65536) (pair cp acc)
                          (let ((v (int- cp 65536)))
                            (pair (int| 56320 (int& v 1023)) (pair (int| 55296 (int>> v 10)) acc))))))
                    (List reverse acc)))))
        (go 0 ())))))

; Is every byte of x string S 1 to 127?
(def %js-ascii?
  (fn (_ s)
    (let ((n (str-byte-len s)))
      (let ((go (fn (self i) (if (int< i n) (if (int< (javascript-byte-at s i) 128) (self (int+ i 1)) #f) #t))))
        (go 0)))))

; (javascript-string-of-utf8 S) -- the String whose text is x string S, read
; as UTF-8
(def javascript-string-of-utf8
  (fn (_ s)
    (if (%js-ascii? s) s (javascript-string-of-units (%js-utf8-units s)))))

; (javascript-string-units S) -- S's code units, a list
(def javascript-string-units
  (fn (_ s)
    (if (str? s)
      (List map (fn (_ i) (javascript-byte-at s i)) (List range 0 (str-byte-len s)))
      (Vector ->list (%js-ustr-units s)))))

(def javascript-string-length
  (fn (_ s)
    (if (str? s) (str-byte-len s) (Vector length (%js-ustr-units s)))))

; (javascript-string-unit S I) -- the code unit at I, which is in range
(def javascript-string-unit
  (fn (_ s i)
    (if (str? s) (javascript-byte-at s i) (Vector ref i (%js-ustr-units s)))))

; (javascript-string-slice S START END) -- the units from START up to END
(def javascript-string-slice
  (fn (_ s start end)
    (if (str? s)
      (str-byte-sub s start (int- end start))
      (javascript-string-of-units
        (List map (fn (_ i) (Vector ref i (%js-ustr-units s))) (List range start end))))))

(def javascript-string-concat
  (fn (_ a b)
    (if (if (str? a) (str? b) #f)
      (str-append a b)
      (type-make-instance %js-ustr-t
        (Vector from-list (List append (javascript-string-units a) (javascript-string-units b)))))))

(def javascript-string=?
  (fn (_ a b)
    (match
      ((str? a) (if (str? b) (str=? a b) #f))
      ((str? b) #f)
      (#t (let ((go (fn (self xs ys)
                      (match
                        ((null? xs) (null? ys))
                        ((null? ys) #f)
                        ((int= (first xs) (first ys)) (self (rest xs) (rest ys)))
                        (#t #f)))))
            (go (javascript-string-units a) (javascript-string-units b)))))))

; (javascript-string<? A B) -- A before B, comparing code units (7.2.11)
(def javascript-string<?
  (fn (_ a b)
    (let ((go (fn (self xs ys)
                (match
                  ((null? ys) #f)
                  ((null? xs) #t)
                  ((int= (first xs) (first ys)) (self (rest xs) (rest ys)))
                  (#t (int< (first xs) (first ys)))))))
      (go (javascript-string-units a) (javascript-string-units b)))))

; (javascript-string->utf8 S) -- S as UTF-8 bytes for output: a surrogate
; pair is its code point, a lone surrogate U+FFFD
(def javascript-string->utf8
  (fn (_ s)
    (if (str? s) s
      (let ((go (fn (self us acc)
                  (if (null? us) (bytes->str (List reverse acc))
                    (let ((u (first us)))
                      (if (if (int< 55295 u) (int< u 56320) #f)
                        (if (if (pair? (rest us)) (if (int< 56319 (first (rest us))) (int< (first (rest us)) 57344) #f) #f)
                          (self (rest (rest us))
                            (List append (List reverse (utf8-encode (int+ 65536 (int+ (int<< (int- u 55296) 10) (int- (first (rest us)) 56320))))) acc))
                          (self (rest us) (List append (List reverse (utf8-encode 65533)) acc)))
                        (self (rest us)
                          (List append (List reverse (utf8-encode (if (if (int< 56319 u) (int< u 57344) #f) 65533 u))) acc))))))))
        (go (javascript-string-units s) ())))))

(provide javascript/string
  javascript-string? javascript-ustr? javascript-string-of-units javascript-string-of-utf8
  javascript-string-units javascript-string-length javascript-string-unit javascript-string-slice
  javascript-string-concat javascript-string=? javascript-string<? javascript-string->utf8)
