import SwiftUI

/// Addresses the App Store requires. They must be live before release.
enum NihongoLinks {
    private static let site = "https://tuoitrevohoc.github.io/nihongo/"
    static let terms = URL(string: site + "terms")!
    static let privacy = URL(string: site + "privacy")!
}

/// The sources of Nihongo's data, as their licences ask. Each entry matches
/// data/README.md.
struct Source: Identifiable {
    var name: String
    var credit: String
    var license: String
    var url: String

    var id: String { name }

    static let dictionaries = [
        Source(name: "JMdict", credit: "The Electronic Dictionary Research and Development Group (EDRDG), Jim Breen",
               license: "CC BY-SA 4.0", url: "https://www.edrdg.org/wiki/index.php/JMdict-EDICT_Dictionary_Project"),
        Source(name: "KANJIDIC2", credit: "EDRDG", license: "CC BY-SA 4.0",
               url: "https://www.edrdg.org/wiki/index.php/KANJIDIC_Project"),
        Source(name: "Mozc open dictionary", credit: "Google; IPAdic (NAIST); Okinawa dictionary",
               license: "BSD-3-Clause / IPAdic licence", url: "https://github.com/google/mozc"),
        Source(name: "Kanjium", credit: "Uros O. (pitch accents)", license: "CC BY-SA 4.0",
               url: "https://github.com/mifunetoshiro/kanjium"),
    ]

    static let others = [
        Source(name: "KanjiVG", credit: "Ulrich Apel and contributors (handwriting)", license: "CC BY-SA 3.0",
               url: "https://kanjivg.tagaini.net"),
        Source(name: "Tanaka Corpus / Tatoeba", credit: "Yasuhito Tanaka; Tatoeba contributors (examples, word-pair counts)",
               license: "CC BY 2.0 FR", url: "https://tatoeba.org"),
        Source(name: "JLPT vocabulary lists", credit: "Jonathan Waller (tanos.co.uk), via stephenmk/yomitan-jlpt-vocab",
               license: "CC BY", url: "https://github.com/stephenmk/yomitan-jlpt-vocab"),
        Source(name: "kanji-data", credit: "David Gouveia (JLPT levels of kanji)", license: "MIT",
               url: "https://github.com/davidluzgouveia/kanji-data"),
        Source(name: "Zhong", credit: "The keyboard this one is built on", license: "Same as this project",
               url: "https://github.com/tuoitrevohoc/Zhong-keyboard"),
    ]
}

struct AboutView: View {
    static let licenses: [(title: String, file: String)] = [
        ("CC BY-SA 4.0 (JMdict, KANJIDIC2, Kanjium)", "LICENSE.jmdict"),
        ("Mozc, IPAdic", "LICENSE.mozc"),
        ("CC BY-SA 3.0 (KanjiVG)", "LICENSE.kanjivg"),
        ("CC BY 2.0 FR (Tanaka Corpus)", "LICENSE.tatoeba"),
    ]

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }

    var body: some View {
        List {
            Section {
                VStack(spacing: 8) {
                    LogoTile(size: 72)
                    Text("Nihongo").font(.title2.weight(.bold))
                    Text(Loc("Bàn phím học tiếng Nhật", "Japanese Learning Keyboard")).foregroundStyle(.secondary)
                    Text(Loc("Phiên bản %1$@", "Version %1$@", "\(version)")).font(.footnote).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            }
            Section {
                Link(Loc("Điều khoản sử dụng", "Terms of Use"), destination: NihongoLinks.terms)
                Link(Loc("Chính sách quyền riêng tư", "Privacy Policy"), destination: NihongoLinks.privacy)
            }
            Section {
                ForEach(Source.dictionaries) { row($0) }
            } header: {
                Text(Loc("Từ điển", "Dictionaries"))
            } footer: {
                Text(Loc("Dữ liệu nghĩa trong Nihongo được rút gọn, kết hợp và chỉnh sửa từ các nguồn này, phát hành theo CC BY-SA 4.0. CVDICT phần lớn do AI dịch nên có thể có lỗi.",
                       "Nihongo's meaning data is trimmed, combined and edited from these sources, and is distributed under CC BY-SA 4.0. CVDICT is largely AI-translated and can contain errors."))
            }
            Section(Loc("Dữ liệu và mã nguồn khác", "Other data and code")) {
                ForEach(Source.others) { row($0) }
            }
            Section(Loc("Toàn văn giấy phép", "Full license texts")) {
                ForEach(Self.licenses, id: \.file) { item in
                    NavigationLink(item.title) { LicenseText(title: item.title, file: item.file) }
                }
            }
        }
        .navigationTitle(Loc("Giới thiệu", "About"))
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder private func row(_ source: Source) -> some View {
        if let url = URL(string: source.url) {
            Link(destination: url) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(source.name).foregroundStyle(.primary)
                        Text("\(source.credit) · \(source.license)").font(.footnote).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "arrow.up.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
}

/// A licence file from the app's resources.
struct LicenseText: View {
    var title: String
    var file: String

    private var text: String {
        Bundle.main.url(forResource: file, withExtension: nil)
            .flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
    }

    var body: some View {
        ScrollView {
            Text(text).font(.system(.footnote, design: .monospaced)).padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}
