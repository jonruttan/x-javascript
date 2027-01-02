# A source on the reader's input

A Script is run from the reader's input stack (`javascript-run-input`, the
lang's `%repl-eval-input`): the tokens are taken off the descriptor as the
parse reaches them, and no text of the source is held. `%js-in` writes its
text to a file and runs it that way; each expectation is what `%js` prints
for the same text.

## statements

### a Script is parsed and run from the input

```x
(%js-in "var a = 6;\nconsole.log(a * 7);\n")
```
---
```output
42
```

### a line terminator ends a statement, and a comment holding one does

```x
(%js-in "var a = 1\nvar b = 2 /* over\n a line */ var c = 3\nconsole.log(a + b + c)\n")
```
---
```output
6
```

### a template and its substitutions are one token

```x
(%js-in "var n = 2;\nconsole.log(`a${n + 1}b\n${`c${n}`}`);\n")
```
---
```output
a3b
c2
```

### a source that ends with no line terminator is read to its end

```x
(%js-in "console.log(1 + 2)")
```
---
```output
3
```

## regular expressions

### a / where an expression starts begins a literal, and elsewhere divides

```x
(%js-in "console.log(/a+/.test('caat'), 'x/y'.split(/\\//).length, 8 / 2 / 2);\n")
```
---
```output
true 2 2
```

### a literal the parser looked ahead across is read again as one

```x
(%js-in "var r = (/b\"/.test('ab\"'));\nconsole.log(r, 'after');\n")
```
---
```output
true after
```

### a literal with flags, then a division on the same line

```x
(%js-in "var m = 'AbA'.replace(/a/gi, 'x'), d = 9 / 3;\nconsole.log(m, d);\n")
```
---
```output
xbx 3
```

## errors

### a syntax error names its line and column

```x
(%js-in "var a = 1;\nvar x = ;\n")
```
---
```output
Uncaught SyntaxError: Unexpected token ; (2:9)
```

### an error thrown by the Script leaves the run

```x
(%js-in "console.log('before');\nthrow new TypeError('no');\n")
```
---
```output
before
Uncaught TypeError: no
```

## a source longer than the reader's buffer

### 1,400 statements over 70,000 bytes

```x
(%js-in
  (Str8 append "var s = 0;\n"
    ((fn (self i acc)
       (if (= i 0) acc
         (self (- i 1) (Str8 append acc "s += 1; // 0123456789012345678901234567890123456789\n"))))
     1400 "")
    "console.log(s);\n"))
```
---
```output
1400
```

## a block of a larger source

### blocks under a closing fence share one realm, and the reader goes on past each

```x
(do
  (def %ji-doc
    (fn (self)
      (let ((l (Reader line)))
        (if (Reader eof? l) ()
          (do
            (if (str=? l "~~~javascript")
              (let ((v (Reader with-fence "~~~" (fn (_) (Lang run-input "javascript")))))
                (Reader line)
                (%js-write (Str8 append (javascript-inspect v) "\n")))
              (%js-write (Str8 append l "\n")))
            (self))))))
  (%js-source "Title\n~~~javascript\nvar n = (/b\"/.test('ab\"')) ? 20 : 1;\nn + 1\n~~~\nBetween.\n~~~javascript\nn * 2\n~~~\nEnd.\n"
    (fn (_) (%ji-doc)))
  ())
```
---
```output
Title
21
Between.
40
End.
```

## the value shown with no prompt

`%js-shown` runs its text from the input through the lang's seams and shows
the answer with the lang's `%repl-print`, as a notebook does.

### a value is shown as the prompt shows one

```x
(do
  (%js-shown "var xs = [1, 2, 3];\nxs.map(x => x * 2)\n")
  (%js-shown "'a' + 1")
  (%js-shown "({a: 1, b: 'two'})"))
```
---
```output
[ 2, 4, 6 ]
'a1'
{ a: 1, b: 'two' }
```

### undefined shows nothing, and null, false, 0 and the empty string are shown

```x
(do
  (%js-shown "var n = 6;")
  (%js-shown "console.log(n * 7);")
  (%js-shown "null")
  (%js-shown "false")
  (%js-shown "0")
  (%js-shown "''"))
```
---
```output
42
null
false
0
''
```

### a value is shown on the output stream, after what its jobs print

Nothing is shown while the Script runs; the file's text is shown after
`shown:`.

```x
(%seq (import x/sys/stream)
  (let ((t (File temp "/tmp/x-spec-js-shown-")))
    (File close (first t))
    (Stream with-file (rest t)
      (fn (_) (%js-shown "Promise.resolve(1).then(v => console.log('job', v));\n7")))
    (display "shown:\n")
    (display (File read-all (rest t)))
    (File unlink (rest t))
    ()))
```
---
```output
shown:
job 1
7
```
