
" Vim global plugin for easily highlighting search patterns in files
" and following the end of the file like BareTail
" Last Change:  2016 Nov 04	
" Maintainer:	Robert Sarkozi <sarkozi.robert@gmail.com>
" License:	This file is placed in the public domain.
" Version:	0.1.0

if exists("g:loaded_baretail")
  finish
endif
let g:loaded_baretail = 0

" options here
let s:baretail_clearhighlights = 0
let g:baretail_set_autoread = 1

let s:save_cpo = &cpo
set cpo&vim

"The functionality BEGIN ++++++++++++++++++++++++++++++++++++++++++

let s:autoreadOldValue = &autoread

" list of default colors
let s:defaultFGColors = ['red', 'blue', 'green', 'yellow', 'orange']
let s:defaultFGColorCount = len(s:defaultFGColors)
let s:defaultBGColors = ['white', 'gray', 'magenta', 'cyan', 'purple']
let s:defaultGBColorCount = len(s:defaultBGColors)

" map of given patterns: stored id=>pattern pairs, where the id helps as 
let s:patternMap = {}

" default Id prefix
let s:idPrefix = 'BareTail_Id_'

"current Id of pattern, generate next starting from this one
let s:currentId = ''

" BareTail_ToggleAutoread - function to toggle autoread
function! s:BareTail_ToggleAutoread()

  if g:baretail_set_autoread == 1
    setlocal autoread
    let g:baretail_set_autoread = 0
  else
    setlocal noautoread
    let g:baretail_set_autoread = 1
  endif

endfunction

" BareTail_GenerateNextId - function for generating unique Ids for patterns
function! s:BareTail_GenerateNextId()

  if s:currentId == ''
    "get current timestamp in number format
    let s:currentTime = localtime()
  else
    let s:currentTime += 1
  endif

  let s:currentId = s:idPrefix.s:currentTime

  return s:currentId
endfunction

" BareTail_DoHighlighting - function that does the actual highlighting
function! s:BareTail_DoHighlighting(patterns)
  let s:i = 0
  for [s:id, s:pattern] in items(s:patternMap)

    let s:fgindex = s:i % s:defaultFGColorCount
    let s:bgindex = s:i % s:defaultFGColorCount

    exe 'highlight '.s:id.' guifg='.s:defaultFGColors[s:fgindex].' guibg='.s:defaultBGColors[s:bgindex]
    exe 'syntax match '.s:id.' /'.s:pattern.'/'

    let s:i += 1

  endfor
endfunction

" BareTail_HighlightPatterns - function to toggle highlighting for given patterns
function! s:BareTail_HighlightPatterns(patterns)

  let s:patternMapValues = values(s:patternMap)

  if s:patternMapValues != a:patterns
    " clear previous highlight patterns
    let s:temp = s:baretail_clearhighlights
    let s:baretail_clearhighlights = 1
    call s:BareTail_Toggle()
    let s:baretail_clearhighlights = s:temp

    "clear map
    let s:patternMap = {}

    "create new map entries
    for s:pattern in a:patterns
      let s:newId = s:BareTail_GenerateNextId()
      let s:patternMap[s:newId] = s:pattern
    endfor
  endif

  call s:BareTail_DoHighlighting(s:patternMap)

  let s:baretail_clearhighlights = 1

endfunction

" BareTail_Toggle - function to enable/disable highlighting for stored
" patterns
function! s:BareTail_Toggle()
  if s:baretail_clearhighlights == 1

    for s:id in keys(s:patternMap)
      exe 'highlight clear '.s:id
    endfor

    let s:baretail_clearhighlights = 0

  else

    call s:BareTail_DoHighlighting(s:patternMap)
    let s:baretail_clearhighlights = 1

  endif
endfunction

"timers related functions
function! s:BareTail_Update()
    edit
    normal G
endfunction

function! BareTail_Tick(timer_id)
    if exists('b:bareTail_timer_id') && b:bareTail_timer_id == a:timer_id
        if getfsize(bufname('%')) != b:bareTail_file_size
            let b:bareTail_file_size = getfsize(bufname('%'))
            call s:BareTail_Update()
        endif
    endif
endfunction

function! BareTail_Start()
    let b:bareTail_file_size = getfsize(bufname('%'))
    let b:bareTail_timer_id = timer_start(1000, 'BareTail_Tick', {'repeat': -1})
    call s:BareTail_update()
endfunction

function! BareTail_Stop()
    if exists('b:bareTail_timer_id')
        call timer_stop(b:bareTail_timer_id)
        unlet b:bareTail_timer_id
        unlet b:bareTail_file_size
    endif
endfunction

" auto groups
augroup BareTail
  au!
  autocmd FileChangedShell <afile> exe "normal! G"
  autocmd FocusGained <afile> exe "normal! G"
  autocmd BufReadPost <afile> exe "normal! G"
  autocmd BufEnter <afile> exe "normal! G"

  autocmd FileChangedShell <afile> checktime
  autocmd FocusGained <afile> checktime
  autocmd BufReadPost <afile> checktime
  autocmd BufEnter <afile> checktime

  autocmd FileChangedShell <afile> call s:BareTail_DoHighlighting(s:patternMap)
  autocmd FocusGained <afile> call s:BareTail_DoHighlighting(s:patternMap)
  autocmd BufReadPost <afile> call s:BareTail_DoHighlighting(s:patternMap)
  autocmd BufEnter <afile> call s:BareTail_DoHighlighting(s:patternMap)
augroup end

"The functionality END ++++++++++++++++++++++++++++++++++++++++++++

" adding commands and example mappings
command! -nargs=* BareTail :call s:BareTail_HighlightPatterns([<f-args>])
command! -nargs=0 BareTailToggle :call s:BareTail_Toggle()

nnoremap <C-m> :BareTail 
nnoremap <silent> <C-n> :BareTailToggle<cr>

let &cpo = s:save_cpo
unlet s:save_cpo
