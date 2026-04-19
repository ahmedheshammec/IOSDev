import Foundation

struct MediumArticle: Codable, Identifiable {
    var id: String { slug }
    var slug: String
    var title: String
    var author: String
    var originalURL: String
    var savedAt: Date
    var readingTime: Int
    var tags: [String]
    var coverImage: String?
    var wordCount: Int

    enum CodingKeys: String, CodingKey {
        case slug, title, author, tags
        case originalURL  = "original_url"
        case savedAt      = "saved_at"
        case readingTime  = "reading_time"
        case coverImage   = "cover_image"
        case wordCount    = "word_count"
    }
}
