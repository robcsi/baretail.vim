
" Vim global plugin for easily highlighting search patterns in files
" and following the end of the file like BareTail
" Last Change:  2016 nov 27 
" Maintainer:	Robert Sarkozi <sarkozi.robert@gmail.com>
" License:	GPL
" Version:	0.1.0

if exists("g:loaded_baretail")
  finish
endif
let g:loaded_baretail = 0

" options here
let s:baretail_clearhighlights = 0

let s:save_cpo = &cpo
set cpo&vim

"The functionality - BEGIN

" list of default colors
let s:defaultFGColors = ['white', 'white', 'white', 'white', 'white', 'white', 'white', 'white', 'white', 'white', 'white', 'white']
let s:defaultFGColorCount = len(s:defaultFGColors)
let s:defaultBGColors = ['#a07041', '#4070a1', '#40a071', '#70a041', '#0070e1', '#007021', '#d4a00d', '#06287e', '#5b3675', '#4c8f2f', '#1060a1', '#a0b0c1']                
let s:defaultGBColorCount = len(s:defaultBGColors)

" map of given patterns: stored id=>pattern pairs, where the id helps to uniquely identify a highlight group
let s:patternMap = {}

" default Id prefix
let s:idPrefix = 'BareTail_Id_'

"current Id of pattern, generate next starting from this one
let s:currentId = ''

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
function! s:BareTail_DoHighlighting()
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
    "let s:patternMap = {}

    "create new map entries
    for s:pattern in a:patterns
      if count(s:patternMapValues, s:pattern) == 0
        let s:newId = s:BareTail_GenerateNextId()
        let s:patternMap[s:newId] = s:pattern
      endif
    endfor
  endif

  call s:BareTail_DoHighlighting()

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

    call s:BareTail_DoHighlighting()
    let s:baretail_clearhighlights = 1

  endif
endfunction

" BareTail_Update - function to show current file in preview window,
" go to its end and center it
function! s:BareTail_Update()
  pedit!
  normal G
  normal zz
endfunction

" baretail_tick - the function executed by the timer
" this function needs to be more public than script (s:) scope!
function! baretail#baretail_tick(timer_id)
  if exists('b:bareTail_timer_id') && b:bareTail_timer_id == a:timer_id
    if getfsize(bufname('%')) != b:bareTail_file_size
      let b:bareTail_file_size = getfsize(bufname('%'))
      call s:BareTail_Update()
    endif
  endif
endfunction

" BareTail_Start - function that starts watching the current file
function! s:BareTail_Start()
  let b:bareTail_file_size = getfsize(bufname('%'))
  let b:bareTail_timer_id = timer_start(1000, 'baretail#baretail_tick', {'repeat': -1})
  call s:BareTail_Update()
endfunction

" BareTail_Stop - function to stop what Start started
function! s:BareTail_Stop()
  if exists('b:bareTail_timer_id')
    call timer_stop(b:bareTail_timer_id)
    unlet b:bareTail_timer_id
    unlet b:bareTail_file_size
  endif
endfunction

"The functionality - END

" adding commands and example mappings
command! -nargs=* BareTailHighlight :call s:BareTail_HighlightPatterns([<f-args>])
command! -nargs=0 BareTailToggle :call s:BareTail_Toggle()
command! -nargs=0 BareTailStart :call s:BareTail_Start()
command! -nargs=0 BareTailStop :call s:BareTail_Stop()

nnoremap <C-m> :BareTailHighlight <C-R><C-W><cr>
nnoremap <silent> <C-n> :BareTailToggle<cr>

let &cpo = s:save_cpo
unlet s:save_cpo
