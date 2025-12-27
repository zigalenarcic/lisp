(define (f-bug x)
(if x
(do
(let found-pos (list 1 2))
found-pos
)))

(define (g)
(let pos (f-bug 2))
(dump pos))

(g)

(quit 0) // success
