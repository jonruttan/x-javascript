# x-javascript card

## Run

```sh
x -l javascript                       # the prompt: > and, to go on, ...
x -l javascript -f prog.js            # prog.js run as a Script
sh tests/card-run.sh FILE             # FILE run as the card runs it
```

| At the prompt         | Does                                               |
|-----------------------|----------------------------------------------------|
| an entry              | runs as a Script; its completion value is shown    |
| an entry left open    | goes on under `... ` until it parses               |
| an error that leaves  | `Uncaught` and what was thrown                     |

## Values

```javascript
console.log(1 + 2, 'a' + 1, 7 / 2, 1 / 0, -0)
console.log(typeof null, typeof undefined, 0 == '', null === undefined)
console.log(`${1 + 1} apples`, String([1, [2, 3]]), parseInt('12px'))
```

```output
3 a1 3.5 Infinity -0
object undefined true false
2 apples 1,2,3 12
```

## Functions

```javascript
function counter() { let n = 0; return () => ++n; }
const c = counter(); c();
console.log(c())
function f(a, b = 2, ...r) { return [a, b, r]; }
console.log(f(1), f(1, 5, 6, 7))
console.log(Math.max(...[3, 9, 4]), [0, ...[1, 2]])
```

```output
2
[ 1, 2, [] ] [ 1, 5, [ 6, 7 ] ]
9 [ 0, 1, 2 ]
```

## Objects

```javascript
const o = { x: 1, m() { return this.x + 1; }, get g() { return 'got'; } };
console.log(o, o.m(), o.g)
function Foo() { this.a = 1; }
Foo.prototype.hi = function () { return 'hi ' + this.a; };
console.log(new Foo(), new Foo().hi(), Object.keys(o))
```

```output
{ x: 1, m: [Function: m], g: [Getter] } 2 got
Foo { a: 1 } hi 1 [ 'x', 'm', 'g' ]
```

## Destructuring

```javascript
const [a, b = 2, ...rest] = [1, undefined, 3, 4];
const { x, y: { z = 5 }, ['k' + 1]: k } = { x: 1, y: {}, k1: 'key' };
console.log(a, b, rest, x, z, k)
let p = 1, q = 2; [p, q] = [q, p];
const area = ({ w, h = w }) => w * h;
console.log(p, q, area({ w: 3 }), area({ w: 3, h: 2 }))
```

```output
1 2 [ 3, 4 ] 1 5 key
2 1 9 6
```

## Classes

```javascript
class Animal {
  constructor(name) { this.name = name; }
  speak() { return this.name + ' makes a sound'; }
  get loud() { return this.speak().toUpperCase(); }
  static create(n) { return new this(n); }
}
class Dog extends Animal {
  constructor(name) { super(name); this.kind = 'dog'; }
  speak() { return super.speak() + ': woof'; }
}
const d = Dog.create('Rex');
console.log(d, d.speak(), d.loud)
console.log(Dog, d instanceof Animal, typeof Dog)
```

```output
Dog { name: 'Rex', kind: 'dog' } Rex makes a sound: woof REX MAKES A SOUND: WOOF
[class Dog extends Animal] true function
```

## Iterators

```javascript
for (const [i, ch] of [...'ab'].entries()) console.log(i, ch)
const range = {
  from: 1, to: 3,
  [Symbol.iterator]() {
    let n = this.from, to = this.to;
    return {
      next: () => n <= to ? { value: n++, done: false } : { done: true }
    };
  }
};
const [first, ...others] = range;
console.log([...range], first, others, Array.from(range, x => x * x))
const tag = Symbol('tag');
console.log({ [tag]: 1 }, typeof tag, [].values())
```

```output
0 a
1 b
[ 1, 2, 3 ] 1 [ 2, 3 ] [ 1, 4, 9 ]
{ Symbol(tag): 1 } symbol Object [Array Iterator] {}
```

## Generators

```javascript
function* fib(limit) {
  let [a, b] = [0, 1];
  while (a < limit) { yield a; [a, b] = [b, a + b]; }
}
function* take(n, it) { for (const x of it) { if (n-- <= 0) return; yield x; } }
console.log([...fib(50)], [...take(3, fib(50))])
function* talk() { const name = yield 'who?'; yield `hi ${name}`; }
const t = talk();
console.log(t.next().value, t.next('Ada').value, t.next().done)
console.log(fib, fib(1))
```

```output
[
  0, 1,  1,  2,  3,
  5, 8, 13, 21, 34
] [ 0, 1, 1 ]
who? hi Ada true
[GeneratorFunction: fib] Object [Generator] {}
```

## Map and Set

```javascript
const ages = new Map([['Ada', 36], ['Alan', 41]]);
ages.set('Grace', 85).delete('Alan');
console.log(ages, ages.get('Ada'), ages.size, [...ages.keys()])
const letters = new Set('mississippi');
console.log(letters, letters.has('s'), [...letters].join(''))
console.log(new Map([[NaN, 'nan']]).get(NaN), ages.entries())
```

```output
Map(2) { 'Ada' => 36, 'Grace' => 85 } 36 2 [ 'Ada', 'Grace' ]
Set(4) { 'm', 'i', 's', 'p' } true misp
nan [Map Entries] { [ 'Ada', 36 ], [ 'Grace', 85 ] }
```

## Well-known symbols

```javascript
class Even { static [Symbol.hasInstance](n) { return n % 2 === 0; } }
const price = { [Symbol.toPrimitive]: h => h === 'number' ? 42 : '$42' };
console.log(4 instanceof Even, 3 instanceof Even, +price, `${price}`)
class Stack extends Array {}
const st = new Stack();
st.push(1, 2, 3);
console.log(st.map(x => x * 2), 'a-b'.replace('-', '+'))
```

```output
true false 42 $42
Stack(3) [ 2, 4, 6 ] a+b
```

## Statements

```javascript
const out = [];
for (let i = 0; i < 3; i++) out.push(() => i);
console.log(out.map(f => f()))
for (const k in { b: 1, 2: 0, a: 1 }) console.log(k)
outer: for (let i = 0; i < 3; i++) {
  switch (i) { case 1: continue outer; default: console.log('i', i) }
}
```

```output
[ 0, 1, 2 ]
2
b
a
i 0
i 2
```

## Errors

```javascript
try { null.x } catch (e) { console.log(e.name, e instanceof TypeError) }
console.log(new RangeError('bad'), [new Error('')])
function f() { try { return 'try' } finally { console.log('finally') } }
console.log(f())
```

```output
TypeError true
[RangeError: bad] [ [Error] ]
finally
try
```

## console.log

```javascript
console.log([1, 2, 3, 4, 5, 6, 7])
const r = { x: 1 }; r.self = r;
console.log(r, { a: { b: { c: { d: 1 } } } })
console.log('%s is %d', 'x', 42, 'and', [1])
```

```output
[
  1, 2, 3, 4,
  5, 6, 7
]
<ref *1> { x: 1, self: [Circular *1] } { a: { b: { c: [Object] } } }
x is 42 and [ 1 ]
```

## Differs

| From node          | Here                                                  |
|--------------------|-------------------------------------------------------|
| an Error printed   | no stack: `[RangeError: bad]`, node's stackless form  |
| an uncaught error  | `Uncaught RangeError: bad` on stderr, exit status 1   |
| a Number printed   | 15 significant digits: `0.1 + 0.2` prints `0.3`       |
| not yet            | tagged templates, `with`, a String pattern as RegExp  |
| not yet            | WeakMap, Promise, RegExp, JSON, modules, `%j` `%o`    |
