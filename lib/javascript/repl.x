; # x-javascript -- JavaScript on x-lang
;
; ## lib/javascript/repl.x -- the prompt and the batch run
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; The prompt is node's: "> ", each entry run as a Script and its completion
; value shown, an entry the parser ran out of continued under "... ", and
; an error shown as Uncaught and what was thrown.  The jobs an entry queued
; run after it is shown, and a promise they leave rejected without a
; handler is shown as Uncaught and its reason.
;
; With -f, x.sh puts the program's text on the stream after the call of
; main, the user's standard input on descriptor 3: the batch run reads the
; text, gives the program descriptor 3 as its standard input, runs the jobs
; it queued, and exits 1 when an error leaves the program or a promise is
; left rejected without a handler, its text on standard error.

(module javascript/repl)
(import x/type/list)
(import x/type/str)
(import x/type/err)
(import x/type/io)
(import x/sys/file)
(import x/sys/stream)
(import x/sys/posix)
(import x/repl/line)
(import x/repl/lang)
(import x/core/doors int= char->int str-byte-len)
(import javascript/script javascript-run javascript-run-input javascript-uncaught-text javascript-run-queued)
(import javascript/console javascript-inspect)
(import javascript/object javascript-undefined?)

; descriptors 1 and 2 are the tops of the session's output and error stacks
(def %r-out
  (fn (_ fd text)
    (File write (if (int= fd 1) (Stream output-fd) (Stream error-fd)) text (str-byte-len text))))

; Did the parser reach the end of the text with the entry still open?
(def %r-unfinished?
  (fn (_ e)
    (guard (_ #f)
      (if (eq? (Err label e) (lit js-syntax)) (str=? (Err text e) "Unexpected end of input") #f))))

; One entry, TEXT the lines read so far
(def %r-entry
  (fn (self text)
    (let ((outcome (guard (e (pair (lit error) e)) (pair (lit value) (javascript-run text)))))
      (if (eq? (first outcome) (lit value))
        (%r-out 1 (Str8 append (javascript-inspect (rest outcome)) "\n"))
        (if (%r-unfinished? (rest outcome))
          (let ((more (Line read "... " text)))
            (if (str? more) (self (Str8 append text "\n" more)) ()))
          (%r-out 1 (Str8 append (javascript-uncaught-text (rest outcome) text) "\n")))))))

; The seam the line editor calls with a finished line
(def javascript-eval-line
  (fn (_ line)
    (unless (int= (str-byte-len line) 0)
      (%r-entry line)
      (List for-each (fn (_ text) (%r-out 1 (Str8 append text "\n"))) (javascript-run-queued)))
    ()))

; The seam a caller with no prompt runs a source through (Lang run,
; run-input): the source is on the reader's input, and it is run as a Script
; from where the reader is to the end of the input or its closing fence.
; The answer is the Script's completion value as it is, the object and not
; its text; nothing is printed but what the Script prints.  The jobs it
; queued run before the answer, and a promise they leave rejected without a
; handler is told on standard error, as the batch run tells it.
(def javascript-eval-input
  (fn (_)
    (let ((v (javascript-run-input)))
      (List for-each (fn (_ text) (%r-out 2 (Str8 append text "\n"))) (javascript-run-queued))
      v)))

; V, the answer of a source run with no prompt, shown as the prompt shows a
; value.  undefined, the value of a source that ends in a declaration or a
; call for its effect, shows nothing.
(def javascript-repl-print
  (fn (_ v)
    (unless (javascript-undefined? v) (%r-out 1 (Str8 append (javascript-inspect v) "\n")))
    ()))

(def javascript-repl-register!
  (fn (_)
    (Lang register! "javascript"
      (list (pair (lit %repl-prompt) "> ")
            (pair (lit %repl-prompt-more) "... ")
            (pair (lit %repl-print) javascript-repl-print)
            (pair (lit %repl-paint) ())
            (pair (lit %repl-complete) ())
            (pair (lit %repl-eval-line) javascript-eval-line)
            (pair (lit %repl-eval-input) javascript-eval-input)))))

; Whether this lang owns the session: the wrapper names the first -l in
; %lang-lead; a wrapper older than the seam binds nothing, and the answer
; then is yes.
; lint-known: %lang-lead
(def javascript-leads?
  (fn (_) (guard (_ #t) (str=? %lang-lead "javascript"))))

; --- the batch run ------------------------------------------------------------------

; A line of the stream, 'eof at its end
(def %r-line
  (fn (_)
    (let ((go (fn (self acc)
                (let ((c (Io read-char)))
                  (if (null? c)
                    (if (null? acc) (lit eof) (bytes->str (List reverse acc)))
                    (if (= (char->int c) 10) (bytes->str (List reverse acc))
                      (self (pair (char->int c) acc))))))))
      (go ()))))

; The program's text: the stream's lines, the rest of main's own line left out
(def %r-source
  (fn (_)
    (let ((lines ((fn (self acc) (let ((l (%r-line))) (if (eq? l (lit eof)) (List reverse acc) (self (pair l acc))))) ())))
      (Str8 append
        (Str8 join "\n" (if (if (pair? lines) (= (str-byte-len (first lines)) 0) #f) (rest lines) lines))
        "\n"))))

(def javascript-batch
  (fn (_)
    (let ((src (%r-source)))
      (guard (_ ()) (do (Sys dup2 3 0) (Sys close 3)))
      (guard (e (do (%r-out 2 (Str8 append (javascript-uncaught-text e src) "\n")) (Sys exit 1)))
        (let ((unhandled (do (javascript-run src) (javascript-run-queued))))
          (unless (null? unhandled)
            (%r-out 2 (Str8 append (first unhandled) "\n"))
            (Sys exit 1))))
      (Sys exit 0))))

(provide javascript/repl javascript-eval-line javascript-eval-input javascript-repl-print javascript-repl-register! javascript-leads? javascript-batch)
