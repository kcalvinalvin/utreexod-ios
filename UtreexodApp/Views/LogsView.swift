import SwiftUI
import UIKit

struct LogsView: View {
    @EnvironmentObject private var nodeManager: NodeManager
    @State private var filterText = ""
    @State private var copied = false

    private var filteredLogs: [LogEntry] {
        let query = filterText.trimmingCharacters(in: .whitespacesAndNewlines)
        if query.isEmpty {
            return nodeManager.logs
        }
        return nodeManager.logs.filter { $0.text.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        NavigationStack {
            Group {
                if filteredLogs.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "terminal")
                            .font(.largeTitle)
                            .foregroundStyle(.secondary)
                        Text(nodeManager.logs.isEmpty ? "No logs yet" : "No matching log lines")
                            .font(.headline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollViewReader { proxy in
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 4) {
                                ForEach(filteredLogs) { entry in
                                    Text(entry.text)
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(colorForLog(entry.text))
                                        .textSelection(.enabled)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .id(entry.id)
                                }
                            }
                            .padding(12)
                        }
                        .onChange(of: nodeManager.logs.count) { _ in
                            if let last = filteredLogs.last {
                                proxy.scrollTo(last.id, anchor: .bottom)
                            }
                        }
                    }
                }
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Node Logs")
            .searchable(text: $filterText, prompt: "Filter logs (CHAN, SYNC, WLLT...)")
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button(copied ? "Copied" : "Copy") {
                        let all = filteredLogs.map(\.text).joined(separator: "\n")
                        UIPasteboard.general.string = all
                        copied = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                            copied = false
                        }
                    }
                    .disabled(filteredLogs.isEmpty)

                    Button(role: .destructive) {
                        nodeManager.clearLogs()
                    } label: {
                        Image(systemName: "trash")
                    }
                    .disabled(nodeManager.logs.isEmpty)
                }
            }
        }
    }

    private func colorForLog(_ line: String) -> Color {
        if line.contains("[ERR]") || line.contains("[CRT]") {
            return .red
        }
        if line.contains("[WRN]") {
            return .orange
        }
        return .primary
    }
}
