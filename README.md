# x-javascript — JavaScript on x-lang

JavaScript on [x-lang](https://github.com/jonruttan/x-lang), loaded as a
lang: ECMA-262 6th edition (ECMAScript 2015) first, its programs printing
through node's `console`.

    x -l javascript                 # a prompt, node's: > and ...
    x -l javascript -f prog.js      # prog.js run as a Script

    > [1, 2, 3].map(x => x * 2)
    [ 2, 4, 6 ]

## Status

Pre-release: no release has been cut. Paired with x-lang v0.73.0
(`bundle.xon` is the checkable row).

Of ES2015 so far:

- **Source text.** The lexical grammar of clause 11: every punctuator,
  numeric literals (`0x`, `0o`, `0b`, legacy octal outside strict code),
  string escapes (`\u{...}` included), template literals, tagged ones with their frozen
  template object included, comments,
  automatic semicolon insertion and its restricted productions.
- **Values.** undefined, null, Boolean, Number and String, a String's
  units UTF-16. A Number is an x integer while it is one exactly, a
  double otherwise; -0, NaN and the infinities are doubles.
- **Statements.** `var`, `let` and `const` with the temporal dead zone,
  a `let` loop binding each iteration afresh; `if`, `for`, `for-in`,
  `while`, `do`, `switch`, labels with `break` and `continue`, `try`,
  `catch` and `finally`, `throw`, `"use strict"`.
- **Functions.** Declarations hoisted, expressions, arrows with the
  enclosing `this`, default and rest parameters, spread arguments and
  array elements, `arguments`, `new`, and names given by bindings and
  keys.
- **Objects.** Literals with shorthand, computed keys, methods, getters
  and setters; prototypes; property attributes.
- **Destructuring.** Array and object patterns in declarations,
  parameters, catch clauses and assignments: defaults, holes, rests,
  computed keys, nesting.
- **Classes.** Declarations and expressions, `extends` (a built-in
  among them, or `null`), `super` calls and `super` properties,
  accessors, static and computed members; `new.target` in a constructor,
  a plain function and the arrows inside them.
- **Iteration.** `Symbol`, with `Symbol.iterator` and
  `Symbol.toStringTag`; the iteration protocol under `for-of`, spread
  and array patterns, an iterator left early closed through its
  `return`; the Array and String iterators, `Array.from`, `Array.of`.
- **Generators.** Generator functions, expressions and methods, `yield`
  and `yield*`, and generator objects' `next`, `return` and `throw`.  A
  generator's body compiles to continuation-passing forms, so a
  suspended generator holds closures, not a copy of the stack; each step
  the driver takes collects the heap.
- **Map and Set.** Keys compared as SameValueZero, entries in the order
  they were added, and iterators and `forEach` that see entries deleted
  or added while they run.  A key is found through a `Dict`, by its
  contents or, for an object or a Symbol, by its address.
- **WeakMap and WeakSet.** Object keys only, as ES2015 has it.  An entry
  is kept on its key object, so it goes when the key does; neither can be
  iterated or counted.
- **Promise.** The constructor, `then`, `catch`, `Promise.resolve`,
  `reject`, `all` and `race`, subclasses through `Symbol.species`, and
  the job queue: the jobs a Script or a prompt entry queues run after it,
  in order.  A promise still rejected without a handler once they have
  run is reported as node's prompt reports it.
- **Proxy.** The constructor and `Proxy.revocable`, every trap but the
  withdrawn `enumerate`, what a trap answers held to ES2015's invariants
  with V8's TypeErrors; a proxy of an array is one to `Array.isArray`,
  `concat` and `JSON.stringify`.
- **JSON.** `parse` with a reviver, its SyntaxErrors worded as V8's;
  `stringify` with a replacer function or array, a gap, `toJSON`, lone
  surrogates escaped, and V8's TypeError naming the path around a
  circular structure.
- **Well-known symbols.** All eleven, and what asks for them:
  `Symbol.hasInstance` under `instanceof`, `Symbol.toPrimitive` in every
  conversion, `Symbol.species` where `map`, `filter`, `slice` and
  `concat` make an array, `Symbol.isConcatSpreadable` in `concat`, and
  `Symbol.split`, `replace`, `match` and `search` in String's methods of
  those names; `Array.prototype[Symbol.unscopables]`.
- **Built-ins.** `Object` (`keys`, `create`, `defineProperty`,
  `defineProperties`, `getOwnPropertyDescriptor`, `getOwnPropertyNames`,
  `getOwnPropertySymbols`, `getPrototypeOf`, `setPrototypeOf`, `assign`,
  `is`, `preventExtensions`, `freeze`, `seal`, `isFrozen`, `isSealed`), a
  String object's units as its own index properties, `Function.prototype` (`call`,
  `apply`, `bind`), `Boolean`, `Number` with every ES2015 function and
  constant (`toFixed`, `toExponential` and `toPrecision` rounding the
  double's exact value, `toString` with a radix as V8 writes it), `Math`
  with every ES2015 function and constant (`fround`, `hypot`, `imul`,
  `clz32`, `cbrt`, the hyperbolics among them), `String` with every
  ES2015 method but `normalize` and `localeCompare` (`fromCodePoint`, `raw`,
  `codePointAt`, `startsWith`, `endsWith`, `includes`, `repeat`,
  `lastIndexOf`, and Annex B's `substr`), `Array` with every ES2015 method (`from` and `of`
  constructing through a subclass, `splice`, `find`, `findIndex`, `fill`,
  `copyWithin`, `lastIndexOf`, `reduceRight` among them), the `Error`
  constructors, `Reflect` with every ES2015 function but the withdrawn
  `enumerate`, `RegExp` (literals, the constructor, `exec`, `test`,
  `lastIndex`, the flag and `source` accessors, `toString`, the g, i, m,
  u and y flags, run by a backtracking matcher of its own, and the
  `Symbol.match`, `Symbol.replace`, `Symbol.search` and `Symbol.split`
  methods String's `match`, `replace`, `search` and `split` ask), `Date`
  with every ES2015 method and Annex B's `getYear`, `setYear` and
  `toGMTString` (local time in the C library's zone, so TZ chooses it;
  `Date.parse` reading the ISO form and the forms `toString` and
  `toUTCString` write), `parseInt`,
  `parseFloat`, `isNaN`, `isFinite`.
- **console.** `log`, `info`, `debug`, `error` and `warn`, formatting as
  node's `util.format` and `util.inspect` do with their defaults: depth
  2, 80 columns, arrays in columns, `[Circular *1]`, `%s %d %i %f %O %c`.

Not yet: `Promise.prototype.finally` and the
later combinators, timers, `super` in an object literal's methods, typed arrays, a match's `groups` and named groups, modules, `with`; the
Unicode and locale tables behind `normalize`, `localeCompare`, case
mapping past ASCII and a Number's `toLocaleString`.

Where it differs from node:

- **Errors** carry no stack, so an Error prints as node prints one
  without a stack: `[RangeError: bad]`. An error that leaves a Script
  prints `Uncaught RangeError: bad` on standard error, and the run exits
  with status 1.  So does a promise left rejected without a handler once
  the jobs have run.
- **Dates** write the zone's abbreviation where node writes its long
  name, `GMT-0500 (EST)` for `GMT-0500 (Eastern Standard Time)`; the
  locale forms, `toLocaleString` and the rest, are the plain ones.
- **Error messages** that quote the source text, as V8's `x is not
  iterable`, name the value's kind in its place.

## Layout

    lib/javascript/
      bytes.x      a text's bytes as integers
      lex.x        source text to tokens
      parse.x      tokens to the syntax tree
      compile.x    the syntax tree to x forms
      string.x     Strings, their UTF-16 units
      number.x     Numbers, their arithmetic and their text
      object.x     objects, properties, [[Get]] and [[Set]]
      runtime.x    the abstract operations and the operators
      realm.x      the intrinsics' roots and the global environment
      iterate.x    the iteration protocol
      builtins.x   the standard built-in objects
      iterators.x  Symbol and the built-in iterators
      generator.x  generator functions, objects and their driver
      collections.x  Map, Set, their iterators, WeakMap and WeakSet
      reflect.x    the Reflect object
      proxy.x      Proxy and the proxy internal methods
      pattern.x    RegExp patterns: their grammar and matcher
      regexp.x     the RegExp object
      date.x       Date and the time values
      promise.x    Promise and the job queue
      json.x       JSON.parse and JSON.stringify
      console.x    console, util.format and util.inspect
      script.x     a Script parsed, compiled and run
      repl.x       the prompt and the batch run
      run.x        the entry

## Tests

    make test       # every spec
    make check      # the suite against tests/contract/known-failures.txt
    make card       # docs/card.md held to its format, its programs run

The run specs' expectations are node's output for the same Script, run
by `vm.runInThisContext`.

## Licence

MIT No Attribution (MIT-0).
