import CodeEditorView
import Combine
import LanguageSupport
import SwiftUI
import UniformTypeIdentifiers
import WebKit

struct ParsedError: Equatable {
    let title: String
    let description: String
    let suggestion: String?
    let rawMessage: String
}

struct ContentView: View {
    @State private var editorText: String = """
    pie title NETFLIX
             "Time spent looking for movie" : 90
             "Time spent watching it" : 10
    """
    
    @State private var position: CodeEditor.Position       = CodeEditor.Position()
    @State private var messages: Set<TextLocated<Message>> = Set()
    @State private var debouncedMermaidCode: String = ""
    @State private var parsedError: ParsedError? = nil
    @StateObject private var webViewProxy = MermaidWebViewProxy()
    private let textSubject = PassthroughSubject<String, Never>()
    @State private var debouncer: AnyCancellable? = nil
    @State private var showContextMenu = false
    @State private var contextMenuPosition = CGPoint.zero
    @Environment(\.colorScheme) private var colorScheme: ColorScheme

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                HSplitView {
                    CodeEditor(text: $editorText, position: $position, messages: $messages, language: .none).environment(\.codeEditorTheme, colorScheme == .dark ? Theme.defaultDark : Theme.defaultLight).font(.system(size: 14, design: .monospaced)).frame(minWidth: 400, idealWidth: 600)
                    rendererAndDebugView.frame(minWidth: 400)
                }
            }
            .navigationTitle("Mermo")
            .toolbar { ToolbarItemGroup(placement: .automatic) { Button(action: exportSVG) { Label("Export SVG", systemImage: "square.and.arrow.up") }; Button(action: { exportPNG(scale: 2.0) }) { Label("Export PNG (Hi-Res)", systemImage: "photo") } } }
            if showContextMenu { Color.black.opacity(0.01).edgesIgnoringSafeArea(.all).onTapGesture { showContextMenu = false }; contextMenuPlaceholder.position(contextMenuPosition) }
        }
        .onAppear(perform: setupDebouncer)
        .onChange(of: editorText) { newText in textSubject.send(newText) }
    }

    private var rendererAndDebugView: some View {
        VStack(spacing: 0) {
            CanvasView(mermaidCode: $debouncedMermaidCode, rawSyntaxError: Binding(get: { parsedError?.rawMessage ?? "" }, set: { newErrorString in
                if newErrorString.isEmpty { self.parsedError = nil; self.messages.removeAll(); return }
                let result = MermaidErrorParser.parse(error: newErrorString, in: self.editorText)
                self.parsedError = result.parsedError
                self.messages.removeAll()
                if let editorMessage = result.editorMessage { self.messages.insert(editorMessage) }
            }), proxy: webViewProxy, onContextMenu: { position in
                self.contextMenuPosition = position
                withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { self.showContextMenu = true }
            })
            if let error = parsedError { errorConsole(error: error) } else { successStatusBar }
        }
    }

    private var successStatusBar: some View {
        HStack { Image(systemName: "checkmark.circle.fill").foregroundColor(.green); Text("Mermaid code compiled successfully"); Spacer() }.padding(12).frame(maxWidth: .infinity, maxHeight: 44).background(Color(NSColor.windowBackgroundColor)).border(Color(NSColor.separatorColor), width: 1)
    }

    @ViewBuilder private func errorConsole(error: ParsedError) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack { Image(systemName: "xmark.octagon.fill").foregroundColor(.red); Text("Syntax Error").font(.headline); Spacer(); Text("mermaid.js").font(.caption).foregroundColor(.secondary) }.padding(12).background(Color(NSColor.windowBackgroundColor)).border(Color(NSColor.separatorColor), width: 1)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ErrorDetailRow(iconName: "exclamationmark.triangle.fill", iconColor: .red, title: error.title, message: try! AttributedString(markdown: error.description))
                    if let suggestion = error.suggestion { ErrorDetailRow(iconName: "lightbulb.fill", iconColor: .yellow, title: "Suggestion", message: AttributedString(suggestion)) }
                }.padding()
            }
        }.frame(maxHeight: 250).background(Color(NSColor.unemphasizedSelectedContentBackgroundColor)).transition(.opacity)
    }

    @ViewBuilder private var contextMenuPlaceholder: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: {}) { Label("Copy Node", systemImage: "doc.on.doc") }; Button(action: {}) { Label("Copy as SVG", systemImage: "square.dashed") }; Divider().padding(.vertical, 4); Button(action: {}) { Label("Delete Node", systemImage: "trash").foregroundColor(.red) }
        }.padding(10).frame(width: 200).background(Material.regular, in: RoundedRectangle(cornerRadius: 12)).buttonStyle(.plain).shadow(radius: 10).transition(.scale(scale: 0.95).combined(with: .opacity))
    }

    private func setupDebouncer() { debouncedMermaidCode = editorText; debouncer = textSubject.debounce(for: .milliseconds(300), scheduler: DispatchQueue.main).removeDuplicates().assign(to: \.debouncedMermaidCode, on: self) }
    
    private func exportSVG() {
        guard parsedError == nil else { showExportErrorAlert(error: parsedError!); return }
        
        webViewProxy.generateExportableSVG(for: editorText) { svgString in
            guard let svgString = svgString, !svgString.isEmpty else {
                showErrorAlert(title: "SVG Export Failed", message: "Could not generate a clean SVG. There might be a syntax error in the code.")
                return
            }
            DispatchQueue.main.async {
                self.saveFile(content: svgString, fileType: .svg, fileName: "diagram.svg")
            }
        }
    }
    
    private func exportPNG(scale: CGFloat) {
        guard parsedError == nil else { showExportErrorAlert(error: parsedError!); return }
        
        webViewProxy.getLiveSVG { liveSVG in
            guard let liveSVG = liveSVG, !liveSVG.isEmpty,
                  let svgData = liveSVG.data(using: .utf8),
                  let nsImage = NSImage(data: svgData) else {
                showErrorAlert(title: "PNG Export Failed", message: "Could not render the live preview for export.")
                return
            }
            
            let newSize = NSSize(width: nsImage.size.width * scale, height: nsImage.size.height * scale)
            guard let bitmapRep = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: Int(newSize.width), pixelsHigh: Int(newSize.height),
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .calibratedRGB, bytesPerRow: 0, bitsPerPixel: 0
            ) else {
                showErrorAlert(title: "Export Error", message: "Failed to create high-resolution image representation.")
                return
            }

            bitmapRep.size = newSize
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmapRep)
            nsImage.draw(in: NSRect(origin: .zero, size: newSize), from: .zero, operation: .sourceOver, fraction: 1.0)
            NSGraphicsContext.restoreGraphicsState()

            guard let pngData = bitmapRep.representation(using: .png, properties: [:]) else {
                showErrorAlert(title: "Export Error", message: "Failed to generate PNG data.")
                return
            }
            
            DispatchQueue.main.async {
                self.saveFile(content: pngData, fileType: .png, fileName: "diagram.png")
            }
        }
    }

    private func saveFile<T>(content: T, fileType: UTType, fileName: String) {
        let savePanel = NSSavePanel(); savePanel.canCreateDirectories = true; savePanel.showsTagField = false; savePanel.allowedContentTypes = [fileType]; savePanel.nameFieldStringValue = fileName
        savePanel.begin { response in
            if response == .OK, let url = savePanel.url {
                do { if let stringContent = content as? String { try stringContent.write(to: url, atomically: true, encoding: .utf8) } else if let dataContent = content as? Data { try dataContent.write(to: url) } } catch { showErrorAlert(title: "Save Error", message: "Could not save the file to the specified location.\n\(error.localizedDescription)") }
            }
        }
    }
    
    private func showExportErrorAlert(error: ParsedError) { let alert = NSAlert(); alert.messageText = "Cannot Export Diagram"; alert.informativeText = "Please fix the syntax error before exporting. The error console below indicates the problem:\n\n\"\(error.title)\""; alert.alertStyle = .critical; alert.addButton(withTitle: "OK"); alert.runModal() }
    private func showErrorAlert(title: String, message: String) { let alert = NSAlert(); alert.messageText = title; alert.informativeText = message; alert.alertStyle = .warning; alert.addButton(withTitle: "OK"); alert.runModal() }
}

struct ErrorDetailRow: View {
    let iconName: String; let iconColor: Color; let title: String; let message: AttributedString
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: iconName).font(.title3).foregroundColor(iconColor).frame(minWidth: 20, alignment: .center)
            VStack(alignment: .leading, spacing: 4) { Text(title).font(.headline).bold(); Text(message).font(.system(.body, design: .monospaced)).foregroundColor(.secondary) }
            Spacer()
        }
    }
}
