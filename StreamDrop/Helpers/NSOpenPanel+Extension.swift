import AppKit
import UniformTypeIdentifiers

extension NSOpenPanel {
    static func pickFolder(prompt: String = "Select Folder") -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = prompt
        panel.message = "Choose the folder where downloads will be saved"
        return panel.runModal() == .OK ? panel.url : nil
    }

    static func pickFile(types: [String], prompt: String = "Select") -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = types.compactMap { UTType(filenameExtension: $0) }
        panel.prompt = prompt
        return panel.runModal() == .OK ? panel.url : nil
    }
}
