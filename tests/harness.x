; # x-javascript -- JavaScript on x-lang
;
; ## tests/harness.x -- what the spec harness adds to the dialect
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; The bundle kit's generator writes tests/lib/harness.gen.x: the dialect
; bundle.xon declares, the bundle's lib/ on the import path, then this file.
(import x/type/list)
(import x/type/str)
(import x/type/vector)
(import javascript/lex javascript-lex javascript-regex-at)

; SRC's tokens as (TAG TEXT) pairs, a newline before a token shown as a
; (nl) entry ahead of it, the end left out
(def %js-tokens
  (fn (_ src)
    (List fold
      (fn (_ acc r)
        (if (eq? (Vector ref 0 r) (lit eof)) acc
          (List append acc
            (List append (if (Vector ref 3 r) (list (list (lit nl))) ())
              (list (list (Vector ref 0 r) (Vector ref 1 r)))))))
      () (Vector ->list (javascript-lex src)))))

; Each token's offset in SRC
(def %js-offsets
  (fn (_ src) (List map (fn (_ r) (Vector ref 2 r)) (Vector ->list (javascript-lex src)))))

(import x/sys/file)
(import x/core/doors str-byte-len)
(import javascript/script javascript-run javascript-uncaught-text javascript-run-queued)
(import javascript/console javascript-inspect)

; Text on descriptor 1, the road console.log takes, so the two keep their order
(def %js-write (fn (_ text) (File write 1 text (str-byte-len text))))

; The jobs queued run, then Uncaught and its reason for each promise they
; left rejected without a handler
(def %js-jobs
  (fn (_) (List for-each (fn (_ text) (%js-write (Str8 append text "\n"))) (javascript-run-queued))))

; SRC run as a Script: what it prints, then Uncaught and what was thrown if
; an error left it, then what its jobs print
(def %js
  (fn (_ src)
    (guard (e (%js-write (Str8 append (javascript-uncaught-text e src) "\n")))
      (javascript-run src))
    (%js-jobs)
    ()))

; SRC run, its completion value shown as the prompt shows it, then what its
; jobs print
(def %js-value
  (fn (_ src)
    (%js-write
      (Str8 append (guard (e (javascript-uncaught-text e src)) (javascript-inspect (javascript-run src))) "\n"))
    (%js-jobs)
    ()))

(import x/reader/reader)
(import x/repl/lang)
; Read out of its module and not imported: an import here would bind the
; name for the whole session, and hide a module that uses it without
; importing it.
(def %js-run-input (eval (lit javascript-run-input) (Module env (lit javascript/script))))
(import javascript/repl javascript-repl-register!)
(javascript-repl-register!)

; SRC written to a fresh file and F called with the file as the reader's
; input; the file removed
(def %js-source
  (fn (_ src f)
    (let ((t (File temp "/tmp/x-spec-javascript-")))
      (File close (first t))
      (File write-all (rest t) src)
      (let ((r (guard (e (do (File unlink (rest t)) (error e)))
                 (Reader with-file (rest t) f))))
        (File unlink (rest t))
        r))))

; SRC run as %js runs it, but as a source on the reader's input: the tokens
; are taken off the file as the parse reaches them
(def %js-in
  (fn (_ src)
    (guard (e (%js-write (Str8 append (javascript-uncaught-text e src) "\n")))
      (%js-source src (fn (_) (%js-run-input))))
    (%js-jobs)
    ()))

; SRC run on the reader's input through the lang's seams, its answer shown
; by the lang's printer
(def %js-shown
  (fn (_ src)
    (let ((v (%js-source src (fn (_) (Lang run-input "javascript")))))
      ((rest (List find (fn (_ r) (eq? (first r) (lit %repl-print))) (Lang get "javascript"))) v))
    ()))
