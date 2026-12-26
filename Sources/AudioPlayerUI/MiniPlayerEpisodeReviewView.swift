import SwiftUI
import AudioPlayerCore

public struct MiniPlayerEpisodeReviewView: View {
    @ObservedObject private var model: PlayerViewModel

    public init(model: PlayerViewModel) {
        self.model = model
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(model.miniPlayerReviewTitle)
                    .font(.headline)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Button(MiniPlayerEpisodeReviewText.copyTitle) {
                    _ = model.copyMiniPlayerReviewSummary()
                }
                .controlSize(.small)
                .disabled(!model.canCopyMiniPlayerReviewSummary)
                .accessibilityIdentifier("miniPlayerReviewCopyButton")
            }
            if model.canEditMiniPlayerReview {
                HStack(spacing: 6) {
                    ForEach(TrackRatingLog.starChoices, id: \.self) { stars in
                        Button {
                            _ = model.tapMiniPlayerReviewStar(stars)
                        } label: {
                            Image(systemName: model.isMiniPlayerReviewStarFilled(stars) ? "star.fill" : "star")
                                .foregroundStyle(model.isMiniPlayerReviewStarFilled(stars) ? Color.yellow : Color.secondary)
                        }
                        .buttonStyle(.borderless)
                        .help(model.miniPlayerReviewStarHelp(stars))
                        .accessibilityIdentifier("miniPlayerReviewStar_\(stars)")
                    }
                    Text(model.miniPlayerReviewRatingText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("miniPlayerReviewRatingText")
                }
                Divider()
                HStack {
                    Text("Tags")
                        .font(.subheadline.weight(.semibold))
                    Spacer(minLength: 8)
                    Text(model.miniPlayerReviewTagCountText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("miniPlayerReviewTagCount")
                }
                if !model.miniPlayerReviewTags.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(model.miniPlayerReviewTags, id: \.self) { tag in
                                Button {
                                    _ = model.removeMiniPlayerReviewTag(tag)
                                } label: {
                                    HStack(spacing: 3) {
                                        Text("#\(tag)")
                                        Image(systemName: "xmark.circle.fill")
                                            .foregroundStyle(.secondary)
                                    }
                                    .font(.caption)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .help("Remove \(tag)")
                                .accessibilityIdentifier("miniPlayerReviewTag_\(tag)")
                            }
                        }
                    }
                }
                HStack(spacing: 6) {
                    TextField(MiniPlayerEpisodeReviewText.tagPlaceholder, text: $model.miniPlayerReviewTagDraft)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit {
                            _ = model.addMiniPlayerReviewTag()
                        }
                        .accessibilityIdentifier("miniPlayerReviewTagField")
                    Button(MiniPlayerEpisodeReviewText.addTagTitle) {
                        _ = model.addMiniPlayerReviewTag()
                    }
                    .controlSize(.small)
                    .disabled(!model.canAddMiniPlayerReviewTag)
                    .accessibilityIdentifier("miniPlayerReviewAddTagButton")
                }
                if let problem = model.miniPlayerReviewTagProblemText {
                    Text(problem)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("miniPlayerReviewTagProblem")
                }
                if !model.miniPlayerReviewTagSuggestions.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(model.miniPlayerReviewTagSuggestions, id: \.self) { tag in
                                Button("#\(tag)") {
                                    _ = model.toggleMiniPlayerReviewTag(tag)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .help("Add \(tag)")
                                .accessibilityIdentifier("miniPlayerReviewSuggestion_\(tag)")
                            }
                        }
                    }
                    .accessibilityIdentifier("miniPlayerReviewSuggestions")
                }
                Divider()
                TextEditor(text: $model.miniPlayerReviewNoteDraft)
                    .font(.body)
                    .frame(height: 80)
                    .overlay(alignment: .topLeading) {
                        if model.miniPlayerReviewNoteDraft.isEmpty {
                            Text(MiniPlayerEpisodeReviewText.notePlaceholder)
                                .foregroundStyle(.tertiary)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 8)
                                .allowsHitTesting(false)
                        }
                    }
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.3)))
                    .accessibilityIdentifier("miniPlayerReviewNoteEditor")
                HStack(spacing: 8) {
                    Button(model.miniPlayerReviewInsertTimestampTitle) {
                        _ = model.insertCurrentTimeIntoMiniPlayerReviewNote()
                    }
                    .accessibilityIdentifier("miniPlayerReviewInsertTimestampButton")
                    Button(MiniPlayerEpisodeReviewText.saveTitle) {
                        _ = model.saveMiniPlayerReviewNote()
                    }
                    .disabled(!model.canSaveMiniPlayerReviewNote)
                    .accessibilityIdentifier("miniPlayerReviewSaveNoteButton")
                    Button(MiniPlayerEpisodeReviewText.clearTitle) {
                        _ = model.clearMiniPlayerReviewNote()
                    }
                    .disabled(!model.canClearMiniPlayerReviewNote)
                    .accessibilityIdentifier("miniPlayerReviewClearNoteButton")
                }
            } else {
                Text(MiniPlayerEpisodeReviewText.noTrack)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("miniPlayerReviewEmpty")
            }
            if let status = model.miniPlayerReviewStatusText {
                HStack(spacing: 6) {
                    Text(status)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .accessibilityIdentifier("miniPlayerReviewPopoverStatus")
                    Spacer(minLength: 4)
                    Button {
                        model.dismissMiniPlayerReviewStatus()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                    .accessibilityIdentifier("miniPlayerReviewPopoverDismissStatusButton")
                }
            }
        }
        .padding(12)
        .frame(width: 400)
        .onDisappear {
            model.commitMiniPlayerReviewNoteIfNeeded()
        }
        .accessibilityIdentifier("miniPlayerReviewPopover")
    }
}
