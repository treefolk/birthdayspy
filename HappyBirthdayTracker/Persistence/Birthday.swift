import Foundation
import SwiftData

@Model
final class Birthday {
    @Attribute(.unique) var id: UUID
    var name: String
    var birthDay: Int
    var birthMonth: Int
    var birthYear: Int?
    @Attribute(.externalStorage) var photoData: Data?

    init(value: BirthdayValue, photoData: Data? = nil) {
        id = value.id
        name = value.name.trimmingCharacters(in: .whitespacesAndNewlines)
        birthDay = value.day
        birthMonth = value.month
        birthYear = value.year
        self.photoData = photoData
    }

    var value: BirthdayValue {
        BirthdayValue(id: id, name: name, day: birthDay, month: birthMonth, year: birthYear)
    }

    func update(from value: BirthdayValue) {
        name = value.name.trimmingCharacters(in: .whitespacesAndNewlines)
        birthDay = value.day
        birthMonth = value.month
        birthYear = value.year
    }
}
