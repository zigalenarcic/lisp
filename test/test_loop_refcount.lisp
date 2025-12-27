
(define glob " STR ")

(define glob-refcount (ref-count glob))

(define (f) 
(for (i 10)
(let a glob)
(print i a)))

(f)

(assert (== (ref-count glob) glob-refcount) "Refcount should match 1")

(define (g)
(let i 0)

(with-loop
(let a glob)
(print i a)
(if (< i 10)
(do (set i (+ i 1)) (next-loop)))))

(g)

(assert (== (ref-count glob) glob-refcount) "Refcount should match 2")

(quit 0)
