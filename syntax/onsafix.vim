vim9script
# [Onsa Fix] 画面の強調（SPEC.md §7.2.3）

if exists('b:current_syntax')
  finish
endif

syntax match onsafixTitle '^Onsa fix:.*$'
syntax match onsafixHelp '^<CR> .*$'
syntax match onsafixLog '^自動修正.*$'
syntax match onsafixDiag '^\[\d\+/\d\+\] .*$' contains=onsafixIndex,onsafixCode
syntax match onsafixIndex '^\[\d\+/\d\+\]' contained
syntax match onsafixCode '\<E\d\{4}\>' contained
syntax match onsafixFound '^      found: .*$'
syntax match onsafixNote '^      note: .*$'
syntax match onsafixNone '^      （修正候補なし）$'
syntax match onsafixFix '^  (\d\+) .*$' contains=onsafixFixNum
syntax match onsafixFixNum '^  (\d\+)' contained
syntax match onsafixEdit '^        \S.*$'

hi def link onsafixTitle Title
hi def link onsafixHelp Comment
hi def link onsafixLog Special
hi def link onsafixIndex Number
hi def link onsafixCode Identifier
hi def link onsafixFound Comment
hi def link onsafixNote Comment
hi def link onsafixNone Comment
hi def link onsafixFixNum Number
hi def link onsafixFix Function
hi def link onsafixEdit String

b:current_syntax = 'onsafix'
