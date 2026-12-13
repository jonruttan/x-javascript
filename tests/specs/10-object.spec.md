The Object constructor's functions added in ES2015 (19.1.2): assign, is,
getOwnPropertySymbols, defineProperties, freeze, seal, isFrozen and isSealed, and
the own index properties of a String object (9.4.3), run end to end.  Each
expectation is node's output for the same Script, run by `vm.runInThisContext`.

## Object

### is is SameValue, and assign copies each source's enumerable own properties with Get and Set

```x
(%js "{\n  console.log(Object.is(NaN, NaN), Object.is(0, -0), Object.is(-0, -0), Object.is('a', 'a'), Object.is({}, {}), Object.is(), Object.is.length);\n  const s = Symbol('s');\n  const t = Object.assign({ a: 1 }, null, { b: 2, [s]: 3 }, undefined, 'xy', { a: 4 });\n  console.log(t, t[s], Object.assign.length);\n  const hidden = Object.defineProperty({ v: 1 }, 'h', { value: 2, enumerable: false });\n  console.log(Object.assign({}, hidden), typeof Object.assign(5), Object.assign([1, 2], [9]));\n  const src = { get g() { console.log('get g'); return 'G'; } };\n  const dst = { set g(v) { console.log('set g', v); } };\n  Object.assign(dst, src);\n  try { Object.assign(null, {}); } catch (e) { console.log(e.constructor.name); }\n}")
```
---
```output
true false true true false true 2
{ '0': 'x', '1': 'y', a: 4, b: 2, Symbol(s): 3 } 3 2
{ v: 1 } object [ 9, 2 ]
get g
set g G
TypeError
```

### getOwnPropertySymbols answers the symbol keys, and defineProperties reads every enumerable own descriptor

```x
(%js "{\n  const s1 = Symbol('one'), s2 = Symbol('two');\n  const o = { a: 1, [s1]: 2 };\n  Object.defineProperty(o, s2, { value: 3, enumerable: false });\n  console.log(Object.getOwnPropertySymbols(o).map(String), Object.getOwnPropertySymbols({}).length, Object.getOwnPropertySymbols('abc').length);\n  const p = Object.defineProperties({}, { x: { value: 1, enumerable: true }, y: { get() { return 2; }, enumerable: true }, z: { value: 3 } });\n  console.log(p, p.z, Object.getOwnPropertyDescriptor(p, 'z').writable, Object.defineProperties.length);\n  const d = Object.create({ inherited: { value: 9 } });\n  console.log(Object.defineProperties({}, d), Object.keys(Object.defineProperties({}, Object.create(null, { k: { value: { value: 5, enumerable: true }, enumerable: true } }))));\n  try { Object.defineProperties(1, {}); } catch (e) { console.log(e.constructor.name + ': ' + e.message); }\n  try { Object.defineProperties({}, { a: 1 }); } catch (e) { console.log(e.constructor.name + ': ' + e.message); }\n}")
```
---
```output
[ 'Symbol(one)', 'Symbol(two)' ] 0 0
{ x: 1, y: [Getter] } 3 false 2
{} [ 'k' ]
TypeError: Object.defineProperties called on non-object
TypeError: Property description must be an object: 1
```

### freeze and seal set the integrity level, and isFrozen and isSealed test it

```x
(%js "{\n  const o = { a: 1, get g() { return 2; } };\n  console.log(Object.isFrozen(o), Object.isSealed(o), Object.freeze(o) === o, Object.isFrozen(o), Object.isSealed(o), Object.isExtensible(o));\n  o.a = 9; o.b = 3; delete o.a;\n  console.log(o, Object.getOwnPropertyDescriptor(o, 'a'), Object.getOwnPropertyDescriptor(o, 'g').configurable);\n  const s = Object.seal({ x: 1 });\n  s.x = 2; s.y = 3; delete s.x;\n  console.log(s, Object.isSealed(s), Object.isFrozen(s), Object.getOwnPropertyDescriptor(s, 'x'));\n  const a = Object.freeze([1, 2]);\n  a[0] = 5; a[2] = 6;\n  console.log(a, a.length, Object.isFrozen(a));\n  const e = Object.preventExtensions({});\n  console.log(Object.isFrozen(e), Object.isSealed(e), Object.isFrozen(Object.preventExtensions({ q: 1 })));\n  console.log(Object.freeze(5), Object.seal('s'), Object.isFrozen(5), Object.isSealed(null), Object.freeze.length, Object.isFrozen.length);\n  const f = Object.freeze({ n: 1 });\n  try { (function () { 'use strict'; f.n = 2; })(); } catch (e) { console.log(e.constructor.name); }\n  try { Object.defineProperty(f, 'n', { value: 3 }); } catch (e) { console.log(e.constructor.name + ': ' + e.message); }\n}")
```
---
```output
false false true true true false
{ a: 1, g: [Getter] } { value: 1, writable: false, enumerable: true, configurable: false } false
{ x: 2 } true false { value: 2, writable: true, enumerable: true, configurable: false }
[ 1, 2 ] 2 true
true true false
5 s true true 1 1
TypeError
TypeError: Cannot redefine property: n
```

## String objects

### a String object's units are its own enumerable, read-only index properties

```x
(%js "{\n  const s = new String('ab');\n  console.log(s, s[1], s[2], s.length, Object.keys(s), Object.getOwnPropertyNames('xyz'));\n  console.log(Object.getOwnPropertyDescriptor(s, '0'), s.hasOwnProperty(1), Object.keys(Object('é€')));\n  s[0] = 'z'; s.extra = 1;\n  console.log(s, s[0], Object.isFrozen(Object.freeze(new String('q'))), Object.assign({}, new String('hi')));\n}")
```
---
```output
[String: 'ab'] b undefined 2 [ '0', '1' ] [ '0', '1', '2', 'length' ]
{ value: 'a', writable: false, enumerable: true, configurable: false } true [ '0', '1' ]
[String: 'ab'] { extra: 1 } a true { '0': 'h', '1': 'i' }
```
