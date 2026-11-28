Source text to tokens (`lib/javascript/lex.x`), clause 11 of ECMA-262 6th
edition.  Every byte belongs to a token, so each token knows where it starts.

## lex tokens

### names, punctuators and numbers

```x
(%seq (write (%js-tokens "let x = a.b + 42;")) (newline))
```
---
    (('name "let") ('name "x") ('punct "=") ('name "a") ('punct ".") ('name "b") ('punct "+") ('number "42") ('punct ";"))

### the longest punctuator wins

```x
(%seq (write (%js-tokens "a>>>=b===c!==d=>e...f")) (newline))
```
---
    (('name "a") ('punct ">>>=") ('name "b") ('punct "===") ('name "c") ('punct "!==") ('name "d") ('punct "=>") ('name "e") ('punct "...") ('name "f"))

### the numeric literals of 11.8.3

```x
(%seq (write (%js-tokens "1 1.5 .5 1e3 2.5E-3 0x1F 0o17 0b101 1.")) (newline))
```
---
    (('number "1") ('number "1.5") ('number ".5") ('number "1e3") ('number "2.5E-3") ('number "0x1F") ('number "0o17") ('number "0b101") ('number "1."))

### strings in either quote, escapes kept raw

```x
(%seq (write (%js-tokens "'a\\'b' \"c\\\"d\"")) (newline))
```
---
    (('string "'a\\'b'") ('string "\"c\\\"d\""))

### a template is one token, its substitutions inside it

```x
(%seq (write (%js-tokens "`a${ {b:`c`}.b }d` + 1")) (newline))
```
---
    (('template "`a${ {b:`c`}.b }d`") ('punct "+") ('number "1"))

## lex lines

### comments are dropped, a newline is flagged on the next token

```x
(%seq (write (%js-tokens "a // one\nb /* two */ c /* three\n */ d")) (newline))
```
---
    (('name "a") ('nl) ('name "b") ('name "c") ('nl) ('name "d"))

### offsets count every byte

```x
(%seq (write (%js-offsets "a  +\n b")) (newline))
```
---
    (0 3 6 7)

## lex regular expressions

### a regular expression read from its offset: body, flags, length

```x
(%seq (write (javascript-regex-at "x = /a[/]\\//gi.test(y)" 4)) (newline))
```
---
    ("a[/]\\/" "gi" 10)
