; # x-javascript -- JavaScript on x-lang
;
; ## lib/javascript/bytes.x -- a text's bytes as integers
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)


(module javascript/bytes)
(import x/core/doors str-byte-ref char->int)

; (javascript-byte-at S I) -- byte I of S as an integer: the door answers a
; character
(def javascript-byte-at (fn (_ s i) (char->int (str-byte-ref s i))))

(provide javascript/bytes javascript-byte-at)
