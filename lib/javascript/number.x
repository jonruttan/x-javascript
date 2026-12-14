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
(import x/core/doors int+ int- int* int/ int% int< int= int& int<< int>> str-byte-len str-byte-sub io-display-to-str type-of type?)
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
; 0.DIGITS x 10^n, from the platform's printing of it, fifteen significant
; digits: (DIGITS . n).  F is finite, positive and not an integer the
; carrier holds.
(def %js-printed-digits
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

; Do the digits DS at exponent N (0.DS x 10^N) read back as Float F?
(def %js-reads-back?
  (fn (_ ds n f)
    (let ((k (str-byte-len ds)))
      (f-eq f (float-of (Str8 append (str-byte-sub ds 0 1) "." (if (int< 1 k) (str-byte-sub ds 1 (int- k 1)) "0")
                          "e" (io-display-to-str (int- n 1))))))))

; The fewest digits that read back as Float F, as 7.1.12.1 asks: (DIGITS . n).
; Where the fifteen the platform prints read back they are the fewest, for
; fifteen-digit decimals are further apart than a normal double's neighbours;
; past them, the exact sixteen or seventeen nearest.  A subnormal's
; neighbours are further apart, so its digits are counted up from one.
(def %js-digits
  (fn (_ f)
    (let ((printed (%js-printed-digits f))
          (subnormal (int= 0 (first (rest (float-split (first f)))))))
      (if (if subnormal #f (%js-reads-back? (first printed) (rest printed) f)) printed
        (let ((go (fn (self p)
                    (let ((d (javascript-precise-digits f p)))
                      (let ((ds (%js-strip-zeros (first d))) (n (int+ (rest d) 1)))
                        (if (if (int< p 17) (not (%js-reads-back? ds n f)) #f) (self (int+ p 1)) (pair ds n)))))))
          (go (if subnormal 1 16)))))))

; DS without its trailing zeros, one digit kept
(def %js-strip-zeros
  (fn (_ ds)
    (let ((end (let ((go (fn (self i) (if (int< 1 i) (if (int= (javascript-byte-at ds (int- i 1)) 48) (self (int- i 1)) i) i))))
                 (go (str-byte-len ds)))))
      (str-byte-sub ds 0 end))))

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

; (javascript-number->string N) -- an x string: the fewest digits that read
; back as the same double (7.1.12.1)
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

; --- the digits of Number.prototype's formats (20.1.3) -----------------------
;
; Each takes a positive finite Number X.  toFixed, toExponential and
; toPrecision round X's exact value, a tie to the larger digits.  A double
; is m x 2^e exactly, so its digits are m x 5^-e's at 10^e, or m x 2^e's:
; worked in limbs of base 10^9 (10^4 on a 4-byte word), each multiplied by
; a factor small enough that a limb's product and carry stay in a machine
; int, as x/num/float prints a double.

(def %js-limb-base (if %js-wide 1000000000 10000))
(def %js-limb-digits (if %js-wide 9 4))
(def %js-pow5-step (if %js-wide 12 6))
(def %js-pow2-step (if %js-wide 29 14))

; The limbs of N, the least significant first
(def %js-limbs-of
  (fn (self n) (if (int= n 0) () (pair (int% n %js-limb-base) (self (int/ n %js-limb-base))))))

(def %js-limbs*s
  (fn (_ ls s)
    (let ((go (fn (self ls carry)
                (if (null? ls) (%js-limbs-of carry)
                  (let ((p (int+ (int* (first ls) s) carry)))
                    (pair (int% p %js-limb-base) (self (rest ls) (int/ p %js-limb-base))))))))
      (go ls 0))))

(def %js-limbs+s
  (fn (_ ls s)
    (let ((go (fn (self ls carry)
                (if (null? ls) (%js-limbs-of carry)
                  (let ((p (int+ (first ls) carry)))
                    (pair (int% p %js-limb-base) (self (rest ls) (int/ p %js-limb-base))))))))
      (go ls s))))

; LS times B^K, STEP powers of B a pass
(def %js-limbs*pow
  (fn (self ls b step k)
    (if (int< k 1) ls
      (let ((c (if (int< step k) step k)))
        (self (%js-limbs*s ls (List fold (fn (_ acc i) (int* acc b)) 1 (List range 0 c))) b step (int- k c))))))

(def %js-limbs->str
  (fn (_ ls)
    (let ((ms (List reverse ls)))
      (List fold
        (fn (_ acc l) (let ((s (io-display-to-str l))) (Str8 append acc (%js-zeros (int- %js-limb-digits (str-byte-len s))) s)))
        (io-display-to-str (first ms)) (rest ms)))))

; X's exact digits and the exponent n of X = 0.DIGITS x 10^n: (DIGITS . n),
; X not negative, -0 written as 0
(def %js-exact-digits
  (fn (_ x)
    (if (if (type? x %js-int-t) #t (f-eq x %js-zero))
      (let ((s (io-display-to-str (if (type? x %js-int-t) x 0)))) (pair s (str-byte-len s)))
      (let ((fields (float-split (first x))))
        (let ((em (first (rest fields))) (fhi (first (rest (rest fields)))) (lo (first (rest (rest (rest fields))))))
          (let ((mh (if (int= em 0) fhi (int+ fhi (int<< 1 (if %js-wide 52 20)))))
                (e (if (int= em 0) -1074 (int- em 1075))))
            ; on a 4-byte word the low word's thirty-two bits join sixteen at a time
            (let ((m (if %js-wide (%js-limbs-of mh)
                       (%js-limbs+s (%js-limbs*s (%js-limbs+s (%js-limbs*s (%js-limbs-of mh) 65536) (int& (int>> lo 16) 65535)) 65536)
                         (int& lo 65535)))))
              (let ((ds (%js-limbs->str (if (int< e 0) (%js-limbs*pow m 5 %js-pow5-step (int- 0 e)) (%js-limbs*pow m 2 %js-pow2-step e)))))
                (pair ds (int+ (str-byte-len ds) (if (int< e 0) e 0)))))))))))

; The decimal digits DS plus one in the last place
(def %js-digits-inc
  (fn (_ ds)
    (let ((go (fn (self i)
                (if (int< i 0) (Str8 append "1" (%js-zeros (str-byte-len ds)))
                  (let ((b (javascript-byte-at ds i)))
                    (if (int= b 57) (self (int- i 1))
                      (Str8 append (str-byte-sub ds 0 i) (io-display-to-str (int- b 47))
                        (%js-zeros (int- (int- (str-byte-len ds) i) 1)))))))))
      (go (int- (str-byte-len ds) 1)))))

; The exact digits D (DIGITS . n) kept to their first K, the rest rounding
; them up from a half: the digits of the integer nearest 0.DIGITS x 10^K
(def %js-round-digits
  (fn (_ d k)
    (let ((ds (first d)))
      (let ((len (str-byte-len ds)) (up? (fn (_ i) (int< 52 (javascript-byte-at ds i)))))
        (match
          ((int< k 0) "0")
          ((int= k 0) (if (up? 0) "1" "0"))
          ((not (int< k len)) (Str8 append ds (%js-zeros (int- k len))))
          (#t (let ((kept (str-byte-sub ds 0 k))) (if (up? k) (%js-digits-inc kept) kept))))))))

; (javascript-rounded-digits X SHIFT) -- the integer nearest X x 10^SHIFT,
; a half rounding up, as an x string of its digits
(def javascript-rounded-digits
  (fn (_ x shift)
    (let ((d (%js-exact-digits x))) (%js-round-digits d (int+ (rest d) shift)))))

; (javascript-precise-digits X P) -- the P digits of X's exact value from its
; leading one, rounded half up, and the exponent of the first: (DIGITS . e),
; X being D.DDD x 10^e
(def javascript-precise-digits
  (fn (_ x p)
    (let ((d (%js-exact-digits x)))
      (let ((ds (%js-round-digits d p)) (e (int- (rest d) 1)))
        ; a rounding to 10^p is one digit more and one place up
        (if (int< p (str-byte-len ds)) (pair (str-byte-sub ds 0 p) (int+ e 1)) (pair ds e))))))

; (javascript-shortest-digits X) -- (DIGITS . e), X being D.DDD x 10^e in
; the digits ToString writes
(def javascript-shortest-digits
  (fn (_ x)
    (if (type? x %js-int-t)
      (let ((s (io-display-to-str x)))
        (pair (%js-strip-zeros s) (int- (str-byte-len s) 1)))
      (let ((d (%js-digits x))) (pair (first d) (int- (rest d) 1))))))

(def %js-radix-chars "0123456789abcdefghijklmnopqrstuvwxyz")
(def %js-radix-text
  (fn (_ ds) (List fold (fn (_ acc d) (Str8 append acc (str-byte-sub %js-radix-chars d 1))) "" ds)))

; The fraction digits of FRACTION in RADIX (Floats both), as V8's
; DoubleToRadixCString writes them: digits until what is left is below
; DELTA, half the gap to the next double, the last rounded half to even.
; (DIGITS . CARRY), CARRY 1 when the rounding reached the integer part.
(def %js-radix-fraction
  (fn (_ fraction delta radix)
    (let ((half (f-div (float-of 1) (float-of 2))) (one (float-of 1)) (r (int- (javascript-canon radix) 1)))
      ; the carry of a rounding up: the last digits that were RADIX - 1 go
      (let ((up (fn (self acc)
                  (if (null? acc) (pair () 1)
                    (if (int< (first acc) r) (pair (List reverse (pair (int+ (first acc) 1) (rest acc))) 0)
                      (self (rest acc)))))))
        (let ((go (fn (self fraction delta acc)
                    (let ((f (f-mul fraction radix)) (dl (f-mul delta radix)))
                      (let ((digit (javascript-canon (Float trunc f))))
                        (let ((left (f-sub f (float-of digit))) (acc (pair digit acc)))
                          (match
                            ((if (if (f-lt half left) #t (if (f-eq left half) (int= (int% digit 2) 1) #f))
                               (f-lt one (f-add left dl)) #f)
                              (up acc))
                            ((not (f-lt left dl)) (self left dl acc))
                            (#t (pair (List reverse acc) 0)))))))))
          (if (f-lt fraction delta) (pair () 0) (go fraction delta ())))))))

; (javascript-radix-string X RADIX) -- X in RADIX, 2 to 36, as V8 writes it:
; the integer part's digits past a double's precision written as zeros
(def javascript-radix-string
  (fn (_ x radix)
    (let ((v (%js-float x)) (r (float-of radix)))
      (let ((em (first (rest (float-split (first v)))))
            (two (float-of 2)))
        (let ((delta (if (int< em 2) (Float pow two (float-of -1074)) (Float pow two (float-of (int- em 1076)))))
              (integer (Float floor v)))
          (let ((fr (%js-radix-fraction (f-sub v integer) delta r))
                (limit (Float pow two (float-of 53))))
            (let ((integer (f-add integer (float-of (rest fr)))))
              (let ((zeros (fn (self i n) (if (f-lt (f-div i r) limit) (pair i n) (self (f-div i r) (int+ n 1))))))
                (let ((z (zeros integer 0)))
                  (let ((digits (fn (self i acc)
                                  (let ((m (f-mod i r)))
                                    (let ((acc (pair (javascript-canon m) acc)) (i (f-div (f-sub i m) r)))
                                      (if (f-lt (float-of 0) i) (self i acc) acc))))))
                    (Str8 append (%js-radix-text (digits (first z) ())) (%js-zeros (rest z))
                      (if (null? (first fr)) "" (Str8 append "." (%js-radix-text (first fr)))))))))))))))

(provide javascript/number
  javascript-int? javascript-float? javascript-number? javascript-canon
  javascript-nan javascript-infinity javascript-minus-infinity javascript-minus-zero
  javascript-nan? javascript-minus-zero? javascript-finite?
  javascript-add javascript-sub javascript-mul javascript-div javascript-mod javascript-negate
  javascript-num< javascript-num= javascript-number->string
  javascript-decimal-value javascript-literal-value
  javascript-rounded-digits javascript-precise-digits javascript-shortest-digits javascript-radix-string)
