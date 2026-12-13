Array.prototype's functions that complete ES2015 (22.1.3): splice,
lastIndexOf, reduceRight, find, findIndex, fill and copyWithin, with indexOf
counting a negative fromIndex from the end, and Array.from and Array.of
constructing through their this (22.1.2), run end to end.  Each expectation is
node's output for the same Script, run by `vm.runInThisContext`.

## Array.prototype

### splice deletes, inserts and moves the rest, holes kept, an array-like and a species too

```x
(%js "{\n  const a = [1, 2, 3, 4, 5];\n  console.log(a.splice(1, 2), a, a.splice(-1), a, a.splice(1, 0, 'x', 'y'), a, a.splice(), a);\n  const b = [1, 2, 3, 4, 5];\n  console.log(b.splice(1, 1, 'p', 'q', 'r'), b, b.splice(2, 99), b, b.splice(-99, 1, 0), b, b.splice(1, -5, 'n'), b);\n  const h = [1, , 3, , 5];\n  console.log(h.splice(1, 2), h, h.length, 1 in h, Array.prototype.splice.length);\n  const like = { length: 3, 0: 'a', 1: 'b', 2: 'c' };\n  console.log(Array.prototype.splice.call(like, 0, 1), like);\n  class Sub extends Array {}\n  const s = Sub.from([1, 2, 3]);\n  console.log(s.splice(0, 1) instanceof Sub, [1, 2, 3].splice(1, undefined), [1, 2, 3].splice(undefined, 1), [1, 2, 3].splice('1', '1'));\n}")
```
---
```output
[ 2, 3 ] [ 1, 'x', 'y', 4 ] [ 5 ] [ 1, 'x', 'y', 4 ] [] [ 1, 'x', 'y', 4 ] [] [ 1, 'x', 'y', 4 ]
[ 2 ] [ 0, 'n', 'p' ] [ 'q', 'r', 3, 4, 5 ] [ 0, 'n', 'p' ] [ 1 ] [ 0, 'n', 'p' ] [] [ 0, 'n', 'p' ]
[ <1 empty item>, 3 ] [ 1, <1 empty item>, 5 ] 3 false 2
[ 'a' ] { '0': 'b', '1': 'c', length: 2 }
true [] [ 1 ] [ 2 ]
```

### indexOf and lastIndexOf take a relative fromIndex, and reduceRight folds from the end

```x
(%js "{\n  const a = [1, 2, 3, 2, 1, NaN];\n  console.log(a.indexOf(2), a.indexOf(2, 2), a.indexOf(2, -3), a.indexOf(1, -1), a.indexOf(1, -99), a.indexOf(9), a.indexOf(NaN), a.indexOf(2, 99));\n  console.log(a.lastIndexOf(2), a.lastIndexOf(2, 2), a.lastIndexOf(2, -3), a.lastIndexOf(1, -99), a.lastIndexOf(1, 99), a.lastIndexOf(NaN), [].lastIndexOf(1), [1, , 1].lastIndexOf(undefined), a.lastIndexOf.length);\n  console.log([1, 2, 3].reduceRight((acc, v, i) => acc + v * i), [[1], [2], [3]].reduceRight((acc, v) => acc.concat(v), []), [1, , 3].reduceRight((acc, v, i) => acc + ':' + i, 'z'));\n  try { [].reduceRight((a, b) => a); } catch (e) { console.log(e.constructor.name + ': ' + e.message); }\n  try { [1].reduceRight(); } catch (e) { console.log(e.constructor.name + ': ' + e.message); }\n  try { [1].reduce(); } catch (e) { console.log(e.constructor.name + ': ' + e.message); }\n  console.log([5].reduceRight((a, b) => a + b), Array.prototype.reduceRight.length);\n}")
```
---
```output
1 3 3 -1 0 -1 -1 -1
3 1 3 -1 4 -1 -1 -1 1
5 [ 3, 2, 1 ] z:2:0
TypeError: Reduce of empty array with no initial value
TypeError: undefined is not a function
TypeError: undefined is not a function
5 1
```

### find and findIndex visit every index, holes included, with this and V8's TypeError

```x
(%js "{\n  const a = [5, 12, 8, 130, 44];\n  const seen = [];\n  console.log(a.find(v => v > 10), a.findIndex(v => v > 10), a.find(v => v > 999), a.findIndex(v => v > 999));\n  console.log([1, , 3].find((v, i) => { seen.push(i + ':' + v); return false; }), seen, [1, , 3].findIndex(v => v === undefined));\n  console.log([1, 2].find(function (v) { return v === this.want; }, { want: 2 }), Array.prototype.find.length, Array.prototype.findIndex.length);\n  try { [1].find(); } catch (e) { console.log(e.constructor.name + ': ' + e.message); }\n  try { [1].findIndex(null); } catch (e) { console.log(e.constructor.name + ': ' + e.message); }\n  console.log(Array.prototype.find.call({ length: 2, 0: 'a', 1: 'b' }, v => v === 'b'), Array.prototype.find.call('xyz', c => c > 'x'));\n}")
```
---
```output
12 1 undefined -1
undefined [ '0:1', '1:undefined', '2:3' ] 1
2 1 1
TypeError: undefined is not a function
TypeError: object null is not a function
b y
```

### fill and copyWithin take relative bounds, copyWithin back to front when it overlaps

```x
(%js "{\n  console.log([1, 2, 3].fill(4), [1, 2, 3].fill(4, 1), [1, 2, 3].fill(4, 1, 2), [1, 2, 3].fill(4, -3, -2), [1, 2, 3].fill(4, NaN, NaN), Array(3).fill(0), [].fill(1), Array.prototype.fill.length);\n  console.log(Array.prototype.fill.call({ length: 3 }, 4), [1, 2, 3].fill(4, 5), [1, 2, 3].fill());\n  console.log([1, 2, 3, 4, 5].copyWithin(0, 3), [1, 2, 3, 4, 5].copyWithin(0, 3, 4), [1, 2, 3, 4, 5].copyWithin(-2), [1, 2, 3, 4, 5].copyWithin(-2, -3, -1), [1, 2, 3, 4, 5].copyWithin(1, 0), [1, 2, 3, 4, 5].copyWithin(0, 1));\n  console.log([1, , 3, 4].copyWithin(2, 0), Array.prototype.copyWithin.call({ length: 5, 3: 1 }, 0, 3), Array.prototype.copyWithin.length);\n  const f = Object.freeze([1, 2]);\n  try { f.fill(0); } catch (e) { console.log(e.constructor.name); }\n}")
```
---
```output
[ 4, 4, 4 ] [ 1, 4, 4 ] [ 1, 4, 3 ] [ 4, 2, 3 ] [ 1, 2, 3 ] [ 0, 0, 0 ] [] 1
{ '0': 4, '1': 4, '2': 4, length: 3 } [ 1, 2, 3 ] [ undefined, undefined, undefined ]
[ 4, 5, 3, 4, 5 ] [ 4, 2, 3, 4, 5 ] [ 1, 2, 3, 1, 2 ] [ 1, 2, 3, 3, 4 ] [ 1, 1, 2, 3, 4 ] [ 2, 3, 4, 5, 5 ]
[ 1, <1 empty item>, 1, <1 empty item> ] { '0': 1, '3': 1, length: 5 } 2
TypeError
```

## Array

### from and of construct through a constructor other than Array

```x
(%js "{\n  class Sub extends Array {}\n  const a = Sub.from({ length: 2, 0: 'x' }), b = Sub.of(7, 8, 9), c = Sub.from(new Set([1, 2]), v => v * 10);\n  console.log(a instanceof Sub, a, b instanceof Sub, b, b.length, c instanceof Sub, c, Array.of.call(Object, 1, 2));\n  console.log(Array.from.call(undefined, [1]), Array.of(), Array.from('ab'), Array.prototype.map.call(Sub.of(1), x => x) instanceof Sub);\n}")
```
---
```output
true Sub(2) [ 'x', undefined ] true Sub(3) [ 7, 8, 9 ] 3 true Sub(2) [ 10, 20 ] [Number: 2] { '0': 1, '1': 2, length: 2 }
[ 1 ] [] [ 'a', 'b' ] true
```
