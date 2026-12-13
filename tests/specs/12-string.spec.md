String's functions that complete ES2015 (21.1): fromCodePoint, raw,
codePointAt, startsWith, endsWith, includes, repeat and lastIndexOf, with
Annex B's substr, and each generic method's TypeError naming it, run end to
end.  Each expectation is node's output for the same Script, run by
`vm.runInThisContext`.

## String

### codePointAt reads a surrogate pair as one, fromCodePoint writes one, and raw joins a template's strings

```x
(%js "{\n  const s = 'a😀b';\n  console.log(s.codePointAt(0), s.codePointAt(1), s.codePointAt(2), s.codePointAt(3), s.codePointAt(4), s.codePointAt(-1), '\\ud800'.codePointAt(0), '\\ud800x'.codePointAt(0), String.prototype.codePointAt.length);\n  console.log(String.fromCodePoint(), String.fromCodePoint(65, 0x1f600, 0x20ac), String.fromCodePoint(0x10ffff).length, String.fromCodePoint('66'), String.fromCodePoint.length);\n  for (const v of [-1, 0x110000, 1.5, 'a', NaN, Infinity]) { try { String.fromCodePoint(v); } catch (e) { console.log(e.constructor.name + ': ' + e.message); } }\n  console.log(String.raw({ raw: ['a', 'b', 'c'] }, 1, 2, 3), String.raw({ raw: 'xyz' }, '-', '+'), String.raw({ raw: [] }), String.raw({ raw: ['only'] }, 9), String.raw.length);\n  try { String.raw(); } catch (e) { console.log(e.constructor.name + ': ' + e.message); }\n}")
```
---
```output
97 128512 56832 98 undefined undefined 55296 55296 1
 A😀€ 2 B 1
RangeError: Invalid code point -1
RangeError: Invalid code point 1114112
RangeError: Invalid code point 1.5
RangeError: Invalid code point NaN
RangeError: Invalid code point NaN
RangeError: Invalid code point Infinity
a1b2c x-y+z  only 1
TypeError: Cannot convert undefined or null to object
```

### startsWith, endsWith and includes take a position and refuse a RegExp, and lastIndexOf searches back

```x
(%js "{\n  const s = 'Hello, world';\n  console.log(s.startsWith('Hell'), s.startsWith('world', 7), s.startsWith('', 99), s.startsWith('H', -5), s.startsWith('ello'), String.prototype.startsWith.length);\n  console.log(s.endsWith('world'), s.endsWith('Hello', 5), s.endsWith('o', 99), s.endsWith('', 0), s.endsWith('H', -1), String.prototype.endsWith.length);\n  console.log(s.includes('lo, w'), s.includes('Hello', 1), s.includes(''), s.includes('z'), 'undefined'.includes(), String.prototype.includes.length);\n  console.log(s.lastIndexOf('o'), s.lastIndexOf('o', 5), s.lastIndexOf('o', 3), s.lastIndexOf(''), s.lastIndexOf('', 3), s.lastIndexOf('z'), s.lastIndexOf('H', -9), s.lastIndexOf('o', NaN), String.prototype.lastIndexOf.length);\n  for (const m of ['startsWith', 'endsWith', 'includes']) { try { s[m]({ [Symbol.match]: true }); } catch (e) { console.log(e.constructor.name + ': ' + e.message); } }\n  console.log(s.startsWith({ [Symbol.match]: false, toString() { return 'Hel'; } }));\n  try { String.prototype.includes.call(null, 'a'); } catch (e) { console.log(e.constructor.name + ': ' + e.message); }\n}")
```
---
```output
true true true true false 1
true true false true false 1
true false true false true 1
8 4 -1 12 3 -1 0 8 1
TypeError: First argument to String.prototype.startsWith must not be a regular expression
TypeError: First argument to String.prototype.endsWith must not be a regular expression
TypeError: First argument to String.prototype.includes must not be a regular expression
true
TypeError: String.prototype.includes called on null or undefined
```

### repeat takes a count, substr counts its start back from the end, and slice takes relative bounds

```x
(%js "{\n  console.log('ab'.repeat(3), 'x'.repeat(0), ''.repeat(5), 'z'.repeat(2.9), 'q'.repeat('2'), 'n'.repeat(NaN), String.prototype.repeat.length);\n  for (const v of [-1, Infinity, -Infinity]) { try { 'a'.repeat(v); } catch (e) { console.log(e.constructor.name + ': ' + e.message); } }\n  console.log('abcdef'.substr(1, 3), 'abcdef'.substr(-2), 'abcdef'.substr(2), 'abcdef'.substr(-99, 2), 'abcdef'.substr(1, -1), 'abcdef'.substr(9), 'abcdef'.substr(NaN, 2), String.prototype.substr.length);\n  console.log('abcdef'.slice(-3, -1), 'abcdef'.slice(2, 1), 'abcdef'.slice(-Infinity, 2));\n}")
```
---
```output
ababab   zz qq  1
RangeError: Invalid count value: -1
RangeError: Invalid count value: Infinity
RangeError: Invalid count value: -Infinity
bcd ef cdef ab   ab 2
de  ab
```

### a generic method on undefined names itself in its TypeError

```x
(%js "{\n  for (const m of ['charAt', 'indexOf', 'slice', 'trim', 'split', 'replace', 'concat', 'toUpperCase', 'repeat', 'codePointAt']) {\n    try { String.prototype[m].call(undefined, 'a'); } catch (e) { console.log(e.constructor.name + ': ' + e.message); }\n  }\n  try { Object.keys(null); } catch (e) { console.log(e.constructor.name + ': ' + e.message); }\n  console.log(String.prototype.trim.call(12.5), String.prototype.slice.call(true, 1), String.prototype.includes.call(123, 2));\n}")
```
---
```output
TypeError: String.prototype.charAt called on null or undefined
TypeError: String.prototype.indexOf called on null or undefined
TypeError: String.prototype.slice called on null or undefined
TypeError: String.prototype.trim called on null or undefined
TypeError: String.prototype.split called on null or undefined
TypeError: String.prototype.replace called on null or undefined
TypeError: String.prototype.concat called on null or undefined
TypeError: String.prototype.toUpperCase called on null or undefined
TypeError: String.prototype.repeat called on null or undefined
TypeError: String.prototype.codePointAt called on null or undefined
TypeError: Cannot convert undefined or null to object
12.5 rue true
```
