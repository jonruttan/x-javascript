; # x-javascript -- JavaScript on x-lang
;
; ## lib/javascript/realm.x -- the realm: intrinsics, the global environment, functions
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; One realm (8.2): %Object.prototype%, %Function.prototype% and the global
; object are made when this module loads; javascript/builtins fills them.
;
; The global environment (8.1.1.4) is the global object, where var and
; function declarations of a script live, and a table of the scripts' let
; and const bindings.  A lexical binding not yet initialized holds the hole,
; and reading it is a ReferenceError (the temporal dead zone, 13.3.1).
;
; Functions made from source carry an x function of THIS and the argument
; list as their [[Call]]; javascript/compile makes those x functions.

(module javascript/realm)
(import x/type/list)
(import x/type/str)
(import x/type/vector)
(import x/type/dict)
(import x/type/err)
(import x/core/doors int+ int- int< int= str->sym)
(import javascript/string javascript-string? javascript-string-concat javascript-string-length javascript-string-of-utf8 javascript-string->utf8)
(import javascript/number javascript-int?)
(import javascript/object
  javascript-undefined javascript-null javascript-undefined? javascript-nullish? javascript-object? javascript-object-make
  javascript-class javascript-proto javascript-internal javascript-internal-set! javascript-call-slot-set! javascript-construct-slot-set!
  javascript-intrinsic javascript-intrinsic-set! javascript-callable? javascript-constructor? javascript-symbol-iterator
  javascript-throw-type javascript-throw-reference
  javascript-key-of-string javascript-key->string javascript-array-index
  javascript-own javascript-own-enumerable? javascript-proxy? javascript-define! javascript-define-accessor! javascript-own-keys javascript-data? javascript-prop-value
  javascript-prop-enumerable? javascript-prop-writable? javascript-flags-all javascript-prevent-extensions!
  javascript-call javascript-construct javascript-object-get javascript-object-set! javascript-object-has? javascript-object-delete!)
(import javascript/runtime javascript-get javascript-to-string javascript-to-object javascript-to-property-key javascript-truthy?)

; The writable, enumerable and configurable bits as builtins want them:
; methods are writable and configurable, not enumerable (17)
(def javascript-flags-method 5)

; --- the fundamental objects ---------------------------------------------------

(def javascript-object-prototype (javascript-object-make (lit Object) javascript-null))
(javascript-intrinsic-set! (lit ObjectPrototype) javascript-object-prototype)

(def javascript-function-prototype (javascript-object-make (lit Function) javascript-object-prototype))
(javascript-call-slot-set! javascript-function-prototype (fn (_ this args) javascript-undefined))
(javascript-intrinsic-set! (lit FunctionPrototype) javascript-function-prototype)

(def javascript-global-object (javascript-object-make (lit global) javascript-object-prototype))
(javascript-intrinsic-set! (lit global) javascript-global-object)

(def %js-key-length (str->sym "length"))
(def %js-key-name (str->sym "name"))
(def %js-key-prototype (str->sym "prototype"))
(def %js-key-constructor (str->sym "constructor"))

; (javascript-object-new) -- an ordinary object, ObjectCreate(%ObjectPrototype%)
(def javascript-object-new
  (fn (_) (javascript-object-make (lit Object) javascript-object-prototype)))

; --- functions -----------------------------------------------------------------

; A function's own name and length (9.2.11, 9.2.4): configurable, nothing else
(def %js-name-length!
  (fn (_ f name length)
    (javascript-define! f %js-key-length length 4)
    (javascript-define! f %js-key-name name 4)))

; (javascript-native NAME LENGTH CALL) -- a built-in function (9.3): CALL an
; x function of THIS and the argument list; no [[Construct]]
(def javascript-native
  (fn (_ name length call)
    (let ((f (javascript-object-make (lit Function) javascript-function-prototype)))
      (javascript-call-slot-set! f call)
      (%js-name-length! f name length)
      f)))

; (javascript-method! O NAME LENGTH CALL) -- a built-in method NAME on O
(def javascript-method!
  (fn (_ o name length call)
    (javascript-define! o (str->sym name) (javascript-native name length call) javascript-flags-method)))

; [[Construct]] of a function made from source (9.2.2): an object whose
; prototype is the new target's prototype property, the call's this
(def %js-ordinary-construct
  (fn (_ f)
    (fn (_ args nt)
      (let ((proto (javascript-get nt %js-key-prototype)))
        (let ((o (javascript-object-make (lit Object) (if (javascript-object? proto) proto javascript-object-prototype))))
          (let ((r (javascript-call f o args)))
            (if (javascript-object? r) r o)))))))

; (javascript-make-function NAME LENGTH KIND CALL) -- a function object
; from source (9.2.3 to 9.2.8): KIND 'normal has a prototype object and
; [[Construct]]; 'arrow and 'method have neither
(def javascript-make-function
  (fn (_ name length kind call)
    (let ((f (javascript-object-make (lit Function) javascript-function-prototype)))
      (javascript-call-slot-set! f call)
      (%js-name-length! f name length)
      (when (eq? kind (lit normal))
        (javascript-construct-slot-set! f (%js-ordinary-construct f))
        (let ((proto (javascript-object-new)))
          (javascript-define! proto %js-key-constructor f javascript-flags-method)
          (javascript-define! f %js-key-prototype proto 1)))
      f)))

; (javascript-make-function-nt NAME LENGTH BODY) -- a normal function
; object whose body reads new.target: BODY takes this, the arguments and
; the new target, undefined when called
(def javascript-make-function-nt
  (fn (_ name length body)
    (let ((f (javascript-make-function name length (lit normal) (fn (_ this args) (body this args javascript-undefined)))))
      (javascript-construct-slot-set! f
        (fn (_ args nt)
          (let ((proto (javascript-get nt %js-key-prototype)))
            (let ((o (javascript-object-make (lit Object) (if (javascript-object? proto) proto javascript-object-prototype))))
              (let ((r (body o args nt)))
                (if (javascript-object? r) r o))))))
      f)))

; --- arrays --------------------------------------------------------------------

(def javascript-array-prototype (javascript-object-make (lit Array) javascript-object-prototype))
(javascript-define! javascript-array-prototype %js-key-length 0 1)
(javascript-intrinsic-set! (lit ArrayPrototype) javascript-array-prototype)

; The hole an elision leaves in an array literal (12.2.5)
(def javascript-hole (lit %js-hole))

; (javascript-array-of VALUES) -- an array of the list VALUES, holes left out
(def javascript-array-of
  (fn (_ values)
    (let ((a (javascript-object-make (lit Array) javascript-array-prototype)))
      (javascript-define! a %js-key-length 0 1)
      (let ((go (fn (self vs i)
                  (if (null? vs)
                    (javascript-define! a %js-key-length i 1)
                    (do (unless (eq? (first vs) javascript-hole)
                          (javascript-define! a (str->sym (Str8 str i)) (first vs) javascript-flags-all))
                        (self (rest vs) (int+ i 1)))))))
        (go values 0))
      a)))

; (javascript-array-list A) -- an array-like's elements as a list, through
; its length and [[Get]]
(def javascript-array-list
  (fn (_ a)
    (let ((n (javascript-get a %js-key-length)))
      (List map (fn (_ i) (javascript-get a (str->sym (Str8 str i)))) (List range 0 (if (javascript-int? n) n 0))))))

; --- the arguments object (9.4.4), unmapped ------------------------------------

(def javascript-arguments-of
  (fn (_ args)
    (let ((o (javascript-object-make (lit Arguments) javascript-object-prototype)))
      (let ((go (fn (self vs i)
                  (if (null? vs) (javascript-define! o %js-key-length i javascript-flags-method)
                    (do (javascript-define! o (str->sym (Str8 str i)) (first vs) javascript-flags-all)
                        (self (rest vs) (int+ i 1)))))))
        (go args 0))
      ; its iterator is the arrays' (9.4.4.6)
      (javascript-define! o javascript-symbol-iterator (javascript-intrinsic (lit ArrayValues)) javascript-flags-method)
      o)))

; --- the global environment ------------------------------------------------------

; The scripts' let and const bindings: KEY -> value, and the const keys
(def %js-global-lexical (Dict make))
(def %js-global-consts (Dict make))
(def javascript-tdz (lit %js-tdz))

(def %js-not-defined
  (fn (_ k) (javascript-throw-reference (Str8 append (javascript-key->string k) " is not defined"))))

(def %js-before-init
  (fn (_ k) (javascript-throw-reference (Str8 append "Cannot access '" (javascript-key->string k) "' before initialization"))))

; (javascript-tdz-check V NAME) -- V, unless it is the hole of a binding not
; yet initialized
(def javascript-tdz-check
  (fn (_ v name)
    (if (eq? v javascript-tdz)
      (javascript-throw-reference (Str8 append "Cannot access '" name "' before initialization"))
      v)))

; A name reference that no enclosing function or block declares
(def javascript-global-get
  (fn (_ k)
    (if (%js-global-lexical has? k)
      (let ((v (%js-global-lexical get k))) (if (eq? v javascript-tdz) (%js-before-init k) v))
      (if (javascript-object-has? javascript-global-object k)
        (javascript-object-get javascript-global-object k javascript-global-object)
        (%js-not-defined k)))))

; typeof of such a reference: no ReferenceError for one never declared
(def javascript-global-typeof-value
  (fn (_ k)
    (if (if (%js-global-lexical has? k) #t (javascript-object-has? javascript-global-object k))
      (javascript-global-get k)
      javascript-undefined)))

; An assignment to it (8.1.1.4.5): a TypeError for a const, a ReferenceError
; in strict code for a name never declared
(def javascript-global-put!
  (fn (_ k v strict)
    (match
      ((%js-global-lexical has? k)
        (match
          ((eq? (%js-global-lexical get k) javascript-tdz) (%js-before-init k))
          ((%js-global-consts has? k) (javascript-throw-type "Assignment to constant variable."))
          (#t (%js-global-lexical set! k v))))
      ((javascript-object-has? javascript-global-object k)
        (do (unless (javascript-object-set! javascript-global-object k v javascript-global-object)
          (when strict (javascript-throw-type (Str8 append "Cannot assign to read only property '" (javascript-key->string k) "' of object"))))
        v))
      (strict (%js-not-defined k))
      (#t (do (javascript-object-set! javascript-global-object k v javascript-global-object) v)))))

; delete of a name in sloppy code (12.5.4)
(def javascript-global-delete!
  (fn (_ k)
    (if (%js-global-lexical has? k) #f (javascript-object-delete! javascript-global-object k))))

; A script's var name (CreateGlobalVarBinding, 8.1.1.4.17)
(def javascript-global-var!
  (fn (_ k)
    (when (%js-global-lexical has? k)
      (javascript-throw-syntax-at k))
    (unless (javascript-object-has? javascript-global-object k)
      (javascript-define! javascript-global-object k javascript-undefined 3))))

; A script's function declaration (CreateGlobalFunctionBinding, 8.1.1.4.18)
(def javascript-global-function!
  (fn (_ k f)
    (let ((own (javascript-own javascript-global-object k)))
      (if (if (null? own) #t (not (int= (javascript-prop-flags-of own) 3)))
        (javascript-define! javascript-global-object k f 3)
        (javascript-object-set! javascript-global-object k f javascript-global-object)))))

(def javascript-prop-flags-of (fn (_ p) (Vector ref (int- (Vector length p) 1) p)))

(def javascript-throw-syntax-at
  (fn (_ k) (Err raise (lit js-syntax) (Str8 append "Identifier '" (javascript-key->string k) "' has already been declared") ())))

; A script's let or const name, in the hole until its declaration runs
(def javascript-global-lexical!
  (fn (_ k const)
    (when (%js-global-lexical has? k) (javascript-throw-syntax-at k))
    (%js-global-lexical set! k javascript-tdz)
    (when const (%js-global-consts set! k #t))))

; Its declaration running: the value it is initialized to
(def javascript-global-initialize!
  (fn (_ k v) (%js-global-lexical set! k v)))

; --- classes (14.5.14) -----------------------------------------------------------

; (javascript-make-class NAME LENGTH PARENT DERIVED? BODY) -- a class's
; constructor: BODY an x function of THIS, the argument list and the new
; target.  A base class makes its object and hands it to BODY; a derived
; one hands BODY the hole, and BODY's super call fills it.  PARENT is the
; value after extends, read only when DERIVED?.
(def javascript-make-class
  (fn (_ name length parent derived body)
    (when derived
      (unless (if (eq? parent javascript-null) #t (javascript-constructor? parent))
        (javascript-throw-type
          (Str8 append "Class extends value " (javascript-string->utf8 (javascript-to-string parent)) " is not a constructor or null"))))
    (let ((inherits (if derived (not (eq? parent javascript-null)) #f)))
      (let ((f (javascript-object-make (lit Function) (if inherits parent javascript-function-prototype)))
            (proto (javascript-object-make (lit Object)
                     (match
                       ((not derived) javascript-object-prototype)
                       ((not inherits) javascript-null)
                       (#t (let ((pp (javascript-get parent %js-key-prototype)))
                             (if (if (javascript-object? pp) #t (eq? pp javascript-null)) pp
                               (javascript-throw-type "Class extends value does not have valid prototype property"))))))))
        (javascript-call-slot-set! f
          (fn (_ this args)
            (javascript-throw-type
              (Str8 append "Class constructor " (javascript-string->utf8 name) " cannot be invoked without 'new'"))))
        (javascript-construct-slot-set! f
          (if derived
            (fn (_ args nt) (body javascript-tdz args nt))
            (fn (_ args nt)
              (let ((p (javascript-get nt %js-key-prototype)))
                (let ((o (javascript-object-make (lit Object) (if (javascript-object? p) p javascript-object-prototype))))
                  (let ((r (body o args nt)))
                    (if (javascript-object? r) r o)))))))
        (%js-name-length! f name length)
        (javascript-define! proto %js-key-constructor f javascript-flags-method)
        (javascript-define! f %js-key-prototype proto 0)
        (javascript-internal-set! f (lit class))
        f))))

; Is F a class's constructor?
(def javascript-class-constructor?
  (fn (_ f) (if (javascript-callable? f) (eq? (javascript-internal f) (lit class)) #f)))

; A getter or setter of a class body: configurable, not enumerable, the
; other half kept when there is one
(def javascript-class-accessor!
  (fn (_ o k getter setter)
    (let ((own (javascript-own o k)))
      (let ((old-get (if (if (null? own) #f (not (javascript-data? own))) (Vector ref 0 own) javascript-undefined))
            (old-set (if (if (null? own) #f (not (javascript-data? own))) (Vector ref 1 own) javascript-undefined)))
        (javascript-define-accessor! o k
          (if (null? getter) old-get getter) (if (null? setter) old-set setter) 4)
        o))))

; --- what object literals, for-in and templates need ---------------------------

; A data property of an object literal (12.2.6.8)
(def javascript-init!
  (fn (_ o k v) (javascript-define! o k v javascript-flags-all) o))

; A getter or setter of one: the other half kept when there is one
(def javascript-init-accessor!
  (fn (_ o k getter setter)
    (let ((own (javascript-own o k)))
      (let ((old-get (if (if (null? own) #f (not (javascript-data? own))) (Vector ref 0 own) javascript-undefined))
            (old-set (if (if (null? own) #f (not (javascript-data? own))) (Vector ref 1 own) javascript-undefined)))
        (javascript-define-accessor! o k
          (if (null? getter) old-get getter) (if (null? setter) old-set setter) 6)
        o))))

; The keys a for-in visits (13.7.5.15): enumerable String keys of the object
; and its prototypes, each once; a proxy's keys all, each asked about when
; its turn comes
(def javascript-for-in-keys
  (fn (_ v)
    (if (javascript-nullish? v) ()
      (let ((go (fn (self o seen acc)
                  (if (eq? o javascript-null) (List reverse acc)
                    (let ((keys (List filter (fn (_ k) (not (javascript-symbol-key? k))) (javascript-own-keys o))))
                      (let ((fresh (List filter (fn (_ k) (not (List includes? k seen))) keys)))
                        (self (javascript-proto o) (List append seen keys)
                          (List append (List reverse (List filter (fn (_ k) (if (javascript-proxy? o) #t (javascript-own-enumerable? o k))) fresh)) acc))))))))
        (go (javascript-to-object v) () ())))))

(def javascript-symbol-key? (fn (_ k) (not (symbol? k))))

; Is a key a for-in found still there, an enumerable one where a proxy has it?
(def javascript-for-in-live?
  (fn (self o k)
    (match
      ((not (javascript-object? o)) #t)
      (#t (let ((p (javascript-own o k)))
            (if (null? p)
              (let ((proto (javascript-proto o)))
                (if (eq? proto javascript-null) #f (self proto k)))
              (if (javascript-proxy? o) (javascript-prop-enumerable? p) #t)))))))

; The String of a template literal's pieces and substitutions (12.2.9.5)
(def javascript-template
  (fn (_ pieces values)
    (let ((go (fn (self ps vs acc)
                (if (null? vs) (javascript-string-concat acc (first ps))
                  (self (rest ps) (rest vs)
                    (javascript-string-concat (javascript-string-concat acc (first ps)) (javascript-to-string (first vs))))))))
      (go pieces values ""))))

; A tagged template's template object (12.2.9.3): the frozen Array of its
; cooked Strings, the frozen Array of its raw ones its own raw property
(def javascript-template-object
  (fn (_ cooked raw)
    (let ((frozen
            (fn (_ values)
              (let ((a (javascript-object-make (lit Array) javascript-array-prototype)))
                (let ((go (fn (self vs i)
                            (if (null? vs) (javascript-define! a %js-key-length i 0)
                              (do (javascript-define! a (str->sym (Str8 str i)) (first vs) 2)
                                  (self (rest vs) (int+ i 1)))))))
                  (go values 0))
                a))))
      (let ((strings (frozen cooked)) (raws (frozen raw)))
        (javascript-define! strings (javascript-key-of-string "raw") raws 0)
        (javascript-prevent-extensions! raws)
        (javascript-prevent-extensions! strings)
        strings))))

(provide javascript/realm
  javascript-flags-method javascript-object-prototype javascript-function-prototype javascript-global-object
  javascript-object-new javascript-native javascript-method! javascript-make-function javascript-make-function-nt
  javascript-array-prototype javascript-hole javascript-array-of javascript-array-list javascript-arguments-of
  javascript-tdz javascript-tdz-check javascript-global-get javascript-global-typeof-value javascript-global-put!
  javascript-global-delete! javascript-global-var! javascript-global-function! javascript-global-lexical!
  javascript-global-initialize!
  javascript-make-class javascript-class-constructor? javascript-class-accessor!
  javascript-init! javascript-init-accessor! javascript-for-in-keys javascript-for-in-live? javascript-template javascript-template-object)
