Proxy (26.2) and the proxy object internal methods (9.5): the traps each
operation asks for and their order, the invariants held to with V8's
TypeErrors, revoked proxies, and the ordinary DefineOwnProperty and
SetPrototypeOf (9.1.6, 9.1.2) a proxy hands its work to, run end to end.
Each expectation is node's output for the same Script, run by
`vm.runInThisContext`.

## Proxy

### handlers at work: default values, validation, calls counted, classes, prototypes, iteration and JSON through a proxy

```x
(%js "function t(name, f) { try { console.log(name, f()); } catch (e) { console.log(name, String(e)); } }\nvar D = Object.defineProperty;\nt(\"negative\", () => { var a = new Proxy([1, 2, 3], { get: (t, k, r) => typeof k === \"string\" && /^-\\d+$/.test(k) ? t[t.length + +k] : Reflect.get(t, k, r) }); return [a[-1], a.length, a.map(x => x * 2)]; });\nt(\"validate\", () => { \"use strict\"; var p = new Proxy({}, { set(t, k, v) { if (typeof v !== \"number\") throw new TypeError(\"not a number: \" + v); t[k] = v; return true; } }); p.a = 1; p.b = \"x\"; });\nt(\"counting calls\", () => { var n = 0, f = new Proxy(function add(a, b) { return a + b; }, { apply(t, th, args) { n++; return t(...args) * 10; } }); return [f(1, 2), f.call(null, 3, 4), f.apply(null, [5, 6]), n, f.name, f.length]; });\nt(\"class\", () => { var C = new Proxy(class A { constructor(x) { this.x = x; } static s() { return 3; } }, { construct(t, args, nt) { return Reflect.construct(t, [args[0] + 1], nt); } }); class B extends C { } var b = new B(4); return [b.x, b instanceof B, b instanceof C, C.s()]; });\nt(\"class call\", () => new Proxy(class A { }, {})());\nt(\"proto chain\", () => { var p = new Proxy({}, { get(t, k, r) { return k === \"who\" ? r.name : undefined; }, has(t, k) { return k === \"q\"; } }); var o = Object.create(p); o.name = \"o\"; return [o.who, \"q\" in o, \"z\" in o]; });\nt(\"setter receiver\", () => { var p = new Proxy({ set v(x) { this.got = x; } }, {}); p.v = 5; return p.got; });\nt(\"super\", () => { class S { m() { return super.k; } } Object.setPrototypeOf(S.prototype, new Proxy({}, { get: (t, k) => \"super \" + String(k) })); return new S().m(); });\nt(\"generator\", () => { var p = new Proxy({ *[Symbol.iterator]() { yield 1; yield 2; } }, {}); return [...p]; });\nt(\"json reviver\", () => JSON.stringify(JSON.parse('{\"a\":{\"b\":1}}', function (k, v) { return k === \"a\" ? new Proxy(v, {}) : v; })));\nt(\"species\", () => { class M extends Array { static get [Symbol.species]() { return function () { return new Proxy([], {}); }; } } return M.from([1, 2]).map(x => x + 1).join(); });\nt(\"symbols\", () => { var s = Symbol(\"s\"), l = []; var p = new Proxy({}, { get(t, k) { l.push(typeof k); } }); p[s]; p.a; p[1]; return l; });\nt(\"template\", () => `${new Proxy({ toString() { return \"T\"; } }, {})}`);\nt(\"equality\", () => { var a = {}, p = new Proxy(a, {}); return [p === a, p == p, Object.is(p, p)]; });\nt(\"handler proxy\", () => { var l = []; var p = new Proxy({ a: 1 }, new Proxy({}, { get(t, k) { l.push(k); } })); p.a; \"a\" in p; return l; });\nt(\"revoke in trap\", () => { var r = Proxy.revocable({ a: 1 }, { get(t, k) { r.revoke(); return t[k]; } }); return [r.proxy.a, (() => { try { r.proxy.a; } catch (e) { return e.message; } })()]; });")
```
---
```output
negative [ 3, 3, [ 2, 4, 6 ] ]
validate TypeError: not a number: x
counting calls [ 30, 70, 110, 3, 'add', 2 ]
class [ 5, true, true, 3 ]
class call TypeError: Class constructor A cannot be invoked without 'new'
proto chain [ 'o', true, false ]
setter receiver 5
super super k
generator [ 1, 2 ]
json reviver {"a":{"b":1}}
species 2,3
symbols [ 'symbol', 'string', 'string' ]
template T
equality [ false, true, true ]
handler proxy [ 'get', 'has' ]
revoke in trap [ 1, "Cannot perform 'get' on a proxy that has been revoked" ]
```

### the traps each operation asks for, in order

```x
(%js "var log = [];\nvar H = new Proxy({}, { get(_, trap) { return function (t, k, ...r) { log.push(trap + (typeof k === \"string\" ? \":\" + k : typeof k === \"symbol\" ? \":\" + String(k) : \"\")); return Reflect[trap](t, k, ...r); }; } });\nfunction run(name, target, f) { log = []; var v; try { v = f(new Proxy(target, H)); } catch (e) { v = String(e); } console.log(name, \"|\", log.join(\" \"), \"|\", typeof v === \"object\" ? JSON.stringify(v) : String(v)); }\nrun(\"get\", { x: 1 }, p => p.x);\nrun(\"set\", { x: 1 }, p => p.x = 2);\nrun(\"set new\", {}, p => p.y = 2);\nrun(\"has\", {}, p => \"x\" in p);\nrun(\"delete\", { x: 1 }, p => delete p.x);\nrun(\"for-in\", { x: 1, y: 2 }, p => { var s = \"\"; for (var k in p) s += k; return s; });\nrun(\"for-in arr\", [7, 8], p => { var s = \"\"; for (var k in p) s += k; return s; });\nrun(\"inherits for-in\", { x: 1 }, p => { var o = Object.create(p); o.z = 1; var s = \"\"; for (var k in o) s += k; return s; });\nrun(\"inherits get\", { x: 1 }, p => Object.create(p).x);\nrun(\"inherits set\", { x: 1 }, p => { var o = Object.create(p); o.x = 5; return Object.keys(o).join(); });\nrun(\"inherits has\", { x: 1 }, p => \"x\" in Object.create(p));\nrun(\"keys\", { x: 1, y: 2 }, p => Object.keys(p));\nrun(\"assign\", { x: 1 }, p => Object.assign({}, p));\nrun(\"assign to\", {}, p => Object.assign(p, { q: 1 }).q);\nrun(\"names\", { x: 1 }, p => Object.getOwnPropertyNames(p));\nrun(\"hasOwn\", { x: 1 }, p => p.hasOwnProperty(\"x\"));\nrun(\"propEnum\", { x: 1 }, p => Object.prototype.propertyIsEnumerable.call(p, \"x\"));\nrun(\"freeze\", { x: 1 }, p => { Object.freeze(p); return Object.isFrozen(p); });\nrun(\"seal\", { x: 1 }, p => { Object.seal(p); return Object.isSealed(p); });\nrun(\"json\", { x: 1 }, p => JSON.stringify(p));\nrun(\"json arr\", [1], p => JSON.stringify(p));\nrun(\"instanceof\", {}, p => p instanceof Object);\nrun(\"rhs instanceof\", function () { }, p => ({}) instanceof p);\nrun(\"push\", [1], p => p.push(2));\nrun(\"concat\", [1], p => [0].concat(p));\nrun(\"spread\", [1, 2], p => [...p]);\nrun(\"destructure\", { a: 1 }, ({ a, b = 3 }) => a + b);\nrun(\"call\", function (a) { return a; }, p => p(4));\nrun(\"method call\", function () { return this.k; }, p => ({ k: 5, p }).p());\nrun(\"new\", function () { this.a = 1; }, p => new p());\nrun(\"new.target\", function () { return { t: new.target === undefined }; }, p => new p());\nrun(\"extends\", class { constructor() { this.b = 2; } }, p => { class D extends p { } return new D(); });\nrun(\"toString\", { x: 1 }, p => String(p));\nrun(\"add\", { x: 1 }, p => p + \"\");\nrun(\"typeof\", function () { }, p => typeof p);\nrun(\"defineProps\", {}, p => Object.defineProperties(p, { a: { value: 1 } }) === p);\nrun(\"as props\", { a: { value: 1 } }, p => Object.defineProperties({}, p).a);\nrun(\"as desc\", { value: 4 }, p => Object.defineProperty({}, \"x\", p).x);\nrun(\"bind\", function f(a, b) { }, p => p.bind(null, 1).name);\nrun(\"apply\", function (a, b) { return a + b; }, p => p.apply(null, [1, 2]));\nrun(\"setProto\", {}, p => Object.getPrototypeOf(Object.setPrototypeOf(p, null)));\nrun(\"isPrototypeOf\", {}, p => Object.prototype.isPrototypeOf(p));\nrun(\"array from\", { length: 2, 0: \"a\", 1: \"b\" }, p => Array.from(p));\nrun(\"symbols\", { [Symbol.iterator]: 1 }, p => Object.getOwnPropertySymbols(p).length);\nrun(\"reviver\", {}, p => JSON.parse('{\"a\":[1]}', function (k, v) { return k === \"0\" ? 9 : v; }));\nrun(\"then\", {}, p => { Promise.resolve(p); return 1; });\nrun(\"splice\", [1, 2, 3], p => p.splice(1, 1));\nvar wm = new WeakMap(), key = new Proxy({}, {}); wm.set(key, 1); console.log(wm.get(key), new Set([key]).has(key), key === key);")
```
---
```output
get | get:x | 1
set | set:x getOwnPropertyDescriptor:x defineProperty:x | 2
set new | set:y getOwnPropertyDescriptor:y defineProperty:y | 2
has | has:x | false
delete | deleteProperty:x | true
for-in | ownKeys getPrototypeOf getOwnPropertyDescriptor:x getOwnPropertyDescriptor:y | xy
for-in arr | ownKeys getPrototypeOf getOwnPropertyDescriptor:0 getOwnPropertyDescriptor:1 getOwnPropertyDescriptor:length | 01
inherits for-in | set:z ownKeys getPrototypeOf getOwnPropertyDescriptor:x | zx
inherits get | get:x | 1
inherits set | set:x | x
inherits has | has:x | true
keys | ownKeys getOwnPropertyDescriptor:x getOwnPropertyDescriptor:y | ["x","y"]
assign | ownKeys getOwnPropertyDescriptor:x get:x | {"x":1}
assign to | set:q getOwnPropertyDescriptor:q defineProperty:q get:q | 1
names | ownKeys | ["x"]
hasOwn | get:hasOwnProperty getOwnPropertyDescriptor:x | true
propEnum | getOwnPropertyDescriptor:x | true
freeze | preventExtensions ownKeys getOwnPropertyDescriptor:x defineProperty:x isExtensible ownKeys getOwnPropertyDescriptor:x | true
seal | preventExtensions ownKeys defineProperty:x isExtensible ownKeys getOwnPropertyDescriptor:x | true
json | get:toJSON ownKeys getOwnPropertyDescriptor:x get:x | {"x":1}
json arr | get:toJSON get:length get:0 | [1]
instanceof | getPrototypeOf | true
rhs instanceof | get:Symbol(Symbol.hasInstance) get:prototype | false
push | get:push get:length set:1 getOwnPropertyDescriptor:1 defineProperty:1 set:length getOwnPropertyDescriptor:length defineProperty:length | 2
concat | get:Symbol(Symbol.isConcatSpreadable) get:length has:0 get:0 | [0,1]
spread | get:Symbol(Symbol.iterator) get:length get:0 get:length get:1 get:length | [1,2]
destructure | get:a get:b | 4
call | apply | 4
method call | apply | 5
new | construct get:prototype | {"a":1}
new.target | construct get:prototype | {"t":false}
extends | get:prototype construct | {"b":2}
toString | get:Symbol(Symbol.toPrimitive) get:toString get:Symbol(Symbol.toStringTag) | [object Object]
add | get:Symbol(Symbol.toPrimitive) get:valueOf get:toString get:Symbol(Symbol.toStringTag) | [object Object]
typeof |  | function
defineProps | defineProperty:a | true
as props | ownKeys getOwnPropertyDescriptor:a get:a | 1
as desc | has:enumerable has:configurable has:value get:value has:writable has:get has:set | 4
bind | get:bind getPrototypeOf getOwnPropertyDescriptor:length get:length get:name | bound f
apply | get:apply apply | 3
setProto | setPrototypeOf getPrototypeOf | null
isPrototypeOf | getPrototypeOf | true
array from | get:Symbol(Symbol.iterator) get:length get:0 get:1 | ["a","b"]
symbols | ownKeys | 1
reviver |  | {"a":[9]}
then | get:then | 1
splice | get:splice get:length get:constructor has:1 get:1 has:2 get:2 set:1 getOwnPropertyDescriptor:1 defineProperty:1 deleteProperty:2 set:length getOwnPropertyDescriptor:length defineProperty:length | [2]
1 true true
```

### the invariants: what a trap may not answer

```x
(%js "function t(name, f) { try { console.log(name, \"=>\", f()); } catch (e) { console.log(name, \"!!\", String(e)); } }\nvar fz = Object.freeze({ x: 1 }), ne = Object.preventExtensions({ x: 1 });\nvar acc = Object.defineProperty({}, \"a\", { get: undefined, set: undefined });\nvar P = (t, h) => new Proxy(t, h);\nt(\"get inv\", () => P(fz, { get() { return 2; } }).x);\nt(\"get inv acc\", () => P(acc, { get() { return 2; } }).a);\nt(\"set false\", () => { \"use strict\"; P({}, { set() { return false; } }).x = 1; });\nt(\"set false sloppy\", () => { P({}, { set() { return false; } }).x = 1; return \"ok\"; });\nt(\"set inv\", () => P(fz, { set() { return true; } }).x = 2);\nt(\"set inv acc\", () => P(acc, { set() { return true; } }).a = 2);\nt(\"has inv\", () => \"x\" in P(fz, { has() { return false; } }));\nt(\"has inv ne\", () => \"x\" in P(ne, { has() { return false; } }));\nt(\"del false\", () => { \"use strict\"; delete P({}, { deleteProperty() { return false; } }).x; });\nt(\"del inv\", () => delete P(fz, { deleteProperty() { return true; } }).x);\nt(\"del ne\", () => delete P(ne, { deleteProperty() { return true; } }).x);\nt(\"def false\", () => Object.defineProperty(P({}, { defineProperty() { return false; } }), \"x\", {}));\nt(\"def ne\", () => Object.defineProperty(P(ne, { defineProperty() { return true; } }), \"y\", {}));\nt(\"def nc absent\", () => Object.defineProperty(P({}, { defineProperty() { return true; } }), \"y\", { configurable: false }));\nt(\"def incompat\", () => Object.defineProperty(P(fz, { defineProperty() { return true; } }), \"x\", { value: 2 }));\nt(\"def nc present\", () => Object.defineProperty(P({ x: 1 }, { defineProperty() { return true; } }), \"x\", { configurable: false }));\nt(\"def nw\", () => Object.defineProperty(P(Object.defineProperty({}, \"x\", { value: 1, writable: true }), { defineProperty() { return true; } }), \"x\", { configurable: false, writable: false }));\nvar G = Object.getOwnPropertyDescriptor;\nt(\"gopd type\", () => G(P({}, { getOwnPropertyDescriptor() { return 1; } }), \"x\"));\nt(\"gopd undef nc\", () => G(P(fz, { getOwnPropertyDescriptor() { } }), \"x\"));\nt(\"gopd undef ne\", () => G(P(ne, { getOwnPropertyDescriptor() { } }), \"x\"));\nt(\"gopd new ne\", () => G(P(ne, { getOwnPropertyDescriptor() { return { value: 1, configurable: true }; } }), \"y\"));\nt(\"gopd incompat\", () => G(P(fz, { getOwnPropertyDescriptor() { return { value: 3 }; } }), \"x\"));\nt(\"gopd nc\", () => G(P({ x: 1 }, { getOwnPropertyDescriptor() { return { value: 1, configurable: false }; } }), \"x\"));\nt(\"gopd nc absent\", () => G(P({}, { getOwnPropertyDescriptor() { return { value: 1, configurable: false }; } }), \"x\"));\nt(\"gopd nw\", () => G(P(Object.defineProperty({}, \"x\", { value: 1, writable: true }), { getOwnPropertyDescriptor() { return { value: 1, configurable: false, writable: false }; } }), \"x\"));\nvar K = Reflect.ownKeys;\nt(\"keys nonobj\", () => K(P({}, { ownKeys() { return 1; } })));\nt(\"keys type\", () => K(P({}, { ownKeys() { return [1]; } })));\nt(\"keys dup\", () => K(P({}, { ownKeys() { return [\"a\", \"a\"]; } })));\nt(\"keys missing nc\", () => K(P(fz, { ownKeys() { return []; } })));\nt(\"keys missing ne\", () => K(P(ne, { ownKeys() { return []; } })));\nt(\"keys extra ne\", () => K(P(ne, { ownKeys() { return [\"x\", \"y\"]; } })));\nt(\"proto type\", () => Object.getPrototypeOf(P({}, { getPrototypeOf() { return 1; } })));\nt(\"proto ne\", () => Object.getPrototypeOf(P(ne, { getPrototypeOf() { return null; } })));\nt(\"setproto false\", () => Object.setPrototypeOf(P({}, { setPrototypeOf() { return false; } }), null));\nt(\"setproto ne\", () => Object.setPrototypeOf(P(ne, { setPrototypeOf() { return true; } }), null));\nt(\"isext\", () => Object.isExtensible(P({}, { isExtensible() { return false; } })));\nt(\"prevent false\", () => Object.preventExtensions(P({}, { preventExtensions() { return false; } })));\nt(\"prevent lie\", () => Object.preventExtensions(P({}, { preventExtensions() { return true; } })));\nt(\"construct ret\", () => new (P(function () { }, { construct() { return 1; } }))());")
```
---
```output
get inv !! TypeError: 'get' on proxy: property 'x' is a read-only and non-configurable data property on the proxy target but the proxy did not return its actual value (expected '1' but got '2')
get inv acc !! TypeError: 'get' on proxy: property 'a' is a non-configurable accessor property on the proxy target and does not have a getter function, but the trap did not return 'undefined' (got '2')
set false !! TypeError: 'set' on proxy: trap returned falsish for property 'x'
set false sloppy => ok
set inv !! TypeError: 'set' on proxy: trap returned truish for property 'x' which exists in the proxy target as a non-configurable and non-writable data property with a different value
set inv acc !! TypeError: 'set' on proxy: trap returned truish for property 'a' which exists in the proxy target as a non-configurable and non-writable accessor property without a setter
has inv !! TypeError: 'has' on proxy: trap returned falsish for property 'x' which exists in the proxy target as non-configurable
has inv ne !! TypeError: 'has' on proxy: trap returned falsish for property 'x' but the proxy target is not extensible
del false !! TypeError: 'deleteProperty' on proxy: trap returned falsish for property 'x'
del inv !! TypeError: 'deleteProperty' on proxy: trap returned truish for property 'x' which is non-configurable in the proxy target
del ne !! TypeError: 'deleteProperty' on proxy: trap returned truish for property 'x' but the proxy target is non-extensible
def false !! TypeError: 'defineProperty' on proxy: trap returned falsish for property 'x'
def ne !! TypeError: 'defineProperty' on proxy: trap returned truish for adding property 'y'  to the non-extensible proxy target
def nc absent !! TypeError: 'defineProperty' on proxy: trap returned truish for defining non-configurable property 'y' which is either non-existent or configurable in the proxy target
def incompat !! TypeError: 'defineProperty' on proxy: trap returned truish for adding property 'x'  that is incompatible with the existing property in the proxy target
def nc present !! TypeError: 'defineProperty' on proxy: trap returned truish for defining non-configurable property 'x' which is either non-existent or configurable in the proxy target
def nw !! TypeError: 'defineProperty' on proxy: trap returned truish for defining non-configurable property 'x' which cannot be non-writable, unless there exists a corresponding non-configurable, non-writable own property of the target object.
gopd type !! TypeError: 'getOwnPropertyDescriptor' on proxy: trap returned neither object nor undefined for property 'x'
gopd undef nc !! TypeError: 'getOwnPropertyDescriptor' on proxy: trap returned undefined for property 'x' which is non-configurable in the proxy target
gopd undef ne !! TypeError: 'getOwnPropertyDescriptor' on proxy: trap returned undefined for property 'x' which exists in the non-extensible proxy target
gopd new ne !! TypeError: 'getOwnPropertyDescriptor' on proxy: trap returned descriptor for property 'y' that is incompatible with the existing property in the proxy target
gopd incompat !! TypeError: 'getOwnPropertyDescriptor' on proxy: trap returned descriptor for property 'x' that is incompatible with the existing property in the proxy target
gopd nc !! TypeError: 'getOwnPropertyDescriptor' on proxy: trap reported non-configurability for property 'x' which is either non-existent or configurable in the proxy target
gopd nc absent !! TypeError: 'getOwnPropertyDescriptor' on proxy: trap reported non-configurability for property 'x' which is either non-existent or configurable in the proxy target
gopd nw !! TypeError: 'getOwnPropertyDescriptor' on proxy: trap reported non-configurable and non-writable for property 'x' which is non-configurable, writable in the proxy target
keys nonobj !! TypeError: CreateListFromArrayLike called on non-object
keys type !! TypeError: 1 is not a valid property name
keys dup !! TypeError: 'ownKeys' on proxy: trap returned duplicate entries
keys missing nc !! TypeError: 'ownKeys' on proxy: trap result did not include 'x'
keys missing ne !! TypeError: 'ownKeys' on proxy: trap result did not include 'x'
keys extra ne !! TypeError: 'ownKeys' on proxy: trap returned extra keys but proxy target is non-extensible
proto type !! TypeError: 'getPrototypeOf' on proxy: trap returned neither object nor null
proto ne !! TypeError: 'getPrototypeOf' on proxy: proxy target is non-extensible but the trap did not return its actual prototype
setproto false !! TypeError: 'setPrototypeOf' on proxy: trap returned falsish for property 'undefined'
setproto ne !! TypeError: 'setPrototypeOf' on proxy: trap returned truish for setting a new prototype on the non-extensible proxy target
isext !! TypeError: 'isExtensible' on proxy: trap result does not reflect extensibility of proxy target (which is 'true')
prevent false !! TypeError: 'preventExtensions' on proxy: trap returned falsish
prevent lie !! TypeError: 'preventExtensions' on proxy: trap returned truish but the proxy target is extensible
construct ret !! TypeError: 'construct' on proxy: trap returned non-object ('1')
```

### the constructor, revoked proxies, and what console and Object.prototype.toString show

```x
(%js "function t(name, f) { try { console.log(name, \"=>\", f()); } catch (e) { console.log(name, \"!!\", String(e)); } }\nvar fz = Object.freeze({ x: 1 }), ne = Object.preventExtensions({ x: 1 });\nvar acc = Object.defineProperty({}, \"a\", { get: undefined, set: undefined });\nt(\"call\", () => Proxy({}, {})); t(\"nonobj\", () => new Proxy(1, {})); t(\"nonobj h\", () => new Proxy({}, 1));\nt(\"trap nonfn\", () => new Proxy({}, { get: 5 }).x);\nt(\"trap obj\", () => new Proxy({}, { get: {} }).x);\nvar P = (t, h) => new Proxy(t, h), K = Reflect.ownKeys, G = Object.getOwnPropertyDescriptor;\nt(\"not ctor\", () => new (P(() => 1, {}))());\nt(\"not fn\", () => P({}, {})());\nvar r = Proxy.revocable({}, {}); r.revoke(); r.revoke(); var p = r.proxy;\nt(\"rev get\", () => p.x); t(\"rev set\", () => p.x = 1); t(\"rev has\", () => \"x\" in p); t(\"rev del\", () => delete p.x);\nt(\"rev keys\", () => K(p)); t(\"rev proto\", () => Object.getPrototypeOf(p)); t(\"rev setproto\", () => Object.setPrototypeOf(p, null));\nt(\"rev isarr\", () => Array.isArray(p)); t(\"rev def\", () => Object.defineProperty(p, \"x\", {})); t(\"rev gopd\", () => G(p, \"x\"));\nt(\"rev ext\", () => Object.isExtensible(p)); t(\"rev prev\", () => Object.preventExtensions(p)); t(\"rev typeof\", () => typeof p);\nvar rf = Proxy.revocable(function () { }, {}); rf.revoke(); t(\"rev call\", () => rf.proxy()); t(\"rev new\", () => new rf.proxy()); t(\"rev typeof f\", () => typeof rf.proxy);\nt(\"new over revoked\", () => typeof new Proxy(p, {}));\nt(\"console\", () => { console.log(P({ a: 1, b: [P([1], {})] }, { get() { return 9; } }), P(function f() { }, {}), p, P(P({ z: 1 }, {}), {}), P(class Q { }, {}), Proxy, Proxy.length, \"prototype\" in Proxy); return \"\"; });\nt(\"tostr\", () => [P([], {}), P(() => 1, {}), P(new Date(0), {}), P(/x/, {})].map(v => Object.prototype.toString.call(v)).join());\nt(\"fn tostr\", () => Function.prototype.toString.call(P(function q() { }, {})));\nt(\"date\", () => P(new Date(0), {}).getTime()); t(\"map\", () => P(new Map(), {}).size); t(\"map m\", () => P(new Map(), {}).get(1));\nt(\"json\", () => JSON.stringify([P([1, 2], {}), P({ a: 1 }, {})]));\nt(\"rev desc\", () => JSON.stringify(Object.keys(Proxy.revocable({}, {}))));")
```
---
```output
call !! TypeError: Constructor Proxy requires 'new'
nonobj !! TypeError: Cannot create proxy with a non-object as target or handler
nonobj h !! TypeError: Cannot create proxy with a non-object as target or handler
trap nonfn !! TypeError: '5' returned for property 'get' of object '#<Object>' is not a function
trap obj !! TypeError: '#<Object>' returned for property 'get' of object '#<Object>' is not a function
not ctor !! TypeError: P(...) is not a constructor
not fn !! TypeError: P(...) is not a function
rev get !! TypeError: Cannot perform 'get' on a proxy that has been revoked
rev set !! TypeError: Cannot perform 'set' on a proxy that has been revoked
rev has !! TypeError: Cannot perform 'has' on a proxy that has been revoked
rev del !! TypeError: Cannot perform 'deleteProperty' on a proxy that has been revoked
rev keys !! TypeError: Cannot perform 'ownKeys' on a proxy that has been revoked
rev proto !! TypeError: Cannot perform 'getPrototypeOf' on a proxy that has been revoked
rev setproto !! TypeError: Cannot perform 'setPrototypeOf' on a proxy that has been revoked
rev isarr !! TypeError: Cannot perform 'IsArray' on a proxy that has been revoked
rev def !! TypeError: Cannot perform 'defineProperty' on a proxy that has been revoked
rev gopd !! TypeError: Cannot perform 'getOwnPropertyDescriptor' on a proxy that has been revoked
rev ext !! TypeError: Cannot perform 'isExtensible' on a proxy that has been revoked
rev prev !! TypeError: Cannot perform 'preventExtensions' on a proxy that has been revoked
rev typeof => object
rev call !! TypeError: Cannot perform 'apply' on a proxy that has been revoked
rev new !! TypeError: Cannot perform 'construct' on a proxy that has been revoked
rev typeof f => function
new over revoked => object
Proxy({ a: 1, b: [ Proxy([ 1 ]) ] }) Proxy([Function: f]) <Revoked Proxy> Proxy(Proxy({ z: 1 })) Proxy([class Q]) [Function: Proxy] 2 false
console => 
tostr => [object Array],[object Function],[object Object],[object Object]
fn tostr => function () { [native code] }
date !! TypeError: this is not a Date object.
map !! TypeError: Method get Map.prototype.size called on incompatible receiver #<Map>
map m !! TypeError: Method Map.prototype.get called on incompatible receiver #<Map>
json => [[1,2],{"a":1}]
rev desc => ["proxy","revoke"]
```

### ordinary objects: DefineOwnProperty and SetPrototypeOf, what is kept, applied and refused

```x
(%js "function t(name, f) { try { console.log(name, f()); } catch (e) { console.log(name, String(e)); } }\nvar D = Object.defineProperty, G = Object.getOwnPropertyDescriptor;\nt(\"keep setter\", () => { var s = function (v) { }, o = D({}, \"x\", { set: s, configurable: true }); D(o, \"x\", { get() { return 1; } }); return G(o, \"x\").set === s; });\nt(\"generic on accessor\", () => { var o = D({}, \"x\", { get() { return 7; }, configurable: true }); D(o, \"x\", { enumerable: true }); return [o.x, G(o, \"x\").enumerable, \"get\" in G(o, \"x\")]; });\nt(\"data to accessor\", () => { var o = { x: 1 }; D(o, \"x\", { get() { return 2; } }); var d = G(o, \"x\"); return [o.x, d.enumerable, d.configurable, \"value\" in d]; });\nt(\"accessor to data\", () => { var o = { get x() { return 1; } }; D(o, \"x\", { value: 5 }); var d = G(o, \"x\"); return [d.value, d.writable, d.enumerable, d.configurable]; });\nt(\"nc writable value\", () => { var o = D({}, \"x\", { value: 1, writable: true }); D(o, \"x\", { value: 2 }); return o.x; });\nt(\"nc to readonly\", () => { var o = D({}, \"x\", { value: 1, writable: true }); D(o, \"x\", { writable: false }); o.x = 3; return [o.x, G(o, \"x\").writable]; });\nt(\"nc back to writable\", () => D(D({}, \"x\", { value: 1 }), \"x\", { writable: true }));\nt(\"nc enumerable\", () => D(D({}, \"x\", { value: 1 }), \"x\", { enumerable: true }));\nt(\"nc same\", () => D(D({}, \"x\", { value: NaN }), \"x\", { value: NaN, configurable: false, enumerable: false, writable: false }).x);\nt(\"nc kind\", () => D(D({}, \"x\", { value: 1 }), \"x\", { get() { } }));\nt(\"nc getter\", () => D(D({}, \"x\", { get() { } }), \"x\", { get() { } }));\nt(\"minus zero\", () => D(D({}, \"x\", { value: 0 }), \"x\", { value: -0 }));\nt(\"empty desc\", () => JSON.stringify(G(D({}, \"x\", {}), \"x\")));\nt(\"reflect refuse\", () => Reflect.defineProperty(D({}, \"x\", { value: 1 }), \"x\", { value: 2 }));\nt(\"desc not object\", () => D({}, \"x\", 1));\nt(\"array length grow\", () => { var a = [1]; D(a, \"length\", { value: 3 }); return [a.length, 2 in a]; });\nt(\"array index\", () => { var a = []; D(a, 4, { value: 1 }); return a.length; });\nt(\"array length ro\", () => { var a = [1, 2]; D(a, \"length\", { writable: false }); a.length = 0; return [a.length, Reflect.defineProperty(a, \"length\", { value: 1 }), Reflect.defineProperty(a, \"length\", { value: 2 })]; });\nt(\"array length config\", () => D([], \"length\", { configurable: true }));\nt(\"setProto same\", () => { var p = {}, o = Object.preventExtensions(Object.create(p)); return Object.setPrototypeOf(o, p) === o; });\nt(\"setProto self\", () => { var o = {}; return [Reflect.setPrototypeOf(o, o), Reflect.setPrototypeOf(o, null), Object.getPrototypeOf(o)]; });\nt(\"setProto primitive\", () => Object.setPrototypeOf(1, null));\nt(\"defineProperties all read first\", () => { var o = {}; try { Object.defineProperties(o, { a: { value: 1 }, b: 2 }); } catch (e) { e; } return Object.getOwnPropertyNames(o).length; });\nt(\"frozen again\", () => Object.isFrozen(Object.freeze(Object.freeze([1, { a: 1 }]))));\nvar fz = Object.freeze({ x: 1 }), ne = Object.preventExtensions({ x: 1 });\nt(\"cycle\", () => { var a = {}, b = Object.create(a); Object.setPrototypeOf(a, b); });\nt(\"setproto ne plain\", () => Object.setPrototypeOf(ne, null));\nt(\"setproto undefined\", () => Object.setPrototypeOf(undefined, null)); t(\"setproto bad\", () => Object.setPrototypeOf({}, 5)); t(\"create bad\", () => Object.create(5));\nt(\"both\", () => Object.defineProperty({}, \"x\", { get() { }, value: 1 }));\nt(\"getter bad\", () => Object.defineProperty({}, \"x\", { get: 5 })); t(\"setter bad\", () => Object.defineProperty({}, \"x\", { set: \"s\" }));\nt(\"redefine same\", () => Object.defineProperty(fz, \"x\", { value: 1 }).x); t(\"redefine\", () => Object.defineProperty(fz, \"x\", { value: 2 }));\nt(\"arr len\", () => { var a = [1, 2, 3]; Object.defineProperty(a, \"length\", { value: 1 }); return a.join(); });\nt(\"arr len bad\", () => Object.defineProperty([], \"length\", { value: -1 }));")
```
---
```output
keep setter true
generic on accessor [ 7, true, true ]
data to accessor [ 2, true, true, false ]
accessor to data [ 5, false, true, true ]
nc writable value 2
nc to readonly [ 1, false ]
nc back to writable TypeError: Cannot redefine property: x
nc enumerable TypeError: Cannot redefine property: x
nc same NaN
nc kind TypeError: Cannot redefine property: x
nc getter TypeError: Cannot redefine property: x
minus zero TypeError: Cannot redefine property: x
empty desc {"writable":false,"enumerable":false,"configurable":false}
reflect refuse false
desc not object TypeError: Property description must be an object: 1
array length grow [ 3, false ]
array index 5
array length ro [ 2, false, true ]
array length config TypeError: Cannot redefine property: length
setProto same true
setProto self [ false, true, null ]
setProto primitive 1
defineProperties all read first 0
frozen again true
cycle TypeError: Cyclic __proto__ value
setproto ne plain TypeError: #<Object> is not extensible
setproto undefined TypeError: Object.setPrototypeOf called on null or undefined
setproto bad TypeError: Object prototype may only be an Object or null: 5
create bad TypeError: Object prototype may only be an Object or null: 5
both TypeError: Invalid property descriptor. Cannot both specify accessors and a value or writable attribute, #<Object>
getter bad TypeError: Getter must be a function: 5
setter bad TypeError: Setter must be a function: s
redefine same 1
redefine TypeError: Cannot redefine property: x
arr len 1
arr len bad RangeError: Invalid array length
```
