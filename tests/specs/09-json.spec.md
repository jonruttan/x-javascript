The JSON object (24.3): JSON.parse with its reviver and its SyntaxErrors,
and JSON.stringify with its replacer, its gap, toJSON and its TypeError for
a circular structure, run end to end.  Each expectation is node's output
for the same Script, run by `vm.runInThisContext`.

## JSON.parse

### values, escapes, numbers and repeated keys, and what is not a string is converted first

```x
(%js "{\n  const v = JSON.parse(' { \"a\" : [1, -2.5, 3e2, 1E-2, -0, 0.125, 12345678901] ,\\n\\t\"b\": {\"c\": null, \"d\": true, \"e\": false}, \"s\": \"x\\\\\"y\\\\\\\\z\\\\/\\\\b\\\\f\\\\n\\\\r\\\\t\" } ');\n  console.log(v, 1 / v.a[4], typeof v.a[6]);\n  console.log(JSON.parse('\"\\\\u0041\\\\u00e9\\\\u20ac\\\\ud83d\\\\ude00\"'), JSON.parse('\"\\\\uD800\"').length, JSON.parse('\"é€\"'));\n  console.log(JSON.parse('[]'), JSON.parse('{}'), JSON.parse('[[[]]]'), JSON.parse('\"\" '), JSON.parse('7'), JSON.parse(' null '));\n  console.log(JSON.parse('{\"a\": 1, \"a\": 2, \"b\": {\"a\": 3}, \"1\": \"one\", \"0\": \"zero\"}'));\n  console.log(JSON.parse(5), JSON.parse(true), JSON.parse(null), JSON.parse({ toString() { return '[1]'; } }));\n  console.log(Object.prototype.toString.call(JSON), JSON.parse.length, JSON.stringify.length, typeof JSON);\n}")
```
---
```output
{
  a: [ 1, -2.5, 300, 0.01, -0, 0.125, 12345678901 ],
  b: { c: null, d: true, e: false },
  s: 'x"y\\z/\b\f\n\r\t'
} -Infinity number
Aé€😀 1 é€
[] {} [ [ [] ] ]  7 null
{ '0': 'zero', '1': 'one', a: 2, b: { a: 3 } }
5 true null [ 1 ]
[object JSON] 2 3 object
```

### each SyntaxError is V8's: a position with its line and column, or the text about an unexpected character

```x
(%js "{\n  const texts = ['', ' ', 'abc', '{', '{\"a\"', '{\"a\":', '{\"a\":1', '{\"a\":1,', '{1:2}', '[1,]', '[1 2]', '[', '\"abc',\n    '\"a\\nb\"', '\"\\\\x\"', '\"\\\\u12g4\"', '\"\\\\', '-', '-a', '1.', '1e+', '01', '-01', '1 2', 'tru', 'tRue', 'undefined', 'NaN',\n    '{\"a\":1,}', 'x23456789012345678901234567890', '{\"aaaaaaaaaa\": [1, 2, 3, x]}', '{\"key\": \"value\", \"other\": ?, \"more\": 1}',\n    '[\\n  1,\\n  2\\n  3\\n]', '{\"a\":\"b\"}}'];\n  for (const t of texts) {\n    try { JSON.parse(t); console.log('parsed', t); } catch (e) { console.log(e.constructor.name + ': ' + e.message); }\n  }\n  try { JSON.parse(); } catch (e) { console.log(e.message); }\n}")
```
---
```output
SyntaxError: Unexpected end of JSON input
SyntaxError: Unexpected end of JSON input
SyntaxError: Unexpected token 'a', "abc" is not valid JSON
SyntaxError: Expected property name or '}' in JSON at position 1 (line 1 column 2)
SyntaxError: Expected ':' after property name in JSON at position 4 (line 1 column 5)
SyntaxError: Unexpected end of JSON input
SyntaxError: Expected ',' or '}' after property value in JSON at position 6 (line 1 column 7)
SyntaxError: Expected double-quoted property name in JSON at position 7 (line 1 column 8)
SyntaxError: Expected property name or '}' in JSON at position 1 (line 1 column 2)
SyntaxError: Unexpected token ']', "[1,]" is not valid JSON
SyntaxError: Expected ',' or ']' after array element in JSON at position 3 (line 1 column 4)
SyntaxError: Unexpected end of JSON input
SyntaxError: Unterminated string in JSON at position 4 (line 1 column 5)
SyntaxError: Bad control character in string literal in JSON at position 2 (line 1 column 3)
SyntaxError: Bad escaped character in JSON at position 2 (line 1 column 3)
SyntaxError: Bad Unicode escape in JSON at position 5 (line 1 column 6)
SyntaxError: Unexpected end of JSON input
SyntaxError: No number after minus sign in JSON at position 1 (line 1 column 2)
SyntaxError: No number after minus sign in JSON at position 1 (line 1 column 2)
SyntaxError: Unterminated fractional number in JSON at position 2 (line 1 column 3)
SyntaxError: Exponent part is missing a number in JSON at position 3 (line 1 column 4)
SyntaxError: Unexpected number in JSON at position 1 (line 1 column 2)
SyntaxError: Unexpected number in JSON at position 2 (line 1 column 3)
SyntaxError: Unexpected non-whitespace character after JSON at position 2 (line 1 column 3)
SyntaxError: Unexpected end of JSON input
SyntaxError: Unexpected token 'R', "tRue" is not valid JSON
SyntaxError: "undefined" is not valid JSON
SyntaxError: "NaN" is not valid JSON
SyntaxError: Expected double-quoted property name in JSON at position 7 (line 1 column 8)
SyntaxError: Unexpected token 'x', "x234567890"... is not valid JSON
SyntaxError: Unexpected token 'x', ..."[1, 2, 3, x]}" is not valid JSON
SyntaxError: Unexpected token '?', ..." "other": ?, "more":"... is not valid JSON
SyntaxError: Expected ',' or ']' after array element in JSON at position 13 (line 4 column 3)
SyntaxError: Unexpected non-whitespace character after JSON at position 9 (line 1 column 10)
"undefined" is not valid JSON
```

### a reviver sees each value after its own properties, its holder as this

```x
(%js "{\n  const r = JSON.parse('{\"a\": 1, \"b\": [1, 2, {\"c\": 3}], \"d\": \"drop\"}', function (k, v) {\n    console.log(JSON.stringify(k), JSON.stringify(v), this === undefined ? 'none' : Array.isArray(this) ? 'array' : typeof this);\n    if (k === 'd') return undefined;\n    return typeof v === 'number' ? v * 10 : v;\n  });\n  console.log(r);\n  console.log(JSON.parse('[1, 2, 3]', (k, v) => k === '1' ? undefined : v), JSON.parse('5', (k, v) => [k, v]));\n}")
```
---
```output
"a" 1 object
"0" 1 array
"1" 2 array
"c" 3 object
"2" {"c":30} array
"b" [10,20,{"c":30}] object
"d" "drop" object
"" {"a":10,"b":[10,20,{"c":30}]} object
{ a: 10, b: [ 10, 20, { c: 30 } ] }
[ 1, <1 empty item>, 3 ] [ '', 5 ]
```

## JSON.stringify

### values that have no JSON form, escapes, lone surrogates and wrapper objects

```x
(%js "{\n  console.log(JSON.stringify({ a: 1, b: 'two', c: [true, false, null], d: { e: 1.5, f: -0 }, g: '' }));\n  console.log(JSON.stringify([undefined, function () {}, Symbol('s'), NaN, Infinity, -Infinity, 1e21, 0.1]));\n  console.log(JSON.stringify({ u: undefined, f() {}, s: Symbol('s'), [Symbol('k')]: 1, n: null }));\n  console.log(JSON.stringify(undefined), JSON.stringify(function () {}), JSON.stringify(Symbol()), JSON.stringify(null), JSON.stringify('s'), JSON.stringify(42));\n  console.log(JSON.stringify('q\"b\\\\s/\\b\\f\\n\\r\\t\\u0001\\u001f é€😀'), JSON.stringify('\\ud800 \\udc00 x\\ud800'));\n  console.log(JSON.stringify([new Number(3), new String('str'), new Boolean(false), Object('x')]));\n  console.log(JSON.stringify({ 2: 'b', 1: 'a', z: 1, y: 2 }), JSON.stringify([[], {}, [[]], { a: {} }]));\n  const o = Object.create({ inherited: 1 });\n  o.own = 2;\n  Object.defineProperty(o, 'hidden', { value: 3, enumerable: false });\n  console.log(JSON.stringify(o), JSON.stringify(new Map([[1, 2]])), JSON.stringify(new Set([1])));\n}")
```
---
```output
{"a":1,"b":"two","c":[true,false,null],"d":{"e":1.5,"f":0},"g":""}
[null,null,null,null,null,null,1e+21,0.1]
{"n":null}
undefined undefined undefined null "s" 42
"q\"b\\s/\b\f\n\r\t\u0001\u001f é€😀" "\ud800 \udc00 x\ud800"
[3,"str",false,"x"]
{"1":"a","2":"b","z":1,"y":2} [[],{},[[]],{"a":{}}]
{"own":2} {} {}
```

### the gap, a replacer array or function, and toJSON

```x
(%js "{\n  const value = { a: [1, { b: 2 }, []], c: {}, d: 'e' };\n  console.log(JSON.stringify(value, null, 2));\n  console.log(JSON.stringify(value, null, '--'));\n  console.log(JSON.stringify([1, [2]], null, 20) === JSON.stringify([1, [2]], null, 10), JSON.stringify({ a: 1 }, null, 'abcdefghijklmnop'));\n  console.log(JSON.stringify({ a: 1 }, null, 0), JSON.stringify({ a: 1 }, null, -3), JSON.stringify({ a: 1 }, null, ''), JSON.stringify({ a: [] }, null, new Number(1)));\n  console.log(JSON.stringify({ a: 1, b: 2, c: { a: 3, d: 4 } }, ['a', 'c', 'a', 1]));\n  console.log(JSON.stringify({ 1: 'one', b: 2 }, [1, new String('b'), {}]));\n  console.log(JSON.stringify({ a: 1, b: 'x', c: [1, 2] }, function (k, v) {\n    if (k === '') return v;\n    if (typeof v === 'number') return v + 100;\n    if (k === 'b') return undefined;\n    return v;\n  }));\n  console.log(JSON.stringify({ date: { toJSON(k) { return 'toJSON with key ' + JSON.stringify(k); } }, list: [{ toJSON() { return 7; } }] }));\n  console.log(JSON.stringify({ toJSON() { return undefined; } }), JSON.stringify([{ toJSON: 5 }]));\n}")
```
---
```output
{
  "a": [
    1,
    {
      "b": 2
    },
    []
  ],
  "c": {},
  "d": "e"
}
{
--"a": [
----1,
----{
------"b": 2
----},
----[]
--],
--"c": {},
--"d": "e"
}
true {
abcdefghij"a": 1
}
{"a":1} {"a":1} {"a":1} {
 "a": []
}
{"a":1,"c":{"a":3}}
{"1":"one","b":2}
{"a":101,"c":[101,102]}
{"date":"toJSON with key \"date\"","list":[7]}
undefined [{"toJSON":5}]
```

### a circular structure is a TypeError naming the path around it; a shared object is not

```x
(%js "{\n  const tries = [];\n  const c = { a: { b: {} } }; c.a.b.c = c; tries.push(c);\n  const d = []; d.push(d); tries.push(d);\n  class K { constructor() { this.self = this; } }\n  tries.push({ k: new K() });\n  const f = { list: [1, {}] }; f.list[1].back = f.list; tries.push(f);\n  for (const t of tries) { try { JSON.stringify(t); } catch (e) { console.log(e.constructor.name + ': ' + e.message); } }\n  const shared = { s: 1 };\n  console.log(JSON.stringify({ x: shared, y: shared, z: [shared, shared] }));\n  try { JSON.stringify({ get bad() { throw new RangeError('getter'); } }); } catch (e) { console.log(e.constructor.name, e.message); }\n  const round = { n: [1, 2.5, -3], s: 'é\"\\n', o: { t: true, f: null } };\n  console.log(JSON.stringify(JSON.parse(JSON.stringify(round))) === JSON.stringify(round));\n}")
```
---
```output
TypeError: Converting circular structure to JSON
    --> starting at object with constructor 'Object'
    |     property 'a' -> object with constructor 'Object'
    |     property 'b' -> object with constructor 'Object'
    --- property 'c' closes the circle
TypeError: Converting circular structure to JSON
    --> starting at object with constructor 'Array'
    --- index 0 closes the circle
TypeError: Converting circular structure to JSON
    --> starting at object with constructor 'K'
    --- property 'self' closes the circle
TypeError: Converting circular structure to JSON
    --> starting at object with constructor 'Array'
    |     index 1 -> object with constructor 'Object'
    --- property 'back' closes the circle
{"x":{"s":1},"y":{"s":1},"z":[{"s":1},{"s":1}]}
RangeError getter
true
```
