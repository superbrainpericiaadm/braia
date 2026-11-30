; Braia: titulo das janelas e barra de progresso unica do instalador.
!macro customHeader
  Caption "Instalação da Braia"
  UninstallCaption "Desinstalação da Braia"
  !ifndef BUILD_UNINSTALLER
    Var braiaBarra

    ; Chamada pela descompactacao: $R8 = bytes feitos, $R9 = total.
    ; Posiciona a barra na escala dela e so entao a mostra.
    Function braiaAvanco
      Pop $R8
      Pop $R9
      ${If} $R9 != 0
        SendMessage $braiaBarra 0x407 0 0 $R7
        System::Int64Op $R8 * $R7
        Pop $R8
        System::Int64Op $R8 / $R9
        Pop $R8
        SendMessage $braiaBarra 0x402 $R8 0
        ShowWindow $braiaBarra 5
      ${EndIf}
    FunctionEnd
  !endif
!macroend
