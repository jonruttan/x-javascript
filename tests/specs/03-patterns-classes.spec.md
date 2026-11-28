Destructuring (12.14.5, 13.3.3) and classes (14.5), run end to end.  Each
expectation is node's output for the same Script, run by
`vm.runInThisContext`.

## destructuring

### an array pattern: defaults, holes, a rest, nesting, a String

```x
(%js "{\n  const [a, b = 5, , ...r] = [1, undefined, 3, 4, 5];\n  console.log(a, b, r);\n  const [p, [q, [s]], t] = [1, [2, [3]]];\n  console.log(p, q, s, t);\n  const [c, ...cs] = 'abc';\n  console.log(c, cs);\n}")
```
---
```output
1 5 [ 4, 5 ]
1 2 3 undefined
a [ 'b', 'c' ]
```

### an object pattern: renames, defaults, computed keys, nesting

```x
(%js "{\n  const { a, b: { c, d = 4 }, e = 5, ['k' + 1]: k } = { a: 1, b: { c: 3 }, k1: 'key' };\n  console.log(a, c, d, e, k);\n  const { length, 0: first } = 'four';\n  console.log(length, first);\n}")
```
---
```output
1 3 4 5 key
4 f
```

### an assignment's target is a pattern; its value is the right side

```x
(%js "{\n  let x = 1, y = 2;\n  [x, y] = [y, x];\n  console.log(x, y);\n  let m, n;\n  ({ m, n = 2 } = { m: 1 });\n  console.log(m, n);\n  const o = {};\n  console.log(({ x: o.p, y: o['q'], z: [o.r] } = { x: 1, y: 2, z: [3] }).x, o);\n  console.log([m, n] = [7, 8], m + n);\n}")
```
---
```output
2 1
1 2
1 { p: 1, q: 2, r: 3 }
[ 7, 8 ] 15
```

### parameters, a catch clause and a for loop take patterns

```x
(%js "function pick({ a, b = 2 }, [c, d] = [3, 4], ...[e, g]) { return [a, b, c, d, e, g]; }\nconsole.log(pick({ a: 1 }), pick({ a: 1, b: 0 }, [9, 8], 7, 6), pick.length);\nconst add = ({ x }, [y]) => x + y;\nconsole.log(add({ x: 1 }, [2]));\ntry { null.x; } catch ({ name }) { console.log(name); }\nfor (var [i, j] = [0, 10]; i < 2; i++, j--) console.log(i, j);")
```
---
```output
[ 1, 2, 3, 4, undefined, undefined ] [ 1, 0, 9, 8, 7, 6 ] 1
3
TypeError
0 10
1 9
```

### a default that makes a function names it; var patterns hoist

```x
(%js "{\n  const { fn = function () {}, arrow = () => 1, keep = function own() {} } = {};\n  const [el = function () {}] = [];\n  console.log(fn.name, arrow.name, keep.name, el.name);\n}\nconsole.log(typeof hoisted, typeof alsoHoisted);\nvar { hoisted, inner: [alsoHoisted] } = { hoisted: 1, inner: [2] };\nconsole.log(hoisted, alsoHoisted);")
```
---
```output
fn arrow own el
undefined undefined
1 2
```

### what cannot be taken apart is a TypeError

```x
(%js "try { var [z1] = undefined; } catch (e) { console.log(e.name + ': ' + e.message); }\ntry { var [z2] = null; } catch (e) { console.log(e.name + ': ' + e.message); }\ntry { let [z3] = 5; } catch (e) { console.log(e.name + ': ' + e.message); }\ntry { var { z4 } = undefined; } catch (e) { console.log(e.name + ': ' + e.message); }\ntry { var { z5 } = null; } catch (e) { console.log(e.name + ': ' + e.message); }\ntry { const { z6 } = 1; z6 = 2; } catch (e) { console.log(e.name + ': ' + e.message); }")
```
---
```output
TypeError: undefined is not iterable
TypeError: null is not iterable
TypeError: 5 is not iterable
TypeError: Cannot destructure property 'z4' of 'undefined' as it is undefined.
TypeError: Cannot destructure property 'z5' of 'null' as it is null.
TypeError: Assignment to constant variable.
```

## classes

### a constructor, methods, accessors and static methods

```x
(%js "{\n  class Point {\n    constructor(x, y) { this.x = x; this.y = y; }\n    norm() { return this.x * this.x + this.y * this.y; }\n    get sum() { return this.x + this.y; }\n    set sum(v) { this.x = v; }\n    static origin() { return new Point(0, 0); }\n  }\n  const p = new Point(3, 4);\n  console.log(p, p.norm(), p.sum, Point.origin(), typeof Point, Point.name, Point.length);\n  p.sum = 10;\n  console.log(p.x, Object.keys(p), Object.getOwnPropertyNames(Point.prototype), p.constructor === Point);\n  console.log(Object.getOwnPropertyDescriptor(Point, 'prototype').writable, Object.keys(Point), Object.keys(Point.prototype));\n}")
```
---
```output
Point { x: 3, y: 4 } 25 7 Point { x: 0, y: 0 } function Point 2
10 [ 'x', 'y' ] [ 'constructor', 'norm', 'sum' ] true
false [] []
```

### a class as node shows it

```x
(%js "{\n  class Plain {}\n  class Child extends Plain {}\n  console.log(Plain, Child, [Plain], { Plain }, class {}, class Named {}.name, new Child());\n  const anon = class {};\n  console.log(anon.name, anon, new anon());\n}")
```
---
```output
[class Plain] [class Child extends Plain] [ [class Plain] ] { Plain: [class Plain] } [class (anonymous)] Named Child {}
anon [class anon] anon {}
```

### extends: super calls, super methods, statics inherited

```x
(%js "{\n  class Animal {\n    constructor(name) { this.name = name; }\n    speak() { return this.name + ' makes a sound'; }\n    static create(n) { return new this(n); }\n  }\n  class Dog extends Animal {\n    constructor(name) { super(name); this.kind = 'dog'; }\n    speak() { return super.speak() + ': woof'; }\n    static create(n) { const d = super.create(n); d.made = true; return d; }\n  }\n  class Puppy extends Dog {}\n  const d = new Dog('Rex');\n  console.log(d, d.speak(), d instanceof Animal, Dog.create('Fido'), new Puppy('Bit'));\n  console.log(Object.getPrototypeOf(Dog) === Animal, Object.getPrototypeOf(Dog.prototype) === Animal.prototype, Puppy.length, Dog.length);\n}")
```
---
```output
Dog { name: 'Rex', kind: 'dog' } Rex makes a sound: woof true Dog { name: 'Fido', kind: 'dog', made: true } Puppy { name: 'Bit', kind: 'dog' }
true true 0 1
```

### this in a derived constructor waits for super

```x
(%js "{\n  class Base { constructor() { this.base = true; } }\n  class Early extends Base { constructor() { this.x = 1; super(); } }\n  class Twice extends Base { constructor() { super(); super(); } }\n  class Never extends Base { constructor() {} }\n  class Arrow extends Base { constructor() { const me = () => this; super(); this.same = me() === this; } }\n  class Other extends Base { constructor() { return { other: true }; } }\n  try { new Early(); } catch (e) { console.log(e.name + ': ' + e.message); }\n  try { new Twice(); } catch (e) { console.log(e.name + ': ' + e.message); }\n  try { new Never(); } catch (e) { console.log(e.name + ': ' + e.message); }\n  console.log(new Arrow(), new Other());\n}")
```
---
```output
ReferenceError: Must call super constructor in derived class before accessing 'this' or returning from derived constructor
ReferenceError: Super constructor may only be called once
ReferenceError: Must call super constructor in derived class before accessing 'this' or returning from derived constructor
Arrow { base: true, same: true } { other: true }
```

### a class is called with new, its code is strict, its name waits for it

```x
(%js "{\n  class A { m() { return this; } }\n  try { A(); } catch (e) { console.log(e.name + ': ' + e.message); }\n  try { class B extends 5 {} } catch (e) { console.log(e.name + ': ' + e.message); }\n  try { new Later(); } catch (e) { console.log(e.name); }\n  class Later {}\n  const m = new A().m;\n  console.log(m(), typeof A.prototype.m, 'prototype' in A.prototype.m);\n  try { new (A.prototype.m)(); } catch (e) { console.log(e.name); }\n}")
```
---
```output
TypeError: Class constructor A cannot be invoked without 'new'
TypeError: Class extends value 5 is not a constructor or null
ReferenceError
undefined function false
TypeError
```

### class expressions, computed and quoted method names, an inner name

```x
(%js "{\n  const K = 'dyn';\n  const A = class {\n    [K + 'M']() { return 1; }\n    static get v() { return 2; }\n    'quoted name'() { return 3; }\n    static [K]() { return 4; }\n  };\n  console.log(A.name, new A().dynM(), A.v, new A()['quoted name'](), A.dyn(), Object.getOwnPropertyNames(A.prototype));\n  const B = class Inner { who() { return Inner.name; } };\n  console.log(B.name, new B().who(), typeof Inner, A.prototype.dynM.name);\n}")
```
---
```output
A 1 2 3 4 [ 'constructor', 'dynM', 'quoted name' ]
Inner Inner undefined dynM
```

### a class extends a built-in

```x
(%js "{\n  class MyError extends Error {\n    constructor(message) { super(message); this.name = 'MyError'; }\n  }\n  const e = new MyError('bad');\n  console.log(e instanceof MyError, e instanceof Error, e.message, String(e), Object.prototype.toString.call(e));\n  class Stack extends Array { top() { return this[this.length - 1]; } }\n  const s = new Stack();\n  s.push(1, 2, 3);\n  console.log(s.top(), s.length, s instanceof Array, Array.isArray(s));\n  class Bare extends null {}\n  console.log(Object.getPrototypeOf(Bare.prototype), Bare);\n}")
```
---
```output
true true bad MyError: bad [object Error]
3 3 true true
null [class Bare]
```

