; # x-javascript -- JavaScript on x-lang
;
; ## lib/javascript/run.x -- the entry
;
; @description ECMAScript 2015, its programs printing through node's console:
;   `x -l javascript` is a prompt, `x -l javascript -f prog.js` runs a file.
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
;     ., .,
;     {O,O}
;     (   )
;      " "
;
; This file contains no path literals.  x.sh boots the dialect bundle.xon
; declares, arms this bundle's lib/ with import-path!, imports this module
; and calls its main, and appends the launcher when no -f was given.
; Importing this module sets JavaScript up and starts nothing: the lang is
; registered, and the prompt is made its own when it leads the session.

(module javascript/run)
(import x/repl/lang)
(import javascript/version javascript-version)
(import javascript/repl javascript-leads? javascript-repl-register! javascript-batch)

(javascript-repl-register!)

(when (javascript-leads?)
  (set! %lang-name "JavaScript")
  (set! %lang-version javascript-version)
  (Lang use! "javascript"))

; With -f, x.sh binds %batch? and puts the program after the call of main
(def main
  (fn (_)
    (when (javascript-leads?)
      (when (guard (_ #f) %batch?) (javascript-batch)))))

(provide javascript/run main)
