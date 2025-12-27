;
; Editor
; Code editor written in lisp with vi-style key bindings
;
; Author: Ziga Lenarcic
;

(load-file "example/sdl3.lisp")
(load-file "example/gl.lisp")

;; General functions

(define (limit x low high)
(if (< x low) low
(if (> x high) high
x)))

(define (are-sorted-positions p1 p2)
(if (or (< p1[0] p2[0])
        (and (== p1[0] p2[0]) (<= p1[1] p2[1])))
        1
        nil))

;; Program

(define *update-tabs* nil)

(define visual-bell-intensity 0.0)
(define (visual-bell)
  (set visual-bell-intensity 0.7))

(define (paint-character c x0 y0 w h)
(let c-y (int/ c 16))
(let c-x (- c (* c-y 16)))

(let x1 (+ x0 w))
(let y1 (+ y0 h))

(let square (/ 1.0 16.0))
(let char-w (* 0.4 square))
(let char-h (* 0.7 square))

(let texx0 (+ (* (+ 0.5 c-x) square) (* -0.5 char-w)))
(let texx1 (+ (* (+ 0.5 c-x) square) (* 0.5 char-w)))
(let texy0 (+ (* (+ 0.5 c-y) square) (* -0.5 char-h)))
(let texy1 (+ (* (+ 0.5 c-y) square) (* 0.5 char-h)))

(glBegin GL_QUADS)
(glTexCoord2d texx0 texy0) (glVertex3d x0 y0 0.0)
(glTexCoord2d texx0 texy1) (glVertex3d x0 y1 0.0)
(glTexCoord2d texx1 texy1) (glVertex3d x1 y1 0.0)
(glTexCoord2d texx1 texy0) (glVertex3d x1 y0 0.0)
(glEnd)
)

(define (paint-string string x0 y0 char-width char-height)
(for (j (len string))
(paint-character string[j] (+ x0 (* j char-width)) y0 char-width char-height)
))

(define (paint-quad x0 y0 w h)
(let x1 (+ x0 w))
(let y1 (+ y0 h))

(glBegin GL_QUADS)
(glVertex3d x0 y0 0.0)
(glVertex3d x0 y1 0.0)
(glVertex3d x1 y1 0.0)
(glVertex3d x1 y0 0.0)
(glEnd)
)

(define command-line (list "" 0))
(define search-line (list "" 0))

(define *last-search-term* nil)

(define *scroll-into-view* nil)
(define *print-level* 0)
(define *print-events* nil)
(define is-fullscreen nil)
(define wwidth 800)
(define wheight 600)
(define window-handle nil)
(define visual-highlight 0.0)
(define *gl-context* nil)

(define registers (make-array 26))

(define font-texture-file (read-whole-file "example/font.raw"))
(define font-texture-bytes (make-array (* 512 512 4) "u1"))
(for (i (* 512 512))
(let val font-texture-file[i])
(let rgbval (if (> val 0) 255 0))
(set font-texture-bytes[(+ (* 4 i) 0)] rgbval)
(set font-texture-bytes[(+ (* 4 i) 1)] rgbval)
(set font-texture-bytes[(+ (* 4 i) 2)] rgbval)
(set font-texture-bytes[(+ (* 4 i) 3)] val)
)

(define font-texture nil)
(define char-width 10.0)
(define char-height 20.0)
(define line-height (* 1.1 char-height))
(define left-text-border 0)

(define cursor-line 0)
(define cursor-column 0)
(define cursor-column-virtual 0)
(define scroll-position (list 0 0.0 0.0))
(define x-scroll-position (list 0 0.0 0.0))

(define min-thumb-size 20)

(define tabs-gap 1.0)
(define tabs-height 20.0)
(define tab-margin 25.0)
(define tab-char-width 8.0)
(define *tabs* (make-array 0))
(define *tabs-scrollpos* (list 0 0.0 0.0))

(define messages (make-array 0))
(define message-time nil)
(define message-txt nil)
(define message-interval 3.0)

(define current-buffer-index nil)
(define buffers (make-array 0))
(define view-data (make-array 0))

(define mouse-drag-down nil)
(define mouse-drag-down-position nil)
(define *selection* nil)
(define selection-line-mode nil)
(define *selection-prev* nil)

(define mode 0) ;; 0 normal, 1 insert, 2 select, 3 select line, 5 command

(define (set-crop-area x y w h)
(glScissor (int x) (int (- wheight y h)) (int w) (int h))
(glEnable GL_SCISSOR_TEST))

(define (disable-crop-area)
(glDisable GL_SCISSOR_TEST))

(define (write-object-to-file filename str)
(let f (file-open filename "w"))
(if f
(do
(file-write f str)
(file-close f)
1
))
)

(define (string-to-lines string)
(let buffer (make-array 0))
(let last-line-start 0)

(for (i (len string))
  (if (== string[i] 0xa) ;; check for line feed (0xa)
  (do
  ;; check for preceeding carriage return (0xd)
  (let line-end (if (and (> i 0) (== string[(- i 1)] 0xd)) (- i 1) i))
  (insert buffer (substring string last-line-start line-end))
  (set last-line-start (+ i 1))
  )
  )
)
; add remaining characters from the last newline
(if (< last-line-start (len string))
(do
  (insert buffer (substring string last-line-start (len string)))
))

buffer
)

(define (read-file-buffer filename)
  (let file-data (read-file-string filename))
  (if file-data
  (do
  (let buffer (make-array 0))
  (let last-line-start 0)
  (let line-count 0)

(for (i (len file-data))
;(print "i " i " char " file-data[i] "\n")
  (if (== file-data[i] 0xa) ;; check for line feed (0xa)
  (do
  ;; check for preceeding carriage return (0xd)
  (let line-end (if (and (> i 0) (== file-data[(- i 1)] 0xd)) (- i 1) i))
  (insert buffer (list line-count (substring file-data last-line-start line-end)))
  (set line-count (+ 1 line-count))
  (set last-line-start (+ i 1))
  )
  )
)
; add remaining characters from the last newline
(if (< last-line-start (len file-data))
(do
  (insert buffer (list line-count (substring file-data last-line-start (len file-data))))
  (set line-count (+ 1 line-count))
)
)
(if (== (len buffer) 0)
  (insert buffer (list 1 (copy ""))))

  buffer
  )
  None)
  )

(define (show-message str)
(insert messages str)
(set message-txt str)
(set message-time (get-time))
)

(define (write-file-buffer index new-filename)
  (let filename (if new-filename new-filename buffers[index][0]))
  ;(let filename new-filename)

  (let buffer buffers[index][1])

  (let output (copy ""))

  (for (i (len buffer))
  (let line buffer[i])

  (if line[1]
  (append output line[1]))
  (append output "\n")
  )

  (if (write-object-to-file filename output)
  (do
  (if (== (len buffers[index][0]) 0)
  (do
  (set buffers[index][0] new-filename)
  (set *tabs*[index][2] new-filename)
  )
  )
  (show-message (string-print "Saved " filename))
  1))
)

(define (get-current-buffer)
(if current-buffer-index
buffers[current-buffer-index]))

(define (get-current-lines)
(let buffer (get-current-buffer))
(if buffer buffer[1]))

(define (get-current-line-count)
(let buffer (get-current-buffer))
(if buffer (len buffer[1]) 0))

(define (get-line-length line-number)
(let current-lines (get-current-lines))
(let line current-lines[line-number])
(len line[1]))

(define (get-line line-number)
(let current-lines (get-current-lines))
(let line current-lines[line-number])
line[1])

(define (get-current-line-length) (get-line-length cursor-line))

(define (get-max-scroll-position)
(let line-count (get-current-line-count))
(* (if (> line-count 0) (- line-count 1) 0) line-height)) 

(define (recalculate-tabs)

(let xoff (* 2 tabs-gap))

(for (i (len *tabs*))
(let tab *tabs*[i])

(set tab[2] i)
(let buffer-name (if (> (len tab[3]) 0) tab[3] "Unnamed"))
(let tab-width (+ (* 2 tab-margin) (* (len buffer-name) tab-char-width)))

(set tab[0] xoff)
(set tab[1] (+ xoff tab-width))
(set xoff (+ xoff tab-width tabs-gap))
)
)

(define (update-scroll-value position)
(if (!= position[2] position[1])
(do
(let delta (- position[2] position[1]))
(set position[1] (if (< (abs delta) 1.0) position[2] (+ position[1] (* 0.05 delta))))
(set position[0] (int position[1]))
))
)

(define (get-current-view-height)

(let origin-y (+ tabs-height))
;;(let text-width (- wwidth (* 2 origin-x)))
(let text-height (- wheight origin-y))

text-height
)

(define (render)
(glClearColor 0.4 0.4 0.4 1.0)
(glClear GL_COLOR_BUFFER_BIT)

(glMatrixMode GL_MODELVIEW)
(glLoadIdentity)

(glColor3d 1.0 1.0 1.0)
(glBindTexture GL_TEXTURE_2D font-texture)

;;;; DRAW TABS

(let tabs-width wwidth)
(let tab-height 18.0)

;; Tabs background
(glColor3d 0.2 0.0 0.3)
(paint-quad 0 0 tabs-width tabs-height)

(glColor3d 0.8 0.4 0.3)
(paint-quad 0 18.0 tabs-width 2.0)

;(glBlendFunc GL_SRC_ALPHA GL_ONE_MINUS_SRC_ALPHA) ; mix of 2 colors (a *c1 + (1 - a) * c2)
(glBlendFunc GL_SRC_ALPHA GL_ONE) ; addition of color (for fonts)

(for (i (len *tabs*))
  (let tab *tabs*[i])
  (if (== tab[2] current-buffer-index)
    (glColor3d 0.8 0.4 0.3)
    (glColor3d 0.4 0.4 1.0))

  ;; draw text
  (let x1 (- tab[0] *tabs-scrollpos*[0]))
  (let x2 (- tab[1] *tabs-scrollpos*[0]))
  (let buffer-name (if (> (len tab[3]) 0) tab[3] "Unnamed"))
  (let tab-width (+ (* 2 tab-margin) (* (len buffer-name) tab-char-width)))
  (paint-quad x1 2.0 (- x2 x1) 16.0)

  (glEnable GL_TEXTURE_2D)
  (glColor3d 1.0 1.0 0.0)
  (glEnable GL_BLEND)
  (paint-string buffer-name (+ tab-margin x1) 4.0 8.0 12.0)
  (glDisable GL_BLEND)
  (glDisable GL_TEXTURE_2D)
)


(let origin-x 0.0)
(let origin-y (+ tabs-height))
(let text-width (- wwidth (* 2 origin-x)))
(let text-height (- wheight origin-y))

;; text area
(glColor3d 0.2 0.3 0.4)
(paint-quad (- origin-x 0) (- origin-y 0) (+ text-width 0) (+ text-height 0))

(set-crop-area origin-x origin-y text-width text-height)

(update-scroll-value scroll-position)
(update-scroll-value x-scroll-position)
(update-scroll-value *tabs-scrollpos*)

(let number-width 4)
(let text-origin-x (+ origin-x (* char-width (+ number-width 1))))
(set left-text-border text-origin-x)

;; DRAW SELECTION
(if *selection*
(do
   (let swap (not (are-sorted-positions *selection*[0] *selection*[1])))
   (let l1 *selection*[(if swap 1 0)][0])
   (let c1 *selection*[(if swap 1 0)][1])
   (let l2 *selection*[(if swap 0 1)][0])
   (let c2 *selection*[(if swap 0 1)][1])

   ;; l1, l2, c1, c2 is inclusive (c1 == c2 produces 1 selected character)
   (if (== mode 3)
   (do
   (set c1 0)
   (set c2 (get-line-length l2))))

   (glColor4d 0.3 0.3 0.7 0.5)
   (let num-lines (+ (- l2 l1) 1))
   (for (il num-lines)
   (let lcurrent (+ l1 il))
   (let cstart (if (== il 0) c1 0))
   (let cend (if (== il (- num-lines 1)) c2 (get-line-length lcurrent)))

  (paint-quad
  (+ text-origin-x (* cstart char-width))
  (+ (- origin-y scroll-position[0]) (* lcurrent line-height))
  (* (+ (- cend cstart) 1) char-width)
  line-height)

   )

)
)

;; DRAW CURSOR

  (glColor3d 1.0 0.0 0.0)
  (paint-quad (+ text-origin-x (* cursor-column char-width)) (+ (- origin-y scroll-position[0]) (* cursor-line line-height)) (* (if (== mode 1) 0.2 1.0) char-width) char-height)

;;; DRAW TEXT

  (glEnable GL_TEXTURE_2D)
  (glEnable GL_BLEND)
  (glColor3d 1.0 1.0 0.6)

(let current-lines (get-current-lines))
(if current-lines
(do
(for (i (len current-lines))
(let line current-lines[i])
(let line-string line[1])
(let number-string (string-print (+ i 1)))
;;(let number-string "00")

  (glColor3d 0.7 0.7 0.7)
(paint-string number-string (+ origin-x (* char-width (- number-width (len number-string)))) (+ (- origin-y scroll-position[0]) (* i line-height)) char-width char-height)

  (glColor3d 1.0 1.0 0.6)
(paint-string line-string text-origin-x (+ (- origin-y scroll-position[0]) (* i line-height)) char-width char-height)

)
  (glDisable GL_BLEND)
  (glDisable GL_TEXTURE_2D)
))

;;; DRAW SCROLLBAR

(let max-scroll-position (get-max-scroll-position))
(let total-scroll-height (+ max-scroll-position (get-current-view-height)))

(let scroll-bar-length (int (get-current-view-height)))
(let thumb-size (int (* scroll-bar-length (/ (get-current-view-height) total-scroll-height))))
(set thumb-size (limit thumb-size min-thumb-size scroll-bar-length))

(let thumb-y (int (+ 0.5 (* (- scroll-bar-length thumb-size) (/ scroll-position[0] max-scroll-position)))))

;;(print "Scroll bar " thumb-y " " thumb-size " " scroll-bar-length " " total-scroll-height "\n")

(glColor3d 0.2 0.3 0.8)
(let scrollbar-width 15)
(paint-quad (- (+ origin-x text-width) scrollbar-width) origin-y scrollbar-width (+ origin-y text-height))
(glColor3d 1.0 0.0 0.4)
(paint-quad (- (+ origin-x text-width) scrollbar-width) (+ origin-y thumb-y) scrollbar-width thumb-size)

(disable-crop-area)

;; DRAW QUERY

(if (== mode 5)
(do
  (let text-origin-x 100.0)
  (let text-origin-y 100.0)
  (let text-w 500.0)
  (let text-h 50.0)

  (glColor3d 0.0 0.0 0.2)
  (paint-quad (+ text-origin-x ) (+  text-origin-y ) text-w text-h)

  (glEnable GL_TEXTURE_2D)
  (glEnable GL_BLEND)
  (glColor3d 1.0 0.0 0.6)
  (paint-string command-line[0] (+ text-origin-x char-width) (+ text-origin-y) char-width char-height)
  (glDisable GL_BLEND)
  (glDisable GL_TEXTURE_2D)

  (glColor3d 1.0 0.0 0.0)
  (paint-quad (+ text-origin-x char-width (* command-line[1] char-width)) (+ text-origin-y) (* (if (== mode 1) 0.2 1.0) char-width) char-height)
))

(if (== mode 6)
(do
  (let text-origin-x 100.0)
  (let text-origin-y 100.0)
  (let text-w 500.0)
  (let text-h 50.0)

  (glColor3d 0.0 0.0 0.2)
  (paint-quad (+ text-origin-x ) (+  text-origin-y ) text-w text-h)

  (glEnable GL_TEXTURE_2D)
  (glEnable GL_BLEND)
  (glColor3d 1.0 0.0 0.6)
  (paint-string "/" (+ text-origin-x) (+ text-origin-y) char-width char-height)
  (paint-string search-line[0] (+ text-origin-x char-width) (+ text-origin-y) char-width char-height)
  (glDisable GL_BLEND)
  (glDisable GL_TEXTURE_2D)

  (glColor3d 1.0 0.0 0.0)
  (paint-quad (+ text-origin-x char-width (* search-line[1] char-width)) (+ text-origin-y) (* (if (== mode 1) 0.2 1.0) char-width) char-height)
))

(let time-now (get-time))

(if message-txt
(if (< (- time-now message-time) message-interval)
(do
  (let alpha (- 1.0 (/ (- time-now message-time) message-interval)))
  
  (glEnable GL_TEXTURE_2D)
  (glEnable GL_BLEND)
  (glColor4d 1.0 0.0 0.6 alpha)
  (paint-string message-txt (+ 10) (- wheight char-height 2.0) char-width char-height)
  (glDisable GL_BLEND)
  (glDisable GL_TEXTURE_2D)

  )
  ))

(if (> visual-bell-intensity 0.0)
(do
  (glColor4d 1.0 1.0 1.0 visual-bell-intensity)
  (glBlendFunc GL_SRC_ALPHA GL_ONE_MINUS_SRC_ALPHA) ; mix of 2 colors (a *c1 + (1 - a) * c2)
  (glEnable GL_BLEND)
  (paint-quad 0 0 wwidth wheight)
  (glDisable GL_BLEND)
  (set visual-bell-intensity (- visual-bell-intensity 0.005))
))

(glBindTexture GL_TEXTURE_2D 0)
(SDL_GL_SwapWindow window-handle)
)

(define (is-insert-mode) (== mode 1))
(define (is-visual-mode) (or (== mode 2) (== mode 3)))

(define (normalize-line-number line-number)
(let current-lines (get-current-lines))
  (limit line-number 0 (- (len current-lines) 1)))

(define (normalize-column line-number column extend-end)
(let allowed-line-length (+ (get-line-length line-number) -1 extend-end))
(let column1 (limit column 0 allowed-line-length))
(if (< column1 0) 0 column1))

(define (normalize-cursor-column allow-end set-virtual)
(let current-line-length (get-current-line-length))
(let column cursor-column)
(set column (if (>= column current-line-length) (- current-line-length (if (> allow-end 0) 0 1)) column))
(set column (if (< column 0) 0 column))
(set cursor-column column)
(if (> set-virtual 0) (set cursor-column-virtual cursor-column))
)

(define (set-cursor-column x)
(set cursor-column x)
(normalize-cursor-column 0 1))

(define (move-cursor-column x)
(set-cursor-column (+ cursor-column x))
)

(comment
(define (find-matching-char char1 char2 forward)
(let l0 cursor-line)
(let c0 cursor-column)
(let count 1)

(let num-lines (if forward (- (len current-lines) l0) 
(+ l0 1)
))

(print "Find matching num-lines " num-lines "\n")

(for (j num-lines)

(let l1 (if forward (+ l0 j) (- l0 j)))
(let line (get-line l1))

(let c (if (== j 0) c0 (if forward 0 (- (len line) 1))))

(let num-chars (if forward (- (len line) c) 
(+ c 1)
))

(print "Find matching lines j " j " c " c " " num-chars "\n")

(for (i num-chars)

(print "Line " line " pos " i "\n")

(let c1 (if forward (+ c i) (- c i)))

(let char line[c1])
(if (== char char1) (set count (- count 1)))
(if (== char char2) (set count (+ count 1)))

(print "Line " line " pos " c1 " char " char " count " count "\n")

(if (== count 0)
(do
(set cursor-line l1)
(set-cursor-column c1)
(break)
))

)))
)

(define (find-matching-char char1 char2 forward)
(let current-lines (get-current-lines))
(let l1 cursor-line)
(let c1 cursor-column)
(let count 1)

(let line (get-line l1))

(let finished nil)

(with-loop

(set c1 (if forward (+ c1 1) (- c1 1)))

(if (< c1 0)
(do
(set l1 (- l1 1))
(if (>= l1 0)
(do
(set line (get-line l1))
(set c1 (- (len line) 1))
))
))

(if (>= c1 (len line))
(do 
(set l1 (+ l1 1))
(if (< l1 (len current-lines))
(do
(set line (get-line l1))
(set c1 0))
)))

(if (and (>= l1 0) (< l1 (len current-lines)))

(do

(let char line[c1])

(if (== char char1) (set count (- count 1)))
(if (== char char2) (set count (+ count 1)))
(print "Line " line " ln " l1 " col " c1 " char " char " count " count "\n")

(if (== count 0)
(do
(set cursor-line l1)
(set-cursor-column c1)
(set finished 1)
))

(if (! finished) (next-loop))
))

finished
)

)

(define (move-to-matching-brace)

(let line (get-line cursor-line))
(let char line[cursor-column])
(print "move to brace line " line " char " char "\n")
;; ( 40
;; ) 41
;; { 123
;; } 125
;; [ 91
;; ] 93
(if (== char 40) (find-matching-char 41 40 1))
(if (== char 41) (find-matching-char 40 41 nil))
(if (== char 123) (find-matching-char 125 123 1))
(if (== char 125) (find-matching-char 123 125 nil))
(if (== char 91) (find-matching-char 93 91 1))
(if (== char 93) (find-matching-char 91 93 nil))
)

(define (move-cursor-line x rel)
(let current-lines (get-current-lines))

; (print "Cursor " cursor-line ", " cursor-column "\n")
(print "move cursor line " (if rel "relative " "absolute ") x "\n")

(let num-of-lines (len current-lines))
(if (< num-of-lines 1) (set num-of-lines 1))

(set cursor-line (if rel (+ cursor-line x) x))

(set cursor-line (if (>= cursor-line num-of-lines) (- num-of-lines 1) cursor-line))
(set cursor-line (if (< cursor-line 0) 0 cursor-line))

(set cursor-column cursor-column-virtual)
(normalize-cursor-column 0 0)
)

(define (switch-tab index)
  (if (< index (len buffers))
  (do
  (set view-data[current-buffer-index] (list
  cursor-line
  cursor-column
  cursor-column-virtual
  scroll-position
  x-scroll-position
  mode
  *selection*
  ))
  (set current-buffer-index index)
  (if view-data[index]
  (do
  (set cursor-line view-data[index][0])
  (set cursor-column view-data[index][1])
  (set cursor-column-virtual view-data[index][2])
  (set scroll-position view-data[index][3])
  (set x-scroll-position view-data[index][4])
  (set mode view-data[index][5])
  (set *selection* view-data[index][6])
  )
  (do
  (set cursor-line 0)
  (set cursor-column 0)
  (set cursor-column-virtual 0)
  (set scroll-position (list 0 0.0 0.0))
  (set x-scroll-position (list 0 0.0 0.0))
  (set mode 0)
  (set *selection* nil)
  )
  
  )
  )))

(define undo-history (make-array 0))
(define undo-history-position nil)

(define (save-cursor-position)
)

(define (save-undo-point)
(let buffer (get-current-buffer))
(let current-lines (get-current-lines))

(remove undo-history (+ undo-history-position 1) (len undo-history))
(insert undo-history (list cursor-line cursor-column (copy-recursive current-lines)))

(if (> (len undo-history) 100) (remove undo-history 0))
(set undo-history-position (- (len undo-history) 1))

(if (> *print-level* 1) (print "Undo history " undo-history "\n"))

)

(define (do-undo)
(if (> *print-level* 0) (print "Do undo " undo-history-position "\n"))
(if (and (> (len undo-history) 0) (>= undo-history-position 0))
(do
(let history undo-history[undo-history-position])
(if (> *print-level* 0) (print "Do undo " history "\n"))
(if (> *print-level* 0) (print "Buffers " buffers "\n"))
(set buffers[current-buffer-index][1] (copy-recursive history[2]))
(if (> *print-level* 0) (print "Buffers " buffers "\n"))
(set cursor-line history[0])
(set cursor-column history[1])
(set undo-history-position (- undo-history-position 1))
(show-message (string-print "New undo position " (+ undo-history-position 1)))
)
(do (visual-bell)
(show-message "No More Undo History"))
))

(define (get-current-num-lines)
(let current-lines (get-current-lines))
(len current-lines))

(define (insert-line what where)

(let current-lines (get-current-lines))

(let line-number (+ cursor-line where))

(insert current-lines (list 1 what nil) line-number)

(set cursor-line line-number)
(set cursor-column 0)
(set cursor-column-virtual cursor-column)
)

(define (first-non-whitespace-index str)
(let first-non-empty nil)
(for (i (len str))
(if (and (! first-non-empty)
     (!= str[i] 0x20)
     (!= str[i] 0xa)
     (!= str[i] 0xd))
     (set first-non-empty i))
)
first-non-empty
)

(define (trim-left str)
(let first-non-empty (first-non-whitespace-index str))
(if (and first-non-empty (> first-non-empty 0))
(substring str first-non-empty)
str))

(define (text-op delete save line-operation l1 c1 l2 c2)
(let current-lines (get-current-lines))
  (let num-lines (+ (- l2 l1) 1))
  (let saved-text (copy ""))
  (let line-offset 0)

  (if (== num-lines 1)
  ;; same line
  (do
    (let line-string (get-line l1))
    (if line-operation
    (do
    (if save (append saved-text line-string))
    (if delete (remove current-lines l1))
    )
    (do
    (if save (set saved-text (substring line-string c1 (+ c2 1))))
    (if delete (remove line-string c1 (+ c2 1)))))
  )
  ;; multiple lines
  (for (i num-lines)
    (let line-index (+ l1 line-offset i))
    (let line-string (get-line line-index))
  (print "i " i " line idx " line-index " : " line-string "\n")
  (if (and (! line-operation) (== i 0))
	(do
        (if save (do (set saved-text (substring line-string c1))
        (append saved-text "\n")
        ))
		(if delete (remove line-string c1 (len line-string)))
		)
	  (if (and (! line-operation) (== i (- num-lines 1)))
      (do
		(if save (append saved-text (substring line-string 0 (+ c2 1))))
		(if delete (do
        (remove line-string 0 (+ c2 1))
        (append (get-line l1) line-string)
        (remove current-lines line-index)
        ))
        )
        (do
        ;; whole line
        (if save
        (do
          (append saved-text line-string)
          (append saved-text "\n")))
        (if delete (do (set line-offset (- line-offset 1)) (remove current-lines line-index)))
        )
        )
  )
  (print "Saved text:" saved-text "\n")
  )
  )
  (print "Saved text:" saved-text "\n")
  (if save (set registers[0] (list (if line-operation 1 nil) saved-text)))
  )

(define (clear-selection)
(set *selection-prev* *selection*)
(set *selection* nil))

(define (enter-mode mode-num)
(if (== mode-num 0) (do (clear-selection) (set mode 0)))
(if (== mode-num 1) (do (clear-selection) (save-undo-point) (set mode 1)))
(if (== mode-num 2) (do (set mode 2)))
(if (== mode-num 3) (do (set mode 3)))
(if (== mode-num 5)
(do 
(set command-line[0] (copy ""))
(set command-line[1] 0)
(set mode 5)))
(if (== mode-num 6)
(do 
(set search-line[0] (copy ""))
(set search-line[1] 0)
(set mode 6)))
)

(define (delete-char)
(save-undo-point)
(let line-string (get-line cursor-line))
(let current-line-length (get-current-line-length))
(if (< cursor-column current-line-length)
(text-op 1 1 nil cursor-line cursor-column cursor-line cursor-column)
)
)

(define (set-cursor-position line column)
(set cursor-line line)
(set cursor-column column)
(normalize-cursor-column 0 1)
1
)

(define (operate-on-selection delete)
(save-undo-point)
(if *selection*
(do
   (let swap (not (are-sorted-positions *selection*[0] *selection*[1])))
   (let l1 *selection*[(if swap 1 0)][0])
   (let c1 *selection*[(if swap 1 0)][1])
   (let l2 *selection*[(if swap 0 1)][0])
   (let c2 *selection*[(if swap 0 1)][1])

(text-op delete 1 (== mode 3) l1 c1 l2 c2)

(set cursor-line l1)
(set-cursor-column c1)
(clear-selection)
(enter-mode 0)
)))

(define (insert-lines before-line-number string)
(let current-lines (get-current-lines))
(let lines (string-to-lines string))
(let last-line cursor-line)
(print "lines " lines "\n")
(let insert-line before-line-number)
(for (i (len lines))
(insert current-lines (list 1 lines[i]) (+ insert-line i))
(set last-line (+ last-line 1)))
last-line)

(define (insert-string line-number before-column-number string)
(let current-lines (get-current-lines))
(let lines (string-to-lines string))
(let line current-lines[line-number])
(let line-string line[1])
(let insert-line line-number)
(let last-line insert-line)
(let last-column before-column-number)
(print "insert-string: " string "\n")

(let remaining-string (substring line-string before-column-number))
(truncate line-string before-column-number)

(for (i (len lines))
(if (== i 0)
(do (append line-string lines[i])
(if (== (len lines) 1)
(do (set last-line insert-line) (set last-column (- (len line-string) 1)) (append line-string remaining-string))
)
)
(if (== i (- (len lines) 1))
(do (set last-line insert-line) (set last-column (- (len lines[i]) 1)) (insert current-lines (list 1 (string-print lines[i] remaining-string)) insert-line))
(insert current-lines (list 1 lines[i]) insert-line)
)
)
(set insert-line (+ insert-line 1))
)
(list last-line last-column) ;; return position of last inserted char (for cursor movement)
)

(define (paste after)
(save-undo-point)
(if registers[0]
(do
(let reg registers[0])
(let string reg[1])
(print "Paste: Registers " reg " " string "\n")
(if reg[0]
(do ;; line operation
(let last-line (insert-lines (if after (+ cursor-line 1) cursor-line) string))
(move-cursor-line last-line nil)
)
(do
(let last-char (insert-string cursor-line (if after (+ cursor-column 1) cursor-column) string))
(set-cursor-position last-char[0] (if after last-char[1] (+ last-char[1] 1)))
)
)
)))

(define (join-line add-space)
(let current-lines (get-current-lines))
(if (< (+ cursor-line 1) (get-current-num-lines))
(do
(let line1 current-lines[cursor-line])
(let line2 current-lines[(+ cursor-line 1)])
(let line-string2 line2[1])
(if (and add-space (> (len line-string2) 0))
(append line1[1] " "))
(append line1[1] (trim-left line-string2))
(remove current-lines (+ cursor-line 1))
)))

(define (do-search str-term start-line start-column direction)
(print "Search: " str-term "\n")
(if str-term
(do
(set *last-search-term* str-term)

(let len-str (len str-term))
(let num-lines (get-current-line-count))
(let found-pos nil)

    (let line-index start-line)
      (let column start-column)

(with-loop
    (let line-string (get-line line-index))
    (let num-chars (len line-string))
;(print "Line: " line-string " num chars " num-chars " line,col " line-index " " column "\n")

    (with-loop 

;(print "Char: " line-string " num chars " num-chars " line,col " line-index " " column "\n")

    (let current-find 1)

    (let j 0)
    (with-loop
(print "string compare: " line-string " num chars " num-chars " line,col " line-index " " column " j " j "\n")

  (if (!= str-term[j] line-string[(+ j column)])
  (set current-find nil)
  (do 
  (set j (+ j 1))
  (if (and (< j len-str) (< (+ j column) num-chars))
  (next-loop)))))

  (if (and current-find (== j len-str))
  (set found-pos (list line-index column))
(do (set column (+ column 1))
  (if (< column num-chars)
     (next-loop))))
  )

(do (set line-index (+ line-index 1)) (set column 0)
  (if (and (not found-pos) (< line-index num-lines))
     (next-loop))))
(print "Found pos " found-pos "\n")

found-pos
)))

(define (jump-to-match str-term start-line start-column direction)

(let pos (do-search str-term start-line start-column direction))
(if pos
(do
;(set-cursor-position pos[0] pos[1])
(print "Pos " pos[0] " " pos[1] "\n")
(set cursor-line pos[0])
(set cursor-column pos[1])
1
))
nil
)

(define (is-word-char c)
(or
(or
(or (and (>= c 65) (<= c 90)) (and (>= c 97) (<= c 122)))
(or (and (>= c 48) (<= c 57)) (== c 95))) ;; _
(== c 45)) ;; -
)

(define (get-word-under-cursor)
(let line (get-line cursor-line))

(let word-start nil)
(let word-end nil)

(for (i (+ cursor-column 1))
(print "i " i " " (- cursor-column i) " char " 
line[(- cursor-column i)])
(if (is-word-char line[(- cursor-column i)])
(set word-start (- cursor-column i))
(set i (+ cursor-column 1))
)
)

(for (i (- (len line) cursor-column))
(print "i " i " " (+ cursor-column i) " char " 
line[(+ cursor-column i)])
(if (is-word-char line[(+ cursor-column i)])
(set word-end (+ cursor-column i))
(set i (len line))
)
)

(print "word start end " word-start " " word-end "\n")

(if (and word-start word-end)
(substring line word-start (+ word-end 1)))
)

(define (cmd-search-word-under-cursor)
(jump-to-match (get-word-under-cursor) cursor-line cursor-column 1))

(define (cmd-search-previous)
(save-cursor-position)
(jump-to-match *last-search-term* cursor-line cursor-column 1)
)

(define (cmd-search-next)
(save-cursor-position)
(jump-to-match *last-search-term* cursor-line cursor-column 1)
)

(define (select-text l1 c1 l2 c2)
(set *selection* (list (list l1 c1) (list l2 c2))))

(define key-buffer nil)

(define (normal-input scancode key)

(let current-lines (get-current-lines))
(let current-line-length (get-current-line-length))
(let line current-lines[cursor-line])

(comment
(if key-buffer
(if (== key-buffer[0] 100)
(if (== key 100)

)) )
)

;; <return>
(if (== key 10) (move-cursor-line 1 1))
;; <space>
(if (== key 32) nil)
;; !
(if (== key 33) nil)
;; "
(if (== key 34) nil)
;; #
(if (== key 35) nil)
;; $
(if (== key 36) (move-cursor-column 100000))
;; %
(if (== key 37) (move-to-matching-brace))
;; &
(if (== key 38) nil)
;; '
(if (== key 39) nil)
;; (
(if (== key 40) nil)
;; )
(if (== key 41) nil)
;; *
(if (== key 42) (cmd-search-word-under-cursor))
;; +
(if (== key 43) nil)
;; ,
(if (== key 44) nil)
;; -
(if (== key 45) nil)
;; .
(if (== key 46) nil)
;; /
(if (== key 47) (enter-mode 6))
;; 0
(if (== key 48) (move-cursor-column -100000))
;; 1
(if (== key 49) nil)
;; 2
(if (== key 50) nil)
;; 3
(if (== key 51) nil)
;; 4
(if (== key 52) nil)
;; 5
(if (== key 53) nil)
;; 6
(if (== key 54) nil)
;; 7
(if (== key 55) nil)
;; 8
(if (== key 56) nil)
;; 9
(if (== key 57) nil)
;; :
(if (== key 58) (enter-mode 5))
;; ;
(if (== key 59) (enter-mode 5))
;; <
(if (== key 60) nil)
;; =
(if (== key 61) nil)
;; >
(if (== key 62) nil)
;; ?
(if (== key 63) nil)
;; @
(if (== key 64) nil)
;; A
(if (== key 65) (do (set cursor-column (+ current-line-length 1)) (normalize-cursor-column 1 1) (enter-mode 1)))
;; B
(if (== key 66) nil)
;; C
(if (== key 67) nil)
;; D
(if (== key 68) (do (let new-col (- cursor-column 1))
(set line[1] (substring line[1] 0 cursor-column))
(set cursor-column new-col) (normalize-cursor-column 0 1)))
;; E
(if (== key 69) nil)
;; F
(if (== key 70) nil)
;; G
(if (== key 71) (do (move-cursor-line 999999 1)))
;; H
(if (== key 72) nil)
;; I
(if (== key 73) (do (set cursor-column (first-non-whitespace-index line[1]))
(if (! cursor-column) (set cursor-column (len line[1])))
(normalize-cursor-column 1 1) (enter-mode 1)))
;; J
(if (== key 74) (do (let new-col (get-current-line-length)) (join-line 1) (set cursor-column new-col) (normalize-cursor-column 0 1)))
;; K
(if (== key 75) nil)
;; L
(if (== key 76) nil)
;; M
(if (== key 77) nil)
;; N
(if (== key 78) (cmd-search-previous))
;; O
(if (== key 79) (do (insert-line (copy "") 0) (enter-mode 1)))
;; P
(if (== key 80) (paste nil))
;; Q
(if (== key 81) nil)
;; R
(if (== key 82) nil)
;; S
(if (== key 83) nil)
;; T
(if (== key 84) nil)
;; U
(if (== key 85) nil)
;; V
(if (== key 86) (do (enter-mode 3) (select-text cursor-line cursor-column cursor-line cursor-column)))
;; W
(if (== key 87) nil)
;; X
(if (== key 88) nil)
;; Y
(if (== key 89) nil)
;; Z
(if (== key 90) nil)
;; [
(if (== key 91) nil)
;; \
(if (== key 92) nil)
;; ]
(if (== key 93) nil)
;; ^
(if (== key 94) nil)
;; _
(if (== key 95) nil)
;; `
(if (== key 96) nil)
;; a
(if (== key 97) (do (set cursor-column (+ cursor-column 1)) (normalize-cursor-column 1 1) (enter-mode 1)))
;; b
(if (== key 98) nil)
;; c
(if (== key 99) nil)
;; d
(if (== key 100) nil)
;; e
(if (== key 101) nil)
;; f
(if (== key 102) nil)
;; g
(if (== key 103) nil)
;; h
(if (== key 104) (move-cursor-column -1))
;; i
(if (== key 105) (enter-mode 1))
;; j
(if (== key 106) (move-cursor-line 1 1))
;; k
(if (== key 107) (move-cursor-line -1 1))
;; l
(if (== key 108) (move-cursor-column 1))
;; m
(if (== key 109) nil)
;; n
(if (== key 110) (cmd-search-next))
;; o
(if (== key 111) (do (insert-line (copy "") 1) (enter-mode 1)))
;; p
(if (== key 112) (paste 1))
;; q
(if (== key 113) nil)
;; r
(if (== key 114) nil)
;; s
(if (== key 115) nil)
;; t
(if (== key 116) nil)
;; u
(if (== key 117) (do (do-undo)))
;; v
(if (== key 118) (do (enter-mode 2) (select-text cursor-line cursor-column cursor-line cursor-column)))
;; w
(if (== key 119) nil)
;; x
(if (== key 120) (do (delete-char) (normalize-cursor-column 0 1)))
;; y
(if (== key 121) nil)
;; z
(if (== key 122) nil)
;; {
(if (== key 123) nil)
;; |
(if (== key 124) nil)
;; }
(if (== key 125) nil)

)

(define (insert-input scancode key)

(let current-lines (get-current-lines))
(let current-line-length (get-current-line-length))
(let line current-lines[cursor-line])
(let line-string line[1])

(if (== key 8) ;; backspace
(do
(if (> cursor-column 0)
(do 
(remove line-string (- cursor-column 1))
(set cursor-column (- cursor-column 1))
)
(if (> cursor-line 0)
(do
(set cursor-line (- cursor-line 1))
(set cursor-column 9999999)
(normalize-cursor-column 1 1)
(join-line nil)

))
)
)

(if (== key 0xa) ;; new line

(do
(let new-line-string (substring line-string cursor-column (len line-string)))
(set line[1] (substring line-string 0 cursor-column))
(insert-line new-line-string 1)
)

(if (== key 127) ;; delete
(if (< cursor-column current-line-length) (remove line-string cursor-column))


;; normal insert
(do
(insert line-string key cursor-column)
(set cursor-column (+ cursor-column 1))
)
))

))

(define (update-selection)
(if (and *selection* (is-visual-mode))
(do
(set *selection*[1][0] cursor-line)
(set *selection*[1][1] cursor-column))))

(define (selection-input scancode key)

(let current-lines (get-current-lines))
(let current-line-length (get-current-line-length))
(let line current-lines[cursor-line])

;; <return>
(if (== key 10) (move-cursor-line 1 1))
;; <space>
(if (== key 32) nil)
;; !
(if (== key 33) nil)
;; "
(if (== key 34) nil)
;; #
(if (== key 35) nil)
;; $
(if (== key 36) (move-cursor-column 100000))
;; %
(if (== key 37) (move-to-matching-brace))
;; &
(if (== key 38) nil)
;; '
(if (== key 39) nil)
;; (
(if (== key 40) nil)
;; )
(if (== key 41) nil)
;; *
(if (== key 42) nil)
;; +
(if (== key 43) nil)
;; ,
(if (== key 44) nil)
;; -
(if (== key 45) nil)
;; .
(if (== key 46) nil)
;; /
(if (== key 47) nil)
;; 0
(if (== key 48) (move-cursor-column -100000))
;; 1
(if (== key 49) nil)
;; 2
(if (== key 50) nil)
;; 3
(if (== key 51) nil)
;; 4
(if (== key 52) nil)
;; 5
(if (== key 53) nil)
;; 6
(if (== key 54) nil)
;; 7
(if (== key 55) nil)
;; 8
(if (== key 56) nil)
;; 9
(if (== key 57) nil)
;; :
(if (== key 58) (enter-mode 5))
;; ;
(if (== key 59) (enter-mode 5))
;; <
(if (== key 60) nil)
;; =
(if (== key 61) nil)
;; >
(if (== key 62) nil)
;; ?
(if (== key 63) nil)
;; @
(if (== key 64) nil)
;; A
(if (== key 65) (do (set cursor-column (+ current-line-length 1)) (normalize-cursor-column 1 1) (enter-mode 1)))
;; B
(if (== key 66) nil)
;; C
(if (== key 67) nil)
;; D
(if (== key 68) (do (let new-col (- cursor-column 1))
(set line[1] (substring line[1] 0 cursor-column))
(set cursor-column new-col) (normalize-cursor-column 0 1)))
;; E
(if (== key 69) nil)
;; F
(if (== key 70) nil)
;; G
(if (== key 71) (do (move-cursor-line 999999 1)))
;; H
(if (== key 72) nil)
;; I
(if (== key 73) (do (set cursor-column (first-non-whitespace-index line[1]))
(if (! cursor-column) (set cursor-column (len line[1])))
(normalize-cursor-column 1 1) (enter-mode 1)))
;; J
(if (== key 74) (do (let new-col (get-current-line-length)) (join-line 1) (set cursor-column new-col) (normalize-cursor-column 0 1)))
;; K
(if (== key 75) nil)
;; L
(if (== key 76) nil)
;; M
(if (== key 77) nil)
;; N
(if (== key 78) nil)
;; O
(if (== key 79) (do (insert-line (copy "") 0) (enter-mode 1)))
;; P
(if (== key 80) (paste nil))
;; Q
(if (== key 81) nil)
;; R
(if (== key 82) nil)
;; S
(if (== key 83) nil)
;; T
(if (== key 84) nil)
;; U
(if (== key 85) nil)
;; V
(if (== key 86) nil)
;; W
(if (== key 87) nil)
;; X
(if (== key 88) nil)
;; Y
(if (== key 89) nil)
;; Z
(if (== key 90) nil)
;; [
(if (== key 91) nil)
;; \
(if (== key 92) nil)
;; ]
(if (== key 93) nil)
;; ^
(if (== key 94) nil)
;; _
(if (== key 95) nil)
;; `
(if (== key 96) nil)
;; a
(if (== key 97) (do (set cursor-column (+ cursor-column 1)) (normalize-cursor-column 1 1) (enter-mode 1)))
;; b
(if (== key 98) nil)
;; c
(if (== key 99) nil)
;; d
(if (== key 100) (do (operate-on-selection 1)))
;; e
(if (== key 101) nil)
;; f
(if (== key 102) nil)
;; g
(if (== key 103) nil)
;; h
(if (== key 104) (do (move-cursor-column -1) (update-selection)))
;; i
(if (== key 105) (enter-mode 1))
;; j
(if (== key 106) (do (move-cursor-line 1 1) (update-selection)))
;; k
(if (== key 107) (do (move-cursor-line -1 1) (update-selection)))
;; l
(if (== key 108) (do (move-cursor-column 1) (update-selection)))
;; m
(if (== key 109) nil)
;; n
(if (== key 110) nil)
;; o
(if (== key 111) (do (insert-line (copy "") 1) (enter-mode 1)))
;; p
(if (== key 112) (paste 1))
;; q
(if (== key 113) nil)
;; r
(if (== key 114) nil)
;; s
(if (== key 115) nil)
;; t
(if (== key 116) nil)
;; u
(if (== key 117) nil)
;; v
(if (== key 118) nil)
;; w
(if (== key 119) nil)
;; x
(if (== key 120) (do (operate-on-selection 1)))
;; y
(if (== key 121) (do (operate-on-selection nil)))
;; z
(if (== key 122) nil)
;; {
(if (== key 123) nil)
;; |
(if (== key 124) nil)
;; }
(if (== key 125) nil)

(update-selection)
)

(define (get-mouse-state)
(let xa (make-array 1 "f4"))
(let ya (make-array 1 "f4"))

(let buttons (SDL_GetMouseState xa ya))
(list buttons xa[0] ya[0]))

(define (make-buffer name lines)
(list (copy name) lines))

(define (open-file filename)
  (if filename
  (do
  (let lines (read-file-buffer filename))
  (if lines
  (do
    (insert *tabs* (list 0 0 (len buffers) filename))
    (insert buffers (make-buffer filename lines))
    (insert view-data nil)
    (set *update-tabs* 1)
    (show-message (string-print "Opened " filename))
    )
    )
  )
  ))

(define (insert-empty-buffer)
(let filename (copy ""))
    (insert *tabs* (list 0 0 (len buffers) filename))
    (insert buffers (make-buffer filename (list (list 0 ""))))
    (insert view-data nil)
    (set *update-tabs* 1)
    )

(define (close-tab index)
(if (< index (len *tabs*))
(do
(if (== index current-buffer-index)
(if (> current-buffer-index 0)
(switch-tab (- current-buffer-index 1))
(do
(if (>= current-buffer-index (- (len buffers) 1))
(insert-empty-buffer))
(switch-tab (+ current-buffer-index 1))
)
)
)
(remove *tabs* index)
(remove view-data index)
(remove buffers index)
(set *update-tabs* 1)
)))

(define (close-current-buffer)
(close-tab current-buffer-index)
)

(define (process-command string)
(print "Command: " string "\n")

(let parts (split1 string " "))

(if (equal parts[0] "quit") (quit 0))
(if (equal parts[0] "save")
(if (== (len parts) 1)
   (write-file-buffer current-buffer-index nil)
   (do
   (write-file-buffer current-buffer-index (trim parts[1]))
   ))
)

(if (equal parts[0] "open")
(if (== (len parts) 2)
  (open-file (trim parts[1])))
  )

(if (equal parts[0] "close")
(close-current-buffer))

)

(define (command-input scancode key)

(let term (if (== mode 5) command-line search-line))

(let line-string term[0])
(let current-line-length (len line-string))

(if (== key 8) ;; backspace
(do
(if (> term[1] 0)
(do 
(remove line-string (- term[1] 1))
(set term[1] (- term[1] 1))
)
)
)

(if (== key 0xa) ;; new line

(do
(let prev-mode mode)
(enter-mode 0)
(if (== prev-mode 5)
(process-command term[0])
(jump-to-match term[0] cursor-line cursor-column 1)
)
)

(if (== key 127) ;; delete
(if (< term[1] current-line-length) (remove line-string term[1]))


;; normal insert
(do
(insert line-string key term[1])
(set term[1] (+ term[1] 1))
)
))

))


(define (calculate-mouse-line x-coord y-coord)
  (let yoff (- y-coord tabs-height))
  (int (/ (+ yoff scroll-position[0]) line-height)))

(define (calculate-mouse-column x-coord y-coord)
(let xoff (- x-coord left-text-border))
  (int (/ (+ xoff x-scroll-position[0] (* (if (is-insert-mode) 0.5 0.0) char-width)) char-width)))

(define (text-input key)

(print "text-input " key "\n")

(let scancode 0)

(if (== mode 0) (normal-input scancode key)
(if (== mode 1) (insert-input scancode key)
(if (or (== mode 2) (== mode 3)) (selection-input scancode key)
(if (== mode 5) (command-input scancode key)
(if (== mode 6) (command-input scancode key))
))))

)

(define (on-mouse-event x-coord y-coord buttons up amount)

  (let mouse-line (calculate-mouse-line x-coord y-coord))
  (let mouse-column (calculate-mouse-column x-coord y-coord))

      (let mouse-line-norm (normalize-line-number mouse-line))
      (let mouse-column-norm (normalize-column mouse-line-norm mouse-column 0))

(if mouse-drag-down
(do

(if buttons
(if (and up (== buttons 1))
(do
(set mouse-drag-down nil)
))
(do
  ;; mouse move

  (if (== mode 2)
    (do 
      (set *selection* (list mouse-drag-down-position (list mouse-line-norm mouse-column-norm)))
      (set selection-line-mode nil)

      (set cursor-line mouse-line-norm)
      (set cursor-column mouse-column-norm)
      (normalize-cursor-column 0 1)

      ;(print "Selection " *selection* "\n")
    )
    )

  (if (and (== mode 0)
           (or (!= mouse-line mouse-drag-down-position[0])
               (!= mouse-column mouse-drag-down-position[1])))
    (do 
      (enter-mode 2) ; visual mode
      (set *selection* (list mouse-drag-down-position (list mouse-line-norm mouse-column-norm)))
      (set selection-line-mode nil)
    )
    )


)
)

)

;; not in a middle of mouse selection
(if (<= y-coord tabs-height)
;; TAB area
(do
(let select-tab nil)

(if (== buttons 10)
(do
   (set *tabs-scrollpos*[2] (+ *tabs-scrollpos*[2] (* amount 30.0)))
   (set *tabs-scrollpos*[2] (limit *tabs-scrollpos*[2] 0.0
   (if (> (len *tabs*) 0) (- *tabs*[(- (len *tabs*) 1)][0] tabs-gap) 0.0) ))
))

(if (== buttons 1)
(do
(for (i (len *tabs*))
(let tab *tabs*[i])
(if (and (>= x-coord (- tab[0] *tabs-scrollpos*[0])) (< y-coord (- tab[1] *tabs-scrollpos*[0])))
(set select-tab i))
)
(if select-tab
  (switch-tab *tabs*[select-tab][2])
)
))
)

;; TEXT area
(do
(let current-lines (get-current-lines))
(if (and (== buttons 1) (! up))
(do
  (set cursor-line (normalize-line-number mouse-line))
  (set cursor-column mouse-column)
  (if (is-insert-mode)
  (normalize-cursor-column 1 1)
  (normalize-cursor-column 0 1))
  (set *selection* nil)
  (set selection-line-mode nil)
      (set mouse-drag-down (list x-coord y-coord))
      (set mouse-drag-down-position (list cursor-line cursor-column))

        )
        )

(if (== buttons 10)
(do
        (set scroll-position[2] (+ scroll-position[2] (* amount line-height)))
        (let num-of-lines (len current-lines))
        (set scroll-position[2] (limit scroll-position[2] 0.0 (* (if (> num-of-lines 0) (- num-of-lines 1) 0) line-height)))
        ))


)))
)

(define (toggle-fullscreen)
(if is-fullscreen
 (set is-fullscreen (if (> (SDL_SetWindowFullscreen window-handle 0) 0) nil 1))
 (set is-fullscreen (if (> (SDL_SetWindowFullscreen window-handle 1) 0) 1 nil))
)
)

(define (close-app)

(quit 0))

(define (on-window-size nw nh)
(set wwidth nw)
(set wheight nh)

  ;; init viewport
(glViewport 0 0 wwidth wheight)

(glMatrixMode GL_PROJECTION)
(glLoadIdentity)
(glOrtho 0.0 (* 1.0 wwidth) (* 1.0 wheight) 0.0 -100.0 100.0)

)

(define (float-to-int x)
(let positive (== 0 (& x 0x80000000)))
(let exponent (>> (& x 0x7f800000) 23))
(let mantissa (& x 0x007fffff))

;(print "Exponent " exponent " mantissa " mantissa "\n")

(if (or (!= exponent 0) (!= mantissa 0))
  (do 
  (set mantissa (| mantissa 0x00800000))
  (let shift-value (+ -23 (- exponent 127)))
  ;(print "Full mantissa " mantissa " Shift value " shift-value "\n")

  (if (< shift-value 0)
  (>> mantissa (- shift-value))
  (<< mantissa shift-value))

  )
  0))

(define (editor filename)
  (let ev-storage (make-array 80 "i4"))

  (SDL_Init SDL_INIT_VIDEO)

  (set window-handle (SDL_CreateWindow "Editor" wwidth wheight (| SDL_WINDOW_OPENGL SDL_WINDOW_RESIZABLE)))
  (set *gl-context* (SDL_GL_CreateContext window-handle))

  (init-gl-functions)

  ;(print "Opengl vendor " (string-from-c-pointer (glGetString GL_VENDOR)) "\n")
  ;(print "Opengl version " (string-from-c-pointer (glGetString GL_VERSION)) "\n")

  ;(reload-shaders)
  ;(build-geometry)

(let tex (make-array 1 "i4"))
(glGenTextures 1 tex)
(print "texture " tex[0] "\n")
(glBindTexture GL_TEXTURE_2D tex[0])
(set font-texture tex[0])
;(glTexImage2D GL_TEXTURE_2D 0 GL_RED 512 512 0 GL_LUMINANCE GL_UNSIGNED_BYTE font-texture-bytes)
;(glTexImage2D GL_TEXTURE_2D 0 GL_RED 512 512 0 GL_ALPHA GL_UNSIGNED_BYTE font-texture-bytes)
;(glTexImage2D GL_TEXTURE_2D 0 GL_RGBA 512 512 0 GL_LUMINANCE GL_UNSIGNED_BYTE font-texture-bytes)
(glTexImage2D GL_TEXTURE_2D 0 GL_RGBA 512 512 0 GL_RGBA GL_UNSIGNED_BYTE font-texture-bytes)
;(print "Error " (glGetError) "\n")
(glTexParameteri GL_TEXTURE_2D GL_TEXTURE_MIN_FILTER GL_LINEAR)
(glTexParameteri GL_TEXTURE_2D GL_TEXTURE_MAG_FILTER GL_LINEAR)
  (glBindTexture GL_TEXTURE_2D 0)

  (on-window-size wwidth wheight)

  (if (open-file filename)
  nil
  (insert-empty-buffer)
  )

  ;(open-file "t2.txt")

  (switch-tab 0)

(let ev-count 0)
(SDL_StartTextInput window-handle) ;; enables TEXT INPUT events

  (with-loop

    (SDL_PollEvent ev-storage)

    (if (== ev-storage[0] SDL_EVENT_QUIT) (quit 0))

    (if (== ev-storage[0] SDL_EVENT_WINDOW_RESIZED)
      (do 
        (let new-width ev-storage[5])
        (let new-height ev-storage[6])

        (if *print-events*
        (do
        (print "\n-----\nEvent " ev-count ":\n")
        (set ev-count (+ ev-count 1))
        (print-array ev-storage)
        (print "Window resize " new-width ", " new-height "\n")
        ))

        (on-window-size new-width new-height)

        ))

    (if (== ev-storage[0] SDL_EVENT_TEXT_INPUT)
      (do 
        (let key-code ev-storage[24])
        (if *print-events*
        (do
        (print "\n-----\nEvent " ev-count ":\n")
        (set ev-count (+ ev-count 1))
        (print-array ev-storage)
        (print "Text input " key-code " \n")
        ))
        (text-input key-code)
        ))

    (if (== ev-storage[0] SDL_EVENT_TEXT_EDITING)
      (do 
        (print "\n-----\nEvent " ev-count ":\n")
        (set ev-count (+ ev-count 1))
        (print-array ev-storage)
        (print "Text editing \n")
        ))

    (if (== ev-storage[0] SDL_EVENT_KEY_DOWN)
      (do 
        (let scancode ev-storage[6])
        (let modifiers (& ev-storage[8] 0xffff))
        (if *print-events*
        (do
		(print "\n-----\nEvent " ev-count ":\n")
		(set ev-count (+ ev-count 1))
        (print-array ev-storage)
        (print "Key down \n")
        (print "Scancode " scancode " modifier " modifiers "\n")
        ))

        (let shift-down (> (& modifiers 0x3) 0))
        (let ctrl-down (> (& modifiers 0xc0) 0))
        (let alt-down (> (& modifiers 0x300) 0))

        (if (== scancode SDL_SCANCODE_ESCAPE)
        (if (!= mode 0) (do (if (is-insert-mode) (move-cursor-column -1)) (enter-mode 0)))
        )

        (if (== scancode SDL_SCANCODE_RETURN) (text-input 0xa))

        (if (and ctrl-down (== scancode SDL_SCANCODE_Q)) (close-app))
        (if (and ctrl-down (== scancode SDL_SCANCODE_W)) (close-app))

        (if (and alt-down (>= scancode SDL_SCANCODE_1) (<= scancode SDL_SCANCODE_0)) (do (switch-tab (- scancode SDL_SCANCODE_1))))

        (if (and shift-down (== scancode SDL_SCANCODE_UP)) (set scroll-position[2] (- scroll-position[2] (* 4 line-height))))
        (if (and shift-down (== scancode SDL_SCANCODE_DOWN)) (set scroll-position[2] (+ scroll-position[2] (* 4 line-height))))

        (let current-lines (get-current-lines))
        (let num-of-lines (len current-lines))
        (set scroll-position[2] (limit scroll-position[2] 0.0 (* (if (> num-of-lines 0) (- num-of-lines 1) 0) line-height)))

        (if (== scancode SDL_SCANCODE_DELETE) (text-input 127))
        (if (== scancode SDL_SCANCODE_BACKSPACE) (text-input 8))

        (if (== scancode SDL_SCANCODE_F2) (write-file-buffer current-buffer-index nil))
        (if (== scancode SDL_SCANCODE_F11) (toggle-fullscreen))

        ))

    (if (== ev-storage[0] SDL_EVENT_MOUSE_WHEEL)
      (do 
        (let amount (- ev-storage[12]))
        (if *print-events*
        (do
    (print "\n-----\nEvent " ev-count ":\n")
    (set ev-count (+ ev-count 1))
        (print-array ev-storage)
        (print "Mouse wheel " amount "\n")
        ))

        (let mouse-state (get-mouse-state))
        (print "Mouse state " mouse-state "\n")
        (let x-coord mouse-state[1])
        (let y-coord mouse-state[2])

        (on-mouse-event x-coord y-coord 10 nil amount)
        )
    )

    (if (or (== ev-storage[0] SDL_EVENT_MOUSE_BUTTON_DOWN)
            (== ev-storage[0] SDL_EVENT_MOUSE_BUTTON_UP))
      (do 
        (let mouse-up (== ev-storage[0] SDL_EVENT_MOUSE_BUTTON_UP))
        (let buttons (& ev-storage[6] 0xff))
        (let x-coord (float-to-int ev-storage[7])) ;; float
        (let y-coord (float-to-int ev-storage[8])) ;; float
        (if *print-events*
        (do
    (print "\n-----\nEvent " ev-count ":\n")
    (set ev-count (+ ev-count 1))
        (print-array ev-storage)
        (print "Mouse button " (if mouse-up "up" "down") " x " x-coord " y " y-coord " b " buttons "\n")
        ))

        ;(let mouse-state (get-mouse-state)) (print "Mouse state " mouse-state "\n")

        (on-mouse-event x-coord y-coord buttons mouse-up nil)

        )
    )

    (if (== ev-storage[0] SDL_EVENT_MOUSE_MOTION)
      (do 
        (let buttons (& ev-storage[6] 0xff))
        (let x-coord (float-to-int ev-storage[7])) ;; float
        (let y-coord (float-to-int ev-storage[8])) ;; float
        (comment
        (if *print-events*
        (do
    (print "\n-----\nEvent " ev-count ":\n")
    (set ev-count (+ ev-count 1))
        (print-array ev-storage)
        (print "Mouse motion x " x-coord " y " y-coord " b " buttons "\n")
        ))
        )

        ;(let mouse-state (get-mouse-state)) (print "Mouse state " mouse-state "\n")

        (on-mouse-event x-coord y-coord nil nil nil)

        )
    )

        (comment
    (if (== ev-storage[0] SDL_EVENT_KEY_UP)
      (do 
        (let scancode ev-storage[6])
        (if *print-events*
        (do
        (print "\n-----\nEvent " ev-count ":\n")
        (set ev-count (+ ev-count 1))
        ;(print-array ev-storage)
        (print "Key up\n")
        (print "Scancode " scancode "\n")
        ))

        (if (== scancode SDL_SCANCODE_UP) (set keys[0] 0))
        (if (== scancode SDL_SCANCODE_DOWN) (set keys[1] 0))
        (if (== scancode SDL_SCANCODE_LEFT) (set keys[2] 0))
        (if (== scancode SDL_SCANCODE_RIGHT) (set keys[3] 0))
        ))
        )

(if *update-tabs* (do
(recalculate-tabs)
(set *update-tabs* nil)
))
    (if *scroll-into-view*
    (do

    (let cursor-y (* cursor-line line-height))

    (let scroll-offset (* 3 line-height))
    (let scroll-y0 (+ scroll-position[0] scroll-offset))
    (let scroll-y1 (- (+ scroll-y0 (get-current-view-height)) scroll-offset))

    (let scroll-pos-line (/ scroll-position[0] line-height))
    (let view-height (/ (get-current-view-height) line-height))

    ;(print "Cursor " cursor-y " " scroll-y0 " " scroll-y1 " " scroll-position[0] "\n")
    (if (< cursor-y scroll-y0)
     (set scroll-position[2] (- cursor-y scroll-offset))
      (if (> cursor-y scroll-y1)
       (set scroll-position[2] (- (+ cursor-y scroll-offset) (get-current-view-height)))
       ))
     (set *scroll-into-view* nil)
     ;(print " new " scroll-position[2] "\n")
     (set scroll-position[2] (limit scroll-position[2] 0 (get-max-scroll-position)))
    ))

    (render)
    ;(process-stdin)
    (next-loop))


  ;;(SDL_GL_DeleteContext *gl-context*)
  (SDL_DestroyWindow window-handle)
  ;(SDL_Quit)
  )

(editor "t.txt")

