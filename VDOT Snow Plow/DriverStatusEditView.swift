import SwiftUI

struct DriverStatusEditView: View {
    
    @Environment(\.dismiss)
    private var dismiss
    
    @State private var block:
    DriverStatusBlock
    
    @State private var isSaving = false
    @State private var saveError: String?
    let onSave:
    @MainActor (DriverStatusBlock) async throws -> Void
    
    init(
        block: DriverStatusBlock,
        onSave:
        @escaping
        @MainActor (DriverStatusBlock) async throws -> Void
    ) {
        
        _block =
        State(
            initialValue:
                block
        )
        
        self.onSave =
        onSave
    }
    
    var body: some View {
        
        NavigationStack {
            
            Form {
                
                Section("Status") {
                    
                    Picker(
                        "Status",
                        selection:
                            $block.status
                    ) {
                        
                        ForEach(
                            BlockType.allCases
                        ) { type in
                            
                            Text(
                                type.rawValue
                            )
                            .tag(type)
                        }
                    }
                }
                
                Section("Times") {
                    
                    DatePicker(
                        "Start",
                        selection:
                            $block.startTime
                    )
                    
                    if block.endTime != nil {
                        
                        DatePicker(
                            "End",
                            selection:
                                Binding(
                                    get: {
                                        block.endTime
                                        ?? Date()
                                    },
                                    set: {
                                        block.endTime =
                                        $0
                                    }
                                )
                        )
                    } else {
                        
                        Text(
                            "This status is currently running."
                        )
                        .font(.caption)
                        .foregroundStyle(
                            .secondary
                        )
                    }
                }
                
                Section("Notes") {
                    
                    TextField(
                        "Notes",
                        text:
                            $block.notes,
                        axis:
                                .vertical
                    )
                    .lineLimit(
                        3...6
                    )
                }
                
                Section {
                    
                    LabeledContent(
                        "Hours"
                    ) {
                        
                        Text(
                            "\(block.hours, specifier: "%.2f")"
                        )
                    }
                }
            }
            .disabled(isSaving)
            .interactiveDismissDisabled(isSaving)
            .alert("Time change not confirmed", isPresented: Binding(get: { saveError != nil }, set: { if !$0 { saveError = nil } })) {
                Button("OK") { saveError = nil }
            } message: { Text(saveError ?? "") }
            .navigationTitle(
                "Edit Time"
            )
            .navigationBarTitleDisplayMode(
                .inline
            )
            .toolbar {
                
                ToolbarItem(
                    placement:
                            .cancellationAction
                ) {
                    
                    Button("Cancel") {
                        
                        dismiss()
                    }
                    .disabled(isSaving)
                }
                
                ToolbarItem(
                    placement:
                            .confirmationAction
                ) {
                    
                    Button("Save") {
                        Task {
                            guard !isSaving else { return }
                            isSaving = true
                            defer { isSaving = false }
                            do {
                                try await onSave(block)
                                dismiss()
                            } catch {
                                saveError = error.localizedDescription
                            }
                        }
                    }
                    .disabled(
                        isSaving || (block.endTime != nil &&
                        block.endTime! <
                        block.startTime)
                    )
                }
            }
        }
    }
}

