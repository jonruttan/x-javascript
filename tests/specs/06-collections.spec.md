Keyed collections (23.1, 23.2): Map and Set, their iterators, and how
console shows them, run end to end.  Each expectation is node's output for
the same Script, run by `vm.runInThisContext`.

## Map

### keys are SameValueZero: NaN is one key, -0 is +0, objects and Symbols by identity

```x
(%js "{\n  const o = {}, sym = Symbol('s'), m = new Map();\n  console.log(m.set('a', 1) === m, m.set(1, 'one').set('1', 'string one').size);\n  m.set(NaN, 'nan').set(-0, 'zero').set(o, 'object').set(sym, 'symbol');\n  m.set(undefined, 'u').set(null, 'n').set(true, 't').set(0.5, 'half').set('é', 'accent');\n  console.log(m.get(1), m.get('1'), m.get(NaN), m.get(0), m.get(+0), m.get(-0), m.get(o), m.get({}));\n  console.log(m.get(sym), m.get(Symbol('s')), m.get(undefined), m.get(null), m.get(true), m.get(1 / 2), m.get('é'));\n  console.log(m.has('a'), m.has('b'), m.has(false), m.size, [...m.keys()].length);\n  console.log(m.delete('a'), m.delete('a'), m.has('a'), m.size);\n  m.set(o, 'again');\n  console.log(m.get(o), m.size, m.get('missing'), new Map().get());\n  m.clear();\n  console.log(m.size, m.has(o), m.get(1), [...m]);\n}")
```
---
```output
true 3
one string one nan zero zero zero object undefined
symbol undefined u n t half accent
true false false 12 12
true false false 11
again 11 undefined undefined
0 false undefined []
```

### entries keep their order, and iterators and forEach see deletes and adds as they go

```x
(%js "{\n  const m = new Map([['x', 1], ['y', 2], ['z', 3]]);\n  m.set('x', 10);\n  console.log([...m], [...m.keys()], [...m.values()], Array.from(m.entries()));\n  for (const [k, v] of m) console.log(k, v);\n  const seen = [];\n  m.forEach(function (v, k, map) { seen.push(k + v, this.tag, map === m); if (k === 'x') { m.delete('y'); m.set('w', 4); } }, { tag: 't' });\n  console.log(seen, [...m.keys()]);\n  const it = m.keys();\n  console.log(it.next(), it.next());\n  m.delete('w'); m.set('v', 5);\n  console.log(it.next(), it.next(), it.next());\n  m.set('late', 0);\n  console.log(it.next());\n  const c = m.values();\n  c.next();\n  m.clear(); m.set('fresh', 1);\n  console.log(c.next(), c.next());\n  const copy = new Map(m);\n  copy.set('fresh', 2);\n  console.log(m.get('fresh'), copy.get('fresh'), new Map(null).size, new Map(undefined).size);\n  function* pairs() { yield ['g', 1]; yield ['h', 2]; }\n  console.log(new Map(pairs()).get('h'), new Map([['p', 1], ['q', 2]]).size);\n}")
```
---
```output
[ [ 'x', 10 ], [ 'y', 2 ], [ 'z', 3 ] ] [ 'x', 'y', 'z' ] [ 10, 2, 3 ] [ [ 'x', 10 ], [ 'y', 2 ], [ 'z', 3 ] ]
x 10
y 2
z 3
[
  'x10', 't', true,
  'z3',  't', true,
  'w4',  't', true
] [ 'x', 'z', 'w' ]
{ value: 'x', done: false } { value: 'z', done: false }
{ value: 'v', done: false } { value: undefined, done: true } { value: undefined, done: true }
{ value: undefined, done: true }
{ value: 1, done: false } { value: undefined, done: true }
1 2 0 0
2 2
```

## Set

### values are unique, in the order added, and iteration sees changes as it goes

```x
(%js "{\n  const s = new Set([1, 2, 2, '2', NaN, NaN, 0, -0]);\n  console.log(s.size, s.has(2), s.has('2'), s.has(NaN), s.has(-0), [...s]);\n  console.log(s.add(3) === s, s.add(1).size, s.delete(2), s.delete(2), s.size);\n  console.log([...new Set('hello')].join(''), [...new Set([3, 1, 3, 2, 1])]);\n  const args = [];\n  new Set(['a']).forEach((v, k, set) => args.push(v, k, set.size));\n  console.log(args, [...new Set([1, 2]).entries()], new Set([1]).keys().next());\n  const t = new Set([1, 2, 3]);\n  for (const v of t) { if (v === 1) { t.delete(2); t.add(4); } console.log('v', v); }\n  const a = {}, b = {};\n  const objs = new Set([a, b, a]);\n  console.log(objs.size, objs.has(a), objs.has({}));\n  const union = new Set([...new Set([1, 2]), ...new Set([2, 3])]);\n  const both = [...new Set([1, 2, 3])].filter(x => new Set([2, 3, 4]).has(x));\n  console.log([...union], both);\n  t.clear();\n  console.log(t.size, [...t]);\n}")
```
---
```output
5 true true true true [ 1, 2, '2', NaN, 0 ]
true 6 true false 5
helo [ 3, 1, 2 ]
[ 'a', 'a', 1 ] [ [ 1, 1 ], [ 2, 2 ] ] { value: 1, done: false }
v 1
v 3
v 4
2 true false
[ 1, 2, 3 ] [ 2, 3 ]
0 []
```

## console

### Maps, Sets and their iterators print as node prints them

```x
(%js "{\n  const m = new Map([['a', 1], [2, { b: 2 }]]);\n  console.log(m, new Map(), new Set([1, 'x', [2]]), new Set());\n  console.log(m.entries(), m.keys(), m.values(), new Set([1, 2]).entries(), new Set([1]).values());\n  const done = m.keys(); done.next(); done.next(); done.next();\n  console.log(done, [m], { a: { b: { m, empty: new Set(), it: m.keys() } } });\n  class Registry extends Map {}\n  const r = new Registry([[1, 2]]);\n  r.note = 'extra';\n  console.log(r, new Registry(), Object.setPrototypeOf(new Map([[1, 2]]), null));\n  const big = new Map();\n  for (let i = 0; i < 8; i++) big.set('key' + i, i * 100);\n  console.log(big);\n  console.log(new Set([new Map([[{ deep: { er: 1 } }, new Set([1])]])]), Map.prototype, Set.prototype);\n  console.log({ [Symbol.toStringTag]: 'T' }, Object.create({ [Symbol.toStringTag]: 'T' }));\n}")
```
---
```output
Map(2) { 'a' => 1, 2 => { b: 2 } } Map(0) {} Set(3) { 1, 'x', [ 2 ] } Set(0) {}
[Map Entries] { [ 'a', 1 ], [ 2, { b: 2 } ] } [Map Iterator] { 'a', 2 } [Map Iterator] { 1, { b: 2 } } [Set Entries] { [ 1, 1 ], [ 2, 2 ] } [Set Iterator] { 1 }
[Map Iterator] {  } [ Map(2) { 'a' => 1, 2 => { b: 2 } } ] {
  a: { b: { m: [Map], empty: Set(0) {}, it: [Object [Map Iterator]] } }
}
Registry(1) [Map] { 1 => 2, note: 'extra' } Registry(0) [Map] {} [Map(1): null prototype] { 1 => 2 }
Map(8) {
  'key0' => 0,
  'key1' => 100,
  'key2' => 200,
  'key3' => 300,
  'key4' => 400,
  'key5' => 500,
  'key6' => 600,
  'key7' => 700
}
Set(1) { Map(1) { { deep: [Object] } => Set(1) { 1 } } } Object [Map] {} Object [Set] {}
{ Symbol(Symbol.toStringTag): 'T' } Object [T] {}
```

## Constructors and errors

### new is required, receivers are checked, and the prototypes are as ES2015 makes them

```x
(%js "{\n  const tryIt = f => { try { f(); } catch (e) { console.log(String(e)); } };\n  tryIt(() => Map());\n  tryIt(() => Set());\n  tryIt(() => Map.prototype.get.call(1, 1));\n  tryIt(() => Map.prototype.get.call({}, 1));\n  tryIt(() => Map.prototype.has.call(new Set(), 1));\n  tryIt(() => Set.prototype.add.call('s', 1));\n  tryIt(() => new Map().keys().next.call({}));\n  tryIt(() => new Map([1]));\n  try { new Map().forEach(3); } catch (e) { console.log(e.name); }\n  tryIt(() => Object.getOwnPropertyDescriptor(Map.prototype, 'size').get.call(new Set()));\n  let closed = false;\n  const iterable = { [Symbol.iterator]() { return { next: () => ({ value: 7, done: false }), return() { closed = true; return {}; } }; } };\n  tryIt(() => new Map(iterable));\n  console.log('closed', closed);\n  class Logged extends Set { add(v) { console.log('add', v); return super.add(v * 2); } }\n  console.log([...new Logged([1, 2])]);\n  console.log(Map.length, Set.length, Map.name, typeof new Map(), Object.prototype.toString.call(new Set()), String(new Map()));\n  console.log(Map.prototype[Symbol.iterator] === Map.prototype.entries, Set.prototype.keys === Set.prototype.values,\n    Set.prototype[Symbol.iterator] === Set.prototype.values);\n  console.log(Object.getOwnPropertyNames(Map.prototype).slice(0, 11));\n  console.log(Object.getOwnPropertyNames(Set.prototype).filter(k => ['constructor', 'has', 'add', 'delete', 'clear', 'entries', 'forEach', 'size', 'values', 'keys'].indexOf(k) >= 0));\n  const d = Object.getOwnPropertyDescriptor(Map.prototype, 'size');\n  console.log(d.get.name, d.set, d.enumerable, d.configurable, Map.prototype.set.length, Map.prototype.forEach.length);\n  const iterProto = Object.getPrototypeOf(new Map().keys());\n  console.log(Object.prototype.toString.call(iterProto), Object.getPrototypeOf(iterProto) === Object.getPrototypeOf(Object.getPrototypeOf([].values())));\n}")
```
---
```output
TypeError: Constructor Map requires 'new'
TypeError: Constructor Set requires 'new'
TypeError: Method Map.prototype.get called on incompatible receiver 1
TypeError: Method Map.prototype.get called on incompatible receiver #<Object>
TypeError: Method Map.prototype.has called on incompatible receiver #<Set>
TypeError: Method Set.prototype.add called on incompatible receiver s
TypeError: Method Map Iterator.prototype.next called on incompatible receiver #<Object>
TypeError: Iterator value 1 is not an entry object
TypeError
TypeError: Method get Map.prototype.size called on incompatible receiver #<Set>
TypeError: Iterator value 7 is not an entry object
closed true
add 1
add 2
[ 2, 4 ]
0 0 Map object [object Set] [object Map]
true true true
[
  'constructor', 'get',
  'set',         'has',
  'delete',      'clear',
  'entries',     'forEach',
  'keys',        'size',
  'values'
]
[
  'constructor', 'has',
  'add',         'delete',
  'clear',       'entries',
  'forEach',     'size',
  'values',      'keys'
]
get size undefined false true 2 1
[object Map Iterator] true
```
