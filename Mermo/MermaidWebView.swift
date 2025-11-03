import Combine
import SwiftUI
import WebKit

class MermaidWebViewProxy: ObservableObject {
    weak var webView: WKWebView?

    func getLiveSVG(completion: @escaping (String?) -> Void) {
        webView?.evaluateJavaScript("getLiveSVGContent();") { result, error in
            completion(result as? String)
        }
    }
    
    func generateExportableSVG(for code: String, completion: @escaping (String?) -> Void) {
        let sanitizedCode = code
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "`", with: "\\`")
            .replacingOccurrences(of: "\n", with: "\\n")
        let script = "generateCleanSVG(`\(sanitizedCode)`);"
        
        webView?.evaluateJavaScript(script) { result, error in
            completion(result as? String)
        }
    }

    func zoomIn() { webView?.evaluateJavaScript("canvasControls.zoomIn();", completionHandler: nil) }
    func zoomOut() { webView?.evaluateJavaScript("canvasControls.zoomOut();", completionHandler: nil) }
    func resetView() { webView?.evaluateJavaScript("canvasControls.reset();", completionHandler: nil) }
}

struct MermaidWebView: NSViewRepresentable {
    @Binding var mermaidCode: String
    @Binding var rawSyntaxError: String
    @ObservedObject var proxy: MermaidWebViewProxy
    var onContextMenu: (CGPoint) -> Void

    func makeNSView(context: Context) -> WKWebView {
        let webView = createWebView(context: context)
        proxy.webView = webView
        return webView
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {
        if context.coordinator.isInitialLoadComplete { render(in: nsView) }
    }

    private func render(in webView: WKWebView) {
        let sanitizedCode = mermaidCode.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "`", with: "\\`").replacingOccurrences(of: "\n", with: "\\n")
        let script = "renderLivePreview(`\(sanitizedCode)`);"
        webView.evaluateJavaScript(script, completionHandler: nil)
    }

    private func createWebView(context: Context) -> WKWebView {
        let webpagePreferences = WKWebpagePreferences()
        webpagePreferences.allowsContentJavaScript = true
        let configuration = WKWebViewConfiguration()
        configuration.defaultWebpagePreferences = webpagePreferences
        let userContentController = WKUserContentController()
        userContentController.add(context.coordinator, name: "mermaidBridge")
        configuration.userContentController = userContentController
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.setValue(false, forKey: "drawsBackground")
        webView.loadHTMLString(htmlTemplate, baseURL: nil)
        return webView
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var parent: MermaidWebView
        var isInitialLoadComplete = false
        init(_ parent: MermaidWebView) { self.parent = parent }
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { if !isInitialLoadComplete { isInitialLoadComplete = true; parent.render(in: webView) } }
        func userContentController(_ ucc: WKUserContentController, didReceive message: WKScriptMessage) {
            if message.name == "mermaidBridge", let body = message.body as? [String: Any] {
                DispatchQueue.main.async {
                    if let error = body["error"] as? String { withAnimation(.easeInOut(duration: 0.1)) { self.parent.rawSyntaxError = error } } else if body["success"] != nil { withAnimation(.easeInOut(duration: 0.1)) { self.parent.rawSyntaxError = "" } }
                    if let event = body["event"] as? String, event == "contextmenu", let x = body["x"] as? CGFloat, let y = body["y"] as? CGFloat { self.parent.onContextMenu(CGPoint(x: x, y: y)) }
                }
            }
        }
    }

    private var htmlTemplate: String {
        var mermaidLibrarySource = ""
        if let url = Bundle.main.url(forResource: "mermaid.min.js", withExtension: nil), let source = try? String(contentsOf: url, encoding: .utf8) { mermaidLibrarySource = source } else { fatalError("CRITICAL: mermaid.min.js not found in bundle.") }

        return """
        <!DOCTYPE html>
        <html lang="en">
        <head>
            <meta charset="UTF-8">
            <style>
                :root { --canvas-bg: #fcfcfd; --dot-color: rgba(0, 0, 0, 0.2); }
                @media (prefers-color-scheme: dark) { :root { --canvas-bg: #2d333b; --dot-color: rgba(255, 255, 255, 0.2); } body { color-scheme: dark; } }
                body { display: flex; justify-content: center; align-items: center; height: 100vh; margin: 0; padding: 0; overflow: hidden; cursor: grab; background-color: var(--canvas-bg); background-image: radial-gradient(circle at 1px 1px, var(--dot-color) 1px, transparent 0); background-size: 25px 25px; }
                body:active { cursor: grabbing; }
                #mermaid-container { transition: transform 0.2s ease-out; }
            </style>
        </head>
        <body>
            <div id="mermaid-container"></div>
            <script>\(mermaidLibrarySource)</script>
            <script>
                const mermaidInstance = mermaid.mermaidAPI;
                mermaidInstance.initialize({
                    startOnLoad: false,
                    theme: window.matchMedia('(prefers-color-scheme: dark)').matches ? 'dark' : 'default',
                    securityLevel: 'loose',
                    htmlLabels: true
                });

                const container = document.getElementById('mermaid-container');
                let cachedLiveSVG = '';
                
                async function renderLivePreview(code) {
                    try {
                        const { svg } = await mermaidInstance.render('live-svg', code);
                        container.innerHTML = svg;
                        cachedLiveSVG = svg; 
                        window.webkit.messageHandlers.mermaidBridge.postMessage({ success: true });
                    } catch (error) {
                        container.innerHTML = '';
                        cachedLiveSVG = ''; 
                        window.webkit.messageHandlers.mermaidBridge.postMessage({ error: error.message });
                    }
                }
                
                function convertForeignObjectsToText(svgElement) {
                    const foreignObjects = svgElement.querySelectorAll('foreignObject');
                    
                    foreignObjects.forEach(fo => {
                        const htmlContent = fo.querySelector('div');
                        if (!htmlContent) return;
                        
                        const text = htmlContent.innerText || htmlContent.textContent || '';
                        const x = parseFloat(fo.getAttribute('x')) || 0;
                        const y = parseFloat(fo.getAttribute('y')) || 0;
                        const width = parseFloat(fo.getAttribute('width')) || 100;
                        const height = parseFloat(fo.getAttribute('height')) || 50;
                        
                        const textElement = document.createElementNS('http://www.w3.org/2000/svg', 'text');
                        textElement.setAttribute('x', (x + width / 2).toString());
                        textElement.setAttribute('y', (y + height / 2).toString());
                        textElement.setAttribute('text-anchor', 'middle');
                        textElement.setAttribute('dominant-baseline', 'middle');
                        textElement.setAttribute('fill', 'currentColor');
                        textElement.setAttribute('font-size', '14');
                        textElement.setAttribute('font-family', 'sans-serif');
                        
                        const lines = text.split('\\n');
                        if (lines.length === 1) {
                            textElement.textContent = text;
                        } else {
                            const lineHeight = 16;
                            const startY = y + height / 2 - ((lines.length - 1) * lineHeight) / 2;
                            
                            lines.forEach((line, index) => {
                                const tspan = document.createElementNS('http://www.w3.org/2000/svg', 'tspan');
                                tspan.setAttribute('x', (x + width / 2).toString());
                                tspan.setAttribute('dy', index === 0 ? '0' : lineHeight.toString());
                                tspan.textContent = line.trim();
                                textElement.appendChild(tspan);
                            });
                            
                            textElement.setAttribute('y', startY.toString());
                        }
                        
                        fo.parentNode.replaceChild(textElement, fo);
                    });
                }
                
                async function generateCleanSVG(code) {
                    try {
                        const { svg } = await mermaidInstance.render('export-svg-' + Date.now(), code);
                        
                        const parser = new DOMParser();
                        const doc = parser.parseFromString(svg, 'image/svg+xml');
                        const svgElement = doc.querySelector('svg');
                        
                        if (svgElement) {
                            convertForeignObjectsToText(svgElement);
                            
                            const serializer = new XMLSerializer();
                            return serializer.serializeToString(svgElement);
                        }
                        
                        return svg;
                    } catch (e) {
                        console.error('Export error:', e);
                        return '';
                    }
                }

                function getLiveSVGContent() { return cachedLiveSVG; }

                let scale = 1; let panX = 0; let panY = 0; let isPanning = false; let startX = 0; let startY = 0;
                function applyTransform() { container.style.transform = `translate(${panX}px, ${panY}px) scale(${scale})`; document.body.style.backgroundPosition = `${panX}px ${panY}px`;}
                document.body.addEventListener('mousedown', (e) => { if(e.button !== 0) return; isPanning = true; startX = e.clientX - panX; startY = e.clientY - panY; container.style.transition = 'none'; });
                window.addEventListener('mouseup', () => { isPanning = false; container.style.transition = 'transform 0.2s ease-out'; });
                window.addEventListener('mouseleave', () => { isPanning = false; container.style.transition = 'transform 0.2s ease-out'; });
                window.addEventListener('mousemove', (e) => { if (!isPanning) return; e.preventDefault(); panX = e.clientX - startX; panY = e.clientY - startY; applyTransform(); });
                window.addEventListener('wheel', (e) => { e.preventDefault(); const zoomIntensity = 0.1; const delta = -e.deltaY * zoomIntensity * 0.1; const rect = container.getBoundingClientRect(); const mouseX = e.clientX - rect.left; const mouseY = e.clientY - rect.top; const newScale = Math.max(0.1, scale + delta); panX -= (mouseX - panX) * (newScale / scale - 1); panY -= (mouseY - panY) * (newScale / scale - 1); scale = newScale; applyTransform(); });
                const canvasControls = { zoom: function(factor) { scale *= factor; applyTransform(); }, zoomIn: function() { this.zoom(1.25); }, zoomOut: function() { this.zoom(0.8); }, reset: function() { scale = 1; panX = 0; panY = 0; applyTransform(); }};
                window.addEventListener('contextmenu', (e) => { e.preventDefault(); window.webkit.messageHandlers.mermaidBridge.postMessage({ event: 'contextmenu', x: e.clientX, y: e.clientY }); });
            </script>
        </body>
        </html>
        """
    }
}
