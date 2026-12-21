RegExp (21.2): regular expression literals and the RegExp constructor, the
pattern grammar with the web extensions of Annex B, the matcher's
backtracking, captures, backreferences and lookahead, the g, i, m, u and y
flags, exec, test, lastIndex and the prototype's accessors, and the
SyntaxErrors and TypeErrors V8 throws, run end to end.  Each expectation is
node's output for the same Script, run by `vm.runInThisContext`.

## RegExp

### matching: alternatives, repeats greedy and lazy, captures, backreferences, lookahead, anchors, classes, escapes and the flags

```x
(%js "function show(m) { return m === null ? \"null\" : JSON.stringify(m.slice()) + \"@\" + m.index; }\nconsole.log(show(/b+/.exec(\"abbbc\")), show(/(a)(b)?(c)/.exec(\"xac\")), show(/x/.exec(\"abc\")));\nconsole.log(show(/a|ab/.exec(\"abc\")), show(/((a)|(ab))((c)|(bc))/.exec(\"abc\")), show(/a[a-z]{2,4}/.exec(\"abcdefghi\")), show(/a[a-z]{2,4}?/.exec(\"abcdefghi\")));\nconsole.log(show(/(aa|aabaac|ba|b|c)*/.exec(\"aabaac\")), show(/(z)((a+)?(b+)?(c))*/.exec(\"zaacbbbcac\")), show(/(a*)*/.exec(\"b\")), show(/(a*)b\\1+/.exec(\"baaaac\")));\nconsole.log(show(/(?=(a+))/.exec(\"baaabac\")), show(/(?=(a+))a*b\\1/.exec(\"baaabac\")), show(/(.*?)a(?!(a+)b\\2c)\\2(.*)/.exec(\"baaabaac\")));\nconsole.log(show(/^\\w+$/m.exec(\"1 2\\nab_9\\n\")), show(/^b/.exec(\"a\\nb\")), show(/^b/m.exec(\"a\\nb\")), show(/a$/m.exec(\"ba\\nc\")), show(/\\bfoo\\b/.exec(\"a foo.\")), show(/\\Bo\\B/.exec(\"foo\")));\nconsole.log(show(/[^a-c\\d]+/.exec(\"ab12xyz3\")), show(/[\\s\\S]+?d/.exec(\"a b\\tc d\")), show(/\\D\\W\\S/.exec(\"1a !b\")), show(/[\\b]/.exec(\"a\\bb\")), show(/[-a]+/.exec(\"x-a-y\")), show(/[a-]+/.exec(\"x-a-y\")), show(/[]/.exec(\"a\")), show(/[^]/.exec(\"\\n\")));\nconsole.log(show(/\\x41\\u0042\\103\\t\\cJ\\0/.exec(\"zABC\\t\\n\\0\")), show(/a.c/.exec(\"a\\nc abc\")), show(/\\//.exec(\"a/b\")), show(/a{2}/.exec(\"aaa\")), show(/a{,2}/.exec(\"a{,2}\")), show(/{/.exec(\"{\")), show(/]/.exec(\"]\")));\nconsole.log(show(/ABC/i.exec(\"xabcx\")), show(/[a-c]+/i.exec(\"xABCx\")), show(/(a)\\1/i.exec(\"aA\")), show(/[^a]/i.exec(\"Ab\")), show(/\\u{1F600}/u.exec(\"x\\u{1F600}\")), show(/^.$/u.exec(\"\\u{1F600}\")), show(/^.$/.exec(\"\\u{1F600}\")), show(/[\\u{1F600}-\\u{1F64F}]/u.exec(\"a\\u{1F610}\")));\nvar g = /o/g, seen = [];\nfor (var m; (m = g.exec(\"foo boo\")) !== null; ) seen.push(m.index + \":\" + g.lastIndex);\nconsole.log(seen.join(\" \"), g.lastIndex);\nvar y = /a/y;\nconsole.log(y.test(\"aab\"), y.lastIndex, y.test(\"aab\"), y.lastIndex, y.test(\"aab\"), y.lastIndex);\nvar r = /a/; r.lastIndex = 5;\nconsole.log(r.test(\"a\"), r.lastIndex, /a/g.test(\"ba\"), /\\d+/.exec(\"ab 123 4\")[0]);\nvar gl = /b/g; gl.lastIndex = -3; console.log(gl.exec(\"abb\").index, gl.lastIndex); gl.lastIndex = 9; console.log(gl.exec(\"abb\"), gl.lastIndex);\nvar m2 = /(\\d+)-(\\d+)?/.exec(\"tel 12- ok\");\nconsole.log(m2.length, m2[0], m2[1], m2[2], m2.index, m2.input, Array.isArray(m2));")
```
---
```output
["bbb"]@1 ["ac","a",null,"c"]@1 null
["a"]@0 ["abc","a","a",null,"bc",null,"bc"]@0 ["abcde"]@0 ["abc"]@0
["aaba","ba"]@0 ["zaacbbbcac","z","ac","a",null,"c"]@0 ["",null]@0 ["b",""]@0
["","aaa"]@1 ["aba","a"]@3 ["baaabaac","ba",null,"abaac"]@0
["ab_9"]@4 null ["b"]@2 ["a"]@1 ["foo"]@2 ["o"]@1
["xyz"]@4 ["a b\tc d"]@0 ["a !"]@1 ["\b"]@1 ["-a-"]@1 ["-a-"]@1 null ["\n"]@0
["ABC\t\n\u0000"]@1 ["abc"]@4 ["/"]@1 ["aa"]@0 ["a{,2}"]@0 ["{"]@0 ["]"]@0
["abc"]@1 ["ABC"]@1 ["aA","a"]@0 ["b"]@1 ["😀"]@1 ["😀"]@0 null ["😐"]@1
1:2 2:3 5:6 6:7 0
true 1 true 2 false 0
true 5 true 123
1 2
null 0
3 12- 12 undefined 4 tel 12- ok true
```

### the constructor, the flags and source accessors, toString, literals, subclasses and how a RegExp is shown

```x
(%js "var a = /x/gi, b = new RegExp(\"x\", \"gi\"), c = RegExp(a), d = new RegExp(a), e = new RegExp(a, \"m\"), f = RegExp(\"a/b\\n[/]\");\nconsole.log(c === a, d === a, d.flags, e.flags, e.source, f.source, String(f), a.toString(), new RegExp().source, String(new RegExp(\"\")));\nconsole.log(a.global, a.ignoreCase, a.multiline, a.sticky, a.unicode, /q/yumg.flags, new RegExp(\"q\", \"yi\").flags, b instanceof RegExp, typeof a, a.constructor === RegExp);\nconsole.log(RegExp.prototype.global, RegExp.prototype.source, RegExp.prototype.flags === \"\", String(RegExp.prototype), Object.prototype.toString.call(/x/), Object.prototype.toString.call(RegExp.prototype));\nvar lid = Object.getOwnPropertyDescriptor(/x/, \"lastIndex\");\nconsole.log(lid.value, lid.writable, lid.enumerable, lid.configurable, Object.getOwnPropertyNames(/x/).join(), typeof Object.getOwnPropertyDescriptor(RegExp.prototype, \"source\").get);\nconsole.log(RegExp.length, RegExp.name, RegExp.prototype.exec.length, RegExp.prototype.test.length, RegExp.prototype.toString.length, RegExp[Symbol.species] === RegExp);\nconsole.log(RegExp.prototype.toString.call({ source: \"S\", flags: \"F\" }), /a/ === /a/, /a/.source === /a/.source);\nfunction lit() { return /k/g; }\nvar l1 = lit(), l2 = lit(); l1.lastIndex = 3;\nconsole.log(l1 === l2, l2.lastIndex);\nvar like = { source: \"p+\", flags: \"g\" }; like[Symbol.match] = true;\nvar fromLike = new RegExp(like);\nconsole.log(fromLike.source, fromLike.flags, RegExp(like) === like, new RegExp(/a/g, \"\").flags);\nvar own = /z/; own.exec = function (s) { return { length: 1, 0: \"fake\" }; };\nconsole.log(own.test(\"nope\"));\nclass R2 extends RegExp {}\nvar sub = new R2(\"a+\", \"g\");\nconsole.log(sub instanceof R2, sub instanceof RegExp, sub.exec(\"caab\")[0], sub.lastIndex);\nconsole.log(/a\\/b/g, [/x/i, /y/], { r: /[/]/ }, new RegExp(\"\\n\"), /\\u2028/);\nvar tagged = /t/; tagged.extra = 1;\nconsole.log(tagged);")
```
---
```output
true false gi m x a\/b\n[/] /a\/b\n[/]/ /x/gi (?:) /(?:)/
true true false false false gmuy iy true object true
undefined (?:) true /(?:)/ [object RegExp] [object Object]
0 true false false lastIndex function
2 RegExp 1 1 0 true
/S/F false true
false 0
p+ g false 
true
true true aa 3
/a\/b/g [ /x/i, /y/ ] { r: /[/]/ } /\n/ /\u2028/
/t/ { extra: 1 }
```

### a literal among division, quotes, templates and comments, the tokens after it read again

```x
(%js "var t = /\"/.test('say \"hi\"'), u = `a\nb${1 / 1}`; /* one\ntwo */ var v = /\\/\\//.exec(\"x//y\").index, q = /'/.source;\nvar w = 8 / 2 / 1, h = [/[/]/.source, 6 /2/ 3];\nconsole.log(t, JSON.stringify(u), v, q, w, h, /`/.test(\"`\"), (/a/g).flags, typeof /b/ + /c/.source);\nconsole.log([1, 2].map(x => /\\d/.test(x)), { k: /k/ }.k.source, `${/t/.source}` + /x/m.flags);")
```
---
```output
true "a\nb1" 1 ' 4 [ '[/]', 1 ] true g objectc
[ true, true ] k tm
```

### the SyntaxErrors of a pattern and its flags, and a receiver that is no RegExp

```x
(%js "function msg(f) { try { f(); } catch (e) { return e.constructor.name + \": \" + e.message; } return \"no throw\"; }\n[\"(\", \"a)\", \"*\", \"a**\", \"+a\", \"?\", \"[b-a]\", \"a{2,1}\", \"\\\\\", \"[a\", \"(?x)\", \"x{1}{2}\", \"^*\", \"a|*\"].forEach(function (p) {\n  console.log(msg(function () { new RegExp(p); }));\n});\n[\"{\", \"}\", \"]\", \"a{2\", \"\\\\u{12\", \"\\\\c\", \"\\\\8\", \"(?=a)*\", \"\\\\q\", \"[\\\\d-z]\"].forEach(function (p) {\n  console.log(JSON.stringify(p), msg(function () { new RegExp(p); }), msg(function () { new RegExp(p, \"u\"); }));\n});\nconsole.log(msg(function () { new RegExp(\"a\", \"gg\"); }), msg(function () { new RegExp(\"a\", \"x\"); }), msg(function () { RegExp(\"a\", \"Gi\"); }));\nconsole.log(msg(function () { RegExp.prototype.exec.call({}, \"a\"); }));\nconsole.log(msg(function () { RegExp.prototype.test.call(1, \"a\"); }));\nconsole.log(msg(function () { RegExp.prototype.toString.call(1); }));\nconsole.log(msg(function () { Object.getOwnPropertyDescriptor(RegExp.prototype, \"global\").get.call({}); }));\nconsole.log(msg(function () { Object.getOwnPropertyDescriptor(RegExp.prototype, \"source\").get.call({}); }));\nconsole.log(msg(function () { Object.getOwnPropertyDescriptor(RegExp.prototype, \"flags\").get.call(1); }));\nvar bad = /z/; bad.exec = function () { return 5; };\nconsole.log(msg(function () { bad.test(\"z\"); }));\nvar frozen = Object.freeze(/a/g);\nconsole.log((function () { try { frozen.exec(\"a\"); } catch (e) { return e.name + \" \" + frozen.lastIndex; } })(), msg(function () { \"use strict\"; /a/.lastIndex = 1; return; }));")
```
---
```output
SyntaxError: Invalid regular expression: /(/: Unterminated group
SyntaxError: Invalid regular expression: /a)/: Unmatched ')'
SyntaxError: Invalid regular expression: /*/: Nothing to repeat
SyntaxError: Invalid regular expression: /a**/: Nothing to repeat
SyntaxError: Invalid regular expression: /+a/: Nothing to repeat
SyntaxError: Invalid regular expression: /?/: Nothing to repeat
SyntaxError: Invalid regular expression: /[b-a]/: Range out of order in character class
SyntaxError: Invalid regular expression: /a{2,1}/: numbers out of order in {} quantifier
SyntaxError: Invalid regular expression: /\/: \ at end of pattern
SyntaxError: Invalid regular expression: /[a/: Unterminated character class
SyntaxError: Invalid regular expression: /(?x)/: Invalid group
SyntaxError: Invalid regular expression: /x{1}{2}/: Nothing to repeat
SyntaxError: Invalid regular expression: /^*/: Nothing to repeat
SyntaxError: Invalid regular expression: /a|*/: Nothing to repeat
"{" no throw SyntaxError: Invalid regular expression: /{/u: Lone quantifier brackets
"}" no throw SyntaxError: Invalid regular expression: /}/u: Lone quantifier brackets
"]" no throw SyntaxError: Invalid regular expression: /]/u: Lone quantifier brackets
"a{2" no throw SyntaxError: Invalid regular expression: /a{2/u: Incomplete quantifier
"\\u{12" no throw SyntaxError: Invalid regular expression: /\u{12/u: Invalid Unicode escape
"\\c" no throw SyntaxError: Invalid regular expression: /\c/u: Invalid Unicode escape
"\\8" no throw SyntaxError: Invalid regular expression: /\8/u: Invalid escape
"(?=a)*" no throw SyntaxError: Invalid regular expression: /(?=a)*/u: Invalid quantifier
"\\q" no throw SyntaxError: Invalid regular expression: /\q/u: Invalid escape
"[\\d-z]" no throw SyntaxError: Invalid regular expression: /[\d-z]/u: Invalid character class
SyntaxError: Invalid flags supplied to RegExp constructor 'gg' SyntaxError: Invalid flags supplied to RegExp constructor 'x' SyntaxError: Invalid flags supplied to RegExp constructor 'Gi'
TypeError: Method RegExp.prototype.exec called on incompatible receiver #<Object>
TypeError: Method RegExp.prototype.test called on incompatible receiver 1
TypeError: Method RegExp.prototype.toString called on incompatible receiver 1
TypeError: RegExp.prototype.global getter called on non-RegExp object
TypeError: RegExp.prototype.source getter called on non-RegExp object
TypeError: RegExp.prototype.flags getter called on non-object 1
TypeError: RegExp exec method returned something other than an Object or null
TypeError 0 no throw
```
