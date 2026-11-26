// Braia de testes - lista as janelas visiveis na tela do macOS (dono, titulo, camada, tamanho).
// Usado pela prova de abertura (provar-macos.sh). O titulo so vem quando o sistema concede
// gravacao de tela ao processo; o nome do dono e o tamanho vem sempre.
import CoreGraphics
import Foundation

let opcoes: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
if let janelas = CGWindowListCopyWindowInfo(opcoes, kCGNullWindowID) as? [[String: Any]] {
  for janela in janelas {
    let dono = janela[kCGWindowOwnerName as String] as? String ?? ""
    let titulo = janela[kCGWindowName as String] as? String ?? ""
    let camada = janela[kCGWindowLayer as String] as? Int ?? -1
    var tamanho = ""
    if let limites = janela[kCGWindowBounds as String] as? [String: Any] {
      let largura = limites["Width"] as? Double ?? 0
      let altura = limites["Height"] as? Double ?? 0
      tamanho = "\(Int(largura))x\(Int(altura))"
    }
    print("\(dono)\t\(titulo)\t\(camada)\t\(tamanho)")
  }
}
