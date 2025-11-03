
import Foundation
import CodeEditorView
import LanguageSupport

struct MermaidErrorParser {

    static func parse(error rawError: String, in fullCode: String) -> (parsedError: ParsedError, editorMessage: TextLocated<Message>?) {
        let lineNumber = findLineNumber(in: rawError, code: fullCode)
        let description = lineNumber != nil ? "A syntax error was detected near **line \(lineNumber!)**." : "A syntax error was detected in the diagram."
        
        var title: String
        var suggestion: String?

        if rawError.contains("ARROW_POINT") || rawError.contains("ARROW_OPEN") || rawError.contains("|->") {
            title = "Invalid Arrow Type"
            suggestion = "Ensure you are using a valid format like `-->` or `-.->`."
        } else if rawError.contains("got 'NEWLINE'") {
            title = "Unexpected End of Line"
            suggestion = "A line ended prematurely or an expected character is missing."
        } else if rawError.contains("failed to parse info definition") {
            title = "Invalid Chart Definition"
            suggestion = "You might be missing a colon (`:`) after keywords like `title`."
        } else if rawError.contains("participant") && rawError.contains("not found") {
            title = "Participant Not Found"
            suggestion = "Ensure all participants are defined with `participant ActorName` at the top."
        } else if rawError.contains("Sanitization error") {
            title = "HTML Content Blocked"
            suggestion = "Mermaid's security level blocked potentially unsafe HTML."
        } else if rawError.contains("end is a reserved word") {
            title = "Reserved Keyword 'end' Used"
            suggestion = "To use 'end' as text, wrap it in quotes like `A[\"end\"]`."
        } else {
            title = "General Syntax Error"
            suggestion = "Please review the Mermaid.js documentation for typos."
        }

        let parsedError = ParsedError(title: title, description: description, suggestion: suggestion, rawMessage: rawError)
        var editorMessage: TextLocated<Message>? = nil

        if let line = lineNumber {
            
            let message = Message(category: .error,
                                  length: 1,
                                  summary: title,
                                  description: AttributedString(suggestion ?? "No details available."))
            
            let location = TextLocation(oneBasedLine: line, column: 1)
            
            editorMessage = TextLocated(location: location, entity: message)
        }

        return (parsedError, editorMessage)
    }

    private static func findLineNumber(in rawError: String, code: String) -> Int? {
        if let lineMatch = rawError.range(of: #"(?<=on line )\d+"#, options: .regularExpression),
           let number = Int(rawError[lineMatch]) {
            return max(1, number)
        }
        
        let contextRegex = try! NSRegularExpression(pattern: #"Unrecognized text\. (.*?)\n(.*?)\n"#)
        if let contextMatch = contextRegex.firstMatch(in: rawError, options: [], range: NSRange(location: 0, length: rawError.utf16.count)) {
            if let range = Range(contextMatch.range(at: 2), in: rawError) {
                let errorSnippet = String(rawError[range]).trimmingCharacters(in: .whitespaces)
                let codeLines = code.components(separatedBy: .newlines)
                if let trueLineIndex = codeLines.firstIndex(where: { $0.contains(errorSnippet) }) {
                    return trueLineIndex + 1
                }
            }
        }

        return nil
    }
}

