RegExp and String (21.1.3, 21.2.5): String's match, replace, search and
split asking a pattern's Symbol.match, Symbol.replace, Symbol.search and
Symbol.split methods, or a RegExp made from it, the RegExp methods behind
them with GetSubstitution, empty matches stepped past, a species
constructor's sticky copy for split, and the TypeErrors V8 throws, run end
to end.  Each expectation is node's output for the same Script, run by
`vm.runInThisContext`.

## RegExp and String

### match and search: the first match or every one, empty matches stepped past, lastIndex, a pattern made a RegExp, a pattern's own method

```x
(%js "function j(v) { return v === null ? \"null\" : JSON.stringify(Array.isArray(v) ? v.slice() : v); }\nvar r = \"a1b22c333\".match(/\\d+/);\nconsole.log(j(r), r.index, r.input, j(\"a1b22c333\".match(/\\d+/g)), j(\"abc\".match(/x/g)), j(\"abc\".match(/x/)));\nconsole.log(j(\"aaa\".match(/a*?/g)), j(\"xyz\".match(/(?:)/g)), j(\"\\u{1F600}\\u{1F600}\".match(/(?:)/gu).length), j(\"\\u{1F600}\".match(/(?:)/g).length));\nconsole.log(j(\"a.b*c\".match(\"b*\")), j(\"abc\".match()), j(\"ab12\".match(/[a-z](\\d)/g)), j(\"ab12\".match(/([a-z])(\\d)?/)));\nvar g = /o/g; g.lastIndex = 5; console.log(j(\"foo\".match(g)), g.lastIndex);\nvar y = /a/gy; console.log(j(\"aab\".match(y)), j(\"baa\".match(y)));\nconsole.log(\"abcabc\".search(/c/), \"abc\".search(/x/), \"a.b\".search(\".\"), \"a.b\".search(), \"xAy\".search(/a/i));\nvar s = /b/g; s.lastIndex = 3; console.log(\"abcb\".search(s), s.lastIndex);\nconsole.log(j(String.prototype.match.call(123, /2/)), \"ABC\".search(\"[B]\"), j(\"null undefined\".match(null)), \"x undefined\".search(undefined));\nvar obj = { [Symbol.match](s) { return \"matched \" + s; }, [Symbol.search](s) { return 42; } };\nconsole.log(\"str\".match(obj), \"str\".search(obj));\nconsole.log(typeof RegExp.prototype[Symbol.match], RegExp.prototype[Symbol.match].name, RegExp.prototype[Symbol.match].length, RegExp.prototype[Symbol.search].name, RegExp.prototype[Symbol.search].length);\nconsole.log(j(/(\\d)/[Symbol.match](\"a5\")), /z/[Symbol.search](\"xyz\"));")
```
---
```output
["1"] 1 a1b22c333 ["1","22","333"] null null
["","","",""] ["","","",""] 3 3
[""] [""] ["b1"] ["a","a",null]
["o","o"] 0
["a","a"] null
2 -1 0 0 1
1 3
["2"] 1 ["null"] 0
matched str 42
function [Symbol.match] 1 [Symbol.search] 1
["5","5"] 2
```

### replace: $ substitutions, a function's answer, global, sticky and empty matches, an exec of a RegExp's own

```x
(%js "console.log(\"a-b-c\".replace(/-/, \"+\"), \"a-b-c\".replace(/-/g, \"+\"), \"abc\".replace(/x/g, \"+\"), \"aaa\".replace(/a*?/g, \"-\"), \"abc\".replace(/(?:)/g, \".\"));\nconsole.log(\"john smith\".replace(/(\\w+)\\s(\\w+)/, \"$2, $1\"), \"abc\".replace(/b/, \"[$&|$`|$'|$$]\"), \"abc\".replace(/(b)/, \"$0$1$2$01$10$9\"), \"abcdefghijkl\".replace(/(a)(b)(c)(d)(e)(f)(g)(h)(i)(j)(k)/, \"$11-$10-$1$\"));\nconsole.log(\"abc\".replace(/(x)?b/, \"[$1]\"), \"aXbX\".replace(/x/gi, function (m, off, s) { return m.toLowerCase() + off + s.length; }), \"2+3\".replace(/(\\d)\\+(\\d)/, function (m, a, b, off) { return String(+a + +b) + \"@\" + off; }));\nconsole.log(\"x\".replace(/x/, \"$<y>\"), \"\\u{1F600}x\".replace(/(?:)/gu, \"|\"), \"\\u{1F600}\".replace(/(?:)/g, \"|\").length);\nvar g = /b/g; g.lastIndex = 2; console.log(\"abab\".replace(g, \"B\"), g.lastIndex);\nvar y = /a/y; y.lastIndex = 1; console.log(\"aab\".replace(y, \"-\"), y.lastIndex, \"bab\".replace(/a/y, \"-\"));\nvar count = 0; console.log(\"aaa\".replace(/a/g, function () { return ++count; }), count, \"x\".replace(/x/, function () { return undefined; }), \"x\".replace(/x/, 5));\nvar fake = { [Symbol.replace](s, v) { return s + \"|\" + v; } };\nconsole.log(\"str\".replace(fake, \"new\"), \"a.b\".replace(\".\", \"$&$&\"), RegExp.prototype[Symbol.replace].name, RegExp.prototype[Symbol.replace].length);\nvar custom = /q/g; custom.exec = function (s) { if (this.done) return null; this.done = true; return { 0: \"zz\", length: 2, 1: \"cap\", index: 1 }; };\nconsole.log(\"abcdef\".replace(custom, \"[$1]\"), /x/[Symbol.replace](\"axb\", \"-\"));")
```
---
```output
a+b-c a+b+c abc -a-a-a- .a.b.c.
smith, john a[b|a|c|$]c a$0b$2bb0$9c k-j-a$l
a[]c ax14bx34 5@0
$<y> |😀|x| 5
aBaB 0
a-b 2 bab
123 3 undefined 5
str|new a..b [Symbol.replace] 2
a[cap]def a-b
```

### split: captures, limits, empty matches, sticky copies made by a subclass and by a species constructor

```x
(%js "function j(v) { return JSON.stringify(v); }\nconsole.log(j(\"a,b,,c\".split(/,/)), j(\"a1b22c\".split(/\\d+/)), j(\"abc\".split(/(?:)/)), j(\"abc\".split(/b/, 1)), j(\"abc\".split(/x/)), j(\"\".split(/x/)), j(\"\".split(/(?:)/)));\nconsole.log(j(\"a1b2c\".split(/(\\d)/)), j(\"a1b2c\".split(/(\\d)/, 2)), j(\"ab\".split(/(x)?/)), j(\"test\".split(/(?:)/, 0)), j(\"A<B>bold</B>and<CODE>coded</CODE>\".split(/<(\\/)?([^<>]+)>/)));\nconsole.log(j(\"\\u{1F600}\\u{1F600}\".split(/(?:)/u).length), j(\"\\u{1F600}\".split(/(?:)/).length), j(\"aXbxc\".split(/x/i)), j(\"abc\".split(/$/)), j(\"a\\nb\".split(/^/m)));\nvar r = /-/g; r.lastIndex = 3; console.log(j(\"a-b-c\".split(r)), r.lastIndex, RegExp.prototype[Symbol.split].name, RegExp.prototype[Symbol.split].length);\nclass R extends RegExp { constructor(p, f) { super(p, f); this.seen = f; } }\nvar sub = new R(\"-\", \"g\"); var parts = \"x-y\".split(sub);\nconsole.log(j(parts));\nvar made = []; var spy = /,/; spy.constructor = function (p, f) { made.push(String(f)); return new RegExp(p, f); };\nspy.constructor[Symbol.species] = spy.constructor;\nconsole.log(j(\"1,2\".split(spy)), j(made));\nvar odd = { [Symbol.split](s, lim) { return [s, lim]; } };\nconsole.log(j(\"str\".split(odd, 3)), j(/b/[Symbol.split](\"abc\")), j(\"a-b-c\".split(\"-\", 2)));")
```
---
```output
["a","b","","c"] ["a","b","c"] ["a","b","c"] ["a"] ["abc"] [""] []
["a","1","b","2","c"] ["a","1"] ["a",null,"b"] [] ["A",null,"B","bold","/","B","and",null,"CODE","coded","/","CODE",""]
2 2 ["a","b","c"] ["abc"] ["a\n","b"]
["a","b","c"] 3 [Symbol.split] 2
["x","y"]
["1","2"] ["y"]
["str",3] ["a","c"] ["a","b"]
```

### the TypeErrors of a receiver that is no object and of a bad species constructor, the SyntaxErrors of a pattern made a RegExp

```x
(%js "function msg(f) { try { f(); return \"no throw\"; } catch (e) { return e.name + \": \" + e.message; } }\nconsole.log(msg(function () { RegExp.prototype[Symbol.match].call(1, \"x\"); }));\nconsole.log(msg(function () { RegExp.prototype[Symbol.replace].call(\"s\", \"x\", \"y\"); }));\nconsole.log(msg(function () { RegExp.prototype[Symbol.search].call(undefined, \"x\"); }));\nconsole.log(msg(function () { RegExp.prototype[Symbol.split].call(null, \"x\"); }));\nconsole.log(msg(function () { \"x\".match(\"(\"); }));\nconsole.log(msg(function () { \"x\".search(\"[a\"); }));\nvar bad = /x/; bad.constructor = 5;\nconsole.log(msg(function () { \"x\".split(bad); }));\nvar notCtor = /x/; notCtor.constructor = {}; notCtor.constructor[Symbol.species] = 7;\nconsole.log(msg(function () { \"x\".split(notCtor); }));")
```
---
```output
TypeError: Method RegExp.prototype.@@match called on incompatible receiver 1
TypeError: Method RegExp.prototype.@@replace called on incompatible receiver s
TypeError: Method RegExp.prototype.@@search called on incompatible receiver undefined
TypeError: Method RegExp.prototype.@@split called on incompatible receiver null
SyntaxError: Invalid regular expression: /(/: Unterminated group
SyntaxError: Invalid regular expression: /[a/: Unterminated character class
TypeError: The .constructor property is not an object
TypeError: object.constructor[Symbol.species] is not a constructor
```
