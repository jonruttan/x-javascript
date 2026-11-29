Symbol (19.4), the iteration protocol (7.4, 25.1) and for-of (13.7.5), run
end to end.  Each expectation is node's output for the same Script, run
by `vm.runInThisContext`.

## Symbol

### a Symbol is itself alone, a property key, and shown by its description

```x
(%js "{\n  const s = Symbol('tag'), t = Symbol('tag');\n  console.log(typeof s, s === t, s.toString(), String(s), s, Symbol(), [s], Object(s) instanceof Symbol);\n  const o = { [s]: 1, plain: 2 };\n  console.log(o[s], o, Object.keys(o), s in o);\n  console.log(Symbol.for('app') === Symbol.for('app'), Symbol.keyFor(Symbol.for('app')), Symbol.keyFor(s), typeof Symbol.iterator, Symbol.iterator);\n  try { new Symbol(); } catch (e) { console.log(e.name); }\n  try { s + ''; } catch (e) { console.log(e.name + ': ' + e.message); }\n}")
```
---
```output
symbol false Symbol(tag) Symbol(tag) Symbol(tag) Symbol() [ Symbol(tag) ] true
1 { plain: 2, Symbol(tag): 1 } [ 'plain' ] true
true app undefined symbol Symbol(Symbol.iterator)
TypeError
TypeError: Cannot convert a Symbol value to a string
```

## for-of

### arrays, Strings and arguments; let, const, var and assignment targets

```x
(%js "{\n  const out = [];\n  for (const x of [1, 2, 3]) out.push(x * 2);\n  for (let [k, v] of [['a', 1], ['b', 2]]) out.push(k + v);\n  for (var ch of 'hi') out.push(ch);\n  let y;\n  for (y of [7]) ;\n  const o = {};\n  for (o.p of [8, 9]) ;\n  for ([o.q] of [[10]]) ;\n  console.log(out, y, o, typeof ch);\n  function args() { const r = []; for (const a of arguments) r.push(a); return r; }\n  console.log(args(1, 2));\n}")
```
---
```output
[
  2,    4,    6,
  'a1', 'b2', 'h',
  'i'
] 7 { p: 9, q: 10 } string
[ 1, 2 ]
```

### a binding for each iteration; break, continue and return

```x
(%js "{\n  const fs = [];\n  for (const i of [0, 1, 2]) fs.push(() => i);\n  console.log(fs.map(f => f()));\n  outer: for (const a of [1, 2, 3]) {\n    for (const b of [1, 2, 3]) {\n      if (b === 2) continue outer;\n      if (a === 3) break outer;\n      console.log(a, b);\n    }\n  }\n  function first(xs) { for (const x of xs) return x; }\n  console.log(first('zy'), first([]));\n}")
```
---
```output
[ 0, 1, 2 ]
1 1
2 1
z undefined
```

## iterators

### the built-in iterators, spread, Array.from and Array.of

```x
(%js "{\n  const it = [10, 20][Symbol.iterator]();\n  console.log(it.next(), it.next(), it.next(), it.next());\n  console.log([...'ab'.concat('c')], [...[1, 2].keys()], [...['x'].entries()], Math.max(...[1, 5, 3].values()));\n  console.log(typeof it[Symbol.iterator], it[Symbol.iterator]() === it, Object.prototype.toString.call(it), [].values(), ''[Symbol.iterator]());\n  console.log(Array.prototype[Symbol.iterator] === Array.prototype.values, Array.from('abc'), Array.from({ length: 2, 0: 'x', 1: 'y' }), Array.from([1, 2], (v, i) => v * 10 + i), Array.of(7, 8));\n}")
```
---
```output
{ value: 10, done: false } { value: 20, done: false } { value: undefined, done: true } { value: undefined, done: true }
[ 'a', 'b', 'c' ] [ 0, 1 ] [ [ 0, 'x' ] ] 5
function true [object Array Iterator] Object [Array Iterator] {} Object [String Iterator] {}
true [ 'a', 'b', 'c' ] [ 'x', 'y' ] [ 10, 21 ] [ 7, 8 ]
```

### an object with Symbol.iterator is iterable; a pattern takes what it needs and closes

```x
(%js "{\n  const log = [];\n  const range = {\n    from: 1, to: 4,\n    [Symbol.iterator]() {\n      let n = this.from, to = this.to;\n      return {\n        next: () => n <= to ? { value: n++, done: false } : { value: undefined, done: true },\n        return() { log.push('closed'); return {}; }\n      };\n    }\n  };\n  console.log([...range], Array.from(range), log);\n  const [a, b] = range;\n  console.log(a, b, log);\n  const [c, ...rest] = range;\n  console.log(c, rest, log);\n  const [p, q, r, s, t] = range;\n  console.log(t, log);\n}")
```
---
```output
[ 1, 2, 3, 4 ] [ 1, 2, 3, 4 ] []
1 2 [ 'closed' ]
1 [ 2, 3, 4 ] [ 'closed' ]
undefined [ 'closed' ]
```

### leaving a for-of early closes its iterator

```x
(%js "{\n  const log = [];\n  const three = {\n    [Symbol.iterator]() {\n      let n = 0;\n      return { next() { return { value: n++, done: n > 3 }; }, return() { log.push('closed at ' + n); return {}; } };\n    }\n  };\n  for (const x of three) { if (x === 1) break; }\n  for (const x of three) { }\n  try { for (const x of three) throw new Error('stop'); } catch (e) { log.push(e.message); }\n  (function () { for (const x of three) return x; })();\n  console.log(log);\n  class Countdown {\n    constructor(n) { this.n = n; }\n    [Symbol.iterator]() { let n = this.n; return { next() { return n > 0 ? { value: n--, done: false } : { done: true }; } }; }\n  }\n  console.log([...new Countdown(3)], Countdown.prototype[Symbol.iterator].name);\n}")
```
---
```output
[ 'closed at 2', 'closed at 1', 'stop', 'closed at 1' ]
[ 3, 2, 1 ] [Symbol.iterator]
```

### what is not iterable is a TypeError

```x
(%js "try { for (const x of 5) ; } catch (e) { console.log(e.name + ': ' + e.message); }\ntry { for (const x of undefined) ; } catch (e) { console.log(e.name + ': ' + e.message); }\ntry { [...null]; } catch (e) { console.log(e.name); }\ntry { Array.from(undefined); } catch (e) { console.log(e.name); }\ntry { const [a] = { [Symbol.iterator]() { return 1; } }; } catch (e) { console.log(e.name + ': ' + e.message); }\ntry { const [a] = { [Symbol.iterator]() { return { next() { return 1; } }; } }; } catch (e) { console.log(e.name + ': ' + e.message); }\ntry { [].values().next.call({}); } catch (e) { console.log(e.name); }")
```
---
```output
TypeError: 5 is not iterable
TypeError: undefined is not iterable
TypeError
TypeError
TypeError: Result of the Symbol.iterator method is not an object
TypeError: Iterator result 1 is not an object
TypeError
```

