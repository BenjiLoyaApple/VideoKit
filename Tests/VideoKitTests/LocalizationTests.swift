import Foundation
import Testing
@testable import VideoKit

struct LocalizationTests {
    @Test(arguments: [
        ("ru", "Failed to load the selected video.", "Не удалось загрузить выбранное видео."),
        ("ru", "The video couldn't be downloaded.", "Не удалось скачать видео."),
        ("ar", "The video is larger than %@.", "حجم الفيديو أكبر من %@."),
        ("ru", "The video is too long to fit in %@.", "Видео слишком длинное, чтобы уместиться в %@.")
    ])
    func packageShipsItsOwnTranslations(language: String, key: String, expected: String) throws {
        // Given
        let path = try #require(Bundle.module.path(forResource: language, ofType: "lproj"))
        let bundle = try #require(Bundle(path: path))

        // When
        let translation = bundle.localizedString(forKey: key, value: nil, table: nil)

        // Then
        #expect(translation == expected)
    }
}
