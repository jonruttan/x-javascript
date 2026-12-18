A call of what is no function (12.3.4.3) throws a TypeError that names the
callee as it is written, as V8 does, run end to end.  Each expectation is
node's output for the same Script, run by `vm.runInThisContext`.

## Callee names

### names, members, literals, a call's result, this, super and a generator's calls

```x
(%js "function msg(f) { try { f(); } catch (e) { return e.constructor.name + \": \" + e.message; } return \"no throw\"; }\nvar n = 5, o = { p: 1, q: { r: null }, list: [1] }, k = \"p\", u;\nconsole.log(msg(function () { n(); }));\nconsole.log(msg(function () { o.p(); }));\nconsole.log(msg(function () { o.q.r(); }));\nconsole.log(msg(function () { o.missing(); }));\nconsole.log(msg(function () { o[\"p\"](); }));\nconsole.log(msg(function () { o[k](); }));\nconsole.log(msg(function () { o.list[0](); }));\nconsole.log(msg(function () { (n)(); }));\nconsole.log(msg(function () { (o.p)(); }));\nconsole.log(msg(function () { msg(function () {})(); }));\nconsole.log(msg(function () { (function () {})()(); }));\nconsole.log(msg(function () { this.p(); }.bind(o)));\nconsole.log(msg(function () { this(); }.bind(o)));\nconsole.log(msg(function () { \"str\"(); }));\nconsole.log(msg(function () { u(); }));\nconsole.log(msg(function () { null(); }));\nconsole.log(msg(function () { o.p.call(); }));\nconsole.log(msg(function () { new n(); }));\nconsole.log(msg(function () { [1].map(n); }));\nfunction* g() { var v = yield 1; o.p(yield v); }\nconsole.log(msg(function () { var it = g(); it.next(); it.next(); it.next(); }));\nfunction* h() { n(yield 1); }\nconsole.log(msg(function () { var it = h(); it.next(); it.next(); }));\nclass A { m() { super.nope(); } }\nconsole.log(msg(function () { new A().m(); }));")
```
---
```output
TypeError: n is not a function
TypeError: o.p is not a function
TypeError: o.q.r is not a function
TypeError: o.missing is not a function
TypeError: o.p is not a function
TypeError: o[k] is not a function
TypeError: o.list[0] is not a function
TypeError: n is not a function
TypeError: o.p is not a function
TypeError: msg(...) is not a function
TypeError: (intermediate value)(...) is not a function
TypeError: this.p is not a function
TypeError: this is not a function
TypeError: "str" is not a function
TypeError: u is not a function
TypeError: null is not a function
TypeError: o.p.call is not a function
TypeError: n is not a constructor
TypeError: number 5 is not a function
TypeError: o.p is not a function
TypeError: n is not a function
TypeError: (intermediate value).nope is not a function
```
