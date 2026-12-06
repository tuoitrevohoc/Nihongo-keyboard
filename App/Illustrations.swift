import SwiftUI

/// The app's pictures. They are drawn here rather than exported, so they stay sharp
/// and follow dark mode. The motif comes from the icon: a white key with a red mark.

/// A keycap with a character on it.
struct ArtKey: View {
    var text: String
    var size: CGFloat = 56
    var filled = false
    var angle: Double = 0

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
            .fill(filled ? AnyShapeStyle(Brand.gradient) : AnyShapeStyle(Brand.key))
            .frame(width: size, height: size)
            .overlay(Text(text).font(.system(size: size * 0.52, weight: .semibold))
                .foregroundStyle(filled ? Color.white : Brand.red))
            .shadow(color: Color.black.opacity(0.12), radius: size * 0.14, y: size * 0.08)
            .rotationEffect(.degrees(angle))
    }
}

/// A rounded speech bubble.
struct Bubble: View {
    var text: String
    var caption: String?
    var filled = false

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(text).font(.subheadline.weight(.bold)).foregroundStyle(filled ? Color.white : Color.primary)
            if let caption {
                Text(caption).font(.caption2).foregroundStyle(filled ? Color.white.opacity(0.85) : Color.secondary)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 7)
        .background(filled ? AnyShapeStyle(Brand.gradient) : AnyShapeStyle(Brand.key),
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .shadow(color: Color.black.opacity(0.10), radius: 8, y: 4)
        .fixedSize()
    }
}

/// The soft red shapes behind every picture.
struct Backdrop: View {
    var height: CGFloat

    var body: some View {
        ZStack {
            Circle().fill(Brand.red.opacity(0.10)).frame(width: height, height: height)
            Circle().fill(Brand.red.opacity(0.08)).frame(width: height * 0.38, height: height * 0.38)
                .offset(x: -height * 0.62, y: height * 0.30)
            Circle().fill(Brand.red.opacity(0.07)).frame(width: height * 0.24, height: height * 0.24)
                .offset(x: height * 0.64, y: -height * 0.34)
        }
    }
}

/// A fixed-height stage for a picture, so that every step lines up.
private struct Stage<Content: View>: View {
    var height: CGFloat = 190
    @ViewBuilder var content: Content

    var body: some View {
        ZStack {
            Backdrop(height: height)
            content
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// Romaji going in, Japanese and its meaning coming out.
struct WelcomeArt: View {
    var body: some View {
        Stage(height: 210) {
            ArtKey(text: "あ", size: 104, filled: true)
            ArtKey(text: "か", size: 54, angle: -10).offset(x: -112, y: -48)
            ArtKey(text: "字", size: 54, angle: 8).offset(x: 112, y: -30)
            ArtKey(text: "カ", size: 42, angle: 12).offset(x: -74, y: 66)
            Bubble(text: "nǐ hǎo").offset(x: -36, y: -86)
            Bubble(text: "你好", caption: Loc("xin chào", "hello"), filled: true).offset(x: 88, y: 62)
        }
    }
}

/// A small iPhone with the keyboard list on it.
struct AddKeyboardArt: View {
    var added: Bool

    private func row(_ title: String, highlighted: Bool = false) -> some View {
        HStack(spacing: 8) {
            Text(title).font(.caption.weight(highlighted ? .bold : .regular))
                .foregroundStyle(highlighted ? Brand.red : .secondary)
            Spacer(minLength: 0)
            if highlighted {
                Image(systemName: added ? "checkmark.circle.fill" : "plus.circle.fill")
                    .font(.footnote).foregroundStyle(added ? Brand.green : Brand.red)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 32)
        .background(highlighted ? Brand.red.opacity(0.10) : .clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    var body: some View {
        Stage {
            VStack(spacing: 2) {
                Capsule().fill(Color(uiColor: .label).opacity(0.85)).frame(width: 44, height: 11).padding(.top, 8).padding(.bottom, 8)
                row("English")
                row("Tiếng Việt")
                row("Nihongo", highlighted: true)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .frame(width: 168, height: 170, alignment: .top)
            .background(Brand.card, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Color(uiColor: .label).opacity(0.85), lineWidth: 3))
            .shadow(color: Color.black.opacity(0.12), radius: 14, y: 8)
            ArtKey(text: "あ", size: 48, filled: true, angle: 10).offset(x: 112, y: 46)
        }
    }
}

/// A shield: what is typed stays on the iPhone.
struct FullAccessArt: View {
    var body: some View {
        Stage(height: 130) {
            Image(systemName: "shield.fill")
                .font(.system(size: 96))
                .foregroundStyle(Brand.gradient)
                .shadow(color: Brand.red.opacity(0.28), radius: 14, y: 8)
            Image(systemName: "lock.fill").font(.system(size: 32, weight: .semibold)).foregroundStyle(.white).offset(y: -2)
            ArtKey(text: "訳", size: 48, angle: -10).offset(x: -104, y: -22)
            Bubble(text: Loc("Trên máy", "On device")).offset(x: 104, y: 34)
        }
    }
}

/// One character, two meaning languages.
struct LanguageArt: View {
    var body: some View {
        Stage(height: 150) {
            ArtKey(text: "学", size: 84, filled: true).offset(x: -62)
            Bubble(text: "học", caption: "Tiếng Việt").offset(x: 72, y: -32)
            Bubble(text: "study", caption: "English", filled: true).offset(x: 86, y: 32)
        }
    }
}

/// The real keyboard, from a screenshot in the asset catalog.
struct KeyboardPicture: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 0) {
                Text("私は").foregroundStyle(.secondary)
                Text("学生").fontWeight(.bold)
                Text("です").foregroundStyle(.secondary)
            }
            .font(.body)
            Text(Loc("学生: học sinh, sinh viên", "学生: student")).font(.footnote).foregroundStyle(.secondary)
            HStack(spacing: 6) {
                candidate("私は学生です", "watashi wa gakusei desu", highlighted: true)
                candidate("私", "watashi")
                candidate("わたし", nil)
            }
            HStack(spacing: 5) {
                ForEach(Array("qwertyuiop"), id: \.self) { key in
                    Text(String(key)).font(.system(size: 15)).frame(maxWidth: .infinity, minHeight: 30)
                        .background(Brand.key, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
            }
        }
        .padding(12)
        .background(Brand.screen, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Loc("Bàn phím Nihongo đang gõ watashihagakuseidesu, gợi ý 私は学生です, nghĩa là tôi là học sinh",
                                "The Nihongo keyboard typing watashihagakuseidesu, offering 私は学生です, meaning I am a student"))
    }

    private func candidate(_ text: String, _ reading: String?, highlighted: Bool = false) -> some View {
        VStack(spacing: 0) {
            Text(text).font(.system(size: 15, weight: highlighted ? .semibold : .regular))
                .foregroundStyle(highlighted ? Color.blue : Color.primary)
            if let reading { Text(reading).font(.system(size: 9)).foregroundStyle(.secondary) }
        }
        .lineLimit(1)
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(highlighted ? AnyShapeStyle(Color.blue.opacity(0.12)) : AnyShapeStyle(Color.clear),
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

/// An open book with a character on its page.
struct DictionaryArt: View {
    var body: some View {
        Stage(height: 170) {
            HStack(spacing: 2) {
                UnevenPage(leading: true).overlay(Text("字").font(.system(size: 46, weight: .semibold)).foregroundStyle(Brand.red))
                UnevenPage(leading: false).overlay(
                    VStack(alignment: .leading, spacing: 8) {
                        Text("ji").font(.footnote.weight(.bold)).foregroundStyle(Brand.red)
                        ForEach([50.0, 62, 40], id: \.self) { width in
                            Capsule().fill(Color(uiColor: .systemGray4)).frame(width: width, height: 5)
                        }
                    })
            }
            .shadow(color: Color.black.opacity(0.12), radius: 14, y: 8)
            ArtKey(text: "語", size: 42, filled: true, angle: 10).offset(x: 118, y: -46)
        }
    }
}

private struct UnevenPage: View {
    var leading: Bool

    var body: some View {
        UnevenRoundedRectangleCompat(leading: leading).fill(Brand.card).frame(width: 96, height: 124)
    }
}

/// Rounded on the outer corners only.
private struct UnevenRoundedRectangleCompat: Shape {
    var leading: Bool

    func path(in rect: CGRect) -> Path {
        let corners: UIRectCorner = leading ? [.topLeft, .bottomLeft] : [.topRight, .bottomRight]
        return Path(UIBezierPath(roundedRect: rect, byRoundingCorners: corners, cornerRadii: CGSize(width: 16, height: 16)).cgPath)
    }
}

/// A corrected sentence, for the empty grammar page.
struct GrammarArt: View {
    var body: some View {
        Stage(height: 150) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Brand.red)
                    Text("大きいな家").strikethrough(color: Brand.red).foregroundStyle(.secondary)
                }
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Brand.green)
                    Text("大きい家").fontWeight(.semibold)
                }
            }
            .font(.title3)
            .padding(16)
            .background(Brand.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .shadow(color: Color.black.opacity(0.10), radius: 12, y: 6)
        }
    }
}

/// Keys and a sparkle, for Nihongo Pro.
struct ProArt: View {
    var body: some View {
        Stage(height: 104) {
            ArtKey(text: "あ", size: 68, filled: true)
            ArtKey(text: "訳", size: 42, angle: -10).offset(x: -74, y: 6)
            ArtKey(text: "文", size: 42, angle: 10).offset(x: 74, y: 6)
            Image(systemName: "sparkles").font(.system(size: 22)).foregroundStyle(Brand.red).offset(x: 46, y: -40)
        }
    }
}

/// What the line above the keyboard shows for one sentence: the meaning of its
/// last word on the free plan, the whole sentence with Pro.
struct SentenceCompareArt: View {
    var body: some View {
        VStack(spacing: 8) {
            line(tag: Text(Loc("Miễn phí", "Free")).font(.caption2.weight(.heavy)).foregroundStyle(.secondary),
                 word: "吗", meaning: Loc("trợ từ nghi vấn", "question particle"), pro: false)
            line(tag: ProBadge(), word: nil, meaning: Loc("Mai bạn có rảnh không?", "Are you free tomorrow?"), pro: true)
        }
        .accessibilityElement(children: .combine)
    }

    private func line(tag: some View, word: String?, meaning: String, pro: Bool) -> some View {
        HStack(alignment: .top, spacing: 10) {
            tag.frame(width: 52, alignment: .leading).padding(.top, 3)
            VStack(alignment: .leading, spacing: 2) {
                Text("明日、時間ありますか").font(.subheadline.weight(.semibold))
                Group {
                    if let word {
                        Text(word + ": ").fontWeight(.semibold).foregroundColor(.primary) + Text(meaning)
                    } else {
                        Text(meaning).fontWeight(.semibold)
                    }
                }
                .font(.footnote)
                .foregroundStyle(pro ? Brand.red : Color.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(Brand.key, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .strokeBorder(pro ? Brand.red.opacity(0.6) : Color.clear, lineWidth: 1.5))
    }
}
