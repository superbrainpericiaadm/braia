; Braia: titulo das janelas e barra de progresso unica do instalador.
!macro customHeader
  Caption "Instalação da Braia"
  UninstallCaption "Desinstalação da Braia"
  !ifndef BUILD_UNINSTALLER
    Var braiaBarra

    ; Cria a nossa barra (0 a 1000) no lugar da barra do NSIS, que fica escondida.
    Function braiaBarraMostrar
      FindWindow $0 "#32770" "" $HWNDPARENT
      GetDlgItem $1 $0 1004
      System::Call '*(i 0, i 0, i 0, i 0) p .r2'
      System::Call 'user32::GetWindowRect(p r1, p r2)'
      System::Call 'user32::MapWindowPoints(p 0, p r0, p r2, i 2)'
      System::Call '*$2(i .r3, i .r4, i .r5, i .r6)'
      System::Free $2
      IntOp $5 $5 - $3
      IntOp $6 $6 - $4
      System::Call 'user32::CreateWindowEx(i 0, t "msctls_progress32", t "", i 0x50000000, i r3, i r4, i r5, i r6, p r0, p 0, p 0, p 0) p .r7'
      StrCpy $braiaBarra $7
      SendMessage $braiaBarra 0x406 0 1000
      SendMessage $braiaBarra 0x402 10 0
      ShowWindow $1 0
    FunctionEnd

    ; Chamada pela descompactacao: $R8 = bytes feitos, $R9 = total.
    Function braiaAvanco
      Pop $R8
      Pop $R9
      ${If} $R9 != 0
        System::Int64Op $R8 * 970
        Pop $R8
        System::Int64Op $R8 / $R9
        Pop $R8
        IntOp $R8 $R8 + 10
        SendMessage $braiaBarra 0x402 $R8 0
      ${EndIf}
    FunctionEnd
  !endif
!macroend

!macro customInstall
  SendMessage $braiaBarra 0x402 1000 0
!macroend
