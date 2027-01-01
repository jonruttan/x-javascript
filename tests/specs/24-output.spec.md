# Output on the session's stream

`console.log` and its peers write to the output the session is on:
descriptor 1, or the one a caller has put in its place (`Stream with-fd`,
`Stream with-file`). What a block prints is captured by redirecting the
stream for the length of its run, and none of it is held in memory.
`console.error` and `console.warn` write to descriptor 2 as they did.

## a redirected stream

### what a Script logs goes where the stream points

The Script runs with the stream on a file. Nothing is shown while it runs;
the file's text is shown after `shown:`.

```x
(%seq (import x/sys/stream)
  (let ((t (File temp "/tmp/x-spec-js-out-")))
    (File close (first t))
    (Stream with-file (rest t)
      (fn (_) (%js-in "console.log(6 * 7);\nconsole.info('two');\n")))
    (display "shown:\n")
    (display (File read-all (rest t)))
    (File unlink (rest t))
    ()))
```
---
```output
shown:
42
two
```

### the stream is the session's again when the run is done

```x
(%js-in "console.log('after');\n")
```
---
```output
after
```

## a stream on the error stack

### what a Script reports as an error goes where the error stream points

`console.log` is shown as it runs; `console.error` goes to the file pushed
on the error stack, whose text is shown after `errors:`.

```x
(let ((t (File temp "/tmp/x-spec-js-err-")))
  (File close (first t))
  (Stream with-error-file (rest t)
    (fn (_) (%js-in "console.log('out');\nconsole.error('bad');\nconsole.warn('worse');\n")))
  (display "errors:\n")
  (display (File read-all (rest t)))
  (File unlink (rest t))
  ())
```
---
```output
out
errors:
bad
worse
```
