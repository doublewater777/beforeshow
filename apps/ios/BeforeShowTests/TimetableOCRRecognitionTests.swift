import XCTest
import UIKit
@testable import BeforeShow

@MainActor
final class TimetableOCRRecognitionTests: XCTestCase {
    private let recognizer = TimetableImageRecognizer(timeZoneIdentifier: "Asia/Shanghai")

    func testVerticalDayLabelsSeparateBothStageColumns() async throws {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 1000, height: 1700)).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 1000, height: 1700))

            func draw(_ text: String, centerX: CGFloat, y: CGFloat, size: CGFloat) {
                let attributes: [NSAttributedString.Key: Any] = [
                    .font: UIFont.boldSystemFont(ofSize: size), .foregroundColor: UIColor.black
                ]
                let width = (text as NSString).size(withAttributes: attributes).width
                (text as NSString).draw(at: CGPoint(x: centerX - width / 2, y: y), withAttributes: attributes)
            }

            draw("草莓舞台", centerX: 370, y: 230, size: 34)
            draw("爱舞台", centerX: 730, y: 230, size: 34)
            let artists = [
                [["OrangeOcean", "IslandMood", "Madi", "Mosaic", "SoundFragments", "Rose"],
                 ["Hamburger", "TwoHundred", "SummerBand", "LandlordCat", "Shark", "DOUDOU"]],
                [["Chairs", "Yu", "Wei", "Gary", "Fiona", "Tiger"],
                 ["Liao", "Chen", "Yang", "Waa", "Hsu", "Cheer"]]
            ]
            for day in 0..<2 {
                let top: CGFloat = day == 0 ? 324 : 980
                let date = "10.\(17 + day)" as NSString
                let attributes: [NSAttributedString.Key: Any] = [
                    .font: UIFont.boldSystemFont(ofSize: 55), .foregroundColor: UIColor.black
                ]
                context.cgContext.saveGState()
                context.cgContext.translateBy(x: 60, y: top + date.size(withAttributes: attributes).width)
                context.cgContext.rotate(by: -.pi / 2)
                date.draw(at: .zero, withAttributes: attributes)
                context.cgContext.restoreGState()
                for stage in 0..<2 {
                    for row in 0..<6 {
                        let y = top + CGFloat(row) * 84
                        let centerX: CGFloat = stage == 0 ? 370 : 730
                        let hour = 14 + row
                        draw("\(hour):10-\(hour):50", centerX: centerX, y: y, size: 24)
                        draw(artists[day][stage][row], centerX: centerX, y: y + 30, size: 32)
                    }
                }
            }
            draw("10.17-18", centerX: 500, y: 1580, size: 55)
        }

        let draft = try await recognizer.recognize(images: [image], defaultYear: 2026)
        XCTAssertEqual(draft.summary.dateRangeDescription, "10.17 - 10.18")
        XCTAssertEqual(draft.days.map { $0.stages.count }, [2, 2])
        XCTAssertEqual(draft.days.map { $0.stages.flatMap(\.performances).count }, [12, 12])
        let namesByDay = draft.days.map { Set($0.stages.flatMap(\.performances).map(\.artistName)) }
        XCTAssertTrue(namesByDay.first?.contains("OrangeOcean") == true)
        XCTAssertTrue(namesByDay.first?.contains("Hamburger") == true)
        XCTAssertTrue(namesByDay.last?.contains("Chairs") == true)
        XCTAssertTrue(namesByDay.last?.contains("Liao") == true)
    }

    func testTaihuBayMultiImageRecognitionAndMerge() async throws {
        let files = [
            "/Users/water/Downloads/时刻表/太湖湾音乐节/IMG_4226.JPG",
            "/Users/water/Downloads/时刻表/太湖湾音乐节/IMG_4227.JPG",
            "/Users/water/Downloads/时刻表/太湖湾音乐节/IMG_4228.JPG",
            "/Users/water/Downloads/时刻表/太湖湾音乐节/IMG_4229.JPG"
        ]
        var images: [UIImage] = []
        for path in files {
            guard FileManager.default.fileExists(atPath: path),
                  let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
                  let img = UIImage(data: data) else {
                continue
            }
            images.append(img)
        }
        guard images.count == 4 else {
            throw XCTSkip("Local sample files not found at expected path")
        }

        let draft = try await recognizer.recognize(images: images)
        XCTAssertEqual(draft.days.count, 4)
        XCTAssertEqual(draft.summary.dayCount, 4)
        XCTAssertGreaterThanOrEqual(draft.summary.performanceCount, 40)
        XCTAssertEqual(draft.summary.dateRangeDescription, "10.01 - 10.04")

        // Invariant check: builds valid Timetable domain entity
        let timetable = try draft.buildTimetable()
        XCTAssertEqual(timetable.orderedDays.count, 4)
        XCTAssertEqual(timetable.orderedDays.map(\.orderedStages.count), [1, 1, 1, 1])
    }

    func testTianmushanRecognition() async throws {
        let path = "/Users/water/Downloads/时刻表/天目山音乐节.JPG"
        guard FileManager.default.fileExists(atPath: path),
              let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
              let image = UIImage(data: data) else {
            throw XCTSkip("Local sample files not found at expected path")
        }

        let draft = try await recognizer.recognize(images: [image])
        XCTAssertEqual(draft.days.count, 2)
        XCTAssertEqual(draft.summary.dayCount, 2)
        XCTAssertEqual(draft.summary.dateRangeDescription, "10.02 - 10.03")
        XCTAssertGreaterThanOrEqual(draft.summary.stageCount, 2)
        XCTAssertGreaterThanOrEqual(draft.summary.performanceCount, 20)

        let timetable = try draft.buildTimetable()
        XCTAssertEqual(timetable.orderedDays.count, 2)
    }

    func testBubblingIslandRecognition() async throws {
        let path = "/Users/water/Downloads/时刻表/泡泡岛时刻表.PNG"
        guard FileManager.default.fileExists(atPath: path),
              let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
              let image = UIImage(data: data) else {
            throw XCTSkip("Local sample files not found at expected path")
        }

        let draft = try await recognizer.recognize(images: [image])
        XCTAssertEqual(draft.days.count, 2)
        XCTAssertEqual(draft.summary.dateRangeDescription, "10.03 - 10.04")
        XCTAssertGreaterThanOrEqual(draft.summary.performanceCount, 20)

        let timetable = try draft.buildTimetable()
        XCTAssertEqual(timetable.orderedDays.count, 2)
    }

    func testNanjingRoamingRecognition() async throws {
        let path = "/Users/water/Downloads/时刻表/南京漫游.JPG"
        guard FileManager.default.fileExists(atPath: path),
              let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
              let image = UIImage(data: data) else {
            throw XCTSkip("Local sample files not found at expected path")
        }

        let draft = try await recognizer.recognize(images: [image])
        XCTAssertEqual(draft.days.count, 3)
        XCTAssertEqual(draft.summary.dateRangeDescription, "10.02 - 10.04")
        XCTAssertGreaterThanOrEqual(draft.summary.performanceCount, 20)

        let timetable = try draft.buildTimetable()
        XCTAssertEqual(timetable.orderedDays.count, 3)
    }

    func testManualCorrectionsOnDraft() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        var comp = DateComponents()
        comp.year = 2026; comp.month = 10; comp.day = 2; comp.hour = 0; comp.minute = 0
        let dayDate = cal.startOfDay(for: cal.date(from: comp)!)

        let perf1 = TimetableDraftPerformance(
            artistName: "Wrong Artist",
            startsAt: cal.date(bySettingHour: 14, minute: 0, second: 0, of: dayDate)!,
            endsAt: cal.date(bySettingHour: 15, minute: 0, second: 0, of: dayDate)!
        )
        let perf2 = TimetableDraftPerformance(
            artistName: "Delete Me",
            startsAt: cal.date(bySettingHour: 16, minute: 0, second: 0, of: dayDate)!,
            endsAt: cal.date(bySettingHour: 17, minute: 0, second: 0, of: dayDate)!
        )
        let stage = TimetableDraftStage(name: "Old Stage", sortOrder: 0, performances: [perf1, perf2])
        let day = TimetableDraftDay(date: dayDate, stages: [stage])
        var draft = TimetableDraft(timeZoneIdentifier: "Asia/Shanghai", days: [day])

        // 1. Correct artist name and time
        let newStart = cal.date(bySettingHour: 14, minute: 30, second: 0, of: dayDate)!
        let newEnd = cal.date(bySettingHour: 15, minute: 30, second: 0, of: dayDate)!
        draft.updatePerformance(id: perf1.id, artistName: "Correct Artist", startsAt: newStart, endsAt: newEnd)
        XCTAssertEqual(draft.days[0].stages[0].performances[0].artistName, "Correct Artist")
        XCTAssertEqual(draft.days[0].stages[0].performances[0].startsAt, newStart)
        XCTAssertEqual(draft.days[0].stages[0].performances[0].endsAt, newEnd)

        // 2. Correct stage name
        draft.updateStageName(stageID: stage.id, newName: "Main Stage")
        XCTAssertEqual(draft.days[0].stages[0].name, "Main Stage")

        // 3. Delete performance
        draft.removePerformance(id: perf2.id)
        XCTAssertEqual(draft.days[0].stages[0].performances.count, 1)

        // 4. Invariant check: builds valid Timetable
        let timetable = try draft.buildTimetable()
        XCTAssertEqual(timetable.orderedDays[0].orderedStages[0].name, "Main Stage")
        XCTAssertEqual(timetable.orderedDays[0].orderedStages[0].orderedPerformances.first?.artistName, "Correct Artist")
    }

    func testEmptyAndNonImageErrors() async {
        do {
            _ = try await recognizer.recognize(images: [])
            XCTFail("Should throw missingImageData")
        } catch {
            XCTAssertEqual(error as? TimetableRecognitionError, .missingImageData)
        }

        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 100, height: 100))
        let blankImage = renderer.image { ctx in
            UIColor.black.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 100, height: 100))
        }

        do {
            _ = try await recognizer.recognize(images: [blankImage])
            XCTFail("Should throw noTimetableFound")
        } catch {
            XCTAssertEqual(error as? TimetableRecognitionError, .noTimetableFound)
        }
    }

    func testTimetableClockFollowsTheShowsOwnZoneInsteadOfShanghai() throws {
        let day = Date(timeIntervalSince1970: 1790956800)
        let named = try Show(name: "LA", date: day, startTime: day, timeZoneIdentifier: "America/Los_Angeles")
        XCTAssertEqual(named.timetableTimeZoneIdentifier, "America/Los_Angeles")

        let offsetOnly = try Show(name: "Denver", date: day, startTime: day, timeZoneSecondsFromGMT: -7 * 3600)
        XCTAssertEqual(TimeZone(identifier: offsetOnly.timetableTimeZoneIdentifier)?.secondsFromGMT(for: day), -7 * 3600)

        let manual = try Show(name: "Manual", date: day, startTime: day)
        XCTAssertEqual(manual.timetableTimeZoneIdentifier, TimeZone.current.identifier)
    }

    func testFailedRecognitionClearsThePreviousImportDraft() async throws {
        let day = Date(timeIntervalSince1970: 1790956800)
        let show = try Show(name: "Festival", date: day, startTime: day.addingTimeInterval(20 * 3600))
        let performance = TimetableDraftPerformance(artistName: "Previous Artist", startsAt: day.addingTimeInterval(20 * 3600), endsAt: day.addingTimeInterval(21 * 3600))
        let coordinator = TimetableManagementCoordinator()
        coordinator.draft = TimetableDraft(timeZoneIdentifier: "Asia/Shanghai", days: [
            TimetableDraftDay(date: day, stages: [TimetableDraftStage(name: "Main", sortOrder: 0, performances: [performance])])
        ])
        let blank = UIGraphicsImageRenderer(size: CGSize(width: 100, height: 100)).image { context in
            UIColor.black.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 100, height: 100))
        }

        await coordinator.recognize(images: [blank], show: show)

        XCTAssertNotNil(coordinator.recognitionError)
        XCTAssertNil(coordinator.draft)
        XCTAssertFalse(coordinator.isRecognizing)
    }
}
