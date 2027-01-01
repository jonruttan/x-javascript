; # x-javascript -- JavaScript on x-lang
;
; ## lib/javascript/script.x -- source text run as a Script
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; ScriptEvaluation (15.1.7) in the one realm: the text parsed, compiled to
; an x form and evaluated.  The global object, its built-ins and its
; console are made when this module is loaded.

(module javascript/script)
(import x/type/list)
(import x/type/str)
(import x/type/err)
(import x/core/doors int+ int- int< int= str-byte-len)
(import javascript/bytes javascript-byte-at)
(import javascript/parse javascript-parse javascript-parse-input)
(import javascript/compile javascript-compile-script)
(import javascript/object javascript-object? javascript-class)
(import javascript/runtime javascript-error-value javascript-to-string)
(import javascript/string javascript-string->utf8)
(import javascript/builtins)
(import javascript/iterators)
(import javascript/generator)
(import javascript/collections)
(import javascript/reflect)
(import javascript/proxy)
(import javascript/regexp)
(import javascript/date)
(import javascript/promise javascript-run-jobs)
(import javascript/json)
(import javascript/console javascript-inspect)

; (javascript-run SRC) -- SRC, UTF-8 text, run as a sloppy-mode Script: its
; completion value
(def javascript-run
  (fn (_ src)
    (let ((parsed (javascript-parse src #f)))
      (eval (javascript-compile-script (first parsed) (rest parsed))))))

; (javascript-run-input) -- the source the reader's input is on, to its end
; or its closing fence, run as a sloppy-mode Script: its completion value.
; The tokens are taken off the input as the parse reaches them
; (javascript-parse-input); no text of the source is held.
(def javascript-run-input
  (fn (_)
    (let ((parsed (javascript-parse-input #f)))
      (eval (javascript-compile-script (first parsed) (rest parsed))))))

; The line and column, from 1, of byte OFFSET of SRC
(def %s-position
  (fn (_ src offset)
    (let ((go (fn (self i line start)
                (if (int< i offset)
                  (if (int= (javascript-byte-at src i) 10) (self (int+ i 1) (int+ line 1) (int+ i 1)) (self (int+ i 1) line start))
                  (Str8 append (Str8 str line) ":" (Str8 str (int+ (int- offset start) 1)))))))
      (go 0 1 0))))

(def %s-js-labels (list (lit js-throw) (lit js-type) (lit js-range) (lit js-reference) (lit js-syntax)))

; Uncaught and the value V, an Error as its name and message
(def %s-thrown-text
  (fn (_ v)
    (Str8 append "Uncaught "
      (if (if (javascript-object? v) (eq? (javascript-class v) (lit Error)) #f)
        (guard (_ (javascript-inspect v)) (javascript-string->utf8 (javascript-to-string v)))
        (javascript-inspect v)))))

; (javascript-uncaught-text E SRC) -- what node's prompt says of the error E
; that left a run of SRC: Uncaught and the value thrown, an Error as its
; name and message.  A syntax error from the parser names where in SRC it
; is; an error from x-lang itself, a defect here, names its label.
(def javascript-uncaught-text
  (fn (_ e src)
    (let ((label (guard (_ ()) (Err label e))))
      (match
        ((not (List includes? label %s-js-labels))
         (Str8 append "x-javascript internal error: " (Str8 str label) ": "
           (guard (_ "") (let ((m (Err text e))) (if (str? m) m (Str8 str m))))))
        ((if (eq? label (lit js-syntax)) (number? (e data)) #f)
         (Str8 append "Uncaught SyntaxError: " (Err text e) " (" (%s-position src (e data)) ")"))
        ; a source on the reader's input has no text to count in: the
        ; parser's place is the line and column already
        ((if (eq? label (lit js-syntax)) (pair? (e data)) #f)
         (Str8 append "Uncaught SyntaxError: " (Err text e)
           " (" (Str8 str (first (e data))) ":" (Str8 str (rest (e data))) ")"))
        (#t (%s-thrown-text (javascript-error-value e)))))))

; What node's prompt says of a promise left rejected with REASON and without
; a handler: an Error as a thrown one; any other value as the error node
; makes of it
(def %s-unhandled-text
  (fn (_ reason)
    (if (if (javascript-object? reason) (eq? (javascript-class reason) (lit Error)) #f)
      (%s-thrown-text reason)
      (Str8 append "Uncaught UnhandledPromiseRejection: This error originated either by throwing inside of an async"
        " function without a catch block, or by rejecting a promise which was not handled with .catch()."
        " The promise rejected with the reason \""
        (guard (_ (javascript-inspect reason)) (javascript-string->utf8 (javascript-to-string reason)))
        "\"."))))

; (javascript-run-queued) -- the queued jobs run (8.4): what node's prompt
; says of each promise rejected meanwhile and left without a handler
(def javascript-run-queued
  (fn (_) (List map (fn (_ v) (%s-unhandled-text v)) (javascript-run-jobs))))

(provide javascript/script javascript-run javascript-run-input javascript-uncaught-text javascript-run-queued)
