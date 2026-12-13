import Foundation
import ReadiumShared
import ReadiumStreamer

/// Opens downloaded books with Readium's parser stack.
final class PublicationLoader {
    static let shared = PublicationLoader()

    private let httpClient: HTTPClient
    private let assetRetriever: AssetRetriever
    private let opener: PublicationOpener

    private init() {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 60
        configuration.timeoutIntervalForResource = 600
        configuration.requestCachePolicy = .returnCacheDataElseLoad

        let client = DefaultHTTPClient(
            configuration: configuration,
            userAgent: "MoRead/1.0 (iOS)"
        )
        httpClient = client
        let retriever = AssetRetriever(httpClient: client)
        assetRetriever = retriever
        opener = PublicationOpener(
            parser: DefaultPublicationParser(
                httpClient: client,
                assetRetriever: retriever,
                pdfFactory: DefaultPDFDocumentFactory()
            )
        )
    }

    func open(url: URL) async throws -> Publication {
        guard let fileURL = FileURL(url: url) else {
            throw LoaderError.invalidFile(url.lastPathComponent)
        }
        let asset: Asset
        switch await assetRetriever.retrieve(url: fileURL) {
        case let .success(retrieved):
            asset = retrieved
        case let .failure(error):
            throw LoaderError.retrieve(String(describing: error))
        }

        switch await opener.open(asset: asset, allowUserInteraction: true) {
        case let .success(publication):
            return publication
        case let .failure(error):
            throw LoaderError.open(String(describing: error))
        }
    }

    enum LoaderError: LocalizedError {
        case invalidFile(String)
        case retrieve(String)
        case open(String)

        var errorDescription: String? {
            switch self {
            case let .invalidFile(name): return "无法读取文件：\(name)"
            case let .retrieve(message): return "解析文件失败：\(message)"
            case let .open(message): return "打开书籍失败：\(message)"
            }
        }
    }
}
