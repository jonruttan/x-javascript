Reflect (26.1): the object internal methods as functions, a Boolean where
an Object function would throw, a receiver for get and set, apply and
construct with a new target, and the TypeErrors V8 throws, run end to end.
Each expectation is node's output for the same Script, run by
`vm.runInThisContext`.

## Reflect

### each function on an object, with its receiver, its Boolean answers and a new target

```x
(%js "var s = Symbol(\"s\"), o = { a: 1, get g() { return this.a; }, set w(v) { this.seen = v; } };\no[s] = 2; o[2] = \"two\"; o[1] = \"one\";\nconsole.log(Reflect.get(o, \"a\"), Reflect.get(o, \"g\"), Reflect.get(o, \"g\", { a: 7 }), Reflect.get(o, s), Reflect.get(o, \"nope\"), Reflect.get([5, 6], 1));\nvar r = {};\nconsole.log(Reflect.set(o, \"a\", 3), o.a, Reflect.set(o, \"w\", 9, r), r.seen, o.seen, Reflect.set(Object.freeze({ x: 1 }), \"x\", 2), Reflect.set(o, \"fresh\", 1, r), r.fresh, \"fresh\" in o);\nconsole.log(Reflect.has(o, \"a\"), Reflect.has(o, \"toString\"), Reflect.has(o, s), Reflect.has(o, \"zz\"), Reflect.has([1], 0), Reflect.has([1], \"length\"));\nconsole.log(Reflect.ownKeys(o).map(String).join(), Reflect.ownKeys([1, 2]).join(), Reflect.ownKeys({}).length);\nconsole.log(Reflect.deleteProperty(o, \"a\"), \"a\" in o, Reflect.deleteProperty(o, \"absent\"), Reflect.deleteProperty(Object.freeze({ k: 1 }), \"k\"), Reflect.deleteProperty([1], \"length\"));\nvar d = {};\nconsole.log(Reflect.defineProperty(d, \"x\", { value: 1 }), Reflect.defineProperty(d, \"x\", { value: 2 }), d.x, Reflect.defineProperty(Object.preventExtensions({}), \"y\", { value: 1 }), Reflect.defineProperty(d, \"z\", { get: function () { return 5; }, enumerable: true }), d.z, Object.keys(d).join());\nvar desc = Reflect.getOwnPropertyDescriptor(d, \"x\");\nconsole.log(desc.value, desc.writable, desc.enumerable, desc.configurable, Reflect.getOwnPropertyDescriptor(d, \"none\"), typeof Reflect.getOwnPropertyDescriptor(d, \"z\").get);\nvar p = {}, child = Object.create(p);\nconsole.log(Reflect.getPrototypeOf(child) === p, Reflect.getPrototypeOf(Object.create(null)), Reflect.setPrototypeOf(child, null), Reflect.getPrototypeOf(child), Reflect.setPrototypeOf(Object.preventExtensions({}), p), Reflect.setPrototypeOf(p, child), Reflect.setPrototypeOf(child, child));\nvar e = {};\nconsole.log(Reflect.isExtensible(e), Reflect.preventExtensions(e), Reflect.isExtensible(e), Reflect.isExtensible(Object.freeze({})));\nfunction add(a, b) { return (this && this.base || 0) + a + b; }\nconsole.log(Reflect.apply(add, { base: 10 }, [1, 2]), Reflect.apply(add, null, { length: 2, 0: 3, 1: 4 }), Reflect.apply(Math.max, undefined, [1, 9, 3]));\nclass P { constructor(v) { this.v = v; } }\nclass Q extends P {}\nvar made = Reflect.construct(P, [4]), other = Reflect.construct(P, [5], Q);\nconsole.log(made.v, made instanceof P, other.v, other instanceof Q, Reflect.construct(Map, []) instanceof Map, Reflect.construct(Array, [3]).length);\nconsole.log(typeof Reflect, String(Reflect), Object.prototype.toString.call(Reflect), Reflect.get.length, Reflect.apply.length, Reflect.construct.length, Reflect.set.length, Reflect.defineProperty.length);")
```
---
```output
1 1 7 2 undefined 6
true 3 true 9 undefined false true 1 false
true true true false true true
1,2,a,g,w,Symbol(s) 0,1,length 0
true false true false false
true false 1 false true 5 z
1 false false false undefined function
true null true null false true false
true true false false
13 7 9
4 true 5 true true 3
object [object Reflect] [object Reflect] 2 3 2 3 3
```

### a target that is no object, a descriptor that is none, and what cannot be called or constructed

```x
(%js "function msg(f) { try { f(); } catch (e) { return e.constructor.name + \": \" + e.message; } return \"no throw\"; }\nconsole.log(msg(function () { Reflect.get(1, \"a\"); }));\nconsole.log(msg(function () { Reflect.set(\"s\", \"a\", 1); }));\nconsole.log(msg(function () { Reflect.has(null, \"a\"); }));\nconsole.log(msg(function () { Reflect.ownKeys(undefined); }));\nconsole.log(msg(function () { Reflect.deleteProperty(true, \"a\"); }));\nconsole.log(msg(function () { Reflect.defineProperty(1, \"a\", {}); }));\nconsole.log(msg(function () { Reflect.defineProperty({}, \"a\", 1); }));\nconsole.log(msg(function () { Reflect.getOwnPropertyDescriptor(1, \"a\"); }));\nconsole.log(msg(function () { Reflect.getPrototypeOf(1); }));\nconsole.log(msg(function () { Reflect.setPrototypeOf(1, null); }));\nconsole.log(msg(function () { Reflect.setPrototypeOf({}, 1); }));\nconsole.log(msg(function () { Reflect.isExtensible(1); }));\nconsole.log(msg(function () { Reflect.preventExtensions(1); }));\nconsole.log(msg(function () { Reflect.apply(1, null, []); }));\nconsole.log(msg(function () { Reflect.apply(Math.max, null); }));\nconsole.log(msg(function () { Reflect.construct(1, []); }));\nconsole.log(msg(function () { new Reflect.get({}, \"a\"); }));\nconsole.log(msg(function () { Reflect(); }));")
```
---
```output
TypeError: Reflect.get called on non-object
TypeError: Reflect.set called on non-object
TypeError: Reflect.has called on non-object
TypeError: Reflect.ownKeys called on non-object
TypeError: Reflect.deleteProperty called on non-object
TypeError: Reflect.defineProperty called on non-object
TypeError: Property description must be an object: 1
TypeError: Reflect.getOwnPropertyDescriptor called on non-object
TypeError: Reflect.getPrototypeOf called on non-object
TypeError: Reflect.setPrototypeOf called on non-object
TypeError: Object prototype may only be an Object or null: 1
TypeError: Reflect.isExtensible called on non-object
TypeError: Reflect.preventExtensions called on non-object
TypeError: Function.prototype.apply was called on 1, which is a number and not a function
TypeError: CreateListFromArrayLike called on non-object
TypeError: 1 is not a constructor
TypeError: Reflect.get is not a constructor
TypeError: Reflect is not a function
```
