Scripts run end to end (`lib/javascript/script.x`): parsed, compiled to x
forms and evaluated, printing through console.log.  Each expectation is
node's output for the same Script, run by `vm.runInThisContext`; an error
that leaves the Script is shown as node's prompt shows it.

## values

### arithmetic, string concatenation and the infinities

```x
(%js "console.log(1 + 2, 'a' + 1, 7 / 2, -7 % 3, 2 - '5', '3' * '4', 1 / 0, -1 / 0, 0 / 0);")
```
---
```output
3 a1 3.5 -1 -3 12 Infinity -Infinity NaN
```

### numbers printed as Number::toString prints them

```x
(%js "console.log(1e21, 123.456, 0.25, 1.5e-7, -0, [-0], 100, 2e3, 255 .toString(), (12).toString());")
```
---
```output
1e+21 123.456 0.25 1.5e-7 -0 [ -0 ] 100 2000 255 12
```

### equality and typeof

```x
(%js "console.log(1 == '1', 1 === '1', null == undefined, null === undefined, NaN == NaN, typeof null, typeof undefined, typeof {}, typeof 'x', typeof 1, typeof true, typeof function () {});")
```
---
```output
true false true false false object undefined object string number boolean function
```

### logical, comma, conditional, void and bitwise operators

```x
(%js "var n = 0;\nconsole.log(true && 'yes', null || 'default', 0 || '', (n++, n++, n), n > 1 ? 'big' : 'small', void 0, !!'x', ~5, 5 & 3, 5 | 3, 5 ^ 3, 1 << 4, -16 >> 2, -16 >>> 28);")
```
---
```output
yes default  2 big undefined true -6 1 7 6 16 -4 15
```

### conversions to string and number

```x
(%js "console.log(String(null), String([1, [2, 3]]), String({}), Number(''), Number('  12  '), Number('0x10'), Number('1e3'), Number('x'), +true, parseInt('0x1f'), parseInt('12px'), parseFloat('3.25abc'), isNaN('x'));")
```
---
```output
null 1,2,3 [object Object] 0 12 16 1000 NaN 1 31 12 3.25 true
```

### template literals

```x
(%js "var a = 2, b = 3;\nconsole.log(`${a} + ${b} = ${a + b}`, `line\\none`, `x${''}y`);")
```
---
```output
2 + 3 = 5 line
one xy
```

## statements

### hoisting: functions whole, var as undefined, let in its dead zone

```x
(%js "console.log(typeof later, v);\nvar v = 1;\nfunction later() { return 'up'; }\ntry { t; } catch (e) { console.log(e.name); }\nlet t = 2;\nconsole.log(later(), v, t);")
```
---
```output
function undefined
ReferenceError
up 1 2
```

### a let loop binds each iteration, a var loop one binding

```x
(%js "var fs = [];\nfor (let i = 0; i < 3; i++) { fs.push(function () { return i; }); }\nconsole.log(fs.map(function (f) { return f(); }));\nvar gs = [];\nfor (var j = 0; j < 3; j++) { gs.push(() => j); }\nconsole.log(gs.map(g => g()));")
```
---
```output
[ 0, 1, 2 ]
[ 3, 3, 3 ]
```

### switch, labelled break and continue, do and while

```x
(%js "function kind(x) { switch (x) { case 1: return 'one'; case 2: case 3: return 'few'; default: return 'many'; } }\nconsole.log(kind(1), kind(3), kind(9));\nvar out = [];\nouter: for (var i = 0; i < 3; i++) { for (var j = 0; j < 3; j++) { if (j === 1) continue outer; if (i === 2) break outer; out.push(i + ':' + j); } }\nconsole.log(out);\nvar k = 0; do { k++; } while (k < 5); var w = 10; while (w > 3) w -= 3;\nconsole.log(k, w);")
```
---
```output
one few many
[ '0:0', '1:0' ]
5 1
```

### for-in visits integer keys in order, then the others as made

```x
(%js "var o = { b: 1, a: 2, 2: 'two', 1: 'one' };\nvar ks = [];\nfor (var k in o) ks.push(k);\nconsole.log(ks, 'a' in o, 'z' in o, delete o.a, o);")
```
---
```output
[ '1', '2', 'b', 'a' ] true false true { '1': 'one', '2': 'two', b: 1 }
```

### try, catch and finally, a finally running past a return

```x
(%js "try { null.x; } catch (e) { console.log(e instanceof TypeError, e.name); }\ntry { undefinedName; } catch (e) { console.log(e.name); }\ntry { throw 42; } catch (e) { console.log(e); } finally { console.log('finally'); }\nfunction f() { try { return 'try'; } finally { console.log('cleanup'); } }\nconsole.log(f());")
```
---
```output
true TypeError
ReferenceError
42
finally
cleanup
try
```

### an empty catch still catches, and an empty finally is one, in functions and generators

```x
(%js "function t1() { try { throw 1; } catch (e) { } return \"after\"; }\nconsole.log(t1());\nfunction t2() { try { null.x; } catch ({ message }) { } finally { console.log(\"finally\"); } return \"done\"; }\nconsole.log(t2());\nfunction t3() { try { return \"kept\"; } finally { } }\nconsole.log(t3());\nfunction t4() { try { throw \"out\"; } finally { } }\ntry { t4(); } catch (e) { console.log(\"caught\", e); }\ntry { } finally { }\ntry { } catch (e) { }\ntry { throw 1; } catch (e) { ; }\nfunction t5() { for (var i = 0, n = 0; i < 3; i++) { try { if (i === 1) throw i; n += 10; } catch (e) { } } return n; }\nconsole.log(t5());\nfunction t6() { try { try { throw \"inner\"; } catch (e) { } throw \"outer\"; } catch (e) { return e; } }\nconsole.log(t6());\nfunction* g1() { try { yield 1; throw 2; } catch (e) { } yield 3; try { yield 4; } finally { } }\nconsole.log([...g1()]);\nvar g2 = g1(); g2.next(); console.log(g2.throw(new Error(\"x\")), g2.return(9), g2.next());\nfunction* g3() { try { yield 1; } finally { } }\nvar g4 = g3(); g4.next(); try { g4.throw(\"through\"); } catch (e) { console.log(\"caught\", e); }\nnew Promise((r, j) => j(5)).catch(e => { try { throw e; } catch (x) { } return \"settled\"; }).then(v => console.log(v));")
```
---
```output
after
finally
done
kept
caught out
20
outer
[ 1, 3, 4 ]
{ value: 3, done: false } { value: 9, done: true } { value: undefined, done: true }
caught through
settled
```

### the completion value of a Script

```x
(%js-value "var x = 1; x + 41;")
(%js-value "if (true) { 't' } else { 1 }")
(%js-value "var y = 2;")
```
---
```output
42
't'
undefined
```

## functions

### closures keep their variables

```x
(%js "function counter() { var n = 0; return function () { n += 1; return n; }; }\nvar c = counter(); c(); c();\nconsole.log(c(), typeof counter, typeof c());")
```
---
```output
3 function number
```

### arrow functions take this from where they are written

```x
(%js "var o = { n: 41, f: function () { return [1, 2].map(x => x + this.n); } };\nconsole.log(o.f(), (() => 7)(), ((a, b) => a * b)(6, 7));")
```
---
```output
[ 42, 43 ] 7 42
```

### default and rest parameters, spread arguments, arguments

```x
(%js "function f(a, b = 2, ...r) { return [a, b, r]; }\nconsole.log(f(1), f(1, 5, 6, 7), Math.max(...[3, 9, 4]), [0, ...[1, 2], 3]);\nfunction g() { return arguments.length; }\nconsole.log(g(1, 2, 3), g());")
```
---
```output
[ 1, 2, [] ] [ 1, 5, [ 6, 7 ] ] 9 [ 0, 1, 2, 3 ]
3 0
```

### arguments in a parameter's default: the function's own, an arrow's its function's, and a parameter of that name in its place

```x
(%js "function f1(a = arguments.length, b = arguments[0]) { return [a, b]; }\nconsole.log(f1(), f1(undefined, undefined, 3), f1(7));\nfunction f2(a = () => arguments[1]) { return a(); }\nconsole.log(f2(undefined, \"second\"));\nfunction f3({ n = arguments.length } = {}, [m = arguments[2]] = []) { return [n, m, arguments.length]; }\nconsole.log(f3(undefined, undefined, \"third\"));\nclass K1 { constructor(a = arguments.length) { this.a = a; } m(a = arguments.length) { return a; } }\nconsole.log(new K1(undefined, 1).a, new K1().m(undefined, 1, 2));\nfunction* g1(a = arguments.length) { yield a; yield arguments.length; }\nconsole.log([...g1(undefined, 5)]);\nfunction f4() { return ((a = arguments[0]) => a)(); }\nconsole.log(f4(\"outer\"));\nfunction f5(a = 1) { a = 2; return [a, arguments[0], arguments.length]; }\nconsole.log(f5(), f5(9));\nfunction f6(arguments) { return arguments; }\nconsole.log(f6(4), f6());\nfunction f7(a = arguments, b = a.length) { return b; }\nconsole.log(f7(undefined, undefined), f7.length);")
```
---
```output
[ 0, undefined ] [ 3, undefined ] [ 7, 7 ]
second
[ 3, 'third', 3 ]
2 3
[ 2, 2 ]
outer
[ 2, undefined, 0 ] [ 2, 9, 1 ]
4 undefined
2 0
```

### this in sloppy and strict functions

```x
(%js "function sloppy() { return typeof this; }\nfunction strict() { 'use strict'; return typeof this; }\nconsole.log(sloppy(), strict(), typeof this, this.Math === Math);")
```
---
```output
object undefined object true
```

### functions are named by their declarations and their bindings

```x
(%js "function named() {}\nvar anon = function () {};\nconsole.log(named, anon, [named], { f: named }, Math.max, named.name, anon.name);")
```
---
```output
[Function: named] [Function: anon] [ [Function: named] ] { f: [Function: named] } [Function: max] named anon
```

## objects

### shorthand, computed keys, methods, getters and setters

```x
(%js "var k = 'dyn', x = 5;\nvar o = { x, [k + 1]: true, m() { return this.x * 2; }, get g() { return 'got'; }, set s(v) { this.x = v; } };\no.s = 21;\nconsole.log(o, o.m(), o.g, Object.keys(o));")
```
---
```output
{ x: 21, dyn1: true, m: [Function: m], g: [Getter], s: [Setter] } 42 got [ 'x', 'dyn1', 'm', 'g', 's' ]
```

### constructors and prototypes

```x
(%js "function Foo() { this.a = 1; }\nFoo.prototype.hi = function () { return 'hi ' + this.a; };\nvar f = new Foo();\nconsole.log(f, f.hi(), f instanceof Foo, Object.getPrototypeOf(f) === Foo.prototype, Object.create(null), f.constructor === Foo);")
```
---
```output
Foo { a: 1 } hi 1 true true [Object: null prototype] {} true
```

### defineProperty and property descriptors

```x
(%js "var o = {};\nObject.defineProperty(o, 'hidden', { value: 1, enumerable: false });\nObject.defineProperty(o, 'shown', { value: 2, enumerable: true });\nconsole.log(o, o.hidden, Object.getOwnPropertyNames(o), Object.getOwnPropertyDescriptor(o, 'shown'));")
```
---
```output
{ shown: 2 } 1 [ 'hidden', 'shown' ] { value: 2, writable: false, enumerable: true, configurable: false }
```

## built-ins

### String.prototype methods

```x
(%js "console.log('abc'.toUpperCase(), 'a,b,,c'.split(','), 'hello'.indexOf('l'), 'hello'.slice(1, -1), 'hello'.charAt(1), 'A'.charCodeAt(0), String.fromCharCode(72, 105), '  pad  '.trim(), 'abc'.length, 'abc'[1]);")
```
---
```output
ABC [ 'a', 'b', '', 'c' ] 2 ell e 65 Hi pad 3 b
```

### Array.prototype methods, length and holes

```x
(%js "var a = [5, 1, 4, 2, 3];\nconsole.log(a.map(x => x * 2), a.filter(x => x % 2), a.reduce((s, x) => s + x, 0), a.join('-'));\nconsole.log(a.slice().sort(), a.concat([6], 7), a.indexOf(4), a.some(x => x > 4), a.every(x => x > 0));\nvar b = [1, 2, 3]; b.push(4); b.pop(); b.unshift(0); b.shift(); b.length = 2; b[4] = 9;\nconsole.log(b, b.length, Array.isArray(b), Array.isArray('b'));")
```
---
```output
[ 10, 2, 8, 4, 6 ] [ 5, 1, 3 ] 15 5-1-4-2-3
[ 1, 2, 3, 4, 5 ] [
  5, 1, 4, 2,
  3, 6, 7
] 2 true true
[ 1, 2, <2 empty items>, 9 ] 5 true false
```

## console

### objects, arrays, holes and empty ones

```x
(%js "console.log({ a: 1, b: 'two', c: [1, 2, { d: 3 }] }, [1, , 3], {}, []);")
```
---
```output
{ a: 1, b: 'two', c: [ 1, 2, { d: 3 } ] } [ 1, <1 empty item>, 3 ] {} []
```

### past depth 2 an object is its name; a cycle is a reference

```x
(%js "var o = { a: { b: { c: { d: 1 } } } }; var r = { x: 1 }; r.self = r;\nconsole.log(o, r, [[1, [2, [3, [4]]]]]);")
```
---
```output
{ a: { b: { c: [Object] } } } <ref *1> { x: 1, self: [Circular *1] } [ [ 1, [ 2, [Array] ] ] ]
```

### a string is quoted by the quote it does not hold

```x
(%js "console.log(['it\\'s', 'say \"hi\"', 'tab\\there', 'both \\' and \"', 'back\\\\slash']);")
```
---
```output
[ "it's", 'say "hi"', 'tab\there', `both ' and "`, 'back\\slash' ]
```

### past 80 columns the entries go a line each; short array entries in columns

```x
(%js "console.log([1, 2, 3, 4, 5, 6, 7]);\nconsole.log([1, 2, 3, 4, 5, 6]);\nconsole.log({ aaaaaaaaaaaaaa: 1111111111, bbbbbbbbbbbbbbbbb: 2222222222, ccccccccccccc: 333333333333 });\nconsole.log(['apple', 'banana', 'cherry', 'dates', 'elderberry', 'figs', 'grape']);")
```
---
```output
[
  1, 2, 3, 4,
  5, 6, 7
]
[ 1, 2, 3, 4, 5, 6 ]
{
  aaaaaaaaaaaaaa: 1111111111,
  bbbbbbbbbbbbbbbbb: 2222222222,
  ccccccccccccc: 333333333333
}
[ 'apple', 'banana', 'cherry', 'dates', 'elderberry', 'figs', 'grape' ]
```

### format directives in the first argument

```x
(%js "console.log('%s is %d years and %i, %f%%', 'Bob', '42.5', 42.9, '3.5x', 'extra');\nconsole.log('%O and %c%s', { a: 1 }, 'color: red', 'tail', 'more');\nconsole.log('100%', 5, '%s');")
```
---
```output
Bob is 42.5 years and 42, 3.5% extra
{ a: 1 } and tail more
100% 5 %s
```

## errors

### an Error with no stack is shown in brackets

```x
(%js "var e = new Error('boom'); var te = new TypeError('t');\nvar q = new Error('');\nconsole.log(e, [te], q, String(e), e.message, e instanceof Error, Object.prototype.toString.call(e));")
```
---
```output
[Error: boom] [ [TypeError: t] ] [Error] Error: boom boom true [object Error]
```

### an error leaving the Script ends it

```x
(%js "console.log('before');\nthrow new RangeError('bad range');")
(%js "throw { code: 7 };")
```
---
```output
before
Uncaught RangeError: bad range
Uncaught { code: 7 }
```

### a syntax error names its line and column

```x
(%js "var a = 1;\nvar = 2;")
```
---
```output
Uncaught SyntaxError: Unexpected token = (2:5)
```
