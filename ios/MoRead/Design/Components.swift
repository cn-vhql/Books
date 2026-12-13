import SwiftUI
import UIKit

// MARK: - Buttons

/// WeRead-like prominent capsule button.
struct PrimaryButtonStyle: ButtonStyle {
    var tint: Color = .brand

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 48)
            .background(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(tint.opacity(configuration.isPressed ? 0.8 : 1))
            )
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

struct GhostButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 16, weight: .medium))
            .foregroundStyle(Color.brand)
            .frame(maxWidth: .infinity)
            .frame(height: 48)
            .background(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .stroke(Color.brand.opacity(0.4), lineWidth: 1)
            )
            .opacity(configuration.isPressed ? 0.65 : 1)
    }
}

/// Small circular icon button used across toolbars.
struct CircleIconButton: View {
    let systemName: String
    var size: CGFloat = 34
    var foreground: Color = .primary
    var background: Color = Color(.secondarySystemBackground)
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: size * 0.44, weight: .medium))
                .foregroundStyle(foreground)
                .frame(width: size, height: size)
                .background(Circle().fill(background))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Book cover

/// Renders a book cover, falling back to a generated typographic cover.
///
/// The cover is sized by an aspect ratio rather than a fixed width so grid
/// cells can flow with the available space, the way the reference reader lays
/// its shelf out.
struct BookCoverView: View {
    let book: LibraryBook
    var cornerRadius: CGFloat = 5
    var localImage: UIImage? = nil

    /// 0.70 matches the typical trade-paperback proportion.
    static let aspectRatio: CGFloat = 0.70

    var body: some View {
        Group {
            if let image = localImage {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                GeneratedCoverView(book: book)
            }
        }
        .aspectRatio(Self.aspectRatio, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .stroke(Color.black.opacity(0.07), lineWidth: 0.5)
        )
        .shadow(color: Color.black.opacity(0.16), radius: 5, x: 0, y: 2)
    }
}

/// A deterministic typographic stand-in cover, in the spirit of WeRead's defaults.
struct GeneratedCoverView: View {
    let book: LibraryBook

    private var palette: [Color] {
        [
            Color(hex: "#3C6E71"), Color(hex: "#6B4F4F"), Color(hex: "#42607B"),
            Color(hex: "#4A5A48"), Color(hex: "#7B5E45"), Color(hex: "#544E68"),
            Color(hex: "#2F4858"), Color(hex: "#7A5C58"), Color(hex: "#455C4F"),
        ]
    }

    private var background: Color {
        let index = abs(book.key.hashValue) % palette.count
        return palette[index]
    }

    var body: some View {
        GeometryReader { geometry in
            let w = geometry.size.width
            let h = geometry.size.height
            ZStack {
                LinearGradient(
                    colors: [background.opacity(0.95), background.opacity(0.72)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                // Spine highlight.
                HStack(spacing: 0) {
                    Rectangle()
                        .fill(Color.black.opacity(0.16))
                        .frame(width: w * 0.05)
                    Spacer()
                }
                VStack(alignment: .leading, spacing: 0) {
                    Spacer(minLength: 0)
                    Text(book.name)
                        .font(.system(size: max(w * 0.14, 9), weight: .semibold, design: .serif))
                        .foregroundStyle(.white)
                        .lineLimit(4)
                        .minimumScaleFactor(0.6)
                        .multilineTextAlignment(.leading)
                        .padding(.horizontal, w * 0.11)
                    Spacer(minLength: w * 0.16)
                    if !book.author.isEmpty {
                        Text(book.author)
                            .font(.system(size: max(w * 0.085, 7)))
                            .foregroundStyle(.white.opacity(0.78))
                            .lineLimit(1)
                            .padding(.horizontal, w * 0.11)
                            .padding(.bottom, h * 0.09)
                    }
                }
            }
        }
    }
}

// MARK: - Section header

struct SectionHeader: View {
    let title: String
    var subtitle: String? = nil
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 18, weight: .semibold))
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 16)
    }
}

// MARK: - Chips

struct FilterChip: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                .foregroundStyle(isSelected ? Color.brand : Color.primary.opacity(0.7))
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(
                    Capsule().fill(isSelected ? Color.brandSoft : Color(.secondarySystemBackground))
                )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Progress bar

struct ThinProgressBar: View {
    var progress: Double
    var tint: Color = .brand
    var height: CGFloat = 3

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.08))
                Capsule()
                    .fill(tint)
                    .frame(width: max(0, min(1, progress)) * geometry.size.width)
            }
        }
        .frame(height: height)
    }
}

// MARK: - Empty state

struct EmptyStateView: View {
    let systemName: String
    let title: String
    var message: String? = nil
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: systemName)
                .font(.system(size: 42, weight: .light))
                .foregroundStyle(Color.primary.opacity(0.22))
            Text(title)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.secondary)
            if let message {
                Text(message)
                    .font(.system(size: 13))
                    .foregroundStyle(.tertiary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 40)
            }
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Color.brand)
                    .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Text helpers

extension String {
    /// Trims and collapses whitespace for compact list rendering.
    var condensedWhitespace: String {
        split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }
}

// MARK: - Haptics

enum Haptics {
    static func tap() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    static func select() {
        UISelectionFeedbackGenerator().selectionChanged()
    }
}
