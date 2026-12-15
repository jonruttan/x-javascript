Math's functions and constants that complete ES2015 (20.2): the value
properties, sign, clz32, imul, fround, hypot, cbrt, the logarithms and
exponentials about 0 and 1, the trigonometric inverses and the hyperbolics,
run end to end.  Each expectation is node's output for the same Script, run
by `vm.runInThisContext`.  A result that libm computes is printed to twelve
places, where one libm and another agree.

## Math

### the constants, sign, clz32, imul and random

```x
(%js "console.log(Math.LN10, Math.LN2, Math.LOG10E, Math.LOG2E, Math.SQRT1_2, Math.SQRT2);\nconsole.log(Object.getOwnPropertyDescriptor(Math, \"SQRT2\").writable, Math.hypot.length, Math.atan2.length, Math.imul.length, Math.random.length, Math.sign.name);\nconsole.log(Math.sign(-3), Math.sign(2.5), Math.sign(0), Object.is(Math.sign(-0), -0), Math.sign(NaN), Math.sign(\"-7\"), Math.sign(-Infinity));\nconsole.log(Math.clz32(1), Math.clz32(0), Math.clz32(-1), Math.clz32(0.5), Math.clz32(1000), Math.clz32(4294967296 + 8), Math.clz32());\nconsole.log(Math.imul(2, 4), Math.imul(-5, 12), Math.imul(0xffffffff, 5), Math.imul(0xfffffffe, 5), Math.imul(65537, 65537), Math.imul(123456789, 987654321), Math.imul(2.9, \"3\"), Math.imul(7));\nvar r = Math.random(), s = Math.random();\nconsole.log(typeof r, r >= 0 && r < 1, s >= 0 && s < 1, r !== s);")
```
---
```output
2.302585092994046 0.6931471805599453 0.4342944819032518 1.4426950408889634 0.7071067811865476 1.4142135623730951
false 2 2 2 0 sign
-1 1 0 true NaN -1 -1
31 32 0 32 22 28 32
8 -60 -5 -10 131073 -67153019 6 0
number true true true
```

### fround rounds to the nearest single, ties to even, through the subnormals and to Infinity

```x
(%js "console.log(Math.fround(5.5), Math.fround(5.05), Math.fround(0.1), Math.fround(16777217), Math.fround(-16777219));\nconsole.log(Math.fround(3.4028235677973366e38), Math.fround(3.4028234663852886e38), Math.fround(1e39), Math.fround(-1e39));\nconsole.log(Math.fround(1e-45), Math.fround(7e-46), Math.fround(1.401298464324817e-45), Math.fround(2.1e-45), Math.fround(1.1754943508222875e-38), Math.fround(1e-40));\nconsole.log(Object.is(Math.fround(-0), -0), Object.is(Math.fround(-1e-50), -0), Math.fround(NaN), Math.fround(Infinity), Math.fround(), Math.fround(\"1.3\"));\nconsole.log(Math.fround(1 + Math.pow(2, -24)), Math.fround(1 + 3 * Math.pow(2, -24)), Math.fround(1 + Math.pow(2, -24) + Math.pow(2, -50)));")
```
---
```output
5.5 5.050000190734863 0.10000000149011612 16777216 -16777220
Infinity 3.4028234663852886e+38 Infinity -Infinity
1.401298464324817e-45 0 1.401298464324817e-45 1.401298464324817e-45 1.1754943508222875e-38 9.99994610111476e-41
true true NaN Infinity NaN 1.2999999523162842
1 1.000000238418579 1.0000001192092896
```

### hypot, cbrt, log2, log10, log1p and expm1

```x
(%js "console.log(Math.hypot(3, 4), Math.hypot(), Math.hypot(-5), Math.hypot(1, 2, 2), Math.hypot(2, 3, 6), Math.hypot(1e200, 1e200).toPrecision(12));\nconsole.log(Math.hypot(NaN, Infinity), Math.hypot(-Infinity, NaN), Math.hypot(1, NaN), Math.hypot(\"3\", \"4\"), Object.is(Math.hypot(-0), 0));\nconsole.log(Math.cbrt(27).toFixed(12), Math.cbrt(-8).toFixed(12), Math.cbrt(2).toFixed(12), Object.is(Math.cbrt(-0), -0), Math.cbrt(Infinity), Math.cbrt(NaN));\nconsole.log(Math.log2(8), Math.log2(1), Math.log2(0), Math.log2(-1), Math.log2(3).toFixed(12), Math.log10(1000).toFixed(12), Math.log10(2).toFixed(12), Math.log10(0));\nconsole.log(Math.log1p(0), Math.log1p(-1), Math.log1p(-2), Math.log1p(1e-10).toPrecision(12), Math.log1p(1).toFixed(12), Object.is(Math.log1p(-0), -0));\nconsole.log(Math.expm1(0), Math.expm1(1e-10).toPrecision(12), Math.expm1(1).toFixed(12), Math.expm1(-Infinity), Math.expm1(Infinity), Object.is(Math.expm1(-0), -0));")
```
---
```output
5 0 5 3 7 1.41421356237e+200
Infinity Infinity NaN 5 true
3.000000000000 -2.000000000000 1.259921049895 true Infinity NaN
3 0 -Infinity NaN 1.584962500721 3.000000000000 0.301029995664 -Infinity
0 -Infinity NaN 9.99999999950e-11 0.693147180560 true
0 1.00000000005e-10 1.718281828459 -1 Infinity true
```

### tan, the inverses, atan2 and the hyperbolics

```x
(%js "console.log(Math.tan(0), Math.tan(1).toFixed(12), Math.asin(1).toFixed(12), Math.asin(2), Math.acos(1), Math.acos(-1).toFixed(12), Math.atan(1).toFixed(12), Math.atan(Infinity).toFixed(12));\nconsole.log(Math.atan2(1, 1).toFixed(12), Math.atan2(0, -1).toFixed(12), Math.atan2(-1, 0).toFixed(12), Math.atan2(0, 0), Object.is(Math.atan2(-0, 1), -0), Math.atan2(NaN, 1), Math.atan2(\"1\", \"2\").toFixed(12));\nconsole.log(Math.sinh(0), Math.sinh(1).toFixed(12), Math.sinh(-Infinity), Math.cosh(0), Math.cosh(1).toFixed(12), Math.cosh(-Infinity), Math.tanh(0), Math.tanh(1).toFixed(12), Math.tanh(Infinity), Math.tanh(-Infinity));\nconsole.log(Math.asinh(0), Math.asinh(1).toFixed(12), Math.acosh(1), Math.acosh(2).toFixed(12), Math.acosh(0.5), Math.atanh(0), Math.atanh(0.5).toFixed(12), Math.atanh(1), Math.atanh(-1), Math.atanh(2));\nconsole.log(Object.is(Math.sinh(-0), -0), Object.is(Math.tanh(-0), -0), Object.is(Math.asinh(-0), -0), Object.is(Math.atanh(-0), -0), Object.is(Math.tan(-0), -0), Object.is(Math.asin(-0), -0), Object.is(Math.atan(-0), -0));")
```
---
```output
0 1.557407724655 1.570796326795 NaN 0 3.141592653590 0.785398163397 1.570796326795
0.785398163397 3.141592653590 -1.570796326795 0 true NaN 0.463647609001
0 1.175201193644 -Infinity 1 1.543080634815 Infinity 0 0.761594155956 1 -1
0 0.881373587020 0 1.316957896925 NaN 0 0.549306144334 Infinity -Infinity NaN
true true true true true true true
```
