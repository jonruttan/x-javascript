; # x-javascript -- JavaScript on x-lang
;
; ## lib/javascript/number.x -- the Number type's values
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; A Number is an IEEE 754 double (6.1.6), x/num/float's Float.  It is
; carried as a machine integer when it is an integer whose magnitude is at
; most 2^53 and is not -0: every such double is exactly that integer, and
; the integer doors are cheaper than the float stubs.  Every other value is
; a Float.  As with strings, one value has one carrier: an operation that
; yields a Float yielding an integer gives it back as one (javascript-canon).
;
; So `1 === 1.0` is two integers, and the one mixed case equality meets is
; -0, a Float, against 0.

(module javascript/number)
(import x/type/list)
(import x/type/str)
(import x/num/float Float float? float-of float-split f-add f-sub f-mul f-div f-mod f-eq f-lt)
(import x/core/doors int+ int- int* int/ int% int< int= int<< str-byte-len str-byte-sub io-display-to-str type-of type?)
(import javascript/bytes javascript-byte-at)

(def %js-int-t (type-of 0))
(def javascript-int? (fn (_ x) (type? x %js-int-t)))
(def javascript-float? float?)
(def javascript-number? (fn (_ x) (if (type? x %js-int-t) #t (float? x))))

; The largest magnitude an integer carrier holds, and the largest factor
; whose products stay in range: 2^53 and 2^26 where a word holds 64 bits.
(def %js-wide (int= %word-size 8))
(def %js-int-max (if %js-wide (int<< 1 53) (int<< 1 28)))
(def %js-mul-max (if %js-wide (int<< 1 26) (int<< 1 14)))

(def %js-zero (float-of 0))
(def javascript-nan (f-div %js-zero %js-zero))
(def javascript-infinity (f-div (float-of 1) %js-zero))
(def javascript-minus-infinity (f-div (float-of -1) %js-zero))
(def javascript-minus-zero (f-mul %js-zero (float-of -1)))

(def javascript-nan? (fn (_ x) (if (float? x) (not (f-eq x x)) #f)))

; Is Float F's sign bit set?
(def %js-negative-bit? (fn (_ f) (first (float-split (first f)))))

(def javascript-minus-zero?
  (fn (_ x) (if (float? x) (if (f-eq x %js-zero) (%js-negative-bit? x) #f) #f)))

(def javascript-finite?
  (fn (_ x) (if (float? x) (Float finite? x) #t)))

; (javascript-canon F) -- Float F in its carrier
(def javascript-canon
  (fn (_ f)
    (if (if (Float finite? f) (f-eq f (Float trunc f)) #f)
      (if (if (f-lt (float-of %js-int-max) (Float abs f)) #t (javascript-minus-zero? f)) f
        (Float ->int f))
      f)))

; An integer's value as a Number: a Float past the integer range
(def %js-of-int
  (fn (_ n)
    (if (if (int< n (int- 0 %js-int-max)) #t (int< %js-int-max n)) (float-of n) n)))

(def %js-float (fn (_ x) (if (float? x) x (float-of x))))

(def javascript-add
  (fn (_ a b)
    (if (if (type? a %js-int-t) (type? b %js-int-t) #f)
      (%js-of-int (int+ a b))
      (javascript-canon (f-add (%js-float a) (%js-float b))))))

(def javascript-sub
  (fn (_ a b)
    (if (if (type? a %js-int-t) (type? b %js-int-t) #f)
      (%js-of-int (int- a b))
      (javascript-canon (f-sub (%js-float a) (%js-float b))))))

(def %js-small? (fn (_ n) (if (int< (int- 0 %js-mul-max) n) (int< n %js-mul-max) #f)))

(def javascript-mul
  (fn (_ a b)
    (if (if (type? a %js-int-t) (if (type? b %js-int-t) (if (%js-small? a) (%js-small? b) #f) #f) #f)
      ; 0 * -5 is -0
      (if (if (int= a 0) (int< b 0) #f) javascript-minus-zero
        (if (if (int= b 0) (int< a 0) #f) javascript-minus-zero (int* a b)))
      (javascript-canon (f-mul (%js-float a) (%js-float b))))))

(def javascript-div
  (fn (_ a b)
    (if (if (type? a %js-int-t) (if (type? b %js-int-t) (if (int= b 0) #f (if (int= a 0) #f (int= (int% a b) 0))) #f) #f)
      (int/ a b)
      (javascript-canon (f-div (%js-float a) (%js-float b))))))

; The remainder, the dividend's sign kept (12.6.3.3): fmod's
(def javascript-mod
  (fn (_ a b)
    (if (if (type? a %js-int-t) (if (type? b %js-int-t) (not (int= b 0)) #f) #f)
      (let ((r (int% a b)))
        (if (if (int= r 0) (int< a 0) #f) javascript-minus-zero r))
      (javascript-canon (f-mod (%js-float a) (%js-float b))))))

(def javascript-negate
  (fn (_ a)
    (if (type? a %js-int-t)
      (if (int= a 0) javascript-minus-zero (int- 0 a))
      (javascript-canon (f-mul a (float-of -1))))))

; Numeric comparison: #t, #f, or undefined's stand-in nil when either is NaN
(def javascript-num<
  (fn (_ a b)
    (if (if (type? a %js-int-t) (type? b %js-int-t) #f)
      (int< a b)
      (if (if (javascript-nan? a) #t (javascript-nan? b)) ()
        (f-lt (%js-float a) (%js-float b))))))

(def javascript-num=
  (fn (_ a b)
    (if (if (type? a %js-int-t) (type? b %js-int-t) #f)
      (int= a b)
      (f-eq (%js-float a) (%js-float b)))))

; --- Number::toString (7.1.12.1) ---------------------------------------------

; A run of N zeros
(def %js-zeros (fn (self n) (if (int< 0 n) (Str8 append "0" (self (int- n 1))) "")))

; Float F's significant digits and the exponent n of 7.1.12.1, F being
; 0.DIGITS x 10^n, from the platform's printing of it: (DIGITS . n).
; F is finite, positive and not an integer the carrier holds.
(def %js-digits
  (fn (_ f)
    (let ((s (io-display-to-str f)))
      (let ((len (str-byte-len s)))
        (let ((e-at (let ((go (fn (self i) (if (int< i len) (if (int= (javascript-byte-at s i) 101) i (self (int+ i 1))) len))))
                      (go 0))))
          (let ((mant (str-byte-sub s 0 e-at))
                (ex (if (int< e-at len)
                      (let ((t (str-byte-sub s (int+ e-at 1) (int- len (int+ e-at 1)))))
                        (Convert to (if (int= (javascript-byte-at t 0) 43) (str-byte-sub t 1 (int- (str-byte-len t) 1)) t) (Type of 0)))
                      0)))
            (let ((dot (let ((go (fn (self i) (if (int< i (str-byte-len mant)) (if (int= (javascript-byte-at mant i) 46) i (self (int+ i 1))) (str-byte-len mant)))))
                         (go 0))))
              (let ((all (Str8 append (str-byte-sub mant 0 dot)
                           (if (int< dot (str-byte-len mant)) (str-byte-sub mant (int+ dot 1) (int- (str-byte-len mant) (int+ dot 1))) ""))))
                ; leading zeros move the point; trailing zeros are not significant
                (let ((lead (let ((go (fn (self i) (if (int< i (str-byte-len all)) (if (int= (javascript-byte-at all i) 48) (self (int+ i 1)) i) i))))
                              (go 0))))
                  (let ((trimmed (str-byte-sub all lead (int- (str-byte-len all) lead))))
                    (let ((end (let ((go (fn (self i) (if (int< 0 i) (if (int= (javascript-byte-at trimmed (int- i 1)) 48) (self (int- i 1)) i) i))))
                                 (go (str-byte-len trimmed)))))
                      (pair (str-byte-sub trimmed 0 end) (int- (int+ dot ex) lead)))))))))))))

; DIGITS (k of them) at exponent n, laid out as 7.1.12.1 steps 6 to 10 lay
; them out
(def %js-layout
  (fn (_ ds n)
    (let ((k (str-byte-len ds)))
      (match
        ((if (int< (int- k 1) n) (int< n 22) #f) (Str8 append ds (%js-zeros (int- n k))))
        ((if (int< 0 n) (int< n 22) #f) (Str8 append (str-byte-sub ds 0 n) "." (str-byte-sub ds n (int- k n))))
        ((if (int< -6 n) (int< n 1) #f) (Str8 append "0." (%js-zeros (int- 0 n)) ds))
        (#t (let ((e (int- n 1)))
              (Str8 append (str-byte-sub ds 0 1)
                (if (int= k 1) "" (Str8 append "." (str-byte-sub ds 1 (int- k 1))))
                (if (int< e 0) "e-" "e+")
                (io-display-to-str (if (int< e 0) (int- 0 e) e)))))))))

; (javascript-number->string N) -- an x string.  The digits are the
; platform's printing of the double, fifteen significant digits; 7.1.12.1
; asks for the fewest that read back as the same double.
(def javascript-number->string
  (fn (_ x)
    (match
      ((type? x %js-int-t) (io-display-to-str x))
      ((javascript-nan? x) "NaN")
      ((f-eq x javascript-infinity) "Infinity")
      ((f-eq x javascript-minus-infinity) "-Infinity")
      ((f-eq x %js-zero) "0")
      ((%js-negative-bit? x)
        (let ((d (%js-digits (f-mul x (float-of -1))))) (Str8 append "-" (%js-layout (first d) (rest d)))))
      (#t (let ((d (%js-digits x))) (%js-layout (first d) (rest d)))))))

; --- StringToNumber (7.1.3.1), for numeric literals and ToNumber ------------

; The value of DIGITS (an x string) in RADIX, as a Number
(def %js-radix-value
  (fn (_ digits radix)
    (let ((n (str-byte-len digits)))
      (let ((go (fn (self i acc)
                  (if (int< i n)
                    (let ((b (javascript-byte-at digits i)))
                      (let ((d (match ((int< b 58) (int- b 48)) ((int< b 71) (int- b 55)) (#t (int- b 87)))))
                        (self (int+ i 1) (javascript-add (javascript-mul acc radix) d))))
                    acc))))
        (go 0 0)))))

; (javascript-decimal-value TEXT) -- the Number a decimal literal's text
; spells: digits, a point, an exponent
(def javascript-decimal-value
  (fn (_ text)
    (let ((n (str-byte-len text)))
      (let ((plain (let ((go (fn (self i) (if (int< i n) (let ((b (javascript-byte-at text i))) (if (if (int< 47 b) (int< b 58) #f) (self (int+ i 1)) #f)) #t))))
                     (go 0))))
        (if (if plain (int< n 16) #f)
          (Convert to text (Type of 0))
          ; the reader takes 0.5 and 1.0, not .5 or 1.
          (let ((t (if (int= (javascript-byte-at text 0) 46) (Str8 append "0" text) text)))
            (let ((t2 (let ((dot (Str8 index-of "." t)))
                        (if (null? dot)
                          ; and 1.0e21, not 1e21
                          (let ((e (let ((lower (Str8 index-of "e" t))) (if (null? lower) (Str8 index-of "E" t) lower))))
                            (if (null? e) t
                              (Str8 append (str-byte-sub t 0 e) ".0" (str-byte-sub t e (int- (str-byte-len t) e)))))
                          (if (if (int= (int+ dot 1) (str-byte-len t)) #t
                                (let ((b (javascript-byte-at t (int+ dot 1)))) (if (int= b 101) #t (int= b 69))))
                            (Str8 append (str-byte-sub t 0 (int+ dot 1)) "0" (str-byte-sub t (int+ dot 1) (int- (str-byte-len t) (int+ dot 1))))
                            t)))))
              (javascript-canon (float-of t2)))))))))

; (javascript-literal-value TEXT LEGACY-OCTAL?) -- the Number a NumericLiteral's
; text spells (11.8.3.1); a 0-led run of octal digits is octal where
; LEGACY-OCTAL? (Annex B.1.1), nil where the text is no such literal
(def javascript-literal-value
  (fn (_ text legacy)
    (let ((n (str-byte-len text)))
      (if (if (int< 1 n) (int= (javascript-byte-at text 0) 48) #f)
        (let ((b (javascript-byte-at text 1)))
          (match
            ((if (int= b 120) #t (int= b 88)) (%js-radix-value (str-byte-sub text 2 (int- n 2)) 16))
            ((if (int= b 111) #t (int= b 79)) (%js-radix-value (str-byte-sub text 2 (int- n 2)) 8))
            ((if (int= b 98) #t (int= b 66)) (%js-radix-value (str-byte-sub text 2 (int- n 2)) 2))
            ((if (int< 47 b) (int< b 58) #f)
              (if (List all? (fn (_ i) (int< (javascript-byte-at text i) 56)) (List range 1 n))
                (if legacy (%js-radix-value (str-byte-sub text 1 (int- n 1)) 8) ())
                (if legacy (javascript-decimal-value text) ())))
            (#t (javascript-decimal-value text))))
        (javascript-decimal-value text)))))

(provide javascript/number
  javascript-int? javascript-float? javascript-number? javascript-canon
  javascript-nan javascript-infinity javascript-minus-infinity javascript-minus-zero
  javascript-nan? javascript-minus-zero? javascript-finite?
  javascript-add javascript-sub javascript-mul javascript-div javascript-mod javascript-negate
  javascript-num< javascript-num= javascript-number->string
  javascript-decimal-value javascript-literal-value)
