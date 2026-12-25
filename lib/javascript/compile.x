; # x-javascript -- JavaScript on x-lang
;
; ## lib/javascript/compile.x -- the syntax tree to x forms
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; A script becomes one x form, evaluated once.  The forms call the runtime
; by value: the head of a call is the runtime's function itself, never its
; name, so nothing the forms do depends on what an environment binds.
;
; NAMES.  A function's parameters, vars and functions, and a block's let and
; const, are x bindings of the symbols js-NAME (no JavaScript name holds a
; hyphen, so none can meet a name of x's).  A JavaScript closure is an x
; closure over them.  A name no enclosing function or block declares is the
; global environment's, looked up by its key when it runs.
;
; COMPLETIONS.  A statement's form answers its completion (6.2.2): nil for
; normal, or (return . VALUE), (break . LABEL), (continue . LABEL), LABEL nil
; for none.  A sequence goes on while its statements answer nil; a loop
; takes the breaks and continues meant for it; a function's body answers
; the value of its return.  So no jump needs a continuation.
;
; A function is an x function of THIS and the argument list, (fn (_ %js-this
; %js-args) ...); an arrow's names its this %js-arrow-this, so %js-this in
; its body is the enclosing function's (14.2.16).

(module javascript/compile)
(import x/type/list)
(import x/type/str)
(import x/type/vector)
(import x/type/err)
(import x/core/doors int+ int- int< int= str->sym)
(import x/sys/collect collect-tick!)
(import javascript/string javascript-string-of-utf8 javascript-string-concat javascript-string->utf8)
(import javascript/number javascript-int? javascript-number->string)
(import javascript/object
  javascript-undefined javascript-null javascript-key-of-string javascript-key->string javascript-throw javascript-throw-type javascript-throw-reference
  javascript-symbol? javascript-symbol-description)
(import javascript/runtime
  javascript-typeof javascript-truthy? javascript-to-number javascript-to-property-key javascript-to-object
  javascript-get javascript-put! javascript-delete! javascript-in javascript-instanceof
  javascript-strict-equal? javascript-loose-equal?
  javascript-plus javascript-minus javascript-times javascript-divide javascript-remainder
  javascript-unary-minus javascript-unary-plus
  javascript-bit-and javascript-bit-or javascript-bit-xor javascript-bit-not javascript-shl javascript-sar javascript-shr
  javascript-less? javascript-greater? javascript-less-equal? javascript-greater-equal?
  javascript-error-value)
(import javascript/object javascript-call javascript-call-named javascript-construct javascript-constructor? javascript-object? javascript-proto javascript-define! javascript-object-get)
(import javascript/number javascript-add javascript-sub)
(import javascript/realm
  javascript-global-object javascript-object-new javascript-make-function javascript-make-function-nt javascript-hole javascript-array-of
  javascript-arguments-of javascript-tdz javascript-tdz-check javascript-global-get javascript-global-typeof-value javascript-global-put!
  javascript-global-delete! javascript-global-var! javascript-global-function! javascript-global-lexical! javascript-global-initialize!
  javascript-init! javascript-init-accessor! javascript-for-in-keys javascript-for-in-live? javascript-template javascript-template-object
  javascript-make-class javascript-class-accessor! javascript-flags-method)
(import javascript/regexp javascript-regexp-flags? javascript-regexp-compile javascript-regexp-literal)
(import javascript/iterate
  javascript-get-iterator javascript-iterator-step javascript-iterator-close javascript-iterable-list javascript-iterable-take)
(import javascript/generator
  javascript-make-generator-function javascript-gen-done javascript-gen-exit javascript-gen-yield javascript-gen-return?
  javascript-gen-protect javascript-gen-delegate)

; --- the context -------------------------------------------------------------
;
; #(SCOPES STRICT? TOP?): SCOPES the declaring frames innermost first, each
; a list of (NAME . KIND), KIND var, let, const, param, function, callee or
; catch; TOP? when the code is a script's, outside every function

(def %c-make (fn (_ scopes strict top) (Vector of scopes strict top () #f)))
(def %c-scopes (fn (_ c) (Vector ref 0 c)))
(def %c-strict? (fn (_ c) (Vector ref 1 c)))
(def %c-top? (fn (_ c) (Vector ref 2 c)))
(def %c-home (fn (_ c) (Vector ref 3 c)))
(def %c-derived? (fn (_ c) (Vector ref 4 c)))
(def %c-with-frame
  (fn (_ c frame) (Vector of (pair frame (%c-scopes c)) (%c-strict? c) (%c-top? c) (%c-home c) (%c-derived? c))))

(def %c-sym (fn (_ name) (str->sym (Str8 append "js-" name))))
(def %c-key (fn (_ name) (javascript-key-of-string (javascript-string-of-utf8 name))))

; The kind NAME is bound as, nil for a global name
(def %c-lookup
  (fn (_ c name)
    (let ((go (fn (self frames)
                (if (null? frames) ()
                  (let ((hit (List find (fn (_ e) (str=? (first e) name)) (first frames))))
                    (if (null? hit) (self (rest frames)) (rest hit)))))))
      (go (%c-scopes c)))))

(def %c-fail
  (fn (_ message) (Err raise (lit js-syntax) message ())))

; --- what a statement list declares -------------------------------------------

; Every var name in STMTS, functions' bodies left out (13.3.2)
(def %c-var-names
  (fn (self s)
    (match
      ((not (pair? s)) ())
      ((eq? (first s) (lit var))
        (if (str=? (first (rest s)) "var")
          (List fold (fn (_ acc d) (List append acc (%c-pattern-names (first d)))) () (first (rest (rest s))))
          ()))
      ((if (eq? (first s) (lit for-in)) #t (eq? (first s) (lit for-of)))
        (List append
          (if (if (str? (first (rest s))) (str=? (first (rest s)) "var") #f) (%c-pattern-names (first (rest (rest s)))) ())
          (self (first (rest (rest (rest (rest s))))))))
      ((List includes? (first s) (list (lit block) (lit if) (lit while) (lit do) (lit for) (lit try) (lit switch) (lit labeled)))
        (List fold (fn (_ acc x) (List append acc (self x))) () (rest s)))
      ((symbol? (first s)) ())
      ; a list of statements, or of switch cases
      (#t (List fold (fn (_ acc x) (List append acc (self x))) () s)))))

; The let and const names a statement list declares at its own level, with
; their kinds; its function declarations as let-like names
(def %c-lexical-names
  (fn (_ stmts)
    (List fold
      (fn (_ acc s)
        (match
          ((if (eq? (first s) (lit var)) (not (str=? (first (rest s)) "var")) #f)
            (List append acc
              (List fold
                (fn (_ names d)
                  (List append names
                    (List map (fn (_ n) (pair n (if (str=? (first (rest s)) "const") (lit const) (lit let)))) (%c-pattern-names (first d)))))
                ()
                (first (rest (rest s))))))
          ((eq? (first s) (lit classdecl)) (List append acc (list (pair (first (rest s)) (lit let)))))
          (#t acc)))
      () stmts)))

(def %c-function-decls
  (fn (_ stmts) (List filter (fn (_ s) (eq? (first s) (lit fundecl))) stmts)))

(def %c-fn-name (fn (_ f) (Vector ref 0 f)))
(def %c-fn-params (fn (_ f) (Vector ref 1 f)))
(def %c-fn-body (fn (_ f) (Vector ref 2 f)))
(def %c-fn-arrow? (fn (_ f) (Vector ref 3 f)))
(def %c-fn-strict? (fn (_ f) (Vector ref 4 f)))
(def %c-fn-generator? (fn (_ f) (Vector ref 5 f)))

; Does tree X hold a node headed by one of HEADS, functions' bodies left out
; (an arrow's looked into when ARROWS?)?
(def %c-holds?
  (fn (self x heads arrows)
    (match
      ((Vector vector? x)
        (if (if arrows (%c-fn-arrow? x) #f)
          (if (self (%c-fn-params x) heads arrows) #t (self (%c-fn-body x) heads arrows))
          #f))
      ((not (pair? x)) #f)
      ((List includes? (first x) heads) #t)
      (#t (List any? (fn (_ y) (self y heads arrows)) x)))))

; Is (id "arguments") referenced, arrows looked into?
(def %c-uses-arguments?
  (fn (self x)
    (match
      ((Vector vector? x)
        (if (%c-fn-arrow? x) (if (self (%c-fn-params x)) #t (self (%c-fn-body x))) #f))
      ((not (pair? x)) #f)
      ((if (eq? (first x) (lit id)) (if (str? (first (rest x))) (str=? (first (rest x)) "arguments") #f) #f) #t)
      (#t (List any? self x)))))

; Whether X, a function's body or part of one, reads new.target: the
; arrows in it read their enclosing function's
(def %c-uses-new-target?
  (fn (self x)
    (match
      ((Vector vector? x)
        (if (%c-fn-arrow? x) (if (self (%c-fn-params x)) #t (self (%c-fn-body x))) #f))
      ((not (pair? x)) #f)
      ((eq? (first x) (lit new-target)) #t)
      (#t (List any? self x)))))

(def %c-may-jump? (fn (_ s) (%c-holds? s (list (lit return) (lit break) (lit continue)) #f)))

; --- expressions ---------------------------------------------------------------

(def %c-expr ())
(def %c-stmts ())
(def %c-function ())
(def %c-function-named ())

; E compiled, an anonymous function or arrow in it given NAME, a String:
; SetFunctionName where a binding or a literal key takes the function
; (12.14.4, 13.3.2.4, 12.2.6.9)
(def %c-expr-named
  (fn (self c e name)
    (match
      ((eq? (first e) (lit paren)) (self c (first (rest e)) name))
      ((if (eq? (first e) (lit class)) (null? (first (rest e))) #f)
        (%c-class c () (first (rest (rest e))) (first (rest (rest (rest e)))) name))
      ((if (eq? (first e) (lit function)) (null? (%c-fn-name (first (rest e)))) #f)
        (%c-function-named c (first (rest e)) #f name))
      (#t (%c-expr c e)))))

(def %c-lit (fn (_ v) (list (lit lit) v)))
(def %c-undefined (list (lit lit) javascript-undefined))

; A name's value
(def %c-ref
  (fn (_ c name)
    (let ((kind (%c-lookup c name)))
      (match
        ((null? kind) (list javascript-global-get (%c-lit (%c-key name))))
        ((if (eq? kind (lit let)) #t (eq? kind (lit const)))
          (list javascript-tdz-check (%c-sym name) name))
        (#t (%c-sym name))))))

; A name assigned VALUE-FORM, the value the assignment's
(def %c-assign-name
  (fn (_ c name value)
    (let ((kind (%c-lookup c name)))
      (match
        ((null? kind) (list javascript-global-put! (%c-lit (%c-key name)) value (%c-strict? c)))
        ((eq? kind (lit const))
          (list (lit do) value
            (list javascript-tdz-check (%c-sym name) name)
            (list javascript-throw-type "Assignment to constant variable.")))
        ((eq? kind (lit callee))
          (if (%c-strict? c)
            (list (lit do) value (list javascript-throw-type "Assignment to constant variable."))
            value))
        ((eq? kind (lit let))
          (list (lit let) (list (list (lit %js-v) value))
            (list (lit do) (list javascript-tdz-check (%c-sym name) name)
              (list (lit set!) (%c-sym name) (lit %js-v)) (lit %js-v))))
        (#t (list (lit let) (list (list (lit %js-v) value))
              (list (lit do) (list (lit set!) (%c-sym name) (lit %js-v)) (lit %js-v))))))))

; A binding initialized: a declaration's, not an assignment's
(def %c-initialize
  (fn (_ c name value)
    (let ((kind (%c-lookup c name)))
      (if (null? kind)
        (list javascript-global-initialize! (%c-lit (%c-key name)) value)
        (list (lit set!) (%c-sym name) value)))))

; The key form of a property name: a constant for a name, string or number;
; ToPropertyKey of a computed one
(def %c-property-key
  (fn (_ c k)
    (match
      ((eq? (first k) (lit key))
        (let ((s (first (rest k))))
          (%c-lit (javascript-to-property-key (if (str? s) (javascript-string-of-utf8 s) s)))))
      ((eq? (first k) (lit key-number)) (%c-lit (javascript-to-property-key (first (rest k)))))
      (#t (list javascript-to-property-key (%c-expr c (first (rest k))))))))

; The argument list's form: (list ...)
(def %c-args
  (fn (_ c args)
    (if (List any? (fn (_ a) (eq? (first a) (lit spread))) args)
      (pair List-append-all
        (List map (fn (_ a) (if (eq? (first a) (lit spread))
                              (list javascript-iterable-list (%c-expr c (first (rest a))))
                              (list list (%c-expr c a))))
          args))
      (pair list (List map (fn (_ a) (%c-expr c a)) args)))))

(def List-append-all (fn (_ . lists) (List fold (fn (_ acc l) (List append acc l)) () lists)))

; --- patterns (12.14.5, 13.3.3) ------------------------------------------------

; The names a binding target declares
(def %c-pattern-names
  (fn (self t)
    (let ((kind (first t)))
      (match
        ((eq? kind (lit id)) (list (first (rest t))))
        ((eq? kind (lit array-pattern))
          (List fold (fn (_ acc x) (if (eq? (first x) (lit hole)) acc (List append acc (self (first (rest x)))))) () (first (rest t))))
        ((eq? kind (lit object-pattern))
          (List fold (fn (_ acc x) (List append acc (self (first (rest (rest x)))))) () (first (rest t))))
        (#t ())))))

; VALUE-FORM, or DEFAULT's value where it is undefined; a function the
; default makes named for the name it goes to
(def %c-default
  (fn (_ c target default value)
    (if (null? default) value
      (list (lit let) (list (list (lit %js-a) value))
        (list (lit if) (list eq? (lit %js-a) %c-undefined)
          (if (eq? (first target) (lit id))
            (%c-expr-named c default (javascript-string-of-utf8 (first (rest target))))
            (%c-expr c default))
          (lit %js-a))))))

; TARGET given the value of VALUE-FORM: a name initialized when INIT?, a
; name, property or element assigned otherwise; a pattern taken apart, its
; parts given in turn.  An array pattern takes its values from the
; value's iterator (13.3.3.6).
(def %c-bind
  (fn (self c target value init)
    (let ((kind (first target)))
      (match
        ((eq? kind (lit id))
          (if init (%c-initialize c (first (rest target)) value) (%c-assign-name c (first (rest target)) value)))
        ((eq? kind (lit array-pattern))
          (let ((go (fn (loop es i acc)
                      (if (null? es) (List reverse acc)
                        (let ((e (first es)))
                          (match
                            ((eq? (first e) (lit hole)) (loop (rest es) (int+ i 1) acc))
                            ((eq? (first e) (lit rest))
                              (loop (rest es) (int+ i 1)
                                (pair (self c (first (rest e)) (list javascript-array-of (list js-list-drop (lit %js-items) i)) init) acc)))
                            (#t (loop (rest es) (int+ i 1)
                                  (pair (self c (first (rest e))
                                          (%c-default c (first (rest e)) (first (rest (rest e))) (list js-arg (lit %js-items) i))
                                          init)
                                        acc)))))))))
            ; a rest takes every value; without one the iterator gives the pattern's count and is closed
            (list (lit let)
              (list (list (lit %js-items)
                      (if (List any? (fn (_ e) (eq? (first e) (lit rest))) (first (rest target)))
                        (list javascript-iterable-list value)
                        (list javascript-iterable-take value (List length (first (rest target)))))))
              (pair (lit do) (List append (go (first (rest target)) 0 ()) (list ()))))))
        ((eq? kind (lit object-pattern))
          (let ((props (first (rest target))))
            (let ((first-name (if (null? props) ()
                                (let ((k (first (rest (first props)))))
                                  (if (if (eq? (first k) (lit key)) (str? (first (rest k))) #f) (first (rest k)) ())))))
              (list (lit let) (list (list (lit %js-src) (list js-destructure-source value (%c-lit first-name))))
                (pair (lit do)
                  (List append
                    (List map
                      (fn (_ pr)
                        (let ((t (first (rest (rest pr)))))
                          (self c t
                            (%c-default c t (first (rest (rest (rest pr))))
                              (list javascript-get (lit %js-src) (%c-property-key c (first (rest pr)))))
                            init)))
                      props)
                    (list ())))))))
        (#t (%c-assign-form c target value))))))

; What an object pattern takes its properties from (RequireObjectCoercible);
; NAME the pattern's first key when it is a name
(def js-destructure-source
  (fn (_ v name)
    (if (if (eq? v javascript-undefined) #t (eq? v javascript-null))
      (let ((text (if (eq? v javascript-null) "null" "undefined")))
        (javascript-throw-type
          (if (null? name)
            (Str8 append "Cannot destructure '" text "' as it is " text ".")
            (Str8 append "Cannot destructure property '" name "' of '" text "' as it is " text "."))))
      v)))

(def %c-binary-ops
  (list (pair "+" javascript-plus) (pair "-" javascript-minus) (pair "*" javascript-times)
        (pair "/" javascript-divide) (pair "%" javascript-remainder)
        (pair "<<" javascript-shl) (pair ">>" javascript-sar) (pair ">>>" javascript-shr)
        (pair "&" javascript-bit-and) (pair "|" javascript-bit-or) (pair "^" javascript-bit-xor)
        (pair "<" javascript-less?) (pair ">" javascript-greater?)
        (pair "<=" javascript-less-equal?) (pair ">=" javascript-greater-equal?)
        (pair "instanceof" javascript-instanceof) (pair "in" javascript-in)
        (pair "==" javascript-loose-equal?) (pair "===" javascript-strict-equal?)))

(def %c-binary
  (fn (_ c op a b)
    (match
      ((str=? op "!=") (list not (list javascript-loose-equal? (%c-expr c a) (%c-expr c b))))
      ((str=? op "!==") (list not (list javascript-strict-equal? (%c-expr c a) (%c-expr c b))))
      (#t (list (rest (List find (fn (_ p) (str=? (first p) op)) %c-binary-ops)) (%c-expr c a) (%c-expr c b))))))

; TARGET (an id, dot or index) read, combined by COMBINE (a function of the
; old value's form answering the new value's), and written back: the new
; value, or the old when OLD? (a postfix ++)
(def %c-update-target
  (fn (_ c target combine old)
    (let ((kind (first target)))
      (match
        ((eq? kind (lit id))
          (let ((name (first (rest target))))
            (if old
              (list (lit let) (list (list (lit %js-old) (list javascript-to-number (%c-ref c name))))
                (list (lit do) (%c-assign-name c name (combine (lit %js-old))) (lit %js-old)))
              (%c-assign-name c name (combine (%c-ref c name))))))
        (#t
          (let ((obj (%c-expr c (first (rest target))))
                (key (if (eq? kind (lit dot))
                       (%c-lit (%c-key (first (rest (rest target)))))
                       (list javascript-to-property-key (%c-expr c (first (rest (rest target))))))))
            (list (lit let) (list (list (lit %js-o) obj))
              (list (lit let) (list (list (lit %js-k) key))
                (if old
                  (list (lit let) (list (list (lit %js-old) (list javascript-to-number (list javascript-get (lit %js-o) (lit %js-k)))))
                    (list (lit do) (list javascript-put! (lit %js-o) (lit %js-k) (combine (lit %js-old)) (%c-strict? c)) (lit %js-old)))
                  (list javascript-put! (lit %js-o) (lit %js-k) (combine (list javascript-get (lit %js-o) (lit %js-k))) (%c-strict? c)))))))))))

(def %c-assign
  (fn (_ c op target value)
    (if (str=? op "=")
      (match
        ((if (eq? (first target) (lit array-pattern)) #t (eq? (first target) (lit object-pattern)))
          (list (lit let) (list (list (lit %js-rhs) (%c-expr c value)))
            (list (lit do) (%c-bind c target (lit %js-rhs) #f) (lit %js-rhs))))
        ((eq? (first target) (lit id))
          (%c-assign-name c (first (rest target)) (%c-expr-named c value (javascript-string-of-utf8 (first (rest target))))))
        ((eq? (first target) (lit dot))
          (list javascript-put! (%c-expr c (first (rest target))) (%c-lit (%c-key (first (rest (rest target)))))
            (%c-expr c value) (%c-strict? c)))
        (#t (list (lit let) (list (list (lit %js-o) (%c-expr c (first (rest target)))))
              (list (lit let) (list (list (lit %js-k) (list javascript-to-property-key (%c-expr c (first (rest (rest target)))))))
                (list javascript-put! (lit %js-o) (lit %js-k) (%c-expr c value) (%c-strict? c))))))
      (let ((bop (Str8 sub 0 (int- (Str8 length op) 1) op)))
        (%c-update-target c target
          (fn (_ old) (list (rest (List find (fn (_ p) (str=? (first p) bop)) %c-binary-ops)) old (%c-expr c value)))
          #f)))))

; A tagged template (12.3.7) as the call it is: the tag applied to the
; site's template object and the substitutions.  The object is made here,
; once for the site, and every evaluation passes the same one.
(def %c-tagged-call
  (fn (_ e)
    (let ((template (first (rest (rest e)))))
      (list (lit call) (first (rest e))
        (pair (list (lit %tmp)
                    (%c-lit (javascript-template-object (first (rest template)) (first (rest (rest (rest template)))))))
              (first (rest (rest template))))))))

(def %c-call
  (fn (_ c callee args)
    (match
      ((%c-super? callee) (%c-super-call c args))
      ((if (if (eq? (first callee) (lit dot)) #t (eq? (first callee) (lit index))) (%c-super? (first (rest callee))) #f)
        (list javascript-call-named (%c-super-get c callee) (%c-this c) (%c-args c args) (%c-callee-text callee)))
      ((eq? (first callee) (lit dot))
        (list (lit let) (list (list (lit %js-o) (%c-expr c (first (rest callee)))))
          (list javascript-call-named (list javascript-get (lit %js-o) (%c-lit (%c-key (first (rest (rest callee))))))
            (lit %js-o) (%c-args c args) (%c-callee-text callee))))
      ((eq? (first callee) (lit index))
        (list (lit let) (list (list (lit %js-o) (%c-expr c (first (rest callee)))))
          (list javascript-call-named (list javascript-get (lit %js-o) (list javascript-to-property-key (%c-expr c (first (rest (rest callee))))))
            (lit %js-o) (%c-args c args) (%c-callee-text callee))))
      ((eq? (first callee) (lit paren)) (%c-call-plain c (first (rest callee)) args))
      (#t (%c-call-plain c callee args)))))

(def %c-call-plain
  (fn (_ c callee args)
    (if (List includes? (first callee) (list (lit dot) (lit index)))
      (%c-call c callee args)
      (list javascript-call-named (%c-expr c callee) %c-undefined (%c-args c args) (%c-callee-text callee)))))

(def %c-unary
  (fn (_ c op e)
    (match
      ((str=? op "-") (if (if (eq? (first e) (lit num)) (javascript-int? (first (rest e))) #f)
                        (%c-lit (javascript-unary-minus (first (rest e))))
                        (list javascript-unary-minus (%c-expr c e))))
      ((str=? op "+") (list javascript-unary-plus (%c-expr c e)))
      ((str=? op "!") (list not (list javascript-truthy? (%c-expr c e))))
      ((str=? op "~") (list javascript-bit-not (%c-expr c e)))
      ((str=? op "void") (list (lit do) (%c-expr c e) %c-undefined))
      ((str=? op "typeof")
        (if (if (eq? (first e) (lit id)) (null? (%c-lookup c (first (rest e)))) #f)
          (list javascript-typeof (list javascript-global-typeof-value (%c-lit (%c-key (first (rest e))))))
          (list javascript-typeof (%c-expr c e))))
      ((str=? op "delete")
        (match
          ((eq? (first e) (lit dot))
            (list javascript-delete! (%c-expr c (first (rest e))) (%c-lit (%c-key (first (rest (rest e))))) (%c-strict? c)))
          ((eq? (first e) (lit index))
            (list (lit let) (list (list (lit %js-o) (%c-expr c (first (rest e)))))
              (list javascript-delete! (lit %js-o) (list javascript-to-property-key (%c-expr c (first (rest (rest e))))) (%c-strict? c))))
          ((eq? (first e) (lit id))
            (if (null? (%c-lookup c (first (rest e)))) (list javascript-global-delete! (%c-lit (%c-key (first (rest e))))) #f))
          (#t (list (lit do) (%c-expr c e) #t))))
      (#t (%c-fail (Str8 append "unary " op))))))

(def %c-object
  (fn (_ c props)
    (list (lit let) (list (list (lit %js-obj) (list javascript-object-new)))
      (pair (lit do)
        (List append
          (List map
            (fn (_ p)
              (let ((kind (first p)) (key (%c-property-key c (first (rest p)))) (v (first (rest (rest p)))))
                (match
                  ((eq? kind (lit init))
                    (list javascript-init! (lit %js-obj) key
                      (if (eq? (first (first (rest p))) (lit computed)) (%c-expr c v)
                        ; a literal key's String, for the function it takes
                        (%c-expr-named c v (javascript-key->string (first (rest key)))))))
                  ((eq? kind (lit get)) (list javascript-init-accessor! (lit %js-obj) key (%c-expr c v) ()))
                  (#t (list javascript-init-accessor! (lit %js-obj) key () (%c-expr c v))))))
            props)
          (list (lit %js-obj)))))))

(set! %c-expr
  (fn (self c e)
    (let ((kind (first e)))
      (match
        ((eq? kind (lit num)) (%c-lit (first (rest e))))
        ((eq? kind (lit str)) (%c-lit (first (rest e))))
        ((eq? kind (lit id)) (%c-ref c (first (rest e))))
        ((eq? kind (lit this)) (%c-this c))
        ((eq? kind (lit new-target)) (lit %js-nt))
        ((eq? kind (lit super)) (%c-fail "'super' keyword unexpected here"))
        ((eq? kind (lit cover-default)) (%c-fail "Invalid shorthand property initializer"))
        ((eq? kind (lit class))
          (%c-class c (first (rest e)) (first (rest (rest e))) (first (rest (rest (rest e)))) ()))
        ((if (if (eq? kind (lit dot)) #t (eq? kind (lit index))) (%c-super? (first (rest e))) #f) (%c-super-get c e))
        ((eq? kind (lit null)) (%c-lit javascript-null))
        ((eq? kind (lit true)) #t)
        ((eq? kind (lit false)) #f)
        ((eq? kind (lit paren)) (self c (first (rest e))))
        ((eq? kind (lit template))
          (list javascript-template (%c-lit (first (rest e)))
            (pair list (List map (fn (_ x) (self c x)) (first (rest (rest e)))))))
        ((eq? kind (lit array))
          (list javascript-array-of
            (%c-args c (List map (fn (_ x) (if (eq? (first x) (lit hole)) (list (lit hole-value)) x)) (first (rest e))))))
        ((eq? kind (lit hole-value)) (%c-lit javascript-hole))
        ((eq? kind (lit object)) (%c-object c (first (rest e))))
        ((eq? kind (lit function)) (%c-function c (first (rest e)) #f))
        ((eq? kind (lit unary)) (%c-unary c (first (rest e)) (first (rest (rest e)))))
        ((eq? kind (lit update))
          (let ((op (first (rest e))) (prefix (first (rest (rest e)))) (target (first (rest (rest (rest e))))))
            (%c-update-target c target
              (fn (_ old) (list (if (str=? op "++") javascript-add javascript-sub)
                                (if prefix (list javascript-to-number old) old) 1))
              (not prefix))))
        ((eq? kind (lit binary)) (%c-binary c (first (rest e)) (first (rest (rest e))) (first (rest (rest (rest e))))))
        ((eq? kind (lit logical))
          (list (lit let) (list (list (lit %js-l) (self c (first (rest (rest e))))))
            (if (str=? (first (rest e)) "&&")
              (list (lit if) (list javascript-truthy? (lit %js-l)) (self c (first (rest (rest (rest e))))) (lit %js-l))
              (list (lit if) (list javascript-truthy? (lit %js-l)) (lit %js-l) (self c (first (rest (rest (rest e)))))))))
        ((eq? kind (lit cond))
          (list (lit if) (list javascript-truthy? (self c (first (rest e))))
            (self c (first (rest (rest e)))) (self c (first (rest (rest (rest e)))))))
        ((eq? kind (lit assign)) (%c-assign c (first (rest e)) (first (rest (rest e))) (first (rest (rest (rest e))))))
        ((eq? kind (lit seq)) (list (lit do) (self c (first (rest e))) (self c (first (rest (rest e))))))
        ((eq? kind (lit call)) (%c-call c (first (rest e)) (first (rest (rest e)))))
        ((eq? kind (lit new))
          (list (lit let) (list (list (lit %js-f) (self c (first (rest e)))))
            (list js-construct (lit %js-f) (%c-args c (first (rest (rest e)))) (%c-callee-text (first (rest e))))))
        ((eq? kind (lit dot))
          (list javascript-get (self c (first (rest e))) (%c-lit (%c-key (first (rest (rest e)))))))
        ((eq? kind (lit index))
          (list (lit let) (list (list (lit %js-o) (self c (first (rest e)))))
            (list javascript-get (lit %js-o) (list javascript-to-property-key (self c (first (rest (rest e))))))))
        ; a value a generator's body holds in a temporary across a yield
        ((eq? kind (lit %tmp)) (first (rest e)))
        ((eq? kind (lit yield)) (%c-fail "yield is not implemented here yet"))
        ((eq? kind (lit regex)) (%c-regex (first (rest e)) (first (rest (rest e)))))
        ((eq? kind (lit tagged)) (self c (%c-tagged-call e)))
        ((eq? kind (lit spread)) (%c-fail "spread is not implemented here yet"))
        (#t (%c-fail (Str8 append "cannot compile " (Str8 str kind))))))))

; A regular expression literal (12.2.8): its pattern compiled here, an
; early SyntaxError when it is none, and a new RegExp each time it is
; evaluated
(def %c-regex
  (fn (_ source flags)
    (unless (javascript-regexp-flags? flags) (%c-fail "Invalid regular expression flags"))
    (list javascript-regexp-literal (%c-lit (javascript-regexp-compile source flags)) (%c-lit source) (%c-lit flags))))

; The source text V8 quotes for a callee in a TypeError: a name or a
; property chain of names, (intermediate value) for anything else
; A callee as V8 prints it in "X is not a function": names, members,
; literals and a call's "(...)" as written, anything else an intermediate
; value.  A generator's temporary carries the text of what it holds.
(def %c-callee-text
  (fn (self e)
    (let ((kind (first e)))
      (match
        ((eq? kind (lit id)) (first (rest e)))
        ((eq? kind (lit this)) "this")
        ((eq? kind (lit null)) "null")
        ((eq? kind (lit paren)) (self (first (rest e))))
        ((eq? kind (lit num)) (javascript-string->utf8 (javascript-number->string (first (rest e)))))
        ((eq? kind (lit str)) (Str8 append "\"" (javascript-string->utf8 (first (rest e))) "\""))
        ((eq? kind (lit call)) (Str8 append (self (first (rest e))) "(...)"))
        ((eq? kind (lit dot)) (Str8 append (self (first (rest e))) "." (first (rest (rest e)))))
        ((eq? kind (lit index))
          (let ((key (first (rest (rest e)))))
            (if (eq? (first key) (lit str))
              (Str8 append (self (first (rest e))) "." (javascript-string->utf8 (first (rest key))))
              (Str8 append (self (first (rest e))) "[" (self key) "]"))))
        ((if (eq? kind (lit %tmp)) (not (null? (rest (rest e)))) #f) (first (rest (rest e))))
        (#t "(intermediate value)")))))

; new F(ARGS) (12.3.3.1): F, quoted as TEXT, must be a constructor
(def js-construct
  (fn (_ f args text)
    (if (javascript-constructor? f) (javascript-construct f args f)
      (javascript-throw-type (Str8 append text " is not a constructor")))))

; --- functions -------------------------------------------------------------------

; The number of parameters before the first default or rest (14.1.6)
(def %c-expected-args
  (fn (_ params)
    (let ((go (fn (self ps n)
                (if (if (null? ps) #t (if (eq? (first (first ps)) (lit rest)) #t (not (null? (first (rest (rest (first ps))))))))
                  n (self (rest ps) (int+ n 1))))))
      (go params 0))))

; Every name the parameters PARAMS bind
(def %c-param-names
  (fn (_ params) (List fold (fn (_ acc p) (List append acc (%c-pattern-names (first (rest p))))) () params)))

; The forms binding the parameters from %js-args, in order (9.2.12)
(def %c-param-forms
  (fn (_ c params)
    (let ((go (fn (self ps i acc)
                (if (null? ps) acc
                  (let ((p (first ps)) (target (first (rest (first ps)))))
                    (let ((bind (fn (_ value)
                                  ; a name is the argument; a pattern's names are made, then given
                                  (if (eq? (first target) (lit id))
                                    (list (list (lit def) (%c-sym (first (rest target))) value))
                                    (List append
                                      (List map (fn (_ n) (list (lit def) (%c-sym n) %c-undefined)) (%c-pattern-names target))
                                      (list (%c-bind c target value #t)))))))
                      (if (eq? (first p) (lit rest))
                        (List append acc (bind (list javascript-array-of (list js-list-drop (lit %js-args) i))))
                        (self (rest ps) (int+ i 1)
                          (List append acc
                            (bind (%c-default c target (first (rest (rest p))) (list js-arg (lit %js-args) i))))))))))))
      (go params 0 ()))))

(def js-arg
  (fn (_ args i)
    (let ((go (fn (self as k) (if (null? as) javascript-undefined (if (int= k 0) (first as) (self (rest as) (int- k 1)))))))
      (go args i))))

(def js-list-drop
  (fn (_ args i) (if (if (null? args) #t (int= i 0)) args (js-list-drop (rest args) (int- i 1)))))

; A function body's answer from its completion
(def js-return-value
  (fn (_ c) (if (if (pair? c) (eq? (first c) (lit return)) #f) (rest c) javascript-undefined)))

; The declarations of a block or body at its top: (FRAME . FORMS), FORMS
; making each let and const's hole and each function declaration's function
(def %c-block-declarations
  (fn (_ c stmts)
    (let ((lexical (%c-lexical-names stmts)) (fns (%c-function-decls stmts)))
      (let ((frame (List append lexical (List map (fn (_ s) (pair (%c-fn-name (first (rest s))) (lit function))) fns))))
        (pair frame frame)))))

(set! %c-function (fn (_ c f declared) (%c-function-named c f declared ())))

(set! %c-function-named (fn (_ c f declared given) (%c-function-form c f declared given ())))

; The function F's form; GIVEN, a String or nil, its name when it has none
; of its own.  MODE is nil for a function, and then the form makes the
; function object; for a class's it is (KIND HOME), KIND method, base or
; derived and HOME the symbol of its home object, and the form is the x
; function alone, a constructor's taking the new target after the arguments.
(def %c-function-form
  (fn (_ c f declared given mode)
    (let ((name (%c-fn-name f)) (params (%c-fn-params f)) (body (%c-fn-body f)) (arrow (%c-fn-arrow? f)))
      (let ((strict (%c-fn-strict? f)))
        (let ((param-frame (List map (fn (_ n) (pair n (lit param))) (%c-param-names params)))
              (uses-args (if arrow #f (if (%c-uses-arguments? params) #t (%c-uses-arguments? body))))
              (uses-nt (if arrow #f (if (%c-uses-new-target? params) #t (%c-uses-new-target? body))))
              (vars (List uniq (List reject (fn (_ n) (List any? (fn (_ p) (str=? p n)) (%c-param-names params))) (%c-var-names body))))
              (lexical (%c-lexical-names body))
              (fns (%c-function-decls body)))
          (let ((frame (List append param-frame
                         (List append (if uses-args (list (pair "arguments" (lit var))) ())
                           (List append (List map (fn (_ n) (pair n (lit var))) vars)
                             (List append lexical (List map (fn (_ s) (pair (%c-fn-name (first (rest s))) (lit var))) fns))))))
                (callee-frame (if (if (null? name) #t (if declared #t arrow)) () (list (pair name (lit callee))))))
            (let ((inner (Vector of (pair frame (if (null? callee-frame) (%c-scopes c) (pair callee-frame (%c-scopes c)))) strict #f
                           ; an arrow's super and this are the enclosing function's
                           (if arrow (%c-home c) (if (null? mode) () (first (rest mode))))
                           (if arrow (%c-derived? c) (if (null? mode) #f (eq? (first mode) (lit derived))))))
                  (constructs (if (null? mode) #f (not (eq? (first mode) (lit method)))))
                  ; a plain function reading new.target takes it after its arguments
                  (takes-nt (if uses-nt (if (null? mode) (not (%c-fn-generator? f)) #f) #f)))
              (let ((call
                      (list (lit fn)
                        (List append (list (lit _) (if arrow (lit %js-arrow-this) (lit %js-this)) (lit %js-args))
                          (if (if constructs #t takes-nt) (list (lit %js-nt)) ()))
                        (pair (lit do)
                          (List append
                            ; a method or a generator reads new.target as undefined
                            (if (if uses-nt (not (if constructs #t takes-nt)) #f)
                              (list (list (lit def) (lit %js-nt) %c-undefined))
                              ())
                          (List append
                            (if (if arrow #f (not strict))
                              ; a sloppy function's this is the global object for undefined or null (9.2.1.2)
                              (list (list (lit set!) (lit %js-this) (list js-sloppy-this (lit %js-this))))
                              ())
                            ; arguments is made before the parameters, whose defaults may read it (9.2.12)
                            (List append (if uses-args (list (list (lit def) (%c-sym "arguments") (list javascript-arguments-of (lit %js-args)))) ())
                              (List append (%c-param-forms inner params)
                                (List append (List map (fn (_ n) (list (lit def) (%c-sym n) %c-undefined)) vars)
                                  (List append (List map (fn (_ l) (list (lit def) (%c-sym (first l)) (%c-lit javascript-tdz))) lexical)
                                    (List append (List map (fn (_ s) (list (lit def) (%c-sym (%c-fn-name (first (rest s)))) (%c-function inner (first (rest s)) #t))) fns)
                                      (list (match
                                              ; a generator's call answers its body's start
                                              ((%c-fn-generator? f) (list (lit fn) (list (lit _)) (%g-stmts inner body () %g-done-k)))
                                              ((if (null? mode) #f (eq? (first mode) (lit derived)))
                                                (list (lit let) (list (list (lit %js-c) (%c-stmts inner body ())))
                                                  (list js-derived-result (lit %js-c) (lit %js-this))))
                                              (#t (list js-return-value (%c-stmts inner body ()))))))))))))))))
                (let ((make (if takes-nt
                              (list javascript-make-function-nt
                                (%c-lit (if (null? name) (if (null? given) "" given) (javascript-string-of-utf8 name)))
                                (%c-expected-args params) call)
                              (%c-make-function f
                              (%c-lit (if (null? name) (if (null? given) "" given) (javascript-string-of-utf8 name)))
                              (%c-lit (if arrow (lit arrow) (lit normal))) call))))
                  (match
                    ((not (null? mode)) call)
                    ((null? callee-frame) make)
                    (#t
                    (list (lit let) (list (list (%c-sym name) ()))
                      (list (lit do) (list (lit set!) (%c-sym name) make) (%c-sym name))))))))))))))

; The form making F's function object of CALL, its form: a generator's has
; no kind
(def %c-make-function
  (fn (_ f name kind call)
    (if (%c-fn-generator? f)
      (list javascript-make-generator-function name (%c-expected-args (%c-fn-params f)) call)
      (list javascript-make-function name (%c-expected-args (%c-fn-params f)) kind call))))

(def js-sloppy-this
  (fn (_ this)
    (if (if (eq? this javascript-undefined) #t (eq? this javascript-null)) javascript-global-object
      (javascript-to-object this))))

; --- classes (14.5) ----------------------------------------------------------------
;
; A class's form binds %js-class, its constructor, and %js-proto, its
; prototype object, around the functions of its body: a method's home
; object (9.2.10) is the one of the two it is defined on, and super in it
; starts from that object's prototype.

(def %c-this
  (fn (_ c) (if (%c-derived? c) (list js-this-check (lit %js-this)) (lit %js-this))))

(def js-this-check
  (fn (_ this)
    (if (eq? this javascript-tdz)
      (javascript-throw-reference "Must call super constructor in derived class before accessing 'this' or returning from derived constructor")
      this)))

; A derived constructor's answer (9.2.2): the object its body returns, or
; the one its super call made
(def js-derived-result
  (fn (_ completion this)
    (let ((r (js-return-value completion)))
      (if (javascript-object? r) r (js-this-check this)))))

(def js-super-once
  (fn (_ this)
    (unless (eq? this javascript-tdz)
      (javascript-throw-reference "Super constructor may only be called once"))))

; super[KEY] (12.3.5): [[Get]] from the home object's prototype, THIS the receiver
(def js-super-get
  (fn (_ home key this)
    (let ((p (javascript-proto home)))
      (if (eq? p javascript-null) javascript-undefined (javascript-object-get p key this)))))

(def %c-super-home
  (fn (_ c)
    (if (null? (%c-home c)) (%c-fail "'super' keyword unexpected here") (%c-home c))))

; super.NAME or super[E] of the node E
(def %c-super-get
  (fn (_ c e)
    (list js-super-get (%c-super-home c)
      (if (eq? (first e) (lit dot))
        (%c-lit (%c-key (first (rest (rest e)))))
        (list javascript-to-property-key (%c-expr c (first (rest (rest e))))))
      (%c-this c))))

(def %c-super? (fn (_ e) (if (pair? e) (eq? (first e) (lit super)) #f)))

; super(ARGS) in a derived constructor (12.3.5.1): the parent constructs
; the object, the new target passed on, and it becomes this
(def %c-super-call
  (fn (_ c args)
    (if (%c-derived? c)
      (list (lit let) (list (list (lit %js-super-args) (%c-args c args)))
        (list (lit do)
          (list js-super-once (lit %js-this))
          (list (lit set!) (lit %js-this)
            (list javascript-construct (list javascript-proto (lit %js-class)) (lit %js-super-args) (lit %js-nt)))
          (lit %js-this)))
      (%c-fail "'super' keyword unexpected here"))))

; A method's name from its key (14.3.9, SetFunctionName): a Symbol's is its
; description in brackets
(def js-method-name
  (fn (_ key)
    (if (javascript-symbol? key)
      (let ((d (javascript-symbol-description key)))
        (if (eq? d javascript-undefined) ""
          (javascript-string-concat "[" (javascript-string-concat d "]"))))
      (javascript-key->string key))))

; The constructor a class has when its body gives none (14.5.14)
(def %c-default-constructor
  (fn (_ derived)
    (if derived
      (Vector of () (list (list (lit rest) (list (lit id) "args")))
        (list (list (lit expr) (list (lit call) (list (lit super)) (list (list (lit spread) (list (lit id) "args"))))))
        #f #t #f)
      (Vector of () () () #f #t #f))))

; The class's form: NAME nil for none, GIVEN then its name, a String or nil
(def %c-class
  (fn (_ c name heritage members given)
    (let ((derived (not (null? heritage)))
          (inner (Vector of (if (null? name) (%c-scopes c) (pair (list (pair name (lit const))) (%c-scopes c)))
                   #t (%c-top? c) (%c-home c) (%c-derived? c))))
      (let ((ctor (let ((m (List find (fn (_ m) (eq? (first m) (lit constructor))) members)))
                    (if (null? m) (%c-default-constructor derived) (first (rest (rest (rest m)))))))
            (define
              (fn (_ m)
                (let ((kind (first m))
                      (home (if (first (rest m)) (lit %js-class) (lit %js-proto)))
                      (key (lit %js-k))
                      (f (first (rest (rest (rest m))))))
                  (let ((made (%c-make-function f (list js-method-name (lit %js-k)) (%c-lit (lit method))
                                (%c-function-form inner f #f () (list (lit method) home)))))
                    ; the key is read once, and names the function (14.3.9)
                    (list (lit let) (list (list (lit %js-k) (%c-property-key inner (first (rest (rest m))))))
                     (match
                      ((eq? kind (lit method)) (list javascript-define! home key made javascript-flags-method))
                      ((eq? kind (lit get)) (list javascript-class-accessor! home key made ()))
                      (#t (list javascript-class-accessor! home key () made)))))))))
        (list (lit let)
          (List append
            (list (list (lit %js-class) ()) (list (lit %js-proto) ()))
            (if (null? name) () (list (list (%c-sym name) (%c-lit javascript-tdz)))))
          (pair (lit do)
            (List append
              (list
                (list (lit set!) (lit %js-class)
                  (list javascript-make-class
                    (%c-lit (if (null? name) (if (null? given) "" given) (javascript-string-of-utf8 name)))
                    (%c-expected-args (%c-fn-params ctor))
                    (if derived (%c-expr inner heritage) ())
                    derived
                    (%c-function-form inner ctor #f () (list (if derived (lit derived) (lit base)) (lit %js-class)))))
                (list (lit set!) (lit %js-proto) (list javascript-get (lit %js-class) (%c-lit (%c-key "prototype")))))
              (List append
                (List map define (List reject (fn (_ m) (eq? (first m) (lit constructor))) members))
                (List append
                  (if (null? name) () (list (list (lit set!) (%c-sym name) (lit %js-class))))
                  (list (lit %js-class)))))))))))

; --- statements ------------------------------------------------------------------

(def %c-stmt ())

; A loop's completion C handled: a break for it ends it with nil, a continue
; for it goes on with NEXT, anything else leaves the loop as it is
(def js-label-in? (fn (_ l labels) (List any? (fn (_ x) (str=? x l)) labels)))

(def js-break-for?
  (fn (_ c labels)
    (if (eq? (first c) (lit break)) (if (null? (rest c)) #t (js-label-in? (rest c) labels)) #f)))
(def js-continue-for?
  (fn (_ c labels)
    (if (eq? (first c) (lit continue)) (if (null? (rest c)) #t (js-label-in? (rest c) labels)) #f)))

; x collects only where code asks: each pass of a loop ticks x/sys/collect,
; which collects once the heap has doubled since its last collect
(def %c-loop-step
  (fn (_ body labels next)
    (list (lit do) (list collect-tick!)
      (list (lit let) (list (list (lit %js-c) body))
        (list (lit match)
          (list (list null? (lit %js-c)) next)
          (list (list js-continue-for? (lit %js-c) (%c-lit labels)) next)
          (list (list js-break-for? (lit %js-c) (%c-lit labels)) ())
          (list #t (lit %js-c)))))))

; A form (fn PARAMS BODY...) that ticks x/sys/collect each time it is called
(def %c-ticking
  (fn (_ f) (pair (first f) (pair (first (rest f)) (pair (list collect-tick!) (rest (rest f)))))))

; A list of statements: a statement that may jump stops the rest when it does
(set! %c-stmts
  (fn (self c stmts labels)
    (if (null? stmts) ()
      (let ((s (first stmts)))
        (if (null? (rest stmts)) (%c-stmt c s labels)
          (if (%c-may-jump? s)
            (list (lit let) (list (list (lit %js-c) (%c-stmt c s labels)))
              (list (lit if) (list null? (lit %js-c)) (self c (rest stmts) labels) (lit %js-c)))
            (list (lit do) (%c-stmt c s labels) (self c (rest stmts) labels))))))))

; A block: its own frame when it declares let, const or functions
(def %c-block
  (fn (_ c stmts)
    (let ((lexical (%c-lexical-names stmts)) (fns (%c-function-decls stmts)))
      (if (if (null? lexical) (null? fns) #f)
        (%c-stmts c stmts ())
        (let ((inner (%c-with-frame c (List append lexical (List map (fn (_ s) (pair (%c-fn-name (first (rest s))) (lit let))) fns)))))
          (list (lit let) ()
            (pair (lit do)
              (List append (List map (fn (_ l) (list (lit def) (%c-sym (first l)) (%c-lit javascript-tdz))) lexical)
                (List append (List map (fn (_ s) (list (lit def) (%c-sym (%c-fn-name (first (rest s)))) (%c-function inner (first (rest s)) #t))) fns)
                  (list (%c-stmts inner stmts ())))))))))))

; A declaration list running: var and let without an initializer, and each
; with one
(def %c-declarations
  (fn (_ c kind decls)
    (pair (lit do)
      (List append
        (List map
          (fn (_ d)
            (let ((name (if (eq? (first (first d)) (lit id)) (first (rest (first d))) ())) (init (first (rest d))))
              (match
                ((null? name) (%c-bind c (first d) (%c-expr c init) (not (str=? kind "var"))))
                ((not (null? init))
                  (let ((value (%c-expr-named c init (javascript-string-of-utf8 name))))
                    (if (str=? kind "var") (%c-assign-name c name value) (%c-initialize c name value))))
                ((str=? kind "var") ())
                (#t (%c-initialize c name %c-undefined)))))
          decls)
        (list ())))))

(def %c-for
  (fn (_ c init test step body labels)
    (let ((lexical (if (if (pair? init) (eq? (first init) (lit var)) #f)
                     (if (str=? (first (rest init)) "var") () (%c-lexical-names (list init)))
                     ())))
      (let ((inner (if (null? lexical) c (%c-with-frame c lexical))))
        (let ((init-form (match ((null? init) ())
                                ((eq? (first init) (lit var)) (%c-declarations inner (first (rest init)) (first (rest (rest init)))))
                                (#t (%c-expr inner (first (rest init))))))
              (test-form (if (null? test) #t (list javascript-truthy? (%c-expr inner test))))
              (step-form (if (null? step) () (%c-expr inner step)))
              (names (List map (fn (_ l) (%c-sym (first l))) lexical)))
          ; a let loop's bindings are copied for each iteration (13.7.4.9): an
          ; iteration is a call of the loop with them, and the step runs in it
          (let ((loop (list (lit fn) (pair (lit %js-loop) (pair (lit %js-first) names))
                        (list (lit do)
                          (list (lit if) (lit %js-first) () step-form)
                          (list (lit if) test-form
                            (%c-loop-step (%c-stmt inner body ()) labels (pair (lit %js-loop) (pair #f names)))
                            ())))))
            (list (lit let) ()
              (pair (lit do)
                (List append (List map (fn (_ n) (list (lit def) n (%c-lit javascript-tdz))) names)
                  (list init-form (pair loop (pair #t names))))))))))))

; A target (an id, dot or index) assigned the value of VALUE-FORM
(def %c-assign-form
  (fn (_ c target value)
    (match
      ((eq? (first target) (lit id)) (%c-assign-name c (first (rest target)) value))
      ((eq? (first target) (lit dot))
        (list javascript-put! (%c-expr c (first (rest target))) (%c-lit (%c-key (first (rest (rest target)))))
          value (%c-strict? c)))
      (#t (list (lit let) (list (list (lit %js-o) (%c-expr c (first (rest target)))))
            (list (lit let) (list (list (lit %js-k) (list javascript-to-property-key (%c-expr c (first (rest (rest target)))))))
              (list javascript-put! (lit %js-o) (lit %js-k) value (%c-strict? c))))))))

; for (TARGET in OBJ) BODY (13.7.5): each key a String, given to the target,
; a let or const target bound afresh for each
(def %c-for-in
  (fn (_ c kind target obj body labels)
    (let ((lexical (if (if (str? kind) (not (str=? kind "var")) #f)
                     (list (pair (first (rest target)) (if (str=? kind "const") (lit const) (lit let))))
                     ())))
      (let ((inner (if (null? lexical) c (%c-with-frame c lexical)))
            (next (list (lit %js-loop) (list rest (lit %js-ks)))))
        (let ((visit
                (if (null? lexical)
                  (list (lit do) (%c-assign-form c target (list javascript-key->string (lit %js-key)))
                    (%c-loop-step (%c-stmt c body ()) labels next))
                  (list (list (lit fn) (list (lit _) (%c-sym (first (first lexical))))
                          (%c-loop-step (%c-stmt inner body ()) labels next))
                    (list javascript-key->string (lit %js-key))))))
          (list (lit let) (list (list (lit %js-obj) (%c-expr c obj)))
            (list (list (lit fn) (list (lit %js-loop) (lit %js-ks))
                    (list (lit if) (list null? (lit %js-ks)) ()
                      (list (lit let) (list (list (lit %js-key) (list first (lit %js-ks))))
                        (list (lit if) (list javascript-for-in-live? (lit %js-obj) (lit %js-key)) visit next))))
              (list javascript-for-in-keys (lit %js-obj)))))))))

; for (TARGET of ITERABLE) BODY (13.7.5.13): each value the iterator gives
; goes to the target, a let or const target bound afresh for each.  A
; break, a return or a throw out of the body closes the iterator.
(def %c-for-of
  (fn (_ c kind target iterable body labels)
    (let ((lexical (if (if (str? kind) (not (str=? kind "var")) #f)
                     (List map (fn (_ n) (pair n (if (str=? kind "const") (lit const) (lit let)))) (%c-pattern-names target))
                     ())))
      (let ((inner (if (null? lexical) c (%c-with-frame c lexical))))
        (let ((step
                (list (lit let)
                  (list (list (lit %js-c)
                          (list (lit guard)
                            (list (lit %js-e) (list js-close-and-raise (lit %js-it) (lit %js-e)))
                            (pair (lit do)
                              (List append
                                (List map (fn (_ l) (list (lit def) (%c-sym (first l)) (%c-lit javascript-tdz))) lexical)
                                (list (%c-bind inner target (lit %js-item) (not (null? lexical)))
                                      (%c-stmt inner body ())))))))
                  (list (lit match)
                    (list (list null? (lit %js-c)) (list (lit %js-loop)))
                    (list (list js-continue-for? (lit %js-c) (%c-lit labels)) (list (lit %js-loop)))
                    (list (list js-break-for? (lit %js-c) (%c-lit labels))
                      (list (lit do) (list javascript-iterator-close (lit %js-it)) ()))
                    (list #t (list (lit do) (list javascript-iterator-close (lit %js-it)) (lit %js-c)))))))
          (list (lit let) (list (list (lit %js-it) (list javascript-get-iterator (%c-expr c iterable))))
            (list (%c-ticking
                    (list (lit fn) (list (lit %js-loop))
                      (list (lit let) (list (list (lit %js-next) (list javascript-iterator-step (lit %js-it))))
                        (list (lit if) (list null? (lit %js-next)) ()
                          ; a call an iteration, so a let target's binding is its own
                          (list (list (lit fn) (list (lit _) (lit %js-item)) step)
                            (list first (lit %js-next))))))))))))))

; The iterator closed for an error leaving a for-of body, the error then
; raised again; what closing raises is dropped for it (7.4.6)
(def js-close-and-raise
  (fn (_ record e)
    (guard (_ ()) (javascript-iterator-close record))
    (error e)))

(set! %c-stmt
  (fn (self c s labels)
    (let ((kind (first s)))
      (match
        ((eq? kind (lit expr))
          (if (%c-top? c)
            (list (lit do) (list (lit set!) (lit %js-completion) (%c-expr c (first (rest s)))) ())
            (list (lit do) (%c-expr c (first (rest s))) ())))
        ((eq? kind (lit var)) (%c-declarations c (first (rest s)) (first (rest (rest s)))))
        ((eq? kind (lit fundecl)) ())
        ((eq? kind (lit classdecl))
          (list (lit do)
            (%c-initialize c (first (rest s))
              (%c-class c (first (rest s)) (first (rest (rest s))) (first (rest (rest (rest s)))) ()))
            ()))
        ((eq? kind (lit empty)) ())
        ((eq? kind (lit debugger)) ())
        ((eq? kind (lit block)) (%c-block c (first (rest s))))
        ((eq? kind (lit if))
          (list (lit if) (list javascript-truthy? (%c-expr c (first (rest s))))
            (self c (first (rest (rest s))) ())
            (let ((e (first (rest (rest (rest s)))))) (if (null? e) () (self c e ())))))
        ((eq? kind (lit while))
          (list (list (lit fn) (list (lit %js-loop))
                  (list (lit if) (list javascript-truthy? (%c-expr c (first (rest s))))
                    (%c-loop-step (self c (first (rest (rest s))) ()) labels (list (lit %js-loop)))
                    ()))))
        ((eq? kind (lit do))
          (let ((again (list (lit if) (list javascript-truthy? (%c-expr c (first (rest (rest s))))) (list (lit %js-loop)) ())))
            (list (list (lit fn) (list (lit %js-loop))
                    (%c-loop-step (self c (first (rest s)) ()) labels again)))))
        ((eq? kind (lit for))
          (%c-for c (first (rest s)) (first (rest (rest s))) (first (rest (rest (rest s)))) (first (rest (rest (rest (rest s))))) labels))
        ((if (eq? kind (lit for-in)) (not (List includes? (first (first (rest (rest s)))) (list (lit id) (lit dot) (lit index)))) #f)
          (%c-fail "a pattern in a for-in head is not implemented yet"))
        ((eq? kind (lit for-in))
          (%c-for-in c (first (rest s)) (first (rest (rest s))) (first (rest (rest (rest s)))) (first (rest (rest (rest (rest s))))) labels))
        ((eq? kind (lit for-of))
          (%c-for-of c (first (rest s)) (first (rest (rest s))) (first (rest (rest (rest s)))) (first (rest (rest (rest (rest s))))) labels))
        ((eq? kind (lit return))
          (list pair (%c-lit (lit return)) (let ((e (first (rest s)))) (if (null? e) %c-undefined (%c-expr c e)))))
        ((eq? kind (lit break)) (%c-lit (pair (lit break) (first (rest s)))))
        ((eq? kind (lit continue)) (%c-lit (pair (lit continue) (first (rest s)))))
        ((eq? kind (lit throw)) (list javascript-throw (%c-expr c (first (rest s)))))
        ((eq? kind (lit try)) (%c-try c (first (rest s)) (first (rest (rest s))) (first (rest (rest (rest s)))) (first (rest (rest (rest (rest s)))))))
        ((eq? kind (lit switch)) (%c-switch c (first (rest s)) (first (rest (rest s)))))
        ((eq? kind (lit labeled))
          (let ((label (first (rest s))) (inner (first (rest (rest s)))))
            (list (lit let) (list (list (lit %js-c) (self c inner (pair label labels))))
              (list (lit if) (list js-break-label? (lit %js-c) label) () (lit %js-c)))))
        (#t (%c-fail (Str8 append "cannot compile statement " (Str8 str kind))))))))

(def js-break-label?
  (fn (_ c label)
    (if (pair? c) (if (eq? (first c) (lit break)) (if (str? (rest c)) (str=? (rest c) label) #f) #f) #f)))

; A catch clause's function of the value caught: its parameter a name, or
; a pattern whose names are made, then given
(def %c-catch-function
  (fn (_ c caught handler)
    (let ((names (%c-pattern-names caught)))
      (let ((inner (%c-with-frame c (List map (fn (_ n) (pair n (lit catch))) names))))
        (if (eq? (first caught) (lit id))
          (list (lit fn) (list (lit _) (%c-sym (first (rest caught)))) (%c-block inner handler))
          (list (lit fn) (list (lit _) (lit %js-caught))
            (pair (lit do)
              (List append (List map (fn (_ n) (list (lit def) (%c-sym n) %c-undefined)) names)
                (list (%c-bind inner caught (lit %js-caught) #t) (%c-block inner handler))))))))))

(def %c-try
  (fn (_ c block caught handler finalizer)
    (let ((protected
            (if (null? handler) (%c-block c block)
              (list (lit guard)
                (list (lit %js-e)
                  (list (%c-catch-function c caught handler)
                    (list javascript-error-value (lit %js-e))))
                (%c-block c block)))))
      (if (null? finalizer) protected
        (list (lit let) (list (list (lit %js-r) (list (lit guard) (list (lit %js-e) (list pair (%c-lit (lit %js-raise)) (lit %js-e))) protected)))
          (list (lit let) (list (list (lit %js-f) (%c-block c finalizer)))
            (list (lit match)
              (list (list not (list null? (lit %js-f))) (lit %js-f))
              (list (list js-raised? (lit %js-r)) (list error (list rest (lit %js-r))))
              (list #t (lit %js-r)))))))))

(def js-raised? (fn (_ r) (if (pair? r) (eq? (first r) (lit %js-raise)) #f)))

; switch (13.12): the clause to start from, then every clause from it on
(def %c-switch
  (fn (_ c d cases)
    (let ((stmts (List fold (fn (_ acc k) (List append acc (first (rest k)))) () cases)))
      (let ((lexical (%c-lexical-names stmts)))
        (let ((inner (if (null? lexical) c (%c-with-frame c lexical))))
          (let ((n (List length cases))
                (default-at (List index-of (lit default) (List map first cases))))
            (let ((start
                    (pair (lit match)
                      (List append
                        (List filter pair?
                          (List map
                            (fn (_ i)
                              (let ((k (List ref i cases)))
                                (if (eq? (first k) (lit default)) ()
                                  (list (list javascript-strict-equal? (lit %js-d) (%c-expr inner (first k))) i))))
                            (List range 0 n)))
                        (list (list #t (if (null? default-at) n default-at))))))
                  (chain (fn (self i)
                           (if (int= i n) ()
                             (let ((body (%c-stmts inner (first (rest (List ref i cases))) ())))
                               (list (lit let) (list (list (lit %js-c) (list (lit if) (list int< (lit %js-start) (int+ i 1)) body ())))
                                 (list (lit if) (list null? (lit %js-c)) (self (int+ i 1)) (lit %js-c))))))))
              (list (lit let) (list (list (lit %js-d) (%c-expr c d)))
                (list (lit let) ()
                  (pair (lit do)
                    (List append (List map (fn (_ l) (list (lit def) (%c-sym (first l)) (%c-lit javascript-tdz))) lexical)
                      (list (list (lit let) (list (list (lit %js-start) start))
                              (list (lit let) (list (list (lit %js-c) (chain 0)))
                                (list (lit if) (list js-plain-break? (lit %js-c)) () (lit %js-c))))))))))))))))

(def js-plain-break? (fn (_ c) (if (pair? c) (if (eq? (first c) (lit break)) (null? (rest c)) #f) #f)))

; --- generators (14.4) ---------------------------------------------------------------
;
; A generator's body compiles to continuation-passing forms.  A statement's
; form is given K, the form of a function of its completion; an
; expression's KV, of a function of its value.  A yield answers its value
; with the function going on from it, so suspending is a return to the
; driver (javascript/generator) and resuming a call.  A statement or
; expression holding no yield compiles as it does anywhere else, its result
; handed to its continuation.  A continuation is bound to a name before any
; scope opens, so the code it holds sees the bindings of where it was made.

(def %g-expr ())
(def %g-stmt ())
(def %g-stmts ())

(def %g-count (Vector of 0))
(def %g-sym
  (fn (_ stem)
    (let ((n (Vector ref 0 %g-count)))
      (Vector set! 0 (int+ n 1) %g-count)
      (str->sym (Str8 append "%js-" stem (Str8 str n))))))

(def %g-has? (fn (_ x) (%c-holds? x (list (lit yield)) #f)))
(def %g-ref (fn (_ e i) (List ref i e)))
(def %g-tmp (fn (_ t) (list (lit %tmp) t)))
(def %g-fn (fn (_ name body) (list (lit fn) (list (lit _) name) body)))
(def %g-done-k (%g-fn (lit %js-c) (list javascript-gen-done (lit %js-c))))
(def %g-exit-k (%g-fn (lit %js-c) (list javascript-gen-exit (lit %js-c))))

; BUILD given K as a name, K bound to one first when it is a form
(def %g-named
  (fn (_ k build)
    (if (pair? k)
      (let ((name (%g-sym "k")))
        (list (lit let) (list (list name k)) (build name)))
      (build k))))

; X's value held in a temporary for REST, a function of its name
(def %g-bind-value
  (fn (_ c x rest)
    (let ((t (%g-sym "t")))
      (if (%g-has? x)
        (%g-expr c x (%g-fn t (rest t)))
        (list (lit let) (list (list t (%c-expr c x))) (rest t))))))

; Is node X's evaluation one no yield can see?
(def %g-pure?
  (fn (_ x)
    (List includes? (first x) (list (lit num) (lit str) (lit true) (lit false) (lit null) (lit function) (lit hole) (lit this) (lit %tmp)))))

; ITEMS evaluated in order, each held in a temporary, BUILD given the list
; of their nodes.  Unless ALL?, an item after the last holding a yield
; stays as it is, as a pure one does.  A spread's operand is the item.
(def %g-values
  (fn (_ c items all build)
    (let ((last (if all (List length items)
                  (List fold (fn (_ acc i) (if (%g-has? (List ref i items)) i acc)) -1 (List range 0 (List length items))))))
      (let ((go (fn (self is i acc)
                  (if (null? is) (build (List reverse acc))
                    (let ((x (first is)))
                      (match
                        ((if (int< last i) #t (%g-pure? x)) (self (rest is) (int+ i 1) (pair x acc)))
                        ((eq? (first x) (lit spread))
                          (%g-bind-value c (first (rest x))
                            (fn (_ t) (self (rest is) (int+ i 1) (pair (list (lit spread) (%g-tmp t)) acc)))))
                        (#t (%g-bind-value c x (fn (_ t) (self (rest is) (int+ i 1) (pair (%g-tmp t) acc)))))))))))
        (go items 0 ())))))

; A member X (dot or index) with its object and key held, BUILD given it
(def %g-member
  (fn (_ c x build)
    (if (eq? (first x) (lit dot))
      (%g-values c (list (%g-ref x 1)) #t (fn (_ vs) (build (list (lit dot) (first vs) (%g-ref x 2)))))
      (%g-values c (rest x) #t (fn (_ vs) (build (pair (lit index) vs)))))))

; A call: a method's function read from its object before the arguments
(def %g-call
  (fn (_ c callee args kv)
    (match
      ((if (%c-super? callee) #t
         (if (List includes? (first callee) (list (lit dot) (lit index))) (%c-super? (%g-ref callee 1)) #f))
        (%c-fail "yield in a super call is not implemented yet"))
      ((List includes? (first callee) (list (lit dot) (lit index)))
        (%g-member c callee
          (fn (_ m)
            (let ((f (%g-sym "f")))
              (list (lit let) (list (list f (%c-expr c m)))
                (%g-values c args #f
                  (fn (_ as)
                    (list kv (list javascript-call-named f (%c-expr c (%g-ref m 1)) (%c-args c as) (%c-callee-text callee))))))))))
      (#t (%g-values c (pair callee args) #f
            (fn (_ vs)
              ; the callee's temporary carries its text, when it is one
              (let ((f (if (eq? (first (first vs)) (lit %tmp))
                         (list (lit %tmp) (first (rest (first vs))) (%c-callee-text callee))
                         (first vs))))
                (list kv (%c-expr c (list (lit call) f (rest vs)))))))))))

; An object literal: its computed keys and its values evaluated in order
(def %g-object
  (fn (_ c props kv)
    (let ((computed? (fn (_ p) (eq? (first (%g-ref p 1)) (lit computed))))
          (init? (fn (_ p) (eq? (first p) (lit init)))))
      (let ((parts (List fold
                     (fn (_ acc p)
                       (List append acc
                         (List append (if (computed? p) (list (%g-ref (%g-ref p 1) 1)) ())
                           (if (init? p) (list (%g-ref p 2)) ()))))
                     () props)))
        (%g-values c parts #f
          (fn (_ vs)
            (let ((go (fn (self ps vs acc)
                        (if (null? ps) (List reverse acc)
                          (let ((p (first ps)))
                            (let ((key (if (computed? p) (list (lit computed) (first vs)) (%g-ref p 1)))
                                  (more (if (computed? p) (rest vs) vs)))
                              (if (init? p)
                                (self (rest ps) (rest more) (pair (list (first p) key (first more)) acc))
                                (self (rest ps) more (pair (list (first p) key (%g-ref p 2)) acc)))))))))
              (list kv (%c-expr c (list (lit object) (go props vs ())))))))))))

(def %g-bop (fn (_ op) (Str8 sub 0 (int- (Str8 length op) 1) op)))

; An assignment: a compound one reads its target before its value
(def %g-assign
  (fn (_ c op target value kv)
    (let ((assign (fn (_ t v) (list kv (%c-expr c (list (lit assign) op t v)))))
          (compound (fn (_ t vs) (list kv (%c-expr c (list (lit assign) "=" t (list (lit binary) (%g-bop op) (first vs) (first (rest vs)))))))))
      (match
        ((List includes? (first target) (list (lit dot) (lit index)))
          (%g-member c target
            (fn (_ m)
              (if (str=? op "=")
                (%g-values c (list value) #f (fn (_ vs) (assign m (first vs))))
                (%g-values c (list m value) #t (fn (_ vs) (compound m vs)))))))
        ((if (eq? (first target) (lit id)) (not (str=? op "=")) #f)
          (%g-values c (list target value) #t (fn (_ vs) (compound target vs))))
        (#t (%g-values c (list value) #f (fn (_ vs) (assign target (first vs)))))))))

(set! %g-expr
  (fn (self c e kv)
    (if (not (%g-has? e)) (list kv (%c-expr c e))
      (%g-named kv
        (fn (_ kv)
          (let ((kind (first e)))
            (match
              ((eq? kind (lit paren)) (self c (%g-ref e 1) kv))
              ((eq? kind (lit yield))
                (let ((arg (%g-ref e 2)))
                  (match
                    ((%g-ref e 1) (%g-bind-value c arg (fn (_ t) (list javascript-gen-delegate t kv))))
                    ((null? arg) (list javascript-gen-yield %c-undefined kv))
                    (#t (%g-bind-value c arg (fn (_ t) (list javascript-gen-yield t kv)))))))
              ((eq? kind (lit binary))
                (%g-values c (list (%g-ref e 2) (%g-ref e 3)) #f
                  (fn (_ vs) (list kv (%c-expr c (list (lit binary) (%g-ref e 1) (first vs) (first (rest vs))))))))
              ((eq? kind (lit logical))
                (%g-bind-value c (%g-ref e 2)
                  (fn (_ t)
                    (let ((other (self c (%g-ref e 3) kv)) (keep (list kv t)))
                      (if (str=? (%g-ref e 1) "&&")
                        (list (lit if) (list javascript-truthy? t) other keep)
                        (list (lit if) (list javascript-truthy? t) keep other))))))
              ((eq? kind (lit cond))
                (%g-bind-value c (%g-ref e 1)
                  (fn (_ t) (list (lit if) (list javascript-truthy? t) (self c (%g-ref e 2) kv) (self c (%g-ref e 3) kv)))))
              ((eq? kind (lit seq))
                (self c (%g-ref e 1) (%g-fn (%g-sym "v") (self c (%g-ref e 2) kv))))
              ((eq? kind (lit unary))
                (let ((x (%g-ref e 2)))
                  (if (if (str=? (%g-ref e 1) "delete") (List includes? (first x) (list (lit dot) (lit index))) #f)
                    (%g-member c x (fn (_ m) (list kv (%c-expr c (list (lit unary) "delete" m)))))
                    (%g-values c (list x) #f (fn (_ vs) (list kv (%c-expr c (list (lit unary) (%g-ref e 1) (first vs)))))))))
              ((eq? kind (lit update))
                (%g-member c (%g-ref e 3) (fn (_ m) (list kv (%c-expr c (list (lit update) (%g-ref e 1) (%g-ref e 2) m))))))
              ((eq? kind (lit assign)) (%g-assign c (%g-ref e 1) (%g-ref e 2) (%g-ref e 3) kv))
              ((eq? kind (lit call)) (%g-call c (%g-ref e 1) (%g-ref e 2) kv))
              ((eq? kind (lit new))
                (%g-values c (pair (%g-ref e 1) (%g-ref e 2)) #f
                  (fn (_ vs) (list kv (%c-expr c (list (lit new) (first vs) (rest vs)))))))
              ((List includes? kind (list (lit dot) (lit index)))
                (%g-member c e (fn (_ m) (list kv (%c-expr c m)))))
              ((eq? kind (lit array))
                (%g-values c (%g-ref e 1) #f (fn (_ vs) (list kv (%c-expr c (list (lit array) vs))))))
              ((eq? kind (lit tagged)) (self c (%c-tagged-call e) kv))
              ((eq? kind (lit template))
                (%g-values c (%g-ref e 2) #f (fn (_ vs) (list kv (%c-expr c (list (lit template) (%g-ref e 1) vs))))))
              ((eq? kind (lit object)) (%g-object c (%g-ref e 1) kv))
              (#t (%c-fail "yield is not implemented here yet")))))))))

; A loop body's continuation: NEXT, a form, for its end or a continue for
; the loop; K's for a break for it or any other completion
(def %g-body-k
  (fn (_ labels next k)
    (%g-fn (lit %js-c)
      (list (lit match)
        (list (list null? (lit %js-c)) next)
        (list (list js-continue-for? (lit %js-c) (%c-lit labels)) next)
        (list (list js-break-for? (lit %js-c) (%c-lit labels)) (list k ()))
        (list #t (list k (lit %js-c)))))))

; LOOP, a name, bound to the function BODY makes of it, then called with ARGS
(def %g-loop
  (fn (_ loop body args)
    (list (lit let) (list (list loop ()))
      (list (lit do) (list (lit set!) loop (%c-ticking body)) (pair loop args)))))

(def %g-block
  (fn (_ c stmts k)
    (let ((lexical (%c-lexical-names stmts)) (fns (%c-function-decls stmts)))
      (if (if (null? lexical) (null? fns) #f)
        (%g-stmts c stmts () k)
        (let ((inner (%c-with-frame c (List append lexical (List map (fn (_ s) (pair (%c-fn-name (first (rest s))) (lit let))) fns)))))
          (list (lit let) ()
            (pair (lit do)
              (List append (List map (fn (_ l) (list (lit def) (%c-sym (first l)) (%c-lit javascript-tdz))) lexical)
                (List append (List map (fn (_ s) (list (lit def) (%c-sym (%c-fn-name (first (rest s)))) (%c-function inner (first (rest s)) #t))) fns)
                  (list (%g-stmts inner stmts () k)))))))))))

(def %g-declarations
  (fn (self c kind decls k)
    (if (null? decls) (list k ())
      (let ((d (first decls)))
        (if (%g-has? d)
          (%g-bind-value c (%g-ref d 1)
            (fn (_ t) (list (lit do) (%c-declarations c kind (list (list (first d) (%g-tmp t)))) (self c kind (rest decls) k))))
          (list (lit do) (%c-declarations c kind (list d)) (self c kind (rest decls) k)))))))

(def %g-while
  (fn (_ c test body labels k)
    (let ((loop (%g-sym "loop")) (v (%g-sym "v")))
      (%g-loop loop
        (list (lit fn) (list (lit _))
          (%g-expr c test
            (%g-fn v (list (lit if) (list javascript-truthy? v) (%g-stmt c body () (%g-body-k labels (list loop) k)) (list k ())))))
        ()))))

(def %g-do
  (fn (_ c body test labels k)
    (let ((loop (%g-sym "loop")) (again (%g-sym "again")) (v (%g-sym "v")))
      (%g-loop loop
        (list (lit fn) (list (lit _))
          (list (lit let)
            (list (list again
                    (list (lit fn) (list (lit _))
                      (%g-expr c test (%g-fn v (list (lit if) (list javascript-truthy? v) (list loop) (list k ())))))))
            (%g-stmt c body () (%g-body-k labels (list again) k))))
        ()))))

; for (INIT; TEST; STEP) BODY, a let loop's bindings each iteration's own
; as in %c-for: an iteration is a call of the loop with them
(def %g-for
  (fn (_ c init test step body labels k)
    (let ((lexical (if (if (pair? init) (eq? (first init) (lit var)) #f)
                     (if (str=? (%g-ref init 1) "var") () (%c-lexical-names (list init)))
                     ())))
      (let ((inner (if (null? lexical) c (%c-with-frame c lexical)))
            (names (List map (fn (_ l) (%c-sym (first l))) lexical))
            (loop (%g-sym "loop")) (go (%g-sym "go")) (v (%g-sym "v")))
        (let ((iteration
                (%c-ticking (list (lit fn) (pair (lit _) (pair (lit %js-first) names))
                  (list (lit let)
                    (list (list go
                            (list (lit fn) (list (lit _))
                              (%g-expr inner (if (null? test) (list (lit true)) test)
                                (%g-fn v
                                  (list (lit if) (list javascript-truthy? v)
                                    (%g-stmt inner body () (%g-body-k labels (pair loop (pair #f names)) k))
                                    (list k ())))))))
                    (list (lit if) (lit %js-first) (list go)
                      (if (null? step) (list go) (%g-expr inner step (%g-fn v (list go)))))))))
              (start (pair #t names)))
          (list (lit let) ()
            (pair (lit do)
              (List append (List map (fn (_ n) (list (lit def) n (%c-lit javascript-tdz))) names)
                (list
                  (list (lit def) loop ())
                  (list (lit set!) loop iteration)
                  (match
                    ((null? init) (pair loop start))
                    ((eq? (first init) (lit var)) (%g-stmt inner init () (%g-fn (lit %js-c) (pair loop start))))
                    (#t (%g-expr inner (%g-ref init 1) (%g-fn v (pair loop start))))))))))))))

(def %g-for-in
  (fn (_ c kind target obj body labels k)
    (let ((lexical (if (if (str? kind) (not (str=? kind "var")) #f)
                     (list (pair (%g-ref target 1) (if (str=? kind "const") (lit const) (lit let))))
                     ())))
      (let ((inner (if (null? lexical) c (%c-with-frame c lexical)))
            (loop (%g-sym "loop")) (ks (%g-sym "ks")))
        (let ((next (list loop (list rest ks))))
          (let ((visit
                  (if (null? lexical)
                    (list (lit do) (%c-assign-form c target (list javascript-key->string (lit %js-key)))
                      (%g-stmt c body () (%g-body-k labels next k)))
                    (list (list (lit fn) (list (lit _) (%c-sym (first (first lexical))))
                            (%g-stmt inner body () (%g-body-k labels next k)))
                      (list javascript-key->string (lit %js-key))))))
            (%g-bind-value c obj
              (fn (_ o)
                (%g-loop loop
                  (list (lit fn) (list (lit _) ks)
                    (list (lit if) (list null? ks) (list k ())
                      (list (lit let) (list (list (lit %js-key) (list first ks)))
                        (list (lit if) (list javascript-for-in-live? o (lit %js-key)) visit next))))
                  (list (list javascript-for-in-keys o)))))))))))

; for-of: the iterator closed for a break, a return or a throw out of the
; body, a generator's return among them
(def %g-for-of
  (fn (_ c kind target iterable body labels k)
    (let ((lexical (if (if (str? kind) (not (str=? kind "var")) #f)
                     (List map (fn (_ n) (pair n (if (str=? kind "const") (lit const) (lit let)))) (%c-pattern-names target))
                     ())))
      (let ((inner (if (null? lexical) c (%c-with-frame c lexical)))
            (loop (%g-sym "loop")) (it (%g-sym "it")))
        (%g-bind-value c iterable
          (fn (_ v)
            (list (lit let) (list (list it (list javascript-get-iterator v)))
              (%g-loop loop
                (list (lit fn) (list (lit _))
                  (list (lit let) (list (list (lit %js-next) (list javascript-iterator-step it)))
                    (list (lit if) (list null? (lit %js-next)) (list k ())
                      (list (list (lit fn) (list (lit _) (lit %js-item))
                              (list javascript-gen-protect
                                (list (lit fn) (list (lit _))
                                  (pair (lit do)
                                    (List append
                                      (List map (fn (_ l) (list (lit def) (%c-sym (first l)) (%c-lit javascript-tdz))) lexical)
                                      (list (%c-bind inner target (lit %js-item) (not (null? lexical)))
                                            (%g-stmt inner body () %g-exit-k)))))
                                (%g-fn (lit %js-e) (list js-close-and-raise it (lit %js-e)))
                                (%g-fn (lit %js-c)
                                  (list (lit match)
                                    (list (list null? (lit %js-c)) (list loop))
                                    (list (list js-continue-for? (lit %js-c) (%c-lit labels)) (list loop))
                                    (list (list js-break-for? (lit %js-c) (%c-lit labels))
                                      (list (lit do) (list javascript-iterator-close it) (list k ())))
                                    (list #t (list (lit do) (list javascript-iterator-close it) (list k (lit %js-c))))))))
                        (list first (lit %js-next))))))
                ()))))))))

(def %g-catch-function
  (fn (_ c caught handler)
    (let ((names (%c-pattern-names caught)))
      (let ((inner (%c-with-frame c (List map (fn (_ n) (pair n (lit catch))) names))))
        (if (eq? (first caught) (lit id))
          (list (lit fn) (list (lit _) (%c-sym (%g-ref caught 1))) (%g-block inner handler %g-exit-k))
          (list (lit fn) (list (lit _) (lit %js-caught))
            (pair (lit do)
              (List append (List map (fn (_ n) (list (lit def) (%c-sym n) %c-undefined)) names)
                (list (%c-bind inner caught (lit %js-caught) #t) (%g-block inner handler %g-exit-k))))))))))

; try: the block and the catch clause protected, what leaves them given to
; the finally clause, a generator's return passing the catch clause by
(def %g-try
  (fn (_ c block caught handler finalizer k)
    (let ((fin (%g-sym "fin")) (r (%g-sym "r")) (f (%g-sym "f")))
      (let ((raised (fn (_ e) (if (null? finalizer) (list error e) (list fin (list pair (%c-lit (lit %js-raise)) e))))))
        (list (lit let)
          (list (list fin
                  (if (null? finalizer) k
                    (%g-fn r
                      (%g-block c finalizer
                        (%g-fn f
                          (list (lit match)
                            (list (list not (list null? f)) (list k f))
                            (list (list js-raised? r) (list error (list rest r)))
                            (list #t (list k r)))))))))
          (list javascript-gen-protect
            (list (lit fn) (list (lit _)) (%g-block c block %g-exit-k))
            (%g-fn (lit %js-e)
              (if (null? handler) (raised (lit %js-e))
                (list (lit if) (list javascript-gen-return? (lit %js-e)) (raised (lit %js-e))
                  (list javascript-gen-protect
                    (list (lit fn) (list (lit _))
                      (list (%g-catch-function c caught handler) (list javascript-error-value (lit %js-e))))
                    (%g-fn (lit %js-e) (raised (lit %js-e)))
                    fin))))
            fin))))))

; switch: the clause to start from as in %c-switch, then each clause's body
; a function going on to the next's
(def %g-switch
  (fn (_ c d cases k)
    (when (List any? (fn (_ cs) (if (eq? (first cs) (lit default)) #f (%g-has? (first cs)))) cases)
      (%c-fail "yield in a case's test is not implemented yet"))
    (let ((stmts (List fold (fn (_ acc cs) (List append acc (%g-ref cs 1))) () cases)))
      (let ((lexical (%c-lexical-names stmts)))
        (let ((inner (if (null? lexical) c (%c-with-frame c lexical)))
              (n (List length cases))
              (default-at (List index-of (lit default) (List map first cases)))
              (out (%g-sym "out")))
          (let ((names (List map (fn (_ i) (%g-sym "case")) (List range 0 (int+ n 1)))))
            (let ((clause
                    (fn (_ i)
                      (if (int= i n) (list (lit fn) (list (lit _)) (list out ()))
                        (list (lit fn) (list (lit _))
                          (list (lit if) (list int< (lit %js-start) (int+ i 1))
                            (%g-stmts inner (%g-ref (List ref i cases) 1) ()
                              (%g-fn (lit %js-c)
                                (list (lit if) (list null? (lit %js-c)) (list (List ref (int+ i 1) names)) (list out (lit %js-c)))))
                            (list (List ref (int+ i 1) names))))))))
              (%g-bind-value c d
                (fn (_ dv)
                  (let ((start
                          (pair (lit match)
                            (List append
                              (List filter pair?
                                (List map
                                  (fn (_ i)
                                    (let ((cs (List ref i cases)))
                                      (if (eq? (first cs) (lit default)) ()
                                        (list (list javascript-strict-equal? dv (%c-expr inner (first cs))) i))))
                                  (List range 0 n)))
                              (list (list #t (if (null? default-at) n default-at)))))))
                    (list (lit let) ()
                      (pair (lit do)
                        (List append (List map (fn (_ l) (list (lit def) (%c-sym (first l)) (%c-lit javascript-tdz))) lexical)
                          (list
                            (list (lit let)
                              (list (list (lit %js-start) start)
                                    (list out (%g-fn (lit %js-c) (list (lit if) (list js-plain-break? (lit %js-c)) (list k ()) (list k (lit %js-c))))))
                              (List fold
                                (fn (_ body i) (list (lit let) (list (list (List ref i names) (clause i))) body))
                                (list (first names))
                                (List range 0 (int+ n 1))))))))))))))))))

(set! %g-stmt
  (fn (self c s labels k)
    (if (not (%g-has? s)) (list k (%c-stmt c s labels))
      (%g-named k
        (fn (_ k)
          (let ((kind (first s)) (v (%g-sym "v")))
            (match
              ((eq? kind (lit expr)) (%g-expr c (%g-ref s 1) (%g-fn v (list k ()))))
              ((eq? kind (lit var)) (%g-declarations c (%g-ref s 1) (%g-ref s 2) k))
              ((eq? kind (lit return))
                (%g-expr c (%g-ref s 1) (%g-fn v (list k (list pair (%c-lit (lit return)) v)))))
              ((eq? kind (lit throw)) (%g-expr c (%g-ref s 1) (%g-fn v (list javascript-throw v))))
              ((eq? kind (lit block)) (%g-block c (%g-ref s 1) k))
              ((eq? kind (lit if))
                (%g-expr c (%g-ref s 1)
                  (%g-fn v
                    (list (lit if) (list javascript-truthy? v)
                      (self c (%g-ref s 2) () k)
                      (if (null? (%g-ref s 3)) (list k ()) (self c (%g-ref s 3) () k))))))
              ((eq? kind (lit while)) (%g-while c (%g-ref s 1) (%g-ref s 2) labels k))
              ((eq? kind (lit do)) (%g-do c (%g-ref s 1) (%g-ref s 2) labels k))
              ((eq? kind (lit for)) (%g-for c (%g-ref s 1) (%g-ref s 2) (%g-ref s 3) (%g-ref s 4) labels k))
              ((eq? kind (lit for-in)) (%g-for-in c (%g-ref s 1) (%g-ref s 2) (%g-ref s 3) (%g-ref s 4) labels k))
              ((eq? kind (lit for-of)) (%g-for-of c (%g-ref s 1) (%g-ref s 2) (%g-ref s 3) (%g-ref s 4) labels k))
              ((eq? kind (lit try)) (%g-try c (%g-ref s 1) (%g-ref s 2) (%g-ref s 3) (%g-ref s 4) k))
              ((eq? kind (lit switch)) (%g-switch c (%g-ref s 1) (%g-ref s 2) k))
              ((eq? kind (lit labeled))
                (let ((label (%g-ref s 1)))
                  (self c (%g-ref s 2) (pair label labels)
                    (%g-fn (lit %js-c)
                      (list (lit if) (list js-break-label? (lit %js-c) label) (list k ()) (list k (lit %js-c)))))))
              (#t (%c-fail "yield is not implemented here yet")))))))))

; A list of statements, each going on to the rest unless it jumps
(set! %g-stmts
  (fn (self c stmts labels k)
    (%g-named k
      (fn (_ k)
        (if (null? stmts) (list k ())
          (let ((s (first stmts)) (more (rest stmts)))
            (let ((then (fn (_ cv) (list (lit if) (list null? cv) (self c more labels k) (list k cv)))))
              (match
                ((null? more) (%g-stmt c s labels k))
                ((%g-has? s) (%g-stmt c s labels (%g-fn (lit %js-c) (then (lit %js-c)))))
                ((%c-may-jump? s)
                  (list (lit let) (list (list (lit %js-c) (%c-stmt c s labels))) (then (lit %js-c))))
                (#t (list (lit do) (%c-stmt c s labels) (self c more labels k)))))))))))

; --- scripts -----------------------------------------------------------------

; (javascript-compile-script STRICT? STATEMENTS) -- the form that runs a
; Script (15.1.9): its declarations made in the global environment, then its
; statements; the form answers the completion value
(def javascript-compile-script
  (fn (_ strict stmts)
    (let ((c (%c-make () strict #t)))
      (let ((vars (List uniq (%c-var-names stmts)))
            (lexical (%c-lexical-names stmts))
            (fns (%c-function-decls stmts)))
        (list (list (lit fn) (list (lit _) (lit %js-this))
                (pair (lit do)
                  (List append
                    (List map (fn (_ l) (list javascript-global-lexical! (%c-lit (%c-key (first l))) (eq? (rest l) (lit const)))) lexical)
                    (List append
                      (List map (fn (_ n) (list javascript-global-var! (%c-lit (%c-key n)))) vars)
                      (List append
                        (List map (fn (_ s) (list javascript-global-function! (%c-lit (%c-key (%c-fn-name (first (rest s))))) (%c-function c (first (rest s)) #t))) fns)
                        (list (list (lit def) (lit %js-completion) %c-undefined)
                              (list (lit let) (list (list (lit %js-c) (%c-stmts c stmts ())))
                                (list (lit if) (list js-escaped? (lit %js-c))
                                  (list javascript-throw-syntax-form "Illegal break or continue")
                                  (lit %js-completion)))))))))
          (%c-lit javascript-global-object))))))

(def js-escaped? (fn (_ c) (pair? c)))
(def javascript-throw-syntax-form (fn (_ m) (Err raise (lit js-syntax) m ())))

(provide javascript/compile javascript-compile-script)
