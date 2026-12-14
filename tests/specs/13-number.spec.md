Number's functions that complete ES2015 (20.1): EPSILON, MAX_VALUE,
MIN_VALUE, isSafeInteger, parseInt and parseFloat, and Number.prototype's
toFixed, toExponential, toPrecision and toString with a radix, rounding the
exact value of the double, and ToString's shortest digits (7.1.12.1), run end
to end.  Each expectation is node's output for the same Script, run by
`vm.runInThisContext`.

## Number

### the constants, isSafeInteger, and parseInt and parseFloat as the global functions

```x
(%js "{\n  console.log(Number.EPSILON, Number.MAX_VALUE, Number.MIN_VALUE, Number.EPSILON === Math.pow(2, -52), Number.MIN_VALUE > 0, Number.MAX_SAFE_INTEGER, Number.MIN_SAFE_INTEGER);\n  console.log(Number.isSafeInteger(Math.pow(2, 53) - 1), Number.isSafeInteger(Math.pow(2, 53)), Number.isSafeInteger(-(Math.pow(2, 53) - 1)), Number.isSafeInteger(1.5), Number.isSafeInteger('1'), Number.isSafeInteger(-0), Number.isSafeInteger(Infinity), Number.isSafeInteger.length);\n  console.log(Number.parseInt === parseInt, Number.parseFloat === parseFloat, Number.parseInt('42px'), Number.parseFloat('3.5e2x'));\n  console.log(Number.isNaN('NaN'), isNaN('NaN'), Number.isFinite('5'), isFinite('5'), Number.isInteger(5.0), Number.isInteger(-0), Number.isInteger(Math.pow(2, 60)));\n}")
```
---
```output
2.220446049250313e-16 1.7976931348623157e+308 5e-324 true true 9007199254740991 -9007199254740991
true false true false false true false 1
true true 42 350
false true false true true true true
```

## Number.prototype

### toFixed rounds the exact value, a tie to the larger, and gives ToString at 1e21

```x
(%js "{\n  const xs = [0, -0, 1, -1.5, 1.005, 2.5, 3.5, -2.5, 0.000001, 123.456, 1e20, 1e21, 1.23e21, -1e-7, 0.5, 1.45, 8.345, 99.995];\n  console.log(xs.map(x => x.toFixed()).join(' '));\n  console.log(xs.map(x => x.toFixed(2)).join(' '));\n  console.log((0.1).toFixed(20), (1 / 3).toFixed(25), (123.456).toFixed(10), NaN.toFixed(2), Infinity.toFixed(1), (-Infinity).toFixed(), Number.prototype.toFixed.length);\n  for (const f of [-1, 101, Infinity]) { try { (1).toFixed(f); } catch (e) { console.log(e.constructor.name + ': ' + e.message); } }\n  console.log((1.5).toFixed(NaN), (1.5).toFixed('1'), (1.5).toFixed(1.9));\n  try { Number.prototype.toFixed.call('1', 2); } catch (e) { console.log(e.constructor.name + ': ' + e.message); }\n}")
```
---
```output
0 0 1 -2 1 3 4 -3 0 123 100000000000000000000 1e+21 1.23e+21 -0 1 1 8 100
0.00 0.00 1.00 -1.50 1.00 2.50 3.50 -2.50 0.00 123.46 100000000000000000000.00 1e+21 1.23e+21 -0.00 0.50 1.45 8.35 100.00
0.10000000000000000555 0.3333333333333333148296163 123.4560000000 NaN Infinity -Infinity 1
RangeError: toFixed() digits argument must be between 0 and 100
RangeError: toFixed() digits argument must be between 0 and 100
RangeError: toFixed() digits argument must be between 0 and 100
2 1.5 1.5
TypeError: Number.prototype.toFixed requires that 'this' be a Number
```

### toExponential and toPrecision take their digits from the exact value, or the shortest when none is asked

```x
(%js "{\n  const xs = [0, -0, 1, 123.456, 0.00015, -1.5e-7, 1e21, 2.5, 255, 1.25, 99.95];\n  console.log(xs.map(x => x.toExponential()).join(' '));\n  console.log(xs.map(x => x.toExponential(2)).join(' '));\n  console.log(xs.map(x => x.toPrecision(3)).join(' '));\n  console.log(xs.map(x => x.toPrecision()).join(' '));\n  console.log((123456).toPrecision(2), (0.000001234).toPrecision(2), (0.0000001234).toPrecision(2), (1e21).toPrecision(5), (12.5).toPrecision(2), (5e-324).toExponential(), (1.7976931348623157e308).toPrecision(4));\n  console.log(NaN.toExponential(2), Infinity.toPrecision(3), (-Infinity).toExponential(), Number.prototype.toExponential.length, Number.prototype.toPrecision.length);\n  for (const [m, f] of [['toExponential', -1], ['toExponential', 101], ['toPrecision', 0], ['toPrecision', 101]]) { try { (1)[m](f); } catch (e) { console.log(e.constructor.name + ': ' + e.message); } }\n  console.log(NaN.toPrecision(0), NaN.toExponential(-5));\n}")
```
---
```output
0e+0 0e+0 1e+0 1.23456e+2 1.5e-4 -1.5e-7 1e+21 2.5e+0 2.55e+2 1.25e+0 9.995e+1
0.00e+0 0.00e+0 1.00e+0 1.23e+2 1.50e-4 -1.50e-7 1.00e+21 2.50e+0 2.55e+2 1.25e+0 1.00e+2
0.00 0.00 1.00 123 0.000150 -1.50e-7 1.00e+21 2.50 255 1.25 100
0 0 1 123.456 0.00015 -1.5e-7 1e+21 2.5 255 1.25 99.95
1.2e+5 0.0000012 1.2e-7 1.0000e+21 13 5e-324 1.798e+308
NaN Infinity -Infinity 1 1
RangeError: toExponential() argument must be between 0 and 100
RangeError: toExponential() argument must be between 0 and 100
RangeError: toPrecision() argument must be between 1 and 100
RangeError: toPrecision() argument must be between 1 and 100
NaN NaN
```

### toString with a radix writes the fraction's digits as V8 does, to half the gap to the next double

```x
(%js "{\n  console.log((255).toString(16), (255).toString(2), (-255).toString(36), (0).toString(7), (Math.pow(2, 53)).toString(36), (1e21).toString(16), (1e300).toString(36).length, Number.prototype.toString.length);\n  console.log((0.5).toString(2), (0.1).toString(2), (0.1).toString(3), (-3.75).toString(16), (255.5).toString(16), (1 / 3).toString(36), (Math.PI).toString(7), (5e-324).toString(2).length);\n  console.log((10).toString(10), (10).toString(undefined), (35.99).toString(36), NaN.toString(2), Infinity.toString(16), (-Infinity).toString(36), (-0).toString(2));\n  for (const r of [1, 37, 0, NaN]) { try { (1).toString(r); } catch (e) { console.log(e.constructor.name + ': ' + e.message); } }\n  try { Number.prototype.toString.call('1'); } catch (e) { console.log(e.constructor.name + ': ' + e.message); }\n}")
```
---
```output
ff 11111111 -73 0 2gosa7pa2gw 3635c9adc5dea00000 193 1
0.1 0.0001100110011001100110011001100110011001100110011001101 0.0022002200220022002200220022002201 -3.c ff.8 0.c 3.066365143203613411 1076
10 10 z.zn1fu8n1g NaN Infinity -Infinity 0
RangeError: toString() radix argument must be between 2 and 36
RangeError: toString() radix argument must be between 2 and 36
RangeError: toString() radix argument must be between 2 and 36
RangeError: toString() radix argument must be between 2 and 36
TypeError: Number.prototype.toString requires that 'this' be a Number
```

## ToString

### a Number is written in the fewest digits that read back as the same double

```x
(%js "{\n  console.log(0.1 + 0.2, 1 / 3, 2 / 3, 123456789.12345679, 5e-324, 1e-323, 2.2250738585072014e-308, 1.7976931348623157e308, 0.000001, 1e-7, 4.35, 9007199254740993, 1e21 + 1);\n  console.log(String(0.1 * 3), String(-1 / 3), [0.7 + 0.1, 1.1 * 1.1, Math.PI, Math.E].join(' '), JSON.stringify([0.1 + 0.2, 1e300 * 10]));\n}")
```
---
```output
0.30000000000000004 0.3333333333333333 0.6666666666666666 123456789.12345679 5e-324 1e-323 2.2250738585072014e-308 1.7976931348623157e+308 0.000001 1e-7 4.35 9007199254740992 1e+21
0.30000000000000004 -0.3333333333333333 0.7999999999999999 1.2100000000000002 3.141592653589793 2.718281828459045 [0.30000000000000004,1e+301]
```
