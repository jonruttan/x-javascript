; # x-javascript -- JavaScript on x-lang
;
; ## lib/javascript/date.x -- Date (20.3)
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; A Date object holds its time value (20.3.1.1) as its internal: a Number,
; milliseconds since 1970-01-01T00:00:00Z, an integer within 8.64e15 of
; it, or NaN.  The calendar is the proleptic Gregorian one of 20.3.1.2 to
; 20.3.1.14 by days-from-civil and civil-from-days; local time is the C
; library's zone, (Sys zone), its offset at the instant asked about, so
; daylight time follows TZ as it does for every C program.  Arithmetic on
; time values goes through javascript/number's operations, so a value past
; the integer carrier is a Float and still exact.

(module javascript/date)
(import x/type/list)
(import x/type/str)
(import x/core/alist)
(import x/num/float Float float?)
(import x/core/doors int+ int- int* int/ int% int< int= str-byte-len str->sym)
(import javascript/bytes javascript-byte-at)
(import javascript/string javascript-string? javascript-string->utf8)
(import javascript/number
  javascript-int? javascript-canon javascript-nan javascript-nan? javascript-finite? javascript-minus-zero?
  javascript-add javascript-sub javascript-mul javascript-div javascript-mod javascript-num<)
(import javascript/object
  javascript-undefined javascript-null javascript-object? javascript-object-make javascript-class javascript-internal javascript-internal-set!
  javascript-construct-slot-set! javascript-symbol-to-primitive javascript-intrinsic-set!
  javascript-throw-type javascript-throw-range javascript-define! javascript-call javascript-callable?)
(import javascript/runtime
  javascript-get javascript-to-number javascript-to-string javascript-to-object javascript-to-primitive
  javascript-ordinary-to-primitive)
(import javascript/realm javascript-flags-method javascript-object-prototype javascript-global-object javascript-native javascript-method!)

(def %d-key (fn (_ s) (str->sym s)))
(def %d-arg (fn (self args i) (if (null? args) javascript-undefined (if (int= i 0) (first args) (self (rest args) (int- i 1))))))
(def %d-count (fn (self args) (if (null? args) 0 (int+ 1 (self (rest args))))))

; --- time values (20.3.1) --------------------------------------------------------

(def %d-ms-day 86400000)
(def %d-max-time 8640000000000000)

; floor(X): an integer carrier is its own floor
(def %d-floor (fn (_ x) (if (javascript-int? x) x (javascript-canon (Float floor x)))))
(def %d-floor-div (fn (_ a b) (%d-floor (javascript-div a b))))
; A mod B with B positive, the answer from 0 below B
(def %d-mod (fn (_ a b) (let ((r (javascript-mod a b))) (if (javascript-num< r 0) (javascript-add r b) (if (javascript-minus-zero? r) 0 r)))))

; ToInteger of a Number already finite, -0 as +0
(def %d-integer (fn (_ n) (if (javascript-int? n) n (let ((t (javascript-canon (Float trunc n)))) (if (javascript-minus-zero? t) 0 t)))))

; Integer division rounding down, on small integers
(def %d-fdiv (fn (_ a b) (let ((q (int/ a b))) (if (if (int< a 0) (not (int= (int* q b) a)) #f) (int- q 1) q))))

; The (YEAR MONTH DAY) of a day number, MONTH from 1 (Hinnant's civil_from_days)
(def %d-civil
  (fn (_ days)
    (let ((z (int+ days 719468)))
      (let ((era (%d-fdiv z 146097)))
        (let ((doe (int- z (int* era 146097))))
          (let ((yoe (int/ (int- (int+ (int- doe (int/ doe 1460)) (int/ doe 36524)) (int/ doe 146096)) 365)))
            (let ((doy (int- doe (int- (int+ (int* 365 yoe) (int/ yoe 4)) (int/ yoe 100)))))
              (let ((mp (int/ (int+ (int* 5 doy) 2) 153)))
                (let ((d (int+ (int- doy (int/ (int+ (int* 153 mp) 2) 5)) 1))
                      (m (if (int< mp 10) (int+ mp 3) (int- mp 9))))
                  (list (int+ (int+ yoe (int* era 400)) (if (int< m 3) 1 0)) m d))))))))))

; The day number of YEAR, MONTH from 1, and DAY 1 (days_from_civil), on
; Numbers: a year past any time value's still answers a Number
(def %d-days-from-civil
  (fn (_ year month)
    (let ((y (if (int< month 3) (javascript-sub year 1) year)))
      (let ((era (%d-floor-div y 400)))
        (let ((yoe (javascript-sub y (javascript-mul era 400))))
          (let ((doy (int/ (int+ (int* 153 (if (int< 2 month) (int- month 3) (int+ month 9))) 2) 5)))
            (let ((doe (javascript-add (javascript-sub (javascript-add (javascript-mul yoe 365) (%d-floor-div yoe 4)) (%d-floor-div yoe 100)) doy)))
              (javascript-sub (javascript-add (javascript-mul era 146097) doe) 719468))))))))

; Day(t) and TimeWithinDay(t) (20.3.1.2)
(def %d-day (fn (_ t) (%d-floor-div t %d-ms-day)))
(def %d-within-day (fn (_ t) (%d-mod t %d-ms-day)))

; The fields of time value T, finite: (YEAR MONTH DATE WEEKDAY HOURS
; MINUTES SECONDS MS), MONTH from 0 as JavaScript counts it
(def %d-fields
  (fn (_ t)
    (let ((day (%d-day t)) (ms (%d-within-day t)))
      (let ((ymd (%d-civil day)))
        (list (first ymd) (int- (List second ymd) 1) (List third ymd)
              (%d-mod (int+ day 4) 7)
              (int/ ms 3600000) (int% (int/ ms 60000) 60) (int% (int/ ms 1000) 60) (int% ms 1000))))))

; Field I of T's fields, NaN where T is NaN
(def %d-field (fn (_ t i) (if (javascript-nan? t) javascript-nan (List ref i (%d-fields t)))))

; MakeTime (20.3.1.11), MakeDay (20.3.1.12), MakeDate (20.3.1.13), TimeClip (20.3.1.14)
(def %d-all-finite? (fn (_ ns) (List all? javascript-finite? ns)))

(def %d-make-time
  (fn (_ h m s ms)
    (if (not (%d-all-finite? (list h m s ms))) javascript-nan
      (javascript-add (javascript-add (javascript-add (javascript-mul (%d-integer h) 3600000) (javascript-mul (%d-integer m) 60000))
                                      (javascript-mul (%d-integer s) 1000))
                      (%d-integer ms)))))

(def %d-make-day
  (fn (_ year month date)
    (if (not (%d-all-finite? (list year month date))) javascript-nan
      (let ((y (%d-integer year)) (m (%d-integer month)) (dt (%d-integer date)))
        (let ((ym (javascript-add y (%d-floor-div m 12))) (mn (%d-mod m 12)))
          (if (not (javascript-finite? ym)) javascript-nan
            (javascript-sub (javascript-add (%d-days-from-civil ym (int+ (if (float? mn) (Float ->int mn) mn) 1)) dt) 1)))))))

(def %d-make-date
  (fn (_ day time)
    (if (if (javascript-finite? day) (javascript-finite? time) #f)
      (javascript-add (javascript-mul day %d-ms-day) time)
      javascript-nan)))

(def %d-clip
  (fn (_ t)
    (if (not (javascript-finite? t)) javascript-nan
      (if (if (javascript-num< t (javascript-sub 0 %d-max-time)) #t (javascript-num< %d-max-time t)) javascript-nan
        (%d-integer t)))))

; --- local time (20.3.1.7 to 20.3.1.10) --------------------------------------------

; The local zone's offset at time value T, finite, in milliseconds east
(def %d-offset
  (fn (_ t) (int* 1000 (Assoc get 'offset (Sys zone (%d-floor-div t 1000))))))

(def %d-zone-name
  (fn (_ t) (Assoc get 'name (Sys zone (%d-floor-div t 1000)))))

; LocalTime(t)
(def %d-local (fn (_ t) (if (javascript-finite? t) (javascript-add t (%d-offset t)) javascript-nan)))

; UTC(t) of local time T: the offset in force a day before, where the
; local clock shows T under it, else the one a day after where it does
; under that; a time the clock skips takes the offset from before the skip
(def %d-utc
  (fn (_ t)
    (if (not (javascript-finite? t)) javascript-nan
      (let ((before (%d-offset (javascript-sub t %d-ms-day))) (after (%d-offset (javascript-add t %d-ms-day))))
        (let ((a (javascript-sub t before)) (b (javascript-sub t after)))
          (match
            ((int= (%d-offset a) before) a)
            ((int= (%d-offset b) after) b)
            (#t a)))))))

; --- Date objects ------------------------------------------------------------------

(def %d-proto (javascript-object-make (lit Object) javascript-object-prototype))
(javascript-intrinsic-set! (lit DatePrototype) %d-proto)

(def %d-date? (fn (_ v) (if (javascript-object? v) (eq? (javascript-class v) (lit Date)) #f)))

; thisTimeValue (20.3.4)
(def %d-this
  (fn (_ this) (if (%d-date? this) (javascript-internal this) (javascript-throw-type "this is not a Date object."))))

(def %d-make
  (fn (_ proto t)
    (let ((o (javascript-object-make (lit Date) proto))) (javascript-internal-set! o t) o)))

; The time now, from the wall clock
(def %d-now
  (fn (_)
    (let ((tod (Sys time-of-day)))
      (javascript-add (javascript-mul (first tod) 1000) (int/ (rest tod) 1000)))))

; --- text ------------------------------------------------------------------------

(def %d-week-days (list "Sun" "Mon" "Tue" "Wed" "Thu" "Fri" "Sat"))
(def %d-months (list "Jan" "Feb" "Mar" "Apr" "May" "Jun" "Jul" "Aug" "Sep" "Oct" "Nov" "Dec"))

(def %d-pad (fn (_ width n) (Str8 pad-left width #\0 (Str8 str n))))

; A year as toString writes it: four digits at least, a sign when negative
(def %d-year-text (fn (_ y) (if (int< y 0) (Str8 append "-" (%d-pad 4 (int- 0 y))) (%d-pad 4 y))))

(def %d-date-text
  (fn (_ f)
    (Str8 append (List ref (List ref 3 f) %d-week-days) " " (List ref (List second f) %d-months) " "
      (%d-pad 2 (List third f)) " " (%d-year-text (first f)))))

(def %d-clock-text
  (fn (_ f)
    (Str8 append (%d-pad 2 (List ref 4 f)) ":" (%d-pad 2 (List ref 5 f)) ":" (%d-pad 2 (List ref 6 f)))))

; The local zone at T as toString writes it: GMT-0500 (EST)
(def %d-zone-text
  (fn (_ t)
    (let ((minutes (int/ (%d-offset t) 60000)))
      (let ((a (if (int< minutes 0) (int- 0 minutes) minutes)))
        (Str8 append "GMT" (if (int< minutes 0) "-" "+") (%d-pad 2 (int/ a 60)) (%d-pad 2 (int% a 60))
          " (" (%d-zone-name t) ")")))))

; ToDateString (20.3.4.41.1) and its parts
(def %d-string
  (fn (_ tv)
    (if (javascript-nan? tv) "Invalid Date"
      (let ((f (%d-fields (%d-local tv))))
        (Str8 append (%d-date-text f) " " (%d-clock-text f) " " (%d-zone-text tv))))))

(def %d-iso
  (fn (_ tv)
    (let ((f (%d-fields tv)) (y (%d-fields-year tv)))
      (Str8 append
        (if (if (int< y 0) #t (int< 9999 y)) (Str8 append (if (int< y 0) "-" "+") (%d-pad 6 (if (int< y 0) (int- 0 y) y))) (%d-pad 4 y))
        "-" (%d-pad 2 (int+ (List second f) 1)) "-" (%d-pad 2 (List third f))
        "T" (%d-clock-text f) "." (%d-pad 3 (List ref 7 f)) "Z"))))

(def %d-fields-year (fn (_ tv) (first (%d-fields tv))))

(def %d-utc-string
  (fn (_ tv)
    (if (javascript-nan? tv) "Invalid Date"
      (let ((f (%d-fields tv)))
        (Str8 append (List ref (List ref 3 f) %d-week-days) ", " (%d-pad 2 (List third f)) " "
          (List ref (List second f) %d-months) " " (%d-year-text (first f)) " " (%d-clock-text f) " GMT")))))

; --- parsing (20.3.1.16, then the forms toString and toUTCString write) ----------------

(def %d-digit? (fn (_ b) (if (int< 47 b) (int< b 58) #f)))

; The value of the N digits of S at I, nil when they are not all digits
(def %d-digits
  (fn (_ s i n)
    (if (int< (str-byte-len s) (int+ i n)) ()
      (let ((go (fn (self k v)
                  (if (int= k n) v
                    (let ((b (javascript-byte-at s (int+ i k))))
                      (if (%d-digit? b) (self (int+ k 1) (int+ (int* v 10) (int- b 48))) ()))))))
        (go 0 0)))))

(def %d-byte-is? (fn (_ s i c) (if (int< i (str-byte-len s)) (int= (javascript-byte-at s i) c) #f)))

; The Date Time String Format (20.3.1.16): YYYY, YYYY-MM or YYYY-MM-DD,
; the year six digits after a sign, then THH:mm, :ss and .sss, then Z or
; an offset.  A date alone is UTC; a time without an offset is local.
; nil where S is not in it.
(def %d-parse-iso
  (fn (_ s)
    (let ((n (str-byte-len s)) (b0 (if (int< 0 (str-byte-len s)) (javascript-byte-at s 0) 0)))
      (let ((signed (if (int= b0 43) #t (int= b0 45))))
        (let ((y (if signed (%d-digits s 1 6) (%d-digits s 0 4))) (i (if signed 7 4)))
          (if (null? y) ()
            (if (if signed (if (int= b0 45) (int= y 0) #f) #f) ()
              (let ((year (if (int= b0 45) (int- 0 y) y)))
                (let ((mo (if (%d-byte-is? s i 45) (%d-digits s (int+ i 1) 2) 1)) (i (if (%d-byte-is? s i 45) (int+ i 3) i)))
                  (let ((dd (if (if (null? mo) #f (%d-byte-is? s i 45)) (%d-digits s (int+ i 1) 2) 1)) (i (if (if (null? mo) #f (%d-byte-is? s i 45)) (int+ i 3) i)))
                    (if (if (null? mo) #t (null? dd)) ()
                      (if (if (int< mo 1) #t (if (int< 12 mo) #t (if (int< dd 1) #t (int< 31 dd)))) ()
                        (if (int= i n) (%d-make-date (%d-make-day year (int- mo 1) dd) 0)
                          (%d-parse-iso-time s i n year mo dd))))))))))))))

(def %d-parse-iso-time
  (fn (_ s i n year mo dd)
    (if (not (if (%d-byte-is? s i 84) #t (%d-byte-is? s i 116))) ()
      (let ((h (%d-digits s (int+ i 1) 2)) (m (if (%d-byte-is? s (int+ i 3) 58) (%d-digits s (int+ i 4) 2) ())))
        (if (if (null? h) #t (null? m)) ()
          (let ((i (int+ i 6)))
            (let ((sec (if (%d-byte-is? s i 58) (%d-digits s (int+ i 1) 2) 0)) (i (if (%d-byte-is? s i 58) (int+ i 3) i)))
              (let ((frac (if (%d-byte-is? s i 46) (%d-fraction s (int+ i 1)) (pair 0 i))))
                (let ((ms (first frac)) (i (rest frac)))
                  (if (if (null? sec) #t (null? ms)) ()
                    (if (if (int< 24 h) #t (if (int< 59 m) #t (if (int< 59 sec) #t (if (int= h 24) (not (int= 0 (int+ m (int+ sec ms)))) #f)))) ()
                      (let ((local (%d-make-date (%d-make-day year (int- mo 1) dd) (%d-make-time h m sec ms))))
                        (match
                          ((int= i n) (%d-utc local))
                          ((if (int= (int+ i 1) n) (if (%d-byte-is? s i 90) #t (%d-byte-is? s i 122)) #f) local)
                          ((if (int= (int+ i 6) n) (if (if (%d-byte-is? s i 43) #t (%d-byte-is? s i 45)) (%d-byte-is? s (int+ i 3) 58) #f) #f)
                            (let ((oh (%d-digits s (int+ i 1) 2)) (om (%d-digits s (int+ i 4) 2)))
                              (if (if (null? oh) #t (null? om)) ()
                                (let ((off (int* 60000 (int+ (int* oh 60) om))))
                                  (if (%d-byte-is? s i 43) (javascript-sub local off) (javascript-add local off))))))
                          (#t ()))))))))))))))

; The milliseconds of the fraction's digits at I, its first three counted,
; and the index past them: (MS . I), MS nil when there are none
(def %d-fraction
  (fn (_ s i)
    (let ((go (fn (self k v scale)
                (if (if (int< k (str-byte-len s)) (%d-digit? (javascript-byte-at s k)) #f)
                  (if (int< 0 scale)
                    (self (int+ k 1) (int+ v (int* scale (int- (javascript-byte-at s k) 48))) (int/ scale 10))
                    (self (int+ k 1) v 0))
                  (pair (if (int= k i) () v) k)))))
      (go i 0 100))))

; The other forms, as V8 reads them: words and numbers apart.  A month
; name sets the month; a weekday's name and text in parentheses are
; passed over; GMT, UTC or Z marks UTC, and a signed number after it the
; offset; HH:mm[:ss] is the time; the other numbers are the day and the
; year, or with no month name the month, the day and the year, a number
; past 31 taken for the year.  nil where any word is none of these.
(def %d-month-of
  (fn (_ word)
    (let ((w (Str8 downcase word)))
      (let ((go (fn (self ms k)
                  (if (null? ms) ()
                    (if (if (int< 2 (str-byte-len w)) (str=? (Str8 downcase (first ms)) (Str8 sub 0 3 w)) #f) k (self (rest ms) (int+ k 1)))))))
        (go %d-months 0)))))

(def %d-week-day? (fn (_ word) (List any? (fn (_ d) (if (int< 2 (str-byte-len word)) (str=? (Str8 downcase d) (Str8 downcase (Str8 sub 0 3 word))) #f)) %d-week-days)))

(def %d-letter? (fn (_ b) (if (if (int< 64 b) (int< b 91) #f) #t (if (int< 96 b) (int< b 123) #f))))

(def %d-parse-legacy
  (fn (_ s)
    (let ((n (str-byte-len s)))
      (let ((step (fn (self i st)
                    ; st: (MONTH NUMBERS TIME OFFSET UTC?)
                    (if (not (int< i n)) st
                      (let ((b (javascript-byte-at s i)))
                        (match
                          ((List includes? b (list 32 44 47 9)) (self (int+ i 1) st))
                          ((int= b 40)
                            (let ((close (fn (c k) (if (int< k n) (if (int= (javascript-byte-at s k) 41) (int+ k 1) (c (int+ k 1))) n))))
                              (self (close i) st)))
                          ((if (if (int= b 43) #t (int= b 45)) (List ref 4 st) #f)
                            (let ((j (%d-run-end s (int+ i 1) n %d-digit?)))
                              (let ((v (%d-digits s (int+ i 1) (int- j (int+ i 1)))))
                                (if (null? v) ()
                                  (let ((minutes (if (int< v 100) (int* v 60) (int+ (int* (int/ v 100) 60) (int% v 100)))))
                                    (self j (%d-set-nth 3 st (if (int= b 45) (int- 0 minutes) minutes))))))))
                          ((int= b 45) (self (int+ i 1) st))
                          ((%d-letter? b)
                            (let ((j (%d-run-end s i n %d-letter?)))
                              (let ((w (Str8 sub i (int- j i) s)))
                                (let ((m (%d-month-of w)) (lw (Str8 downcase w)))
                                  (match
                                    ((List any? (fn (_ z) (str=? lw z)) (list "gmt" "utc" "z" "ut"))
                                      (self j (%d-set-nth 3 (%d-set-nth 4 st #t) (if (null? (List ref 3 st)) 0 (List ref 3 st)))))
                                    ((not (null? m)) (if (null? (first st)) (self j (%d-set-nth 0 st m)) ()))
                                    ((%d-week-day? w) (self j st))
                                    ((if (str=? lw "am") #t (str=? lw "pm"))
                                      (let ((tm (List ref 2 st)))
                                        (if (null? tm) ()
                                          (let ((h (first tm)))
                                            (if (int< 12 h) ()
                                              (self j (%d-set-nth 2 st (pair (if (str=? lw "pm") (if (int= h 12) 12 (int+ h 12)) (if (int= h 12) 0 h)) (rest tm)))))))))
                                    (#t ()))))))
                          ((%d-digit? b)
                            (let ((j (%d-run-end s i n %d-digit?)))
                              (let ((v (%d-digits s i (int- j i))))
                                (if (%d-byte-is? s j 58)
                                  (let ((t (%d-time-of s i n)))
                                    (if (null? t) () (self (rest t) (%d-set-nth 2 st (first t)))))
                                  (self j (%d-set-nth 1 st (List append (List ref 1 st) (list v))))))))
                          (#t ())))))))
        (let ((st (step 0 (list () () () () #f))))
          (if (null? st) ()
            (%d-legacy-value (first st) (List ref 1 st) (List ref 2 st) (List ref 3 st))))))))

; ST with field I set to V
(def %d-set-nth (fn (self i st v) (if (int= i 0) (pair v (rest st)) (pair (first st) (self (int- i 1) (rest st) v)))))

(def %d-run-end (fn (self s i n ok?) (if (if (int< i n) (ok? (javascript-byte-at s i)) #f) (self s (int+ i 1) n ok?) i)))

; HH:mm[:ss[.sss]] at I: ((H M S MS) . END), nil when it is not one
(def %d-time-of
  (fn (_ s i n)
    (let ((parts (fn (self k acc)
                   (let ((j (%d-run-end s k n %d-digit?)))
                     (if (int= j k) ()
                       (let ((acc (pair (%d-digits s k (int- j k)) acc)))
                         (if (if (%d-byte-is? s j 58) (int< (List length acc) 3) #f) (self (int+ j 1) acc) (pair (List reverse acc) j))))))))
      (let ((p (parts i ())))
        (if (null? p) ()
          (let ((hms (first p)) (j (rest p)))
            (let ((ms (if (%d-byte-is? s j 46) (%d-fraction s (int+ j 1)) (pair 0 j))))
              (if (null? (first ms)) ()
                (pair (list (first hms) (List second hms) (if (null? (rest (rest hms))) 0 (List third hms)) (first ms))
                      (rest ms))))))))))

(def %d-legacy-value
  (fn (_ month numbers time offset)
    (let ((ymd (match
                 ((not (null? month))
                   (match
                     ((int= (List length numbers) 2)
                       (if (int< 31 (first numbers)) (list (first numbers) month (List second numbers))
                         (list (List second numbers) month (first numbers))))
                     ((int= (List length numbers) 1) (if (int< 31 (first numbers)) (list (first numbers) month 1) ()))
                     (#t ())))
                 ((int= (List length numbers) 3)
                   (if (int< 31 (first numbers))
                     (list (first numbers) (int- (List second numbers) 1) (List third numbers))
                     (list (List third numbers) (int- (first numbers) 1) (List second numbers))))
                 (#t ()))))
      (if (null? ymd) javascript-nan
        (let ((y (first ymd)))
          (let ((year (if (int< y 50) (int+ y 2000) (if (int< y 100) (int+ y 1900) y))))
            (if (if (int< (List second ymd) 0) #t (if (int< 11 (List second ymd)) #t (if (int< (List third ymd) 1) #t (int< 31 (List third ymd))))) javascript-nan
              (let ((tm (if (null? time) (list 0 0 0 0) time)))
                (if (if (int< 24 (first tm)) #t (if (int< 59 (List second tm)) #t (int< 59 (List third tm)))) javascript-nan
                  (let ((t (%d-make-date (%d-make-day year (List second ymd) (List third ymd))
                             (%d-make-time (first tm) (List second tm) (List third tm) (List ref 3 tm)))))
                    (if (null? offset) (%d-utc t) (javascript-sub t (int* offset 60000)))))))))))))

; Date.parse's reading of S, a String: a time value, NaN where it is
; neither form
(def %d-parse
  (fn (_ s)
    (let ((text (javascript-string->utf8 s)))
      (let ((iso (%d-parse-iso text)))
        (%d-clip (if (null? iso) (let ((l (%d-parse-legacy text))) (if (null? l) javascript-nan l)) iso))))))

; --- the constructor (20.3.2) -----------------------------------------------------

; The year argument of the constructor and Date.UTC: 0 to 99 is 1900 on
(def %d-full-year
  (fn (_ y)
    (if (javascript-nan? y) y
      (let ((i (%d-integer y)))
        (if (if (javascript-int? i) (if (int< -1 i) (int< i 100) #f) #f) (int+ 1900 i) y)))))

; The time value of the constructor's or Date.UTC's ARGS, two or more,
; on the local clock or UTC's
(def %d-of-fields
  (fn (_ args)
    (let ((num (fn (_ i default) (if (int< i (%d-count args)) (javascript-to-number (%d-arg args i)) default))))
      (let ((y (num 0 javascript-nan)) (m (num 1 0)) (dt (num 2 1)) (h (num 3 0)) (min (num 4 0)) (s (num 5 0)) (ms (num 6 0)))
        (%d-make-date (%d-make-day (%d-full-year y) m dt) (%d-make-time h min s ms))))))

(def %d-construct
  (fn (_ args nt)
    (let ((proto (javascript-get nt (%d-key "prototype"))))
      (let ((n (%d-count args)))
        (%d-make (if (javascript-object? proto) proto %d-proto)
          (match
            ((int= n 0) (%d-now))
            ((int= n 1)
              (let ((v (first args)))
                (if (%d-date? v) (javascript-internal v)
                  (let ((p (javascript-to-primitive v (lit default))))
                    (if (javascript-string? p) (%d-parse p) (%d-clip (javascript-to-number p)))))))
            (#t (%d-clip (%d-utc (%d-of-fields args))))))))))

(def %d-constructor (javascript-native "Date" 7 (fn (_ this args) (%d-string (%d-now)))))
(javascript-construct-slot-set! %d-constructor (fn (_ args nt) (%d-construct args nt)))
(javascript-define! %d-constructor (%d-key "prototype") %d-proto 0)
(javascript-define! %d-proto (%d-key "constructor") %d-constructor javascript-flags-method)
(javascript-define! javascript-global-object (%d-key "Date") %d-constructor javascript-flags-method)
(javascript-intrinsic-set! (lit Date) %d-constructor)

(javascript-method! %d-constructor "now" 0 (fn (_ this args) (%d-now)))
(javascript-method! %d-constructor "parse" 1 (fn (_ this args) (%d-parse (javascript-to-string (%d-arg args 0)))))
(javascript-method! %d-constructor "UTC" 7
  (fn (_ this args) (%d-clip (%d-of-fields (if (null? args) (list javascript-nan) args)))))

; --- getters (20.3.4.2 to 20.3.4.20) ----------------------------------------------

(def %d-getter!
  (fn (_ name i local)
    (javascript-method! %d-proto name 0
      (fn (_ this args)
        (let ((t (%d-this this))) (%d-field (if local (%d-local t) t) i))))))

(List for-each
  (fn (_ g) (%d-getter! (first g) (List second g) #t) (%d-getter! (List third g) (List second g) #f))
  (list (list "getFullYear" 0 "getUTCFullYear") (list "getMonth" 1 "getUTCMonth") (list "getDate" 2 "getUTCDate")
        (list "getDay" 3 "getUTCDay") (list "getHours" 4 "getUTCHours") (list "getMinutes" 5 "getUTCMinutes")
        (list "getSeconds" 6 "getUTCSeconds") (list "getMilliseconds" 7 "getUTCMilliseconds")))

(javascript-method! %d-proto "getTime" 0 (fn (_ this args) (%d-this this)))
(javascript-method! %d-proto "valueOf" 0 (fn (_ this args) (%d-this this)))
(javascript-method! %d-proto "getTimezoneOffset" 0
  (fn (_ this args)
    (let ((t (%d-this this))) (if (javascript-nan? t) t (javascript-div (javascript-sub t (%d-local t)) 60000)))))

; --- setters (20.3.4.20 to 20.3.4.28) ---------------------------------------------

; A setter's new time value: T, the time value on the local clock or
; UTC's, its fields FIELDS with those from FIRST replaced by ARGS, as many
; as are given up to COUNT
(def %d-set!
  (fn (_ this args from count local)
    (let ((tv (%d-this this)))
      (let ((t (if local (%d-local tv) tv)))
        (let ((f (if (javascript-nan? t) (List repeat 8 javascript-nan) (%d-fields t)))
              (given (List take count (if (null? args) (list javascript-undefined) args))))
          (let ((nums (List map javascript-to-number given)))
            (let ((f (%d-splice f from nums)))
              (let ((v (%d-make-date (%d-make-day (first f) (List second f) (List third f))
                                     (%d-make-time (List ref 4 f) (List ref 5 f) (List ref 6 f) (List ref 7 f)))))
                (let ((u (%d-clip (if local (%d-utc v) v))))
                  (javascript-internal-set! this u)
                  u)))))))))

; F with the fields from FROM replaced by NUMS, the weekday skipped
(def %d-splice
  (fn (_ f from nums)
    (let ((go (fn (self fs i ns)
                (match
                  ((null? fs) ())
                  ((int= i 3) (pair (first fs) (self (rest fs) (int+ i 1) ns)))
                  ((if (int< i from) #t (null? ns)) (pair (first fs) (self (rest fs) (int+ i 1) ns)))
                  (#t (pair (first ns) (self (rest fs) (int+ i 1) (rest ns))))))))
      (go f 0 nums))))

(def %d-setter!
  (fn (_ name from count local)
    (javascript-method! %d-proto name count (fn (_ this args) (%d-set! this args from count local)))))

(List for-each
  (fn (_ s)
    (%d-setter! (first s) (List second s) (List third s) #t)
    (%d-setter! (List ref 3 s) (List second s) (List third s) #f))
  (list (list "setMilliseconds" 7 1 "setUTCMilliseconds") (list "setSeconds" 6 2 "setUTCSeconds")
        (list "setMinutes" 5 3 "setUTCMinutes") (list "setHours" 4 4 "setUTCHours")
        (list "setDate" 2 1 "setUTCDate") (list "setMonth" 1 2 "setUTCMonth")))

; setFullYear and setUTCFullYear (20.3.4.21, 20.3.4.23): a NaN time value is +0
(def %d-set-year!
  (fn (_ this args local)
    (let ((tv (%d-this this)))
      (let ((f (%d-fields (if (javascript-nan? tv) 0 (if local (%d-local tv) tv)))) (nums (List map javascript-to-number (List take 3 (if (null? args) (list javascript-undefined) args)))))
        (let ((f (%d-splice f 0 nums)))
          (let ((v (%d-make-date (%d-make-day (first f) (List second f) (List third f))
                                 (%d-make-time (List ref 4 f) (List ref 5 f) (List ref 6 f) (List ref 7 f)))))
            (let ((u (%d-clip (if local (%d-utc v) v))))
              (javascript-internal-set! this u)
              u)))))))

(javascript-method! %d-proto "setFullYear" 3 (fn (_ this args) (%d-set-year! this args #t)))
(javascript-method! %d-proto "setUTCFullYear" 3 (fn (_ this args) (%d-set-year! this args #f)))

(javascript-method! %d-proto "setTime" 1
  (fn (_ this args)
    (%d-this this)
    (let ((v (%d-clip (javascript-to-number (%d-arg args 0))))) (javascript-internal-set! this v) v)))

; --- strings (20.3.4.35 to 20.3.4.45) ---------------------------------------------

(javascript-method! %d-proto "toString" 0 (fn (_ this args) (%d-string (%d-this this))))
(javascript-method! %d-proto "toDateString" 0
  (fn (_ this args)
    (let ((tv (%d-this this))) (if (javascript-nan? tv) "Invalid Date" (%d-date-text (%d-fields (%d-local tv)))))))
(javascript-method! %d-proto "toTimeString" 0
  (fn (_ this args)
    (let ((tv (%d-this this)))
      (if (javascript-nan? tv) "Invalid Date" (Str8 append (%d-clock-text (%d-fields (%d-local tv))) " " (%d-zone-text tv))))))
(javascript-method! %d-proto "toUTCString" 0 (fn (_ this args) (%d-utc-string (%d-this this))))
(javascript-method! %d-proto "toISOString" 0
  (fn (_ this args)
    (let ((tv (%d-this this))) (if (javascript-nan? tv) (javascript-throw-range "Invalid time value") (%d-iso tv)))))

; The locale forms are implementation-defined (20.3.4.38 to 20.3.4.40): here the plain ones
(javascript-define! %d-proto (%d-key "toLocaleString") (javascript-get %d-proto (%d-key "toString")) javascript-flags-method)
(javascript-define! %d-proto (%d-key "toLocaleDateString") (javascript-get %d-proto (%d-key "toDateString")) javascript-flags-method)
(javascript-define! %d-proto (%d-key "toLocaleTimeString") (javascript-get %d-proto (%d-key "toTimeString")) javascript-flags-method)

; Date.prototype.toJSON (20.3.4.37)
(javascript-method! %d-proto "toJSON" 1
  (fn (_ this args)
    (let ((o (javascript-to-object this)))
      (let ((tv (javascript-to-primitive o (lit number))))
        (if (if (float? tv) (not (javascript-finite? tv)) #f) javascript-null
          (let ((f (javascript-get o (%d-key "toISOString"))))
            (if (javascript-callable? f) (javascript-call f o ())
              (javascript-throw-type "toISOString is not a function"))))))))

; Date.prototype[Symbol.toPrimitive] (20.3.4.45)
(javascript-define! %d-proto javascript-symbol-to-primitive
  (javascript-native "[Symbol.toPrimitive]" 1
    (fn (_ this args)
      (unless (javascript-object? this) (javascript-throw-type "Date.prototype [ @@toPrimitive ] called on non-object"))
      (let ((hint (%d-arg args 0)))
        (match
          ((if (javascript-string? hint) (List any? (fn (_ h) (str=? h (javascript-string->utf8 hint))) (list "string" "default")) #f) (javascript-ordinary-to-primitive this (lit string)))
          ((if (javascript-string? hint) (str=? (javascript-string->utf8 hint) "number") #f) (javascript-ordinary-to-primitive this (lit number)))
          (#t (javascript-throw-type "Invalid hint"))))))
  4)

; --- Annex B (B.2.4) ----------------------------------------------------------------

(javascript-method! %d-proto "getYear" 0
  (fn (_ this args) (let ((y (%d-field (%d-local (%d-this this)) 0))) (if (javascript-nan? y) y (int- y 1900)))))
(javascript-method! %d-proto "setYear" 1
  (fn (_ this args)
    (let ((tv (%d-this this)))
      (let ((t (if (javascript-nan? tv) 0 (%d-local tv))) (y (javascript-to-number (%d-arg args 0))))
        (if (javascript-nan? y) (do (javascript-internal-set! this javascript-nan) javascript-nan)
          (let ((f (%d-fields t)))
            (let ((v (%d-clip (%d-utc (%d-make-date (%d-make-day (%d-full-year y) (List second f) (List third f)) (%d-within-day t))))))
              (javascript-internal-set! this v)
              v)))))))
(javascript-define! %d-proto (%d-key "toGMTString") (javascript-get %d-proto (%d-key "toUTCString")) javascript-flags-method)

(provide javascript/date)
