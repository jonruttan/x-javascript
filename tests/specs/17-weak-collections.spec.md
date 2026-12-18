WeakMap (23.3) and WeakSet (23.4): keys that are objects, entries that
belong to their key, a subclass through super, what console shows of one,
and the TypeErrors V8 throws, run end to end.  Each expectation is node's
output for the same Script, run by `vm.runInThisContext`.

## WeakMap and WeakSet

### get, set, has and delete, an iterable to start from, a subclass, and how one prints

```x
(%js "var wm = new WeakMap(), a = {}, b = function () {}, c = [1], d = Object.freeze({});\nconsole.log(wm.set(a, 1) === wm, wm.set(b, \"f\").get(b), wm.set(c, c).get(c) === c, wm.set(d, null).get(d));\nconsole.log(wm.has(a), wm.has({}), wm.get({}), wm.get(1), wm.has(\"a\"));\nwm.set(a, 2);\nconsole.log(wm.get(a), wm.delete(a), wm.delete(a), wm.has(a), wm.get(a), wm.delete(1), wm.has(d));\nvar other = new WeakMap([[a, \"x\"], [b, \"y\"]]);\nconsole.log(other.get(a), other.get(b), wm.has(a), wm.get(b));\nvar ws = new WeakSet([a, c]);\nconsole.log(ws.add(b) === ws, ws.has(a), ws.has(b), ws.has(c), ws.has(d), ws.delete(c), ws.has(c), ws.delete(c), ws.has(1));\nclass Tagged extends WeakMap { constructor(it) { super(it); this.made = true; } }\nvar t = new Tagged([[a, 9]]);\nconsole.log(t.get(a), t.made, t instanceof WeakMap, Object.getPrototypeOf(t) === Tagged.prototype);\nconsole.log(wm, ws, String(wm), Object.prototype.toString.call(ws), WeakMap.length, WeakSet.length, WeakMap.name);\nconsole.log([\"constructor\", \"delete\", \"get\", \"set\", \"has\"].every(function (n) { return WeakMap.prototype.hasOwnProperty(n); }), [\"constructor\", \"delete\", \"has\", \"add\"].every(function (n) { return WeakSet.prototype.hasOwnProperty(n); }), \"size\" in WeakMap.prototype, \"forEach\" in WeakSet.prototype, Symbol.iterator in WeakMap.prototype);")
```
---
```output
true f true null
true false undefined undefined false
2 true false false undefined false true
x y false f
true true true true false true false false false
9 true true true
WeakMap { <items unknown> } WeakSet { <items unknown> } [object WeakMap] [object WeakSet] 0 0 WeakMap
true true false false false
```

### a key that is no object, a receiver that is no WeakMap or WeakSet, and a call without new

```x
(%js "function msg(f) { try { f(); } catch (e) { return e.constructor.name + \": \" + e.message; } return \"no throw\"; }\nvar k = {};\nconsole.log(msg(function () { new WeakMap().set(1, 2); }));\nconsole.log(msg(function () { new WeakMap().set(\"s\", 2); }));\nconsole.log(msg(function () { new WeakMap().set(null, 2); }));\nconsole.log(msg(function () { new WeakSet().add(true); }));\nconsole.log(msg(function () { new WeakSet().add(undefined); }));\nconsole.log(msg(function () { WeakMap.prototype.get.call({}, k); }));\nconsole.log(msg(function () { WeakMap.prototype.set.call(new Map(), k, 1); }));\nconsole.log(msg(function () { WeakSet.prototype.has.call(new WeakMap(), k); }));\nconsole.log(msg(function () { WeakSet.prototype.add.call(new Set(), k); }));\nconsole.log(msg(function () { WeakMap(); }));\nconsole.log(msg(function () { WeakSet(); }));\nconsole.log(msg(function () { new WeakMap([1]); }));\nconsole.log(msg(function () { new WeakMap([[1, 2]]); }));\nconsole.log(msg(function () { new WeakSet([k, 2]); }));")
```
---
```output
TypeError: Invalid value used as weak map key
TypeError: Invalid value used as weak map key
TypeError: Invalid value used as weak map key
TypeError: Invalid value used in weak set
TypeError: Invalid value used in weak set
TypeError: Method WeakMap.prototype.get called on incompatible receiver #<Object>
TypeError: Method WeakMap.prototype.set called on incompatible receiver #<Map>
TypeError: Method WeakSet.prototype.has called on incompatible receiver #<WeakMap>
TypeError: Method WeakSet.prototype.add called on incompatible receiver #<Set>
TypeError: Constructor WeakMap requires 'new'
TypeError: Constructor WeakSet requires 'new'
TypeError: Iterator value 1 is not an entry object
TypeError: Invalid value used as weak map key
TypeError: Invalid value used in weak set
```
