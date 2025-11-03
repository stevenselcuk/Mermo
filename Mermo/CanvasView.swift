import SwiftUI
import WebKit

struct CanvasView: View {
    @Binding var mermaidCode: String
    @Binding var rawSyntaxError: String
    @ObservedObject var proxy: MermaidWebViewProxy
    
    // ContentView'den gelen eylemi alacak olan property
    var onContextMenu: (CGPoint) -> Void

    var body: some View {
        ZStack {
            MermaidWebView(
                mermaidCode: $mermaidCode,
                rawSyntaxError: $rawSyntaxError,
                proxy: proxy,
                onContextMenu: onContextMenu // Eylemi MermaidWebView'e iletiyoruz
            )
            
            // UI Kontrolleri
            VStack {
                Spacer()
                HStack {
                    Spacer()
                    canvasControls
                        .padding()
                }
            }
        }
        .clipShape(Rectangle())
    }

    private var canvasControls: some View {
        HStack(spacing: 12) {
            Button(action: { proxy.zoomOut() }) {
                Image(systemName: "minus")
            }
            
            Button(action: { proxy.resetView() }) {
                Image(systemName: "arrow.up.left.and.down.right.magnifyingglass")
            }

            Button(action: { proxy.zoomIn() }) {
                Image(systemName: "plus")
            }
        }
        .font(.system(size: 16, weight: .bold))
        .padding(12)
        .background(Material.regular, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .shadow(color: .black.opacity(0.2), radius: 8, y: 4)
        .buttonStyle(.borderless)
    }
}
