import Foundation

/// Third-party code that ships inside the app binary, with the license notice its license
/// requires in every copy (B-090). The texts are the packages' own `LICENSE` files at the
/// versions pinned in `Package.resolved`; hard line wraps are joined into paragraphs so they
/// reflow on screen. `OpenSourceLicensesTests` fails when a pinned package has no entry here.
///
/// The texts stay in English on purpose: a license is shown verbatim, never translated.
nonisolated struct OpenSourceLicense: Identifiable, Sendable {
    /// The package identity from `Package.resolved`, for example `feedkit`.
    let id: String
    let name: String
    let licenseName: String
    let projectURL: URL
    let text: String
}

nonisolated enum OpenSourceLicenses {
    /// Where the public source mirror of Wave lives (GPL-3.0-or-later).
    static let sourceCodeURL = URL(string: "https://github.com/Biggie239/wave-rss")!

    static let all: [OpenSourceLicense] = [
        OpenSourceLicense(
            id: "feedkit",
            name: "FeedKit",
            licenseName: "MIT License",
            projectURL: URL(string: "https://github.com/nmdias/FeedKit")!,
            text: """
            The MIT License (MIT)

            Copyright (c) 2016 - 2025 Nuno Dias

            \(mitBody)
            """
        ),
        OpenSourceLicense(
            id: "swiftsoup",
            name: "SwiftSoup",
            licenseName: "MIT License",
            projectURL: URL(string: "https://github.com/scinfu/SwiftSoup")!,
            text: """
            The MIT License

            Copyright (c) 2009-2025 Jonathan Hedley <https://jsoup.org/>
            Copyright (c) 2016-2025 Nabil Chatbi (Swift port)

            \(mitBody)
            """
        ),
    ]

    /// The MIT permission and warranty paragraphs, identical in both packages.
    private static let mitBody = """
    Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:

    The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.

    THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
    """
}
