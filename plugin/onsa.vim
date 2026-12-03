vim9script
# Onsa の開発環境（SPEC.md）。:Onsa コマンドと <Plug> の割り当てだけを定義し、本体は autoload に置く。

if exists('g:loaded_onsa')
  finish
endif
g:loaded_onsa = 1

command! -nargs=+ -range -complete=customlist,onsa#Complete Onsa onsa#Command(<line1>, <line2>, <range>, <q-args>)

nnoremap <silent> <Plug>(onsa-check) <Cmd>Onsa check<CR>
nnoremap <silent> <Plug>(onsa-fix) <Cmd>Onsa fix<CR>
nnoremap <silent> <Plug>(onsa-fix-auto) <Cmd>Onsa fix --auto<CR>
nnoremap <silent> <Plug>(onsa-run) <Cmd>Onsa run<CR>
nnoremap <silent> <Plug>(onsa-render) <Cmd>Onsa render<CR>
nnoremap <silent> <Plug>(onsa-render-stop) <Cmd>Onsa render stop<CR>
nnoremap <silent> <Plug>(onsa-fmt) <Cmd>Onsa fmt<CR>
nnoremap <silent> <Plug>(onsa-test) <Cmd>Onsa test<CR>
nnoremap <silent> <Plug>(onsa-chat) <Cmd>Onsa chat<CR>
nnoremap <silent> <Plug>(onsa-chat-send) <Cmd>Onsa chat send<CR>
xnoremap <silent> <Plug>(onsa-chat-add) :Onsa chat add<CR>

augroup onsa_fmt_on_save
  autocmd!
  autocmd BufWritePost *.onsa if get(g:, 'onsa_fmt_on_save', 0) | onsa#fmt#OnSave(expand('<afile>:p')) | endif
augroup END
