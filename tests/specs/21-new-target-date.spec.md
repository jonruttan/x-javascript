new.target (12.3.8) and Date (20.3): new.target in plain functions,
arrows, class constructors and methods, and Reflect.construct's new
target; Date's constructor, Date.now, Date.parse and Date.UTC, the time
value's fields in UTC and in local time, the setters, the string forms,
toJSON and Symbol.toPrimitive, and the TypeErrors and RangeError V8
throws, run end to end.  Each expectation is node's output for the same
Script, run by `vm.runInThisContext`; the local-time case sets TZ for both.

## new.target and Date

### new.target: the constructor a plain function, a class or Reflect.construct was given, undefined in a call, a method or a generator, an arrow's its function's

```x
(%js "function F() { return new.target === F; }\nconsole.log(F(), new F() instanceof F);\nfunction G() { this.t = new.target; }\nconsole.log(new G().t === G, typeof G.call({}));\nfunction H() { const a = () => new.target; return a(); }\nconsole.log(H() === undefined, new H() instanceof H);\nclass A { constructor() { this.nt = new.target.name; } m() { return new.target; } }\nclass B extends A {}\nconsole.log(new A().nt, new B().nt, new A().m());\nconsole.log(Reflect.construct(G, [], A).t === A);\nfunction* gen() { yield new.target; }\nconsole.log(gen().next().value);")
```
---
```output
false true
true undefined
true false
A B undefined
true
undefined
```

### new.target in a parameter's default: the function's own, its arrow's and its pattern's, undefined in a method or a generator

```x
(%js "function f(a = new.target) { return a; }\nfunction G(a = new.target) { this.t = a; }\nconsole.log(f(), f(1), new G().t === G, new G(2).t);\nfunction H({ t = new.target } = {}, [u] = [new.target]) { this.r = t === H && u === H; }\nconsole.log(new H().r);\nfunction K(a = () => new.target) { this.t = a(); }\nconsole.log(new K().t === K);\nclass P { constructor(a = new.target.name) { this.n = a; } m(a = new.target) { return a; } set s(v = new.target) { this.v = v; } }\nclass Q extends P {}\nconsole.log(new P().n, new Q().n, new P().m());\nfunction* gen(a = new.target) { yield a; }\nconsole.log(gen().next().value, { m(a = new.target) { return a; } }.m());\nfunction L() { return ((a = new.target) => a)(); }\nconsole.log(L(), typeof new L());\nconsole.log(Reflect.construct(G, [], P).t === P, f.length, G.length);")
```
---
```output
undefined 1 true 2
true
true
P Q undefined
undefined undefined
undefined function
true 0 0
```

### Date in UTC: the constructor's fields, Date.UTC, the range's ends, toISOString, toUTCString and toJSON

```x
(%js "var d = new Date(Date.UTC(2026, 11, 22, 19, 5, 7, 89));\nconsole.log(d.getTime(), d.toISOString(), d.toUTCString(), JSON.stringify(d), d.getUTCDay());\nconsole.log(Date.UTC(2026), Date.UTC(99, 1), Date.UTC(), new Date(8.64e15).toISOString(), new Date(-8.64e15).toUTCString(), new Date(8.64e15 + 1).getTime());\nconsole.log(new Date(-62198755200000).toISOString(), new Date(0).getUTCFullYear(), new Date(NaN).getTime(), String(new Date(NaN)));")
```
---
```output
1797966307089 2026-12-22T19:05:07.089Z Tue, 22 Dec 2026 19:05:07 GMT "2026-12-22T19:05:07.089Z" 2
1767225600000 917827200000 NaN +275760-09-13T00:00:00.000Z Tue, 20 Apr -271821 00:00:00 GMT NaN
-000001-01-01T00:00:00.000Z 1970 NaN Invalid Date
```

### Date.parse: the ISO forms, date alone as UTC, the fraction past three digits, an offset, 24:00, and the forms toString and toUTCString write

```x
(%js "var xs = [\"2026\", \"2026-02\", \"2026-02-30\", \"+002026-01-01\", \"2026-01-01T10:20Z\", \"2026-01-01T10:20:30.12345Z\", \"2026-01-01T10:20+05:30\", \"2026-01-01T24:00Z\", \"2026-01-01T24:00:01Z\", \"Tue, 22 Dec 2026 19:00:00 GMT\", \"Tue Dec 22 2026 19:00:00 GMT-0500 (Eastern Standard Time)\", \"junk\", \"\"];\nconsole.log(xs.map(Date.parse).join(\" \"));")
```
---
```output
1767225600000 1769904000000 1772409600000 1767225600000 1767262800000 1767262830123 1767243000000 1767312000000 NaN 1797966000000 1797984000000 NaN NaN
```

### the setters carrying past each field, the constructor and its prototype, toPrimitive, a subclass, and V8's errors

```x
(%js "var d = new Date(Date.UTC(2026, 11, 22, 19, 5, 7, 89));\nvar e = new Date(0); e.setUTCFullYear(2000, 1, 29); e.setUTCHours(25, 61); console.log(e.toISOString(), e.setUTCMonth(12), e.toISOString(), e.setUTCDate(0), e.toISOString());\nconsole.log(typeof Date(), Date.length, Date.UTC.length, Date.prototype.setHours.length, Object.prototype.toString.call(d), d[Symbol.toPrimitive](\"number\"), typeof (d + 1), d - 1);\ntry { Date.prototype.getTime.call({}); } catch (err) { console.log(err.name, err.message); }\ntry { new Date(NaN).toISOString(); } catch (err) { console.log(err.name, err.message); }\nconsole.log(new Date(d).getTime() === d.getTime(), new Date(\"2026-01-01T00:00:00Z\").getTime(), new Date(2026, 0, 1, 0, 0, 0, 0) instanceof Date);\nclass D extends Date { y() { return this.getUTCFullYear(); } }\nconsole.log(new D(0).y(), new D(0) instanceof Date, Date.prototype.toGMTString === Date.prototype.toUTCString, new Date(0).getYear === undefined);")
```
---
```output
2000-03-01T02:01:00.000Z 978314460000 2001-01-01T02:01:00.000Z 978228060000 2000-12-31T02:01:00.000Z
string 7 7 4 [object Date] 1797966307089 string 1797966307088
TypeError this is not a Date object.
RangeError Invalid time value
true 1767225600000 true
1970 true true false
```

### local time in America/New_York: the fields, the offset each side of a daylight change, a time the clock skips and one it shows twice, the local forms parsed, the setters, toString without its zone name

```x
(Sys setenv "TZ" "America/New_York")
(%js "function s(t) { return t.replace(/ \\(.*\\)$/, \"\"); }\nvar d = new Date(2026, 11, 22, 19, 5, 7, 89);\nconsole.log(d.getTime(), s(d.toString()), d.toDateString(), s(d.toTimeString()), d.getTimezoneOffset());\nconsole.log(d.getFullYear(), d.getMonth(), d.getDate(), d.getDay(), d.getHours(), d.getMinutes(), d.getSeconds(), d.getMilliseconds(), d.getUTCHours());\nvar a = new Date(2026, 2, 8, 2, 30), b = new Date(2026, 10, 1, 1, 30), c = new Date(2026, 6, 1);\nconsole.log(s(a.toString()), s(b.toString()), c.getTimezoneOffset(), a.getHours(), b.getTime());\nconsole.log(Date.parse(d.toString()) === d.getTime() - d.getMilliseconds(), Date.parse(d.toUTCString()), Date.parse(\"2026-01-01T10:20\"), Date.parse(\"2026-1-1\"), Date.parse(\"Dec 22, 2026 10:00:00\"), Date.parse(\"Dec 22 2026\"));\nvar e = new Date(2026, 0, 31); e.setMonth(1); console.log(e.getMonth(), e.getDate()); e.setHours(48); console.log(s(e.toString()));\nvar f = new Date(NaN); f.setFullYear(2020); console.log(f.getTime(), new Date(99, 0).getFullYear(), new Date(-1, 0).getFullYear());\nconsole.log(s(new Date(-62198755200000).toString()), new Date(0).getYear(), new Date(0).setYear(99));")
(let ((cleared (Sys unsetenv "TZ"))) ())
```
---
```output
1797984307089 Tue Dec 22 2026 19:05:07 GMT-0500 Tue Dec 22 2026 19:05:07 GMT-0500 300
2026 11 22 2 19 5 7 89 0
Sun Mar 08 2026 03:30:00 GMT-0400 Sun Nov 01 2026 01:30:00 GMT-0400 240 3 1793511000000
true 1797984307000 1767280800000 1767243600000 1797951600000 1797915600000
2 3
Thu Mar 05 2026 00:00:00 GMT-0500
1577854800000 1999 -1
Thu Dec 31 -0002 19:03:58 GMT-0456 69 946684800000
```

### new.target outside a function, or in an arrow outside one or its parameters, is a SyntaxError

```x
(%js "new.target")
(%js "var f = () => new.target;")
(%js "var f = (a = new.target) => a;")
(%js "function f(a = new.target) {} new.target")
(%js "function g() { return () => new.target; } console.log(typeof g()());")
```
---
```output
Uncaught SyntaxError: new.target expression is not allowed here (1:5)
Uncaught SyntaxError: new.target expression is not allowed here (1:19)
Uncaught SyntaxError: new.target expression is not allowed here (1:18)
Uncaught SyntaxError: new.target expression is not allowed here (1:35)
undefined
```
