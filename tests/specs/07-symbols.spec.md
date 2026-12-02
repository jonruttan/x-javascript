The well-known symbols (6.1.5.1) and the protocols that ask for them:
instanceof, ToPrimitive, Array species and concat, and String's pattern
methods, run end to end.  Each expectation is node's output for the same
Script, run by `vm.runInThisContext`.

## Conversions

### Symbol.hasInstance decides instanceof, and Symbol.toPrimitive converts an object first

```x
(%js "{\n  const tryIt = f => { try { console.log(f()); } catch (e) { console.log(String(e)); } };\n  class Even { static [Symbol.hasInstance](n) { return n % 2 === 0; } }\n  const like = { [Symbol.hasInstance]: v => typeof v === 'string' };\n  console.log(2 instanceof Even, 3 instanceof Even, [] instanceof Array, 's' instanceof like, 1 instanceof like);\n  function F() {}\n  const f = new F(), has = Function.prototype[Symbol.hasInstance];\n  console.log(has.call(F, f), has.call(F, {}), has.call({}, f), has.call(F.bind(null), f));\n  const d = Object.getOwnPropertyDescriptor(Function.prototype, Symbol.hasInstance);\n  console.log(d.writable, d.enumerable, d.configurable, d.value.name, d.value.length);\n  const money = { [Symbol.toPrimitive](hint) { return hint === 'number' ? 42 : hint === 'string' ? '$42' : 'default'; } };\n  console.log(+money, `${money}`, money + '', money * 2, String(money), money == 'default', money < 50);\n  const s = Symbol('t'), boxed = Object(s);\n  console.log(boxed[Symbol.toPrimitive]('string') === s, Symbol.prototype[Symbol.toPrimitive].name, boxed == s);\n  tryIt(() => 1 instanceof {});\n  tryIt(() => ({ [Symbol.toPrimitive]() { return {}; } }) + 1);\n  tryIt(() => ({ [Symbol.toPrimitive]: 1 }) + 1);\n  tryIt(() => ({ [Symbol.toPrimitive]: undefined, valueOf: () => 7 }) + 1);\n}")
```
---
```output
true false true true false
true false false true
false false false [Symbol.hasInstance] 1
42 $42 default 84 $42 true true
true [Symbol.toPrimitive] true
TypeError: Right-hand side of 'instanceof' is not callable
TypeError: Cannot convert object to primitive value
TypeError: number 1 is not a function
8
```

## Arrays

### Symbol.species picks what map, filter, slice and concat make; Symbol.isConcatSpreadable what concat spreads

```x
(%js "{\n  const tryIt = f => { try { console.log(f()); } catch (e) { console.log(String(e)); } };\n  class Stack extends Array {}\n  const st = new Stack();\n  st.push(1, 2, 3);\n  console.log(st.map(x => x * 2) instanceof Stack, st.filter(x => x > 1), st.slice(1), st.concat([4]));\n  class Plain extends Array { static get [Symbol.species]() { return Array; } }\n  const p = new Plain();\n  p.push(1, 2);\n  console.log(p.map(x => x).constructor.name, p instanceof Plain, p.slice().constructor === Array);\n  console.log(Array[Symbol.species] === Array, Map[Symbol.species] === Map, Set[Symbol.species] === Set);\n  const sd = Object.getOwnPropertyDescriptor(Array, Symbol.species);\n  console.log(sd.get.name, sd.set, sd.enumerable, sd.configurable);\n  function Box(n) { this.made = n; }\n  const arr = [1, 2];\n  arr.constructor = { [Symbol.species]: Box };\n  console.log(arr.map(x => x * 10), arr.slice(1), arr.filter(x => x > 1));\n  arr.constructor = { [Symbol.species]: null };\n  console.log(arr.map(x => x), Array.isArray(arr.concat()));\n  arr.constructor = { [Symbol.species]: () => [] };\n  tryIt(() => arr.map(x => x));\n  arr.constructor = 5;\n  tryIt(() => arr.slice());\n  const spreadable = { length: 2, 0: 'a', 1: 'b', [Symbol.isConcatSpreadable]: true };\n  const kept = [3, 4];\n  kept[Symbol.isConcatSpreadable] = false;\n  console.log([1].concat(spreadable, kept, 'x').length, [1].concat(spreadable)[2], [].concat(kept)[0] === kept);\n}")
```
---
```output
true Stack(2) [ 2, 3 ] Stack(2) [ 2, 3 ] Stack(4) [ 1, 2, 3, 4 ]
Array true true
true true true
get [Symbol.species] undefined false true
Box { '0': 10, '1': 20, made: 2 } Box { '0': 2, made: 1, length: 1 } Box { '0': 2, made: 0 }
[ 1, 2 ] true
TypeError: object.constructor[Symbol.species] is not a constructor
TypeError: object.constructor[Symbol.species] is not a constructor
5 b true
```

## Strings and the symbols themselves

### split, replace, match and search ask a pattern its method; the symbols and unscopables are as ES2015 makes them

```x
(%js "{\n  const splitter = { [Symbol.split](s, limit) { return ['split', s, limit]; } };\n  console.log('a-b'.split(splitter, 3), 'a-b-c'.split('-'), 'a-b-c'.split('-', 2), 'abc'.split('', 2), 'abc'.split());\n  const pattern = { [Symbol.match]: s => 'match ' + s, [Symbol.search]: s => s.length, [Symbol.replace]: (s, r) => s + ':' + r };\n  console.log('text'.match(pattern), 'text'.search(pattern), 'text'.replace(pattern, 'R'));\n  console.log('a-b-a'.replace('a', 'x'), 'a-b'.replace('-', \"[$&|$`|$'|$$|$1]\"), 'abc'.replace('b', (m, i, s) => m.toUpperCase() + i + s));\n  console.log('none'.replace('z', 'y'), 'x'.replace('', '_'), 'aaa'.replace('a', '$'));\n  const names = ['hasInstance', 'isConcatSpreadable', 'iterator', 'match', 'replace', 'search', 'species', 'split', 'toPrimitive', 'toStringTag', 'unscopables'];\n  console.log(names.map(k => String(Symbol[k])));\n  const sd = Object.getOwnPropertyDescriptor(Symbol, 'species');\n  console.log(sd.writable, sd.enumerable, sd.configurable, typeof Symbol.match, Symbol.keyFor(Symbol.split));\n  const u = Array.prototype[Symbol.unscopables];\n  console.log(Object.getPrototypeOf(u), ['copyWithin', 'entries', 'fill', 'find', 'findIndex', 'keys', 'values'].map(k => u[k]));\n  const ud = Object.getOwnPropertyDescriptor(Array.prototype, Symbol.unscopables);\n  console.log(ud.writable, ud.enumerable, ud.configurable, Object.prototype.toString.call(Math));\n}")
```
---
```output
[ 'split', 'a-b', 3 ] [ 'a', 'b', 'c' ] [ 'a', 'b' ] [ 'a', 'b' ] [ 'abc' ]
match text 4 text:R
x-b-a a[-|a|b|$|$1]b aB1abcc
none _x $aa
[
  'Symbol(Symbol.hasInstance)',
  'Symbol(Symbol.isConcatSpreadable)',
  'Symbol(Symbol.iterator)',
  'Symbol(Symbol.match)',
  'Symbol(Symbol.replace)',
  'Symbol(Symbol.search)',
  'Symbol(Symbol.species)',
  'Symbol(Symbol.split)',
  'Symbol(Symbol.toPrimitive)',
  'Symbol(Symbol.toStringTag)',
  'Symbol(Symbol.unscopables)'
]
false false false symbol undefined
null [
  true, true,
  true, true,
  true, true,
  true
]
false false true [object Math]
```
