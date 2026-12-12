Promise objects (25.4) and the job queue (8.4), run end to end.  The jobs a
Script queues run after it, in the order they were queued.  Each
expectation is node's output for the same Script, run by
`vm.runInThisContext`; an unhandled rejection is shown as node's prompt
shows it, without the stack.

## Jobs

### jobs run after the Script, in order, a thenable followed by a job of its own

```x
(%js "{\n  console.log('start');\n  Promise.resolve(1).then(v => { console.log('a', v); return v + 1; }).then(v => console.log('b', v));\n  Promise.resolve(10).then(v => console.log('c', v));\n  new Promise(r => { console.log('executor'); r('x'); }).then(v => console.log('d', v));\n  const thenable = { then(f) { console.log('thenable called'); f('t'); } };\n  Promise.resolve(thenable).then(v => console.log('e', v));\n  new Promise(r => r(Promise.resolve('inner'))).then(v => console.log('f', v));\n  const p = Promise.resolve('shared');\n  p.then(v => console.log('g1', v));\n  p.then(v => console.log('g2', v));\n  console.log('end');\n}")
```
---
```output
start
executor
end
a 1
c 10
d x
thenable called
g1 shared
g2 shared
b 2
e t
f inner
```

### a rejection goes to the first handler for it, and a promise settles once

```x
(%js "{\n  Promise.resolve(1).then(() => { throw new Error('in then'); }).catch(e => { console.log('caught', e.message); return 'recovered'; }).then(v => console.log('then', v));\n  Promise.reject('r').then(v => console.log('skipped', v)).catch(e => console.log('passed through', e));\n  Promise.resolve('kept').then(undefined, () => 'never').then(v => console.log('value through', v));\n  new Promise(() => { throw new TypeError('executor'); }).catch(e => console.log(e instanceof TypeError, e.message));\n  new Promise((res, rej) => { rej('first'); res('second'); rej('third'); }).then(null, e => console.log('once', e));\n  new Promise(res => { res('done'); throw new Error('ignored'); }).then(v => console.log('after resolve', v));\n  let resolveSelf;\n  const self = new Promise(r => { resolveSelf = r; });\n  resolveSelf(self);\n  self.catch(e => console.log(e.constructor.name, e.message));\n  const bad = { get then() { throw 'getter'; } };\n  Promise.resolve(bad).catch(e => console.log('then getter', e));\n  Promise.resolve({ then: 5 }).then(v => console.log('not callable', v.then));\n  Promise.resolve({ then(f, r) { r('thenable rejects'); f('too late'); } }).catch(e => console.log(e));\n}")
```
---
```output
true executor
once first
after resolve done
TypeError Chaining cycle detected for promise #<Promise>
then getter getter
not callable 5
caught in then
passed through r
value through kept
thenable rejects
then recovered
```

## Combinators

### Promise.all keeps the order of its values and Promise.race settles with the first

```x
(%js "{\n  const later = new Promise(r => Promise.resolve().then(() => r('late')));\n  Promise.all([later, 1, Promise.resolve(2), 'three']).then(v => console.log('all', v));\n  Promise.all([]).then(v => console.log('empty', v));\n  Promise.all([Promise.resolve(1), Promise.reject('no'), Promise.reject('again')]).catch(e => console.log('all rejects', e));\n  function* gen() { yield 'g1'; yield Promise.resolve('g2'); }\n  Promise.all(gen()).then(v => console.log('from generator', v));\n  Promise.all(new Set(['s'])).then(v => console.log('from set', v));\n  Promise.all(5).catch(e => console.log('not iterable', e instanceof TypeError));\n  Promise.race([later, Promise.resolve('quick')]).then(v => console.log('race', v));\n  Promise.race([new Promise(() => {}), Promise.reject('lost')]).catch(e => console.log('race rejects', e));\n  Promise.race([]).then(() => console.log('never'));\n  console.log(Promise.all([]) instanceof Promise, Promise.race([]) instanceof Promise);\n}")
```
---
```output
true true
empty []
not iterable true
all rejects no
from generator [ 'g1', 'g2' ]
from set [ 's' ]
race quick
race rejects lost
all [ 'late', 1, 2, 'three' ]
```

## The constructor and its prototype

### console shows a promise's state, and a subclass makes promises of its own kind

```x
(%js "{\n  console.log(Promise.resolve(1), new Promise(() => {}), Promise.resolve({ a: [1, 2] }));\n  const r = Promise.reject('no');\n  r.catch(() => {});\n  console.log(r, [Promise.resolve('s')]);\n  class P extends Promise {}\n  const p = P.resolve(3);\n  console.log(p, p instanceof P, p.then(x => x) instanceof P, P.reject(0).catch(x => x) instanceof P);\n  const q = Promise.resolve(2);\n  q.extra = 1;\n  console.log(q, Promise.resolve(Promise.resolve(5)));\n}")
```
---
```output
Promise { 1 } Promise { <pending> } Promise { { a: [ 1, 2 ] } }
Promise { <rejected> 'no' } [ Promise { 's' } ]
P [Promise] { 3 } true true true
Promise { 2, extra: 1 } Promise { 5 }
```

### the TypeErrors, Promise.resolve's own promise back, and the properties

```x
(%js "{\n  const tries = [\n    () => Promise(),\n    () => new Promise(),\n    () => new Promise(5),\n    () => Promise.prototype.then.call({}, () => {}),\n    () => Promise.prototype.then.call(1),\n    () => Promise.resolve.call(5),\n    () => Promise.reject.call(5),\n    () => Promise.all.call(undefined, []),\n    () => Promise.race.call(5, []),\n    () => { class Y { constructor(ex) {} } return Promise.resolve.call(Y, 1); },\n    () => { class Z { constructor(ex) { ex(1); ex(2); } } return Promise.resolve.call(Z, 1); },\n    () => { const p = Promise.resolve(1); p.constructor = 5; return p.then(); }\n  ];\n  for (const t of tries) { try { t(); console.log('no error'); } catch (e) { console.log(e.constructor.name + ': ' + e.message); } }\n  const p = Promise.resolve(1);\n  console.log(Promise.resolve(p) === p, Promise.resolve(1) === Promise.resolve(1), Promise[Symbol.species] === Promise);\n  console.log(Object.prototype.toString.call(p), typeof Promise, Promise.length, Promise.name);\n  console.log(Promise.prototype.then.length, Promise.prototype.catch.length, Promise.all.length, Promise.resolve.length);\n  console.log(Promise.prototype.constructor === Promise, Object.getPrototypeOf(p) === Promise.prototype);\n  const caps = [];\n  class Spy extends Promise { constructor(ex) { caps.push('construct'); super(ex); } }\n  Spy.resolve(1).then(v => v);\n  console.log(caps);\n}")
```
---
```output
TypeError: Promise constructor cannot be invoked without 'new'
TypeError: Promise resolver undefined is not a function
TypeError: Promise resolver 5 is not a function
TypeError: Method Promise.prototype.then called on incompatible receiver #<Object>
TypeError: Method Promise.prototype.then called on incompatible receiver 1
TypeError: PromiseResolve called on non-object
TypeError: PromiseReject called on non-object
TypeError: Promise.all called on non-object
TypeError: Promise.race called on non-object
TypeError: Promise resolve or reject function is not callable
TypeError: Promise executor has already been invoked with non-undefined arguments
TypeError: The .constructor property is not an object
true false true
[object Promise] function 1 Promise
2 1 1 1
true true
[ 'construct', 'construct' ]
```

## Unhandled rejections

### a promise left rejected without a handler once the jobs have run is reported

```x
(%js "{\n  Promise.reject(42);\n  Promise.reject(new RangeError('range'));\n  const handledLater = Promise.reject('late handler');\n  Promise.resolve().then(() => handledLater.catch(() => console.log('handled in a job')));\n  Promise.resolve().then(() => { throw 'from a then'; });\n  console.log('sync done');\n}")
```
---
```output
sync done
handled in a job
Uncaught UnhandledPromiseRejection: This error originated either by throwing inside of an async function without a catch block, or by rejecting a promise which was not handled with .catch(). The promise rejected with the reason "42".
Uncaught RangeError: range
Uncaught UnhandledPromiseRejection: This error originated either by throwing inside of an async function without a catch block, or by rejecting a promise which was not handled with .catch(). The promise rejected with the reason "from a then".
```
