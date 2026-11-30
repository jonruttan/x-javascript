Generators (14.4, 25.3): generator functions and methods, yield and
yield*, and the generator objects they make, run end to end.  Each
expectation is node's output for the same Script, run by
`vm.runInThisContext`.

## Generators

### next answers each value then the return value, and a generator is iterable

```x
(%js "{\n  function* count(n) { for (let i = 0; i < n; i++) yield i; return 'end'; }\n  const g = count(2);\n  console.log(g.next(), g.next(), g.next(), g.next());\n  console.log([...count(4)], Array.from(count(3), x => x * 10));\n  for (const x of count(2)) console.log('x', x);\n  const [a, b = 'b', ...r] = count(5);\n  console.log(a, b, r);\n  console.log(typeof count, count.name, count.length, Object.prototype.toString.call(g), g[Symbol.iterator]() === g);\n}")
```
---
```output
{ value: 0, done: false } { value: 1, done: false } { value: 'end', done: true } { value: undefined, done: true }
[ 0, 1, 2, 3 ] [ 0, 10, 20 ]
x 0
x 1
0 1 [ 2, 3, 4 ]
function count 1 [object Generator] true
```

### next sends a value in, yields stand inside expressions, evaluated in order

```x
(%js "{\n  function* echo() { const a = yield 1; const b = (yield a + 1) * 2; console.log('got', a, b); return a + b; }\n  const g = echo();\n  console.log(g.next('ignored'), g.next(10), g.next(3), g.next());\n  function* order() {\n    const log = [];\n    log.push('a', yield 'first', 'c');\n    const o = { x: yield 'second', [yield 'key']: yield 'value' };\n    let n = 1;\n    n += yield 'add';\n    return [log, o, [1, yield 'spread', ...(yield 'rest')], `t${yield 't'}`, n, (yield 'left') || 'right'];\n  }\n  const h = order(), seen = [], feed = ['B', 'X', 'k', 'v', 5, 2, [3, 4], 'T', 0];\n  let s = h.next(), i = 0;\n  while (!s.done) { seen.push(s.value); s = h.next(feed[i++]); }\n  console.log(seen, s.value);\n}")
```
---
```output
got 10 6
{ value: 1, done: false } { value: 11, done: false } { value: 16, done: true } { value: undefined, done: true }
[
  'first', 'second',
  'key',   'value',
  'add',   'spread',
  'rest',  't',
  'left'
] [
  [ 'a', 'B', 'c' ],
  { x: 'X', k: 'v' },
  [ 1, 2, 3, 4 ],
  'tT',
  6,
  'right'
]
```

## Statements

### loops, labels, switch and for-in around yields

```x
(%js "{\n  function* flow(n) {\n    let total = 0;\n    outer: for (let i = 0; i < n; i++) {\n      if (i === 1) continue;\n      let j = 0;\n      while (true) { if (j++ > i) continue outer; total += yield `${i}.${j}`; if (total > 100) break outer; }\n    }\n    do { total += yield 'do'; } while (total < 8);\n    switch (yield 'which') { case 'a': yield 'case a'; case 'b': yield 'case b'; break; default: yield 'default'; }\n    for (const k in { p: 1, q: 2 }) yield k;\n    const fs = [];\n    for (let m = 0; m < 2; m++) { fs.push(() => m); yield 'm' + m; }\n    return [total, fs.map(f => f())];\n  }\n  const out = [], g = flow(3);\n  let s = g.next();\n  while (!s.done) { out.push(s.value); s = g.next(s.value === 'which' ? 'a' : 1); }\n  console.log(out.join(' '), s.value);\n}")
```
---
```output
0.1 2.1 2.2 2.3 do do do do which case a case b p q m0 m1 [ 8, [ 0, 1 ] ]
```

### try, catch and finally around yields; throw and return from outside

```x
(%js "{\n  function* guarded() {\n    try { yield 1; yield 2; } catch (e) { console.log('caught', e); yield 'after catch'; } finally { console.log('finally'); yield 'in finally'; }\n    yield 'end';\n  }\n  let g = guarded();\n  console.log(g.next(), g.throw('boom'), g.next(), g.next(), g.next());\n  g = guarded();\n  console.log(g.next(), g.return('early'), g.next(), g.next());\n  g = guarded();\n  console.log(g.return('before start'), g.next());\n  g = guarded();\n  try { g.throw(new Error('unstarted')); } catch (e) { console.log(e.message, g.next()); }\n  function* thrower() { yield 1; throw new TypeError('inside'); }\n  g = thrower(); g.next();\n  try { g.next(); } catch (e) { console.log(e.name, e.message, g.next()); }\n  function* again() { g2.next(); yield 1; }\n  const g2 = again();\n  try { g2.next(); } catch (e) { console.log(e.name + ': ' + e.message); }\n}")
```
---
```output
caught boom
finally
{ value: 1, done: false } { value: 'after catch', done: false } { value: 'in finally', done: false } { value: 'end', done: false } { value: undefined, done: true }
finally
{ value: 1, done: false } { value: 'in finally', done: false } { value: 'early', done: true } { value: undefined, done: true }
{ value: 'before start', done: true } { value: undefined, done: true }
unstarted { value: undefined, done: true }
TypeError inside { value: undefined, done: true }
TypeError: Generator is already running
```

## Delegation

### yield* passes values both ways; an iterator left early is closed

```x
(%js "{\n  function* inner() { const x = yield 'i1'; console.log('inner got', x); yield 'i2'; return 'inner done'; }\n  function* outer() { const r = yield* inner(); console.log('r', r); yield* [10, 20]; yield* 'ab'; }\n  const g = outer();\n  console.log(g.next(), g.next('X'), g.next(), g.next(), g.next(), g.next(), g.next(), g.next());\n  function* closing() { try { yield 1; yield 2; } finally { console.log('closed'); } }\n  for (const v of closing()) { console.log('v', v); break; }\n  const [first] = closing();\n  console.log(first);\n  const it = {\n    [Symbol.iterator]() { return this; },\n    next() { return { value: 'n', done: false }; },\n    return(v) { console.log('return called', v); return { value: v, done: true }; }\n  };\n  function* wrap() { yield* it; }\n  const w = wrap();\n  console.log(w.next(), w.return('R'));\n}")
```
---
```output
inner got X
r inner done
{ value: 'i1', done: false } { value: 'i2', done: false } { value: 10, done: false } { value: 20, done: false } { value: 'a', done: false } { value: 'b', done: false } { value: undefined, done: true } { value: undefined, done: true }
v 1
closed
closed
1
return called R
{ value: 'n', done: false } { value: 'R', done: true }
```

## Generator functions

### methods, classes, what they print and what they are not

```x
(%js "{\n  const o = { *gen() { yield this === o; }, *[Symbol.iterator]() { yield 'a'; yield 'b'; } };\n  class Tree {\n    constructor(...kids) { this.kids = kids; }\n    *[Symbol.iterator]() { for (const k of this.kids) { if (k instanceof Tree) yield* k; else yield k; } }\n    static *range(a, b) { while (a < b) yield a++; }\n  }\n  console.log(o.gen().next(), [...o], [...new Tree(1, new Tree(2, 3), 4)], [...Tree.range(3, 6)]);\n  function* named() {}\n  console.log(named, function* () {}, named(), o.gen, Object.getPrototypeOf(named) === Object.getPrototypeOf(function* () {}));\n  try { new named(); } catch (e) { console.log(e.name + ': ' + e.message); }\n  const anon = function* () {};\n  console.log(anon.name, named.prototype, Object.getPrototypeOf(named()) === named.prototype);\n  console.log(typeof named().next, 'next' in named(), String(named()));\n}")
```
---
```output
{ value: true, done: false } [ 'a', 'b' ] [ 1, 2, 3, 4 ] [ 3, 4, 5 ]
[GeneratorFunction: named] [GeneratorFunction (anonymous)] Object [Generator] {} [GeneratorFunction: gen] true
TypeError: named is not a constructor
anon Object [Generator] {} true
function true [object Generator]
```
