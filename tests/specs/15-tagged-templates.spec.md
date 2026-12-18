Tagged templates (12.3.7): the tag called with the site's template object
and the substitutions, the object's cooked and raw Strings, its frozen
shape and its identity across evaluations of one site, run end to end.
Each expectation is node's output for the same Script, run by
`vm.runInThisContext`.

## Tagged templates

### the tag receives the cooked Strings, their raw spellings and the substitutions

```x
(%js "function tag(strings) {\n  var values = Array.prototype.slice.call(arguments, 1);\n  return JSON.stringify(strings) + \" \" + JSON.stringify(strings.raw) + \" \" + JSON.stringify(values);\n}\nvar a = 5, b = \"x\";\nconsole.log(tag`plain`);\nconsole.log(tag`${a}`);\nconsole.log(tag`sum ${a + 1} and ${b}!`);\nconsole.log(tag``);\nconsole.log(tag`line\\nbreak \\u0041 \\x42 \\u{1F600} \\\\ \\` \\${a}`);\nconsole.log(tag`é ${\"ü\"} 日本`);\nconsole.log(tag`a\nb`);")
```
---
```output
["plain"] ["plain"] []
["",""] ["",""] [5]
["sum "," and ","!"] ["sum "," and ","!"] [6,"x"]
[""] [""] []
["line\nbreak A B 😀 \\ ` ${a}"] ["line\\nbreak \\u0041 \\x42 \\u{1F600} \\\\ \\` \\${a}"] []
["é "," 日本"] ["é "," 日本"] ["ü"]
["a\nb"] ["a\nb"] []
```

### the template object is frozen, and one site passes the same object every time

```x
(%js "function id(s) { return s; }\nfunction site() { return id`x${1}y`; }\nvar first = site(), second = site();\nconsole.log(first === second, id`x${1}y` === first, Array.isArray(first), Array.isArray(first.raw));\nconsole.log(Object.isFrozen(first), Object.isFrozen(first.raw), first.length, first.raw.length);\nvar d = Object.getOwnPropertyDescriptor(first, \"raw\"), e = Object.getOwnPropertyDescriptor(first, \"0\"), l = Object.getOwnPropertyDescriptor(first, \"length\");\nconsole.log(d.writable, d.enumerable, d.configurable, e.writable, e.enumerable, e.configurable, l.writable, l.enumerable, l.configurable);\nconsole.log(Object.keys(first).join(), (function () { \"use strict\"; try { first[0] = \"z\"; } catch (err) { return err instanceof TypeError; } })(), first[0]);")
```
---
```output
true false true true
true true 2 2
false false false false true false false false false
0,1 true x
```

### a member tag keeps its receiver; tags chain, yield in a substitution, and a tag that is no function throws

```x
(%js "var o = { name: \"o\", tag: function (s, v) { return this.name + \":\" + s[0] + v + s[1]; } };\nconsole.log(o.tag`<${1}>`, o[\"tag\"]`[${2}]`);\nfunction outer() { return function (s, v) { return s.raw[0] + v; }; }\nconsole.log(outer()`a\\tb${3}`, (function (s) { return s.length; })`${1}${2}${3}`);\nfunction chain(s) { return function (t) { return s[0] + t[0]; }; }\nconsole.log(chain`one``two`);\nconsole.log(String.raw`C:\\new\\table${1 + 1}\\x`, String.raw`${\"a\"}${\"b\"}`);\nvar order = [];\nfunction log(s, x, y) { order.push(\"call\"); return x + y; }\nconsole.log((order.push(\"tag\"), log)`${(order.push(\"one\"), 1)}${(order.push(\"two\"), 2)}`, order.join());\nclass Greeter { constructor(n) { this.n = n; } hi(s, who) { return s[0] + who + s[1] + this.n; } }\nconsole.log(new Greeter(\"G\").hi`hello ${\"w\"} from `);\nfunction* gen() { var got = yield 1; return id2`a${yield got}b${3}`; }\nfunction id2(s, x, y) { return s.join(\"|\") + x + y; }\nvar g = gen(); g.next(); g.next(\"p\");\nconsole.log(g.next(\"q\").value);\ntry { var n = 5; n`x`; } catch (err) { console.log(err instanceof TypeError); }\ntry { undefinedTag`x`; } catch (err) { console.log(err instanceof ReferenceError, err.message); }\nconsole.log(typeof `a${1}`, `t${chain`u``w`}v`);")
```
---
```output
o:<1> o:[2]
a\tb3 4
onetwo
C:\new\table2\x ab
3 tag,one,two,call
hello w from G
a|b|q3
true
true undefinedTag is not defined
string tuwv
```
