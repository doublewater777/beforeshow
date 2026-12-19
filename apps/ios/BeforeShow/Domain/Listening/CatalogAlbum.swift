import Foundation
import SwiftData

@Model
final class CatalogAlbum {
    @Attribute(.unique)
    private(set) var appleMusicAlbumID: String
    var title: String
    var artworkURL: String?
    var releaseDate: Date?
    var artistIDs: [String]
    private var storedArtistNames: [String]?
    var editorialText: String?
    private var storedGenreNames: [String]?
    var copyright: String?
    var recordLabelName: String?
    var contentRatingRawValue: String?
    private var storedAudioVariantRawValues: [String]?
    var isAppleDigitalMaster: Bool?
    var isCompilation: Bool?
    var isSingle: Bool?
    var appleMusicURL: String?
    var orderedTrackIDs: [String]
    var updatedAt: Date

    var artistNames: [String] { storedArtistNames ?? [] }
    var genreNames: [String] { storedGenreNames ?? [] }
    var audioVariantRawValues: [String] { storedAudioVariantRawValues ?? [] }

    init(
        appleMusicAlbumID: String,
        title: String,
        artworkURL: String? = nil,
        releaseDate: Date? = nil,
        artistIDs: [String] = [],
        artistNames: [String] = [],
        editorialText: String? = nil,
        genreNames: [String] = [],
        copyright: String? = nil,
        recordLabelName: String? = nil,
        contentRatingRawValue: String? = nil,
        audioVariantRawValues: [String] = [],
        isAppleDigitalMaster: Bool? = nil,
        isCompilation: Bool? = nil,
        isSingle: Bool? = nil,
        appleMusicURL: String? = nil,
        orderedTrackIDs: [String] = [],
        updatedAt: Date = Date()
    ) {
        self.appleMusicAlbumID = appleMusicAlbumID
        self.title = title
        self.artworkURL = artworkURL
        self.releaseDate = releaseDate
        self.artistIDs = artistIDs
        self.storedArtistNames = artistNames
        self.editorialText = editorialText
        self.storedGenreNames = genreNames
        self.copyright = copyright
        self.recordLabelName = recordLabelName
        self.contentRatingRawValue = contentRatingRawValue
        self.storedAudioVariantRawValues = audioVariantRawValues
        self.isAppleDigitalMaster = isAppleDigitalMaster
        self.isCompilation = isCompilation
        self.isSingle = isSingle
        self.appleMusicURL = appleMusicURL
        self.orderedTrackIDs = orderedTrackIDs
        self.updatedAt = updatedAt
    }

    convenience init(payload: ListeningCatalogAlbumPayload, updatedAt: Date) {
        self.init(
            appleMusicAlbumID: payload.albumID, title: payload.title, artworkURL: payload.artworkURL,
            releaseDate: payload.releaseDate, artistIDs: payload.artistIDs, artistNames: payload.artistNames,
            editorialText: payload.editorialText, genreNames: payload.genreNames, copyright: payload.copyright,
            recordLabelName: payload.recordLabelName, contentRatingRawValue: payload.contentRatingRawValue,
            audioVariantRawValues: payload.audioVariantRawValues, isAppleDigitalMaster: payload.isAppleDigitalMaster,
            isCompilation: payload.isCompilation, isSingle: payload.isSingle, appleMusicURL: payload.appleMusicURL,
            orderedTrackIDs: payload.orderedTrackIDs, updatedAt: updatedAt
        )
    }

    func apply(payload: ListeningCatalogAlbumPayload, updatedAt: Date) {
        title = payload.title
        artworkURL = payload.artworkURL
        releaseDate = payload.releaseDate
        artistIDs = payload.artistIDs
        storedArtistNames = payload.artistNames
        editorialText = payload.editorialText
        storedGenreNames = payload.genreNames
        copyright = payload.copyright
        recordLabelName = payload.recordLabelName
        contentRatingRawValue = payload.contentRatingRawValue
        storedAudioVariantRawValues = payload.audioVariantRawValues
        isAppleDigitalMaster = payload.isAppleDigitalMaster
        isCompilation = payload.isCompilation
        isSingle = payload.isSingle
        appleMusicURL = payload.appleMusicURL
        orderedTrackIDs = payload.orderedTrackIDs
        self.updatedAt = updatedAt
    }
}
