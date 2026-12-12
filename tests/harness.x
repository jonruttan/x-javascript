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
