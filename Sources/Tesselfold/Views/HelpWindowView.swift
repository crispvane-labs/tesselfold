import SwiftUI

public struct HelpWindowView: View {
    @Environment(\.colorScheme) private var colorScheme

    public let initialTopic: HelpTopic
    @State private var selectedTopic: HelpTopic
    @State private var searchQuery: String = ""

    public init(initialTopic: HelpTopic) {
        self.initialTopic = initialTopic
        self._selectedTopic = State(initialValue: initialTopic)
    }

    private var matchingTopics: [HelpTopic] {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else {
            return HelpTopic.alphabeticalTopics
        }
        return HelpTopic.alphabeticalTopics.filter { topic in
            topic.menuTitle.lowercased().contains(query) ||
            topic.summary.lowercased().contains(query) ||
            topic.bodySections.contains {
                $0.heading.lowercased().contains(query) || $0.text.lowercased().contains(query)
            }
        }
    }

    public var body: some View {
        let palette = MonochromePalette(colorScheme: colorScheme)

        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                Text(selectedTopic.menuTitle)
                    .font(TesselfoldTypography.title)
                    .foregroundStyle(palette.primaryText)

                if initialTopic == .searchHelp || selectedTopic == .searchHelp {
                    TesselfoldTextField("Search Help topics and guides…", text: $searchQuery)
                }
            }
            .padding(24)

            Rectangle()
                .fill(palette.border)
                .frame(height: 1)

            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 20) {
                    if initialTopic == .searchHelp || selectedTopic == .searchHelp {
                        if matchingTopics.isEmpty {
                            Text("No matching help topics found.")
                                .font(TesselfoldTypography.body)
                                .foregroundStyle(palette.primaryText)
                        } else {
                            ForEach(matchingTopics) { topic in
                                VStack(alignment: .leading, spacing: 8) {
                                    Text(topic.menuTitle)
                                        .font(TesselfoldTypography.headline)
                                        .foregroundStyle(palette.primaryText)
                                    Text(topic.summary)
                                        .font(TesselfoldTypography.body)
                                        .foregroundStyle(palette.secondaryText)
                                        .fixedSize(horizontal: false, vertical: true)
                                    TesselfoldButton("Open \(topic.menuTitle)") {
                                        selectedTopic = topic
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(16)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .stroke(palette.border, lineWidth: 1.5)
                                )
                            }
                        }
                    } else {
                        Text(selectedTopic.summary)
                            .font(TesselfoldTypography.bodyBold)
                            .foregroundStyle(palette.primaryText)
                            .fixedSize(horizontal: false, vertical: true)

                        ForEach(Array(selectedTopic.bodySections.enumerated()), id: \.offset) { _, section in
                            VStack(alignment: .leading, spacing: 6) {
                                Text(section.heading)
                                    .font(TesselfoldTypography.headline)
                                    .foregroundStyle(palette.primaryText)
                                Text(section.text)
                                    .font(TesselfoldTypography.body)
                                    .foregroundStyle(palette.secondaryText)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(16)
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(palette.border, lineWidth: 1.5)
                            )
                        }

                        if initialTopic == .searchHelp {
                            TesselfoldButton("Back to Search Help") {
                                selectedTopic = .searchHelp
                            }
                        }
                    }
                }
                .padding(24)
            }
        }
        .background(palette.windowBackground)
    }
}
