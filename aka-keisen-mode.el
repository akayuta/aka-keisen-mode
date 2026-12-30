;;; aka-keisen-mode.el --- Box-drawing minor mode with rule protection -*- lexical-binding: t; -*-

;; Copyright (C) 2026 akayuta and aka-keisen-mode contributors

;; Author: aka-keisen-mode contributors
;; Version: 0.1.0
;; Package-Requires: ((emacs "28.1"))
;; Keywords: convenience, text, outlines
;; URL: https://github.com/akayuta/aka-keisen-mode
;; SPDX-License-Identifier: GPL-3.0-or-later

;; This program is free software: you can redistribute it and/or modify
;; it under the terms of the GNU General Public License as published by
;; the Free Software Foundation, either version 3 of the License, or
;; (at your option) any later version.
;;
;; This program is distributed in the hope that it will be useful,
;; but WITHOUT ANY WARRANTY; without even the implied warranty of
;; MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
;; GNU General Public License for more details.
;;
;; You should have received a copy of the GNU General Public License
;; along with this program.  If not, see <https://www.gnu.org/licenses/>.

;;; Commentary:

;; `aka-keisen-mode' provides interactive box-drawing (罫線) and viMarkdown-inspired
;; rule protection (罫線保護) for Emacs in both GUI and terminal (`emacs -nw')
;; environments.
;;
;; Key features:
;; - Draw box lines with `C-<up/down/left/right>' (automatic corners, T-junctions,
;;   crossings, and thin/thick mixed intersections).
;; - Erase box lines cleanly with `C-M-<up/down/left/right>' or
;;   `C-S-<up/down/left/right>' (automatically repairing adjacent
;;   corners/junctions without touching normal text).  `C-M-<arrow>' works out
;;   of the box in Windows Terminal and tmux without conflicting with
;;   `S-<arrow>' (`shift-select-mode' or tmux pane navigation).
;; - Full `-nw' terminal support via `C-c k' prefix bindings (`p/n/b/f' to draw,
;;   `P/N/B/F' to erase, `e' to toggle draw/erase pen for `C-<arrow>', plus
;;   `repeat-mode' support).
;; - Switchable line styles: Unicode thin (`─│┌┐'), Unicode thick (`━┃┏┓'),
;;   and ASCII (`-|+').
;; - Dynamic column-width awareness: works accurately whether Unicode box-drawing
;;   characters have width 1 or width 2 (East Asian Ambiguous Width) and when
;;   mixed with fullwidth Japanese characters.
;; - Rule protection (`aka-keisen-protect-mode'): automatically adjusts whitespace
;;   before the nearest rule character to the right when inserting or deleting
;;   text inside a box or Markdown table, keeping vertical alignment intact.
;;   Also optionally guards against accidentally deleting rule characters with
;;   Backspace or Delete.
;;
;; Usage:
;;   (require 'aka-keisen-mode)
;;   M-x aka-keisen-mode          ; Toggle box-drawing mode (auto-enables protection)
;;   M-x aka-keisen-protect-mode  ; Toggle rule protection independently

;;; Code:

(require 'cl-lib)
(require 'subr-x)

;;; Customization

(defgroup aka-keisen nil
  "Box-drawing minor mode with viMarkdown-style rule protection."
  :group 'text
  :prefix "aka-keisen-")

(defcustom aka-keisen-default-style 'thin
  "Default line style when enabling `aka-keisen-mode'.
Supported values are `thin', `thick', and `ascii'."
  :type '(choice (const :tag "Unicode thin (─│┌┐)" thin)
                 (const :tag "Unicode thick (━┃┏┓)" thick)
                 (const :tag "ASCII (-|+)" ascii))
  :group 'aka-keisen)

(defcustom aka-keisen-box-char-width 1
  "Display column width for Unicode box-drawing characters (U+2500..U+257F).
Modern terminals (Windows Terminal, WSL, xterm/UTF-8, Kitty, Alacritty) and
Markdown renderers display Unicode box-drawing characters in 1 column, whereas
Emacs under Japanese locale (`ja_JP.UTF-8') defaults them to width 2, which
causes wide gaps and TTY screen corruption in `emacs -nw'.

Set to 1 (recommended) for 1-column terminals/fonts, 2 for East Asian
ambiguous width-2 terminals/fonts, or nil to leave `char-width-table' as-is."
  :type '(choice (const :tag "1 column (Recommended for modern terminals / WSL)" 1)
                 (const :tag "2 columns (East Asian width-2 terminals/fonts)" 2)
                 (const :tag "Leave Emacs default unchanged" nil))
  :group 'aka-keisen)

(defcustom aka-keisen-auto-enable-protect t
  "When non-nil, enable `aka-keisen-protect-mode' with `aka-keisen-mode'.
Disabling `aka-keisen-mode' will then disable `aka-keisen-protect-mode' if it
was enabled automatically."
  :type 'boolean
  :group 'aka-keisen)

(defcustom aka-keisen-protect-prevent-rule-deletion t
  "When non-nil, prevent accidental deletion of rule characters.
While `aka-keisen-protect-mode' is active, Backspace and Delete will avoid
removing protected rule characters unless a region is active.  `kill-line'
\(`C-k') is left unguarded so full lines containing rules can be deleted freely."
  :type 'boolean
  :group 'aka-keisen)

(defcustom aka-keisen-protect-ascii-pipe t
  "When non-nil, treat ASCII `|' as a protected rule boundary in all styles.
This enables automatic alignment protection inside Markdown tables as well as
Unicode and ASCII boxes."
  :type 'boolean
  :group 'aka-keisen)

(defcustom aka-keisen-mode-line-language 'japanese
  "Language used for mode-line status indicators."
  :type '(choice (const :tag "Japanese ([罫線:細/保護])" japanese)
                 (const :tag "English ([Keisen:thin/P])" english))
  :group 'aka-keisen)

(defcustom aka-keisen-keymap-prefix "C-c k"
  "Prefix key for terminal-friendly (`-nw') `aka-keisen-mode' commands.
Set this before loading `aka-keisen-mode', or via `customize-set-variable'."
  :type 'string
  :group 'aka-keisen)

(defface aka-keisen-mode-line-face
  '((t :inherit mode-line-emphasis :weight bold))
  "Face used for the `aka-keisen-mode' indicator in the mode line."
  :group 'aka-keisen)

;;; Buffer-local state

(defvar aka-keisen-mode)
(defvar aka-keisen-protect-mode)

(defvar-local aka-keisen-style 'thin
  "Current box-drawing line style in this buffer (`thin', `thick', or `ascii').")

(defvar-local aka-keisen-pen 'draw
  "Current pen action for `C-<arrow>' keys (`draw' or `erase').
Toggling to `erase' lets terminal users erase with `C-<arrow>' when
`C-S-<arrow>' is unavailable.")

(defvar-local aka-keisen--protect-auto-enabled nil
  "Non-nil if `aka-keisen-protect-mode' was enabled by `aka-keisen-mode'.")

(defvar aka-keisen--inhibit-protect nil
  "Non-nil while internal `aka-keisen-mode' edits are running.")

(defvar-local aka-keisen--pending-change nil
  "Pending change info captured in `before-change-functions'.
Plist with `:beg', `:end', `:old-width', `:skip'.")

;;; Box-drawing character table
;;
;; Each Unicode box-drawing character maps to a 4-element vector [UP RIGHT DOWN LEFT]
;; where each element is 0 (none), 1 (thin), or 2 (thick).
;; We intentionally exclude U+257C..U+257F (half-heavy straight lines) because
;; their East Asian width differs from U+2500..U+254B in Japanese locales.

(defconst aka-keisen--unicode-specs
  '(;; Straight lines (thin / thick)
    (?─ . [0 1 0 1])
    (?━ . [0 2 0 2])
    (?│ . [1 0 1 0])
    (?┃ . [2 0 2 0])
    ;; Corners: DOWN + RIGHT
    (?┌ . [0 1 1 0])
    (?┍ . [0 2 1 0])
    (?┎ . [0 1 2 0])
    (?┏ . [0 2 2 0])
    ;; Corners: DOWN + LEFT
    (?┐ . [0 0 1 1])
    (?┑ . [0 0 1 2])
    (?┒ . [0 0 2 1])
    (?┓ . [0 0 2 2])
    ;; Corners: UP + RIGHT
    (?└ . [1 1 0 0])
    (?┕ . [1 2 0 0])
    (?┖ . [2 1 0 0])
    (?┗ . [2 2 0 0])
    ;; Corners: UP + LEFT
    (?┘ . [1 0 0 1])
    (?┙ . [1 0 0 2])
    (?┚ . [2 0 0 1])
    (?┛ . [2 0 0 2])
    ;; T-junctions: UP + DOWN + RIGHT
    (?├ . [1 1 1 0])
    (?┝ . [1 2 1 0])
    (?┞ . [2 1 1 0])
    (?┟ . [1 1 2 0])
    (?┠ . [2 1 2 0])
    (?┡ . [2 2 1 0])
    (?┢ . [1 2 2 0])
    (?┣ . [2 2 2 0])
    ;; T-junctions: UP + DOWN + LEFT
    (?┤ . [1 0 1 1])
    (?┥ . [1 0 1 2])
    (?┦ . [2 0 1 1])
    (?┧ . [1 0 2 1])
    (?┨ . [2 0 2 1])
    (?┩ . [2 0 1 2])
    (?┪ . [1 0 2 2])
    (?┫ . [2 0 2 2])
    ;; T-junctions: DOWN + LEFT + RIGHT
    (?┬ . [0 1 1 1])
    (?┭ . [0 1 1 2])
    (?┮ . [0 2 1 1])
    (?┯ . [0 2 1 2])
    (?┰ . [0 1 2 1])
    (?┱ . [0 1 2 2])
    (?┲ . [0 2 2 1])
    (?┳ . [0 2 2 2])
    ;; T-junctions: UP + LEFT + RIGHT
    (?┴ . [1 1 0 1])
    (?┵ . [1 1 0 2])
    (?┶ . [1 2 0 1])
    (?┷ . [1 2 0 2])
    (?┸ . [2 1 0 1])
    (?┹ . [2 1 0 2])
    (?┺ . [2 2 0 1])
    (?┻ . [2 2 0 2])
    ;; Crosses: UP + RIGHT + DOWN + LEFT
    (?┼ . [1 1 1 1])
    (?┽ . [1 1 1 2])
    (?┾ . [1 2 1 1])
    (?┿ . [1 2 1 2])
    (?╀ . [2 1 1 1])
    (?╁ . [1 1 2 1])
    (?╂ . [2 1 2 1])
    (?╃ . [2 1 1 2])
    (?╄ . [2 2 1 1])
    (?╅ . [1 1 2 2])
    (?╆ . [1 2 2 1])
    (?╇ . [2 2 1 2])
    (?╈ . [1 2 2 2])
    (?╉ . [2 1 2 2])
    (?╊ . [2 2 2 1])
    (?╋ . [2 2 2 2]))
  "Alist mapping Unicode box-drawing characters to `[UP RIGHT DOWN LEFT]' weights.")

(defconst aka-keisen--char-to-vec
  (let ((tbl (make-hash-table :test 'eql :size 80)))
    (dolist (pair aka-keisen--unicode-specs)
      (puthash (car pair) (cdr pair) tbl))
    tbl)
  "Hash table mapping Unicode box-drawing char -> `[U R D L]' vector.")

(defconst aka-keisen--vec-to-char
  (let ((tbl (make-hash-table :test 'equal :size 80)))
    (dolist (pair aka-keisen--unicode-specs)
      (puthash (cdr pair) (car pair) tbl))
    tbl)
  "Hash table mapping `[U R D L]' vector -> Unicode box-drawing char.")

(defconst aka-keisen--ascii-specs
  '((?- . [0 1 0 1])
    (?| . [1 0 1 0])
    (?+ . [1 1 1 1]))
  "Alist mapping ASCII box-drawing characters to `[UP RIGHT DOWN LEFT]' weights.")

(defun aka-keisen--unicode-box-char-p (ch)
  "Return non-nil if CH is a recognized Unicode box-drawing character."
  (and ch (gethash ch aka-keisen--char-to-vec) t))

(defun aka-keisen--ascii-box-char-p (ch)
  "Return non-nil if CH is an ASCII box-drawing character (`-', `|', `+')."
  (and ch (memq ch '(?- ?| ?+)) t))

(defun aka-keisen--char-vec (ch &optional style)
  "Return a fresh `[U R D L]' weight vector for CH in STYLE, or nil."
  (when ch
    (let ((st (or style aka-keisen-style)))
      (cond
       ((eq st 'ascii)
        (when-let* ((v (cdr (assq ch aka-keisen--ascii-specs))))
          (copy-sequence v)))
       (t
        (when-let* ((v (gethash ch aka-keisen--char-to-vec)))
          (copy-sequence v)))))))

(defun aka-keisen--any-char-vec (ch)
  "Return a fresh `[U R D L]' weight vector for any Unicode or ASCII box CH."
  (when ch
    (or (when-let* ((v (gethash ch aka-keisen--char-to-vec)))
          (copy-sequence v))
        (when-let* ((v (cdr (assq ch aka-keisen--ascii-specs))))
          (copy-sequence v)))))

(defun aka-keisen--vec-to-box-char (vec &optional style preferred-weight)
  "Convert `[U R D L]' VEC to a box-drawing character for STYLE.
Return nil if all directions are 0.  PREFERRED-WEIGHT (1 or 2) resolves
mixed opposite-direction straight lines without using width-1 half-heavy chars."
  (let ((u (aref vec 0))
        (r (aref vec 1))
        (d (aref vec 2))
        (l (aref vec 3))
        (st (or style aka-keisen-style)))
    (if (and (= u 0) (= r 0) (= d 0) (= l 0))
        nil
      (if (eq st 'ascii)
          (cond
           ((and (or (> u 0) (> d 0)) (or (> l 0) (> r 0))) ?+)
           ((or (> u 0) (> d 0)) ?|)
           (t ?-))
        ;; Unicode thin/thick:
        ;; Normalize single-arm and opposite-mixed straight lines to uniform-width chars.
        (cond
         ;; Pure horizontal (no U, no D)
         ((and (= u 0) (= d 0))
          (let ((w (cond
                    ((and (> l 0) (> r 0) (= l r)) l)
                    ((and (> l 0) (> r 0)) (or preferred-weight (max l r)))
                    ((> l 0) l)
                    (t r))))
            (if (= w 2) ?━ ?─)))
         ;; Pure vertical (no L, no R)
         ((and (= l 0) (= r 0))
          (let ((w (cond
                    ((and (> u 0) (> d 0) (= u d)) u)
                    ((and (> u 0) (> d 0)) (or preferred-weight (max u d)))
                    ((> u 0) u)
                    (t d))))
            (if (= w 2) ?┃ ?│)))
         ;; Corner, T-junction, or cross: exact lookup in table.
         (t
          (or (gethash vec aka-keisen--vec-to-char)
              ;; Fallback (should never happen for valid 0/1/2 vectors)
              (if (eq preferred-weight 2) ?╋ ?┼))))))))

(defun aka-keisen--style-weight (&optional style)
  "Return line weight (1 for thin/ascii, 2 for thick) for STYLE."
  (if (eq (or style aka-keisen-style) 'thick) 2 1))

(defun aka-keisen--apply-box-char-width (&optional width)
  "Configure buffer-local `char-width-table' for U+2500..U+257F to WIDTH.
When WIDTH is nil, uses `aka-keisen-box-char-width'.  Does nothing if the
effective width is nil."
  (let ((w (or width aka-keisen-box-char-width)))
    (when (and w (/= (char-width ?─) w))
      (let ((cwt (copy-sequence char-width-table)))
        (set-char-table-range cwt (cons #x2500 #x257f) w)
        (setq-local char-width-table cwt))
      (when (and (not noninteractive) (not (display-graphic-p)))
        (redraw-display)))))

(defun aka-keisen-toggle-box-char-width ()
  "Toggle buffer-local display width of Unicode box characters between 1 and 2.
Use this if your terminal or font displays `─' in 2 columns instead of 1."
  (interactive)
  (let ((new-w (if (= (char-width ?─) 1) 2 1)))
    (aka-keisen--apply-box-char-width new-w)
    (force-mode-line-update)
    (message "Keisen box char width: %d" new-w)))

(defun aka-keisen-setup-gui-box-font (&optional family)
  "Assign monospace font FAMILY to Unicode box-drawing chars (U+2500..U+257F).
When called interactively, prompts for FAMILY (defaulting to the current
`default' face family, or \"Cascadia Mono\" / \"Consolas\" on Windows).
This fixes GUI alignment when CJK fallback fonts render `─' at double width."
  (interactive
   (let* ((def (face-attribute 'default :family nil t))
          (candidates (delq nil (delete-dups
                                 (list def "Cascadia Mono" "Consolas"
                                       "Bizin Gothic" "HackGen" "PlemolJP"
                                       "DejaVu Sans Mono")))))
     (list (completing-read
            (format "Font family for box chars (default %s): " (or def "Consolas"))
            candidates nil nil nil nil (or def "Consolas")))))
  (unless (display-graphic-p)
    (user-error "Fontset configuration only applies to GUI Emacs frames"))
  (let ((fam (or family (face-attribute 'default :family nil t))))
    (set-fontset-font t '(#x2500 . #x257f) (font-spec :family fam))
    (redraw-display)
    (message "Keisen: mapped U+2500..U+257F to font family `%s'" fam)))

(defun aka-keisen-check-font-width ()
  "Report logical (`char-width') and GUI pixel widths of space, `─', and `あ'.
Helps diagnose font-fallback misalignment in Windows/GUI Emacs."
  (interactive)
  (let ((cw-sp (char-width ?\s))
        (cw-h (char-width ?─))
        (cw-jp (char-width ?あ)))
    (if (and (display-graphic-p) (fboundp 'string-pixel-width))
        (let* ((px-sp (string-pixel-width " "))
               (px-h (string-pixel-width "─"))
               (px-v (string-pixel-width "│"))
               (px-jp (string-pixel-width "あ"))
               (hint (cond
                      ((= px-h px-sp) "OK (1:1 aligned with ASCII space)")
                      ((and (= cw-h 1) (= px-h (* 2 px-sp)))
                       "MISMATCH: font draws ─ at 2x width while char-width=1! Run M-x aka-keisen-setup-gui-box-font or C-c k w")
                      (t "MISMATCH: box font width differs from space; run M-x aka-keisen-setup-gui-box-font"))))
          (message "Keisen font check: char-width(sp=%d ─=%d あ=%d) pixel(sp=%d ─=%d │=%d あ=%d) -> %s"
                   cw-sp cw-h cw-jp px-sp px-h px-v px-jp hint))
      (message "Keisen width check (TTY): char-width(sp=%d ─=%d あ=%d)"
               cw-sp cw-h cw-jp))))

(defun aka-keisen--style-width (&optional style)
  "Return visual column width of box-drawing characters for STYLE."
  (let ((st (or style aka-keisen-style)))
    (if (eq st 'ascii)
        1
      (max 1 (char-width ?─)))))

(defun aka-keisen--dir-index (dir)
  "Return vector index (0=up, 1=right, 2=down, 3=left) for DIR."
  (pcase dir
    ('up 0)
    ('right 1)
    ('down 2)
    ('left 3)
    (_ (error "Invalid direction: %S" dir))))

(defun aka-keisen--opposite-dir (dir)
  "Return the opposite direction of DIR."
  (pcase dir
    ('up 'down)
    ('down 'up)
    ('left 'right)
    ('right 'left)
    (_ (error "Invalid direction: %S" dir))))

;;; Column-safe buffer primitives

(defun aka-keisen--goto-line-exact (line)
  "Move to beginning of 1-based LINE if it exists; return non-nil on success."
  (when (>= line 1)
    (goto-char (point-min))
    (let ((rem (forward-line (1- line))))
      (and (= rem 0)
           (or (= line 1) (bolp))))))

(defun aka-keisen--ensure-line (line)
  "Move to beginning of 1-based LINE, appending newlines if needed."
  (goto-char (point-min))
  (let ((rem (forward-line (1- line))))
    (when (or (> rem 0) (and (> line 1) (not (bolp))))
      (let ((need (+ rem (if (and (> line 1) (not (bolp))) 1 0))))
        (goto-char (point-max))
        (insert (make-string need ?\n))))
    (beginning-of-line)))

(defun aka-keisen--line-exists-p (line)
  "Return non-nil if 1-based LINE exists in the current buffer."
  (save-excursion
    (aka-keisen--goto-line-exact line)))

(defun aka-keisen--char-at (line col)
  "Return the character starting exactly at (LINE, COL), or nil.
Does not modify the buffer."
  (when (and (>= line 1) (>= col 0))
    (save-excursion
      (when (aka-keisen--goto-line-exact line)
        (move-to-column col)
        (when (and (= (current-column) col) (not (eolp)))
          (char-after))))))

(defun aka-keisen--char-ending-at (line col)
  "Return the character ending immediately at (LINE, COL), or nil.
Does not modify the buffer."
  (when (and (>= line 1) (> col 0))
    (save-excursion
      (when (aka-keisen--goto-line-exact line)
        (move-to-column col)
        (when (and (= (current-column) col) (not (bolp)))
          (char-before))))))

(defun aka-keisen--untabify-current-line ()
  "Expand tabs on the current line to spaces."
  (save-excursion
    (let ((beg (line-beginning-position))
          (end (line-end-position)))
      (when (save-excursion
              (goto-char beg)
              (search-forward "\t" end t))
        (untabify beg end)))))

(defun aka-keisen--replace-columns (line col width str)
  "On 1-based LINE, replace visual column range [COL, COL+WIDTH) with STR.
Preserves exact visual column alignment of all characters to the right of
COL+WIDTH, splitting fullwidth characters into spaces when partially overlapped.
Leaves point at (LINE, COL)."
  (aka-keisen--ensure-line line)
  (aka-keisen--untabify-current-line)
  (let* ((end-col (+ col width))
         (indent-tabs-mode nil)
         p1 c1 p2 c2)
    ;; Locate start boundary c1 <= col
    (move-to-column col)
    (cond
     ((and (eolp) (< (current-column) col))
      (insert (make-string (- col (current-column)) ?\s))
      (setq p1 (point) c1 col))
     ((> (current-column) col)
      ;; Landed past a multi-column char that spans col
      (backward-char 1)
      (setq p1 (point) c1 (current-column)))
     (t
      (setq p1 (point) c1 col)))
    ;; Locate end boundary c2 >= end-col (or EOL)
    (move-to-column end-col)
    (setq p2 (point) c2 (current-column))
    ;; Build replacement preserving exact column boundaries
    (let ((prefix (if (> col c1) (make-string (- col c1) ?\s) ""))
          (suffix (if (> c2 end-col) (make-string (- c2 end-col) ?\s) "")))
      (goto-char p1)
      (delete-region p1 p2)
      (insert prefix str suffix))
    (move-to-column col)))

(defun aka-keisen--goto-cell (line col &optional pad)
  "Move point to (LINE, COL).  If PAD is non-nil, create lines/spaces as needed."
  (if pad
      (progn
        (aka-keisen--ensure-line line)
        (aka-keisen--untabify-current-line)
        (let ((indent-tabs-mode nil))
          (move-to-column col t)))
    (when (aka-keisen--goto-line-exact line)
      (move-to-column col))))

;;; Neighbor-aware active connection analysis

(defun aka-keisen--active-vec (line col &optional style)
  "Compute active `[U R D L]' connections of the box char at (LINE, COL).
A direction is active only if BOTH the cell itself has that arm AND the
adjacent neighbor in that direction has the opposing arm.
STYLE restricts which box-char family is considered; if nil, accepts any."
  (let* ((ch (aka-keisen--char-at line col))
         (vec (if style
                  (aka-keisen--char-vec ch style)
                (aka-keisen--any-char-vec ch))))
    (if (null vec)
        (vector 0 0 0 0)
      (let* ((w (max 1 (char-width ch)))
             (res (vector 0 0 0 0))
             ;; UP neighbor: (line - 1, col)
             (up-ch (aka-keisen--char-at (1- line) col))
             (up-v (if style (aka-keisen--char-vec up-ch style) (aka-keisen--any-char-vec up-ch)))
             ;; DOWN neighbor: (line + 1, col)
             (dn-ch (aka-keisen--char-at (1+ line) col))
             (dn-v (if style (aka-keisen--char-vec dn-ch style) (aka-keisen--any-char-vec dn-ch)))
             ;; LEFT neighbor: char ending at col
             (lt-ch (aka-keisen--char-ending-at line col))
             (lt-v (if style (aka-keisen--char-vec lt-ch style) (aka-keisen--any-char-vec lt-ch)))
             ;; RIGHT neighbor: char starting at col + w
             (rt-ch (aka-keisen--char-at line (+ col w)))
             (rt-v (if style (aka-keisen--char-vec rt-ch style) (aka-keisen--any-char-vec rt-ch))))
        (when (and (> (aref vec 0) 0) up-v (> (aref up-v 2) 0))
          (aset res 0 (aref vec 0)))
        (when (and (> (aref vec 1) 0) rt-v (> (aref rt-v 3) 0))
          (aset res 1 (aref vec 1)))
        (when (and (> (aref vec 2) 0) dn-v (> (aref dn-v 0) 0))
          (aset res 2 (aref vec 2)))
        (when (and (> (aref vec 3) 0) lt-v (> (aref lt-v 1) 0))
          (aset res 3 (aref vec 3)))
        res))))

(defun aka-keisen--dest-cell (line col dir step)
  "Return `(DEST-LINE . DEST-COL)' from (LINE, COL) in DIR by STEP, or nil if OOB."
  (pcase dir
    ('up    (when (> line 1) (cons (1- line) col)))
    ('down  (cons (1+ line) col))
    ('left  (when (>= col step) (cons line (- col step))))
    ('right (cons line (+ col step)))
    (_ nil)))

;;; Drawing and erasing engine

(defun aka-keisen--draw-step (dir)
  "Draw one box-drawing segment from point in direction DIR and move point."
  (let* ((aka-keisen--inhibit-protect t)
         (style aka-keisen-style)
         (weight (aka-keisen--style-weight style))
         (step (aka-keisen--style-width style))
         (line (line-number-at-pos))
         (col (current-column))
         (dest (aka-keisen--dest-cell line col dir step)))
    (if (null dest)
        (message "Keisen: boundary reached")
      (let* ((dline (car dest))
             (dcol (cdr dest))
             (dir-idx (aka-keisen--dir-index dir))
             (opp-idx (aka-keisen--dir-index (aka-keisen--opposite-dir dir)))
             ;; Compute active connections BEFORE mutating buffer
             (vec-a (aka-keisen--active-vec line col style))
             (vec-b (if (aka-keisen--line-exists-p dline)
                        (aka-keisen--active-vec dline dcol style)
                      (vector 0 0 0 0))))
        ;; Connect A -> B
        (aset vec-a dir-idx weight)
        (aset vec-b opp-idx weight)
        (let ((ch-a (aka-keisen--vec-to-box-char vec-a style weight))
              (ch-b (aka-keisen--vec-to-box-char vec-b style weight)))
          ;; Write A then B (if on same line, column-safe replace keeps positions exact)
          (aka-keisen--replace-columns line col step (char-to-string ch-a))
          (aka-keisen--replace-columns dline dcol step (char-to-string ch-b))
          (aka-keisen--goto-cell dline dcol nil))))))

(defun aka-keisen--erase-step (dir)
  "Erase one box-drawing segment from point in direction DIR and move point.
Non-box characters are left untouched."
  (let* ((aka-keisen--inhibit-protect t)
         (line (line-number-at-pos))
         (col (current-column))
         (ch-a (aka-keisen--char-at line col))
         (a-is-unicode (aka-keisen--unicode-box-char-p ch-a))
         (a-is-ascii (aka-keisen--ascii-box-char-p ch-a))
         ;; Determine step width: match existing box char at A, or active style
         (step (cond
                (a-is-unicode (max 1 (char-width ch-a)))
                (a-is-ascii 1)
                (t (aka-keisen--style-width aka-keisen-style))))
         (dest (aka-keisen--dest-cell line col dir step)))
    (if (null dest)
        (message "Keisen: boundary reached")
      (let* ((dline (car dest))
             (dcol (cdr dest))
             (ch-b (aka-keisen--char-at dline dcol))
             (b-is-unicode (aka-keisen--unicode-box-char-p ch-b))
             (b-is-ascii (aka-keisen--ascii-box-char-p ch-b))
             (dir-idx (aka-keisen--dir-index dir))
             (opp-idx (aka-keisen--dir-index (aka-keisen--opposite-dir dir)))
             (style-a (cond (a-is-unicode 'thin) (a-is-ascii 'ascii) (t nil)))
             (style-b (cond (b-is-unicode 'thin) (b-is-ascii 'ascii) (t nil)))
             (vec-a (when style-a (aka-keisen--active-vec line col style-a)))
             (vec-b (when style-b (aka-keisen--active-vec dline dcol style-b))))
        ;; Remove connection A <-> B
        (when vec-a
          (aset vec-a dir-idx 0)
          (let* ((w-a (max 1 (char-width ch-a)))
                 (new-a (aka-keisen--vec-to-box-char vec-a style-a))
                 (str-a (if new-a
                            (char-to-string new-a)
                          (make-string w-a ?\s))))
            (aka-keisen--replace-columns line col w-a str-a)))
        (when vec-b
          (aset vec-b opp-idx 0)
          (let* ((w-b (max 1 (char-width ch-b)))
                 (new-b (aka-keisen--vec-to-box-char vec-b style-b))
                 (str-b (if new-b
                            (char-to-string new-b)
                          (make-string w-b ?\s))))
            (aka-keisen--replace-columns dline dcol w-b str-b)))
        (if (aka-keisen--line-exists-p dline)
            (aka-keisen--goto-cell dline dcol nil)
          (aka-keisen--goto-cell line col nil))))))

;;; Interactive drawing & erasing commands

(defun aka-keisen-draw-up (&optional n)
  "Draw a box line upward N steps (default 1)."
  (interactive "p")
  (dotimes (_ (or n 1))
    (aka-keisen--draw-step 'up)))

(defun aka-keisen-draw-down (&optional n)
  "Draw a box line downward N steps (default 1)."
  (interactive "p")
  (dotimes (_ (or n 1))
    (aka-keisen--draw-step 'down)))

(defun aka-keisen-draw-left (&optional n)
  "Draw a box line leftward N steps (default 1)."
  (interactive "p")
  (dotimes (_ (or n 1))
    (aka-keisen--draw-step 'left)))

(defun aka-keisen-draw-right (&optional n)
  "Draw a box line rightward N steps (default 1)."
  (interactive "p")
  (dotimes (_ (or n 1))
    (aka-keisen--draw-step 'right)))

(defun aka-keisen-erase-up (&optional n)
  "Erase a box line upward N steps (default 1)."
  (interactive "p")
  (dotimes (_ (or n 1))
    (aka-keisen--erase-step 'up)))

(defun aka-keisen-erase-down (&optional n)
  "Erase a box line downward N steps (default 1)."
  (interactive "p")
  (dotimes (_ (or n 1))
    (aka-keisen--erase-step 'down)))

(defun aka-keisen-erase-left (&optional n)
  "Erase a box line leftward N steps (default 1)."
  (interactive "p")
  (dotimes (_ (or n 1))
    (aka-keisen--erase-step 'left)))

(defun aka-keisen-erase-right (&optional n)
  "Erase a box line rightward N steps (default 1)."
  (interactive "p")
  (dotimes (_ (or n 1))
    (aka-keisen--erase-step 'right)))

(defun aka-keisen-arrow-up (&optional n)
  "Draw or erase upward N steps according to `aka-keisen-pen'."
  (interactive "p")
  (if (eq aka-keisen-pen 'erase)
      (aka-keisen-erase-up n)
    (aka-keisen-draw-up n)))

(defun aka-keisen-arrow-down (&optional n)
  "Draw or erase downward N steps according to `aka-keisen-pen'."
  (interactive "p")
  (if (eq aka-keisen-pen 'erase)
      (aka-keisen-erase-down n)
    (aka-keisen-draw-down n)))

(defun aka-keisen-arrow-left (&optional n)
  "Draw or erase leftward N steps according to `aka-keisen-pen'."
  (interactive "p")
  (if (eq aka-keisen-pen 'erase)
      (aka-keisen-erase-left n)
    (aka-keisen-draw-left n)))

(defun aka-keisen-arrow-right (&optional n)
  "Draw or erase rightward N steps according to `aka-keisen-pen'."
  (interactive "p")
  (if (eq aka-keisen-pen 'erase)
      (aka-keisen-erase-right n)
    (aka-keisen-draw-right n)))

(defun aka-keisen-draw-box (width height)
  "Draw a box of WIDTH horizontal steps and HEIGHT vertical steps from point."
  (interactive "nBox width (steps >= 1): \nnBox height (lines >= 1): ")
  (when (or (< width 1) (< height 1))
    (user-error "Box width and height must be at least 1"))
  (dotimes (_ width) (aka-keisen--draw-step 'right))
  (dotimes (_ height) (aka-keisen--draw-step 'down))
  (dotimes (_ width) (aka-keisen--draw-step 'left))
  (dotimes (_ height) (aka-keisen--draw-step 'up)))

;;; Style and pen switching

(defun aka-keisen-set-style (style)
  "Set the current buffer's box-drawing style to STYLE (`thin', `thick', `ascii')."
  (interactive
   (list (intern (completing-read "Keisen style: " '("thin" "thick" "ascii") nil t))))
  (unless (memq style '(thin thick ascii))
    (user-error "Unknown keisen style: %S" style))
  (setq aka-keisen-style style)
  (force-mode-line-update)
  (message "Keisen style: %s" style))

(defun aka-keisen-cycle-style ()
  "Cycle through box-drawing styles: `thin' -> `thick' -> `ascii'."
  (interactive)
  (aka-keisen-set-style
   (pcase aka-keisen-style
     ('thin 'thick)
     ('thick 'ascii)
     (_ 'thin))))

(defun aka-keisen-set-style-thin ()
  "Switch to Unicode thin box-drawing style."
  (interactive)
  (aka-keisen-set-style 'thin))

(defun aka-keisen-set-style-thick ()
  "Switch to Unicode thick box-drawing style."
  (interactive)
  (aka-keisen-set-style 'thick))

(defun aka-keisen-set-style-ascii ()
  "Switch to ASCII box-drawing style."
  (interactive)
  (aka-keisen-set-style 'ascii))

(defun aka-keisen-toggle-pen ()
  "Toggle `C-<arrow>' pen between `draw' and `erase'.
Useful in terminals (`-nw') where `C-S-<arrow>' is not forwarded."
  (interactive)
  (setq aka-keisen-pen (if (eq aka-keisen-pen 'erase) 'draw 'erase))
  (force-mode-line-update)
  (message "Keisen pen: %s" aka-keisen-pen))

(defun aka-keisen-toggle-prevent-rule-deletion ()
  "Toggle accidental deletion prevention for protected rule characters."
  (interactive)
  (setq-local aka-keisen-protect-prevent-rule-deletion
              (not aka-keisen-protect-prevent-rule-deletion))
  (message "Keisen rule deletion guard: %s"
           (if aka-keisen-protect-prevent-rule-deletion "ON" "OFF")))

;;; Rule Protection Algorithm (viMarkdown-compatible 罫線保護)

(defun aka-keisen--protected-rule-char-p (ch)
  "Return non-nil if CH is treated as a protected rule boundary."
  (and ch
       (or (aka-keisen--unicode-box-char-p ch)
           (and aka-keisen-protect-ascii-pipe (eql ch ?|))
           (and (eq aka-keisen-style 'ascii) (eql ch ?+)))))

(defun aka-keisen--string-has-rule-char-p (str)
  "Return non-nil if STR contains any protected rule character."
  (cl-some #'aka-keisen--protected-rule-char-p str))

(defun aka-keisen--ime-composing-p ()
  "Return non-nil if an Emacs input method is currently in preedit/conversion."
  (or (bound-and-true-p quail-converting)
      (and (boundp 'mozc-preedit-overlay)
           mozc-preedit-overlay
           (overlay-buffer mozc-preedit-overlay))
      (bound-and-true-p skk-henkan-mode)
      (bound-and-true-p isearch-mode)))

(defun aka-keisen--find-next-rule-on-line (from-pos)
  "Return buffer position of the nearest protected rule char from FROM-POS on line.
Return nil if none exists before end of line."
  (save-excursion
    (goto-char from-pos)
    (let ((eol (line-end-position))
          found)
      (while (and (< (point) eol) (not found))
        (if (aka-keisen--protected-rule-char-p (char-after))
            (setq found (point))
          (forward-char 1)))
      found)))

(defun aka-keisen--shrink-spaces-before (limit-pos rule-pos need-width)
  "Remove up to NEED-WIDTH columns of whitespace right before RULE-POS.
Only deletes consecutive ASCII spaces (` ') or fullwidth spaces (`　')
strictly within [LIMIT-POS, RULE-POS).  If a fullwidth space (`　', width 2)
would overshoot by 1 column, replaces it with a single ASCII space."
  (let ((rem need-width)
        (cur rule-pos))
    (while (and (> rem 0) (> cur limit-pos))
      (let* ((ch (char-before cur))
             (is-space (or (eql ch ?\s) (eql ch ?　))))
        (if (not is-space)
            (setq cur limit-pos) ; stop at non-space
          (let ((cw (char-width ch)))
            (cond
             ((<= cw rem)
              (delete-region (1- cur) cur)
              (setq cur (1- cur)
                    rem (- rem cw)))
             ((and (= cw 2) (= rem 1))
              ;; Split fullwidth space into 1 ASCII space to match exact column
              (delete-region (1- cur) cur)
              (goto-char (1- cur))
              (insert " ")
              (setq rem 0))
             (t
              (setq cur limit-pos)))))))))

(defun aka-keisen--protect-adjust-line (pos delta)
  "Adjust whitespace before the nearest rule to the right of POS by DELTA columns.
DELTA > 0 removes up to DELTA columns of padding before the rule.
DELTA < 0 inserts (- DELTA) ASCII spaces before the rule.
Preserves point accurately, including when point is right before the rule."
  (when (/= delta 0)
    (let ((rule-pos (aka-keisen--find-next-rule-on-line pos)))
      (when rule-pos
        (let ((aka-keisen--inhibit-protect t)
              (orig-pt (point)))
          (cond
           ((> delta 0)
            (aka-keisen--shrink-spaces-before pos rule-pos delta)
            (goto-char (min orig-pt (point-max))))
           ((< delta 0)
            (goto-char rule-pos)
            (insert (make-string (- delta) ?\s))
            ;; Keep point BEFORE newly inserted spaces if point was <= rule-pos
            (goto-char orig-pt))))))))

(defun aka-keisen--before-change (beg end)
  "Capture pre-edit width between BEG and END for `aka-keisen-protect-mode'."
  (if (or aka-keisen--inhibit-protect
          undo-in-progress
          (aka-keisen--ime-composing-p))
      (setq aka-keisen--pending-change '(:skip t))
    (let* ((old-str (buffer-substring-no-properties beg end))
           (multiline (string-search "\n" old-str))
           (has-rule (aka-keisen--string-has-rule-char-p old-str)))
      (setq aka-keisen--pending-change
            (list :beg beg
                  :end end
                  :old-width (if (or multiline has-rule) 0 (string-width old-str))
                  :skip (or multiline has-rule))))))

(defun aka-keisen--after-change (beg end _old-len)
  "Adjust right-side rule padding after single-line edits between BEG and END."
  (let ((info aka-keisen--pending-change))
    (setq aka-keisen--pending-change nil)
    (when (and info
               (not (plist-get info :skip))
               (not aka-keisen--inhibit-protect)
               (not undo-in-progress)
               (not (aka-keisen--ime-composing-p)))
      (let ((new-str (buffer-substring-no-properties beg end)))
        (unless (or (string-search "\n" new-str)
                    (aka-keisen--string-has-rule-char-p new-str))
          (let* ((old-w (plist-get info :old-width))
                 (new-w (string-width new-str))
                 (delta (- new-w old-w)))
            (when (/= delta 0)
              (aka-keisen--protect-adjust-line end delta))))))))

;;; Accidental rule deletion guards

(defun aka-keisen-protect-delete-backward (&optional n killflag)
  "Delete N characters backward while guarding protected rule characters.
Passes KILLFLAG through to `backward-delete-char-untabify'."
  (interactive "*p\nP")
  (if (or (not aka-keisen-protect-mode)
          (not aka-keisen-protect-prevent-rule-deletion)
          (use-region-p)
          killflag)
      (backward-delete-char-untabify (or n 1) killflag)
    (let ((count (or n 1))
          (blocked nil))
      (if (< count 0)
          (aka-keisen-protect-delete-forward (- count))
        (dotimes (_ count)
          (unless blocked
            (if (and (not (bobp))
                     (aka-keisen--protected-rule-char-p (char-before)))
                (progn
                  (setq blocked t)
                  (message "Keisen: rule protected (use C-M-<arrow> or C-S-<arrow> to erase, C-c k t to toggle)"))
              (backward-delete-char-untabify 1))))))))

(defun aka-keisen-protect-delete-forward (&optional n killflag)
  "Delete N characters forward while guarding protected rule characters.
Passes KILLFLAG through to `delete-char'."
  (interactive "*p\nP")
  (if (or (not aka-keisen-protect-mode)
          (not aka-keisen-protect-prevent-rule-deletion)
          (use-region-p)
          killflag)
      (delete-char (or n 1) killflag)
    (let ((count (or n 1))
          (blocked nil))
      (if (< count 0)
          (aka-keisen-protect-delete-backward (- count))
        (dotimes (_ count)
          (unless blocked
            (if (and (not (eobp))
                     (aka-keisen--protected-rule-char-p (char-after)))
                (progn
                  (setq blocked t)
                  (message "Keisen: rule protected (use C-M-<arrow> or C-S-<arrow> to erase, C-c k t to toggle)"))
              (delete-char 1))))))))

;;; Mode-line formatting

(defun aka-keisen--mode-line-lighter ()
  "Return propertized mode-line indicator for `aka-keisen-mode'."
  (let* ((jp (eq aka-keisen-mode-line-language 'japanese))
         (st (pcase aka-keisen-style
               ('thin  (if jp "細" "thin"))
               ('thick (if jp "太" "thick"))
               ('ascii "ASCII")
               (_ "?")))
         (pen (when (eq aka-keisen-pen 'erase)
                (if jp "/消去" "/erase")))
         (prot (when aka-keisen-protect-mode
                 (if jp "/保護" "/P")))
         (label (if jp
                    (format " [罫線:%s%s%s]" st (or pen "") (or prot ""))
                  (format " [Keisen:%s%s%s]" st (or pen "") (or prot "")))))
    (propertize label 'face 'aka-keisen-mode-line-face)))

(defun aka-keisen--protect-mode-line-lighter ()
  "Return mode-line indicator when `aka-keisen-protect-mode' is standalone."
  (unless aka-keisen-mode
    (let ((label (if (eq aka-keisen-mode-line-language 'japanese)
                     " [罫線保護]"
                   " [Keisen-P]")))
      (propertize label 'face 'aka-keisen-mode-line-face))))

;;; Help

(defun aka-keisen-help ()
  "Display a concise summary of `aka-keisen-mode' keybindings in the echo area."
  (interactive)
  (message
   "Keisen [%s/%s/保護:%s] Draw: C-矢印 or %s p/n/b/f | Erase: C-M-矢印 / C-S-矢印 or %s P/N/B/F | Pen:%s e | Style:%s s | Protect:%s t | Box:%s x"
   aka-keisen-style
   aka-keisen-pen
   (if aka-keisen-protect-mode "ON" "OFF")
   aka-keisen-keymap-prefix
   aka-keisen-keymap-prefix
   aka-keisen-keymap-prefix
   aka-keisen-keymap-prefix
   aka-keisen-keymap-prefix
   aka-keisen-keymap-prefix))

;;; Keymaps and repeat-mode integration

(defvar aka-keisen-prefix-map
  (let ((map (make-sparse-keymap)))
    ;; Terminal-friendly (-nw) draw commands
    (define-key map (kbd "p") #'aka-keisen-draw-up)
    (define-key map (kbd "n") #'aka-keisen-draw-down)
    (define-key map (kbd "b") #'aka-keisen-draw-left)
    (define-key map (kbd "f") #'aka-keisen-draw-right)
    (define-key map (kbd "<up>") #'aka-keisen-draw-up)
    (define-key map (kbd "<down>") #'aka-keisen-draw-down)
    (define-key map (kbd "<left>") #'aka-keisen-draw-left)
    (define-key map (kbd "<right>") #'aka-keisen-draw-right)
    ;; Terminal-friendly (-nw) erase commands
    (define-key map (kbd "P") #'aka-keisen-erase-up)
    (define-key map (kbd "N") #'aka-keisen-erase-down)
    (define-key map (kbd "B") #'aka-keisen-erase-left)
    (define-key map (kbd "F") #'aka-keisen-erase-right)
    (define-key map (kbd "S-<up>") #'aka-keisen-erase-up)
    (define-key map (kbd "S-<down>") #'aka-keisen-erase-down)
    (define-key map (kbd "S-<left>") #'aka-keisen-erase-left)
    (define-key map (kbd "S-<right>") #'aka-keisen-erase-right)
    ;; Mode controls & utilities
    (define-key map (kbd "e") #'aka-keisen-toggle-pen)
    (define-key map (kbd "s") #'aka-keisen-cycle-style)
    (define-key map (kbd "1") #'aka-keisen-set-style-thin)
    (define-key map (kbd "2") #'aka-keisen-set-style-thick)
    (define-key map (kbd "3") #'aka-keisen-set-style-ascii)
    (define-key map (kbd "t") #'aka-keisen-protect-mode)
    (define-key map (kbd "d") #'aka-keisen-toggle-prevent-rule-deletion)
    (define-key map (kbd "w") #'aka-keisen-toggle-box-char-width)
    (define-key map (kbd "x") #'aka-keisen-draw-box)
    (define-key map (kbd "k") #'aka-keisen-mode)
    (define-key map (kbd "?") #'aka-keisen-help)
    map)
  "Prefix keymap for `aka-keisen-mode' commands (friendly to `emacs -nw').")

(defvar aka-keisen-repeat-map
  (let ((map (make-sparse-keymap)))
    (define-key map (kbd "p") #'aka-keisen-draw-up)
    (define-key map (kbd "n") #'aka-keisen-draw-down)
    (define-key map (kbd "b") #'aka-keisen-draw-left)
    (define-key map (kbd "f") #'aka-keisen-draw-right)
    (define-key map (kbd "<up>") #'aka-keisen-draw-up)
    (define-key map (kbd "<down>") #'aka-keisen-draw-down)
    (define-key map (kbd "<left>") #'aka-keisen-draw-left)
    (define-key map (kbd "<right>") #'aka-keisen-draw-right)
    (define-key map (kbd "P") #'aka-keisen-erase-up)
    (define-key map (kbd "N") #'aka-keisen-erase-down)
    (define-key map (kbd "B") #'aka-keisen-erase-left)
    (define-key map (kbd "F") #'aka-keisen-erase-right)
    (define-key map (kbd "S-<up>") #'aka-keisen-erase-up)
    (define-key map (kbd "S-<down>") #'aka-keisen-erase-down)
    (define-key map (kbd "S-<left>") #'aka-keisen-erase-left)
    (define-key map (kbd "S-<right>") #'aka-keisen-erase-right)
    (define-key map (kbd "s") #'aka-keisen-cycle-style)
    (define-key map (kbd "e") #'aka-keisen-toggle-pen)
    map)
  "Repeat keymap for `repeat-mode' continuous drawing and erasing in `-nw'.")

(dolist (cmd '(aka-keisen-draw-up aka-keisen-draw-down aka-keisen-draw-left aka-keisen-draw-right
               aka-keisen-erase-up aka-keisen-erase-down aka-keisen-erase-left aka-keisen-erase-right))
  (put cmd 'repeat-map 'aka-keisen-repeat-map))

(defvar aka-keisen-protect-mode-map (make-sparse-keymap)
  "Keymap for `aka-keisen-protect-mode'.")

(let ((map aka-keisen-protect-mode-map))
  (define-key map [remap delete-backward-char] #'aka-keisen-protect-delete-backward)
  (define-key map [remap backward-delete-char-untabify] #'aka-keisen-protect-delete-backward)
  (define-key map [remap delete-char] #'aka-keisen-protect-delete-forward)
  (define-key map [remap delete-forward-char] #'aka-keisen-protect-delete-forward)
  (define-key map [remap kill-line] nil))

(defvar aka-keisen-mode-map (make-sparse-keymap)
  "Keymap for `aka-keisen-mode'.")

(let ((map aka-keisen-mode-map))
  ;; Primary drawing bindings
  (define-key map (kbd "C-<up>") #'aka-keisen-arrow-up)
  (define-key map (kbd "C-<down>") #'aka-keisen-arrow-down)
  (define-key map (kbd "C-<left>") #'aka-keisen-arrow-left)
  (define-key map (kbd "C-<right>") #'aka-keisen-arrow-right)
  ;; Portable erasing bindings (work in Windows Terminal & tmux without extra config).
  ;; Bind both `C-M-<arrow>' (GUI / CSI 1;7) and `ESC C-<arrow>' (TTY ESC + CSI 1;5).
  (define-key map (kbd "C-M-<up>") #'aka-keisen-erase-up)
  (define-key map (kbd "C-M-<down>") #'aka-keisen-erase-down)
  (define-key map (kbd "C-M-<left>") #'aka-keisen-erase-left)
  (define-key map (kbd "C-M-<right>") #'aka-keisen-erase-right)
  (define-key map (kbd "ESC C-<up>") #'aka-keisen-erase-up)
  (define-key map (kbd "ESC C-<down>") #'aka-keisen-erase-down)
  (define-key map (kbd "ESC C-<left>") #'aka-keisen-erase-left)
  (define-key map (kbd "ESC C-<right>") #'aka-keisen-erase-right)
  ;; viMarkdown / OASYS compatible erasing bindings
  (define-key map (kbd "C-S-<up>") #'aka-keisen-erase-up)
  (define-key map (kbd "C-S-<down>") #'aka-keisen-erase-down)
  (define-key map (kbd "C-S-<left>") #'aka-keisen-erase-left)
  (define-key map (kbd "C-S-<right>") #'aka-keisen-erase-right)
  ;; Ensure S-<arrow> stays unbound even on live reload
  (define-key map (kbd "S-<up>") nil)
  (define-key map (kbd "S-<down>") nil)
  (define-key map (kbd "S-<left>") nil)
  (define-key map (kbd "S-<right>") nil)
  ;; Terminal-friendly prefix map
  (define-key map (kbd aka-keisen-keymap-prefix) aka-keisen-prefix-map))

;;; Minor mode definitions

;;;###autoload
(define-minor-mode aka-keisen-protect-mode
  "Minor mode that protects box-drawing lines from shifting during text edits.
When enabled, inserting or deleting text to the left of a box-drawing character
automatically removes or inserts whitespace immediately before that rule so the
layout stays aligned, inspired by viMarkdown's rule protection algorithm."
  :init-value nil
  :lighter (:eval (aka-keisen--protect-mode-line-lighter))
  :keymap aka-keisen-protect-mode-map
  :group 'aka-keisen
  (if aka-keisen-protect-mode
      (progn
        (aka-keisen--apply-box-char-width)
        (setq aka-keisen--pending-change nil)
        (add-hook 'before-change-functions #'aka-keisen--before-change nil t)
        (add-hook 'after-change-functions #'aka-keisen--after-change nil t))
    (remove-hook 'before-change-functions #'aka-keisen--before-change t)
    (remove-hook 'after-change-functions #'aka-keisen--after-change t)
    (setq aka-keisen--pending-change nil))
  (force-mode-line-update))

;;;###autoload
(define-minor-mode aka-keisen-mode
  "Minor mode for drawing and erasing box lines with rule protection.

\\{aka-keisen-mode-map}"
  :init-value nil
  :lighter (:eval (aka-keisen--mode-line-lighter))
  :keymap aka-keisen-mode-map
  :group 'aka-keisen
  (if aka-keisen-mode
      (progn
        (aka-keisen--apply-box-char-width)
        (setq aka-keisen-style aka-keisen-default-style
              aka-keisen-pen 'draw)
        (when (and aka-keisen-auto-enable-protect (not aka-keisen-protect-mode))
          (setq aka-keisen--protect-auto-enabled t)
          (aka-keisen-protect-mode 1))
        (force-mode-line-update))
    (when aka-keisen--protect-auto-enabled
      (setq aka-keisen--protect-auto-enabled nil)
      (when aka-keisen-protect-mode
        (aka-keisen-protect-mode -1)))
    (force-mode-line-update)))

(provide 'aka-keisen-mode)

;;; aka-keisen-mode.el ends here
