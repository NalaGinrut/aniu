;; Breakout for aniμ — Scheme, compiled by laco, booted straight from BIOS.
;; 320x200 VGA mode 13h.  Arrow keys move the paddle; until the first key
;; press the paddle plays itself (attract mode).

(define bricks (make-bytevector 60 1))          ; 10 cols x 6 rows, 1 = alive
(define row-color #u8(40 42 44 47 50 53))
(define font                                    ; 3x5 digits, row-major
  #u8(1 1 1 1 0 1 1 0 1 1 0 1 1 1 1
      0 1 0 1 1 0 0 1 0 0 1 0 1 1 1
      1 1 1 0 0 1 1 1 1 1 0 0 1 1 1
      1 1 1 0 0 1 0 1 1 0 0 1 1 1 1
      1 0 1 1 0 1 1 1 1 0 0 1 0 0 1
      1 1 1 1 0 0 1 1 1 0 0 1 1 1 1
      1 1 1 1 0 0 1 1 1 1 0 1 1 1 1
      1 1 1 0 0 1 0 1 0 0 1 0 0 1 0
      1 1 1 1 0 1 1 1 1 1 0 1 1 1 1
      1 1 1 1 0 1 1 1 1 0 0 1 1 1 1))

(define bx 158) (define by 120) (define dx 2) (define dy -2)
(define px 140) (define score 0) (define lives 3) (define left 60)
(define auto #t)

(define (reset-bricks!)
  (let loop ((i 0))
    (if (< i 60)
        (begin (bytevector-u8-set! bricks i 1) (loop (+ i 1)))))
  (set! left 60))

(define (serve!)
  (set! bx (+ px 18)) (set! by 120) (set! dy -2)
  (if (< dx 0) (set! dx -2) (set! dx 2)))

(define (draw-digit d x y)
  (let loop ((i 0))
    (if (< i 15)
        (begin
          (if (= 1 (bytevector-u8-ref font (+ (* d 15) i)))
              (fill-rect! (+ x (* 2 (modulo i 3))) (+ y (* 2 (truncate-quotient i 3))) 2 2 15))
          (loop (+ i 1))))))

(define (draw-number n x)
  (let loop ((n n) (x x) (k 0))
    (if (< k 5)
        (begin
          (draw-digit (modulo n 10) x 3)
          (loop (truncate-quotient n 10) (- x 8) (+ k 1))))))

(define (draw!)
  (fill-rect! 0 0 320 200 0)
  (fill-rect! 0 15 320 1 8)
  (draw-number score 36)
  (let loop ((i 0))
    (if (< i lives)
        (begin (fill-rect! (- 310 (* i 8)) 4 5 5 12) (loop (+ i 1)))))
  (let loop ((i 0))
    (if (< i 60)
        (begin
          (if (= 1 (bytevector-u8-ref bricks i))
              (fill-rect! (+ 1 (* 32 (modulo i 10))) (+ 30 (* 10 (truncate-quotient i 10)))
                          30 8 (bytevector-u8-ref row-color (truncate-quotient i 10))))
          (loop (+ i 1)))))
  (fill-rect! px 186 40 4 15)
  (fill-rect! bx by 4 4 14))

(define (follow! target)
  (cond ((< px (- target 3)) (set! px (+ px 4)))
        ((> px (+ target 3)) (set! px (- px 4)))
        (else #f)))

(define (move-paddle!)
  (cond
   ((key-down? 75) (set! auto #f) (set! px (- px 5)))
   ((key-down? 77) (set! auto #f) (set! px (+ px 5)))
   (auto (follow! (- (+ bx 2) 20)))
   (else #f))
  (if (< px 0) (set! px 0))
  (if (> px 280) (set! px 280)))

(define (hit-brick!)
  (let ((cx (+ bx 2)) (cy (+ by 2)))
    (if (>= cy 30)
        (if (< cy 90)
            (let ((i (+ (* 10 (truncate-quotient (- cy 30) 10))
                        (truncate-quotient (- cx 1) 32))))
              (if (= 1 (bytevector-u8-ref bricks i))
                  (begin
                    (bytevector-u8-set! bricks i 0)
                    (set! dy (- 0 dy))
                    (set! score (+ score 10))
                    (set! left (- left 1)))))))))

(define (paddle-bounce! off)
  (if (>= off -22)
      (if (<= off 22)
          (begin
            (set! dy -2)
            (set! dx (truncate-quotient off 6))
            (if (= dx 0) (set! dx 1))))))

(define (move-ball!)
  (set! bx (+ bx dx))
  (set! by (+ by dy))
  (if (< bx 0) (begin (set! bx 0) (set! dx (- 0 dx))))
  (if (> bx 316) (begin (set! bx 316) (set! dx (- 0 dx))))
  (if (< by 16) (begin (set! by 16) (set! dy (- 0 dy))))
  (hit-brick!)
  (if (> dy 0)
      (if (>= by 182)
          (if (<= by 186)
              (paddle-bounce! (- (+ bx 2) (+ px 20)))))))

(define (frame!)
  (move-paddle!)
  (move-ball!)
  (cond
   ((> by 200)
    (set! lives (- lives 1))
    (if (= lives 0)
        (begin (set! lives 3) (set! score 0) (reset-bricks!)))
    (serve!))
   ((= left 0) (reset-bricks!) (serve!))
   (else #f))
  (draw!)
  (wait-frame))

(let main () (frame!) (main))
