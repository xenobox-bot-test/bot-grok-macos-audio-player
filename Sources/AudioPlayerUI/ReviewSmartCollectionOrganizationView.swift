import SwiftUI
import AudioPlayerCore

struct ReviewSmartCollectionOrganizationBar: View {
    @ObservedObject var library: ReviewNotesLibraryModel

    var body: some View {
        HStack(spacing: 8) {
            Picker("Order", selection: $library.smartCollectionSortOrder) {
                ForEach(ReviewSmartCollectionSortOrder.allCases) { order in
                    Text(order.rawValue).tag(order)
                }
            }
            .frame(maxWidth: 200)
            .accessibilityIdentifier("reviewSmartCollectionSortPicker")
            TextField("Filter smart collections", text: $library.smartCollectionSearchText)
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("reviewSmartCollectionFilterField")
            if !library.smartCollectionSearchText.isEmpty {
                Button("Clear") {
                    library.clearSmartCollectionSearch()
                }
                .accessibilityIdentifier("reviewSmartCollectionClearFilterButton")
            }
        }
        .controlSize(.small)
    }
}
