import Foundation

/// 本地优先（Vision OCR / 粘贴公告文案）的语义提取与正则合并器。
/// 1. 送入端侧 Apple 智能前强制剔除票务敏感字段（订单号、身份证、手机号、取票码等）。
/// 2. 确定性正则（`ShowScreenshotRecognitionService`）优先保底日期与时间，端侧语义模型补齐演出名、多艺人阵容、城市与场馆。
/// 3. 未开启 Apple 智能或超时/失败时，无感退回纯正则结果。
struct ShowTextSemanticDraftParser: Sendable {
    var regexParser: ShowScreenshotRecognitionService = ShowScreenshotRecognitionService()
    var semanticEngine: any OnDeviceShowTextExtracting = LiveOnDeviceTextExtractionEngine()
    var calendar: Calendar = .current

    /// 用于截图 OCR：先脱敏，并行/顺序跑正则 + 端侧语义，合并输出 `ShowDraft`。
    func draftFromOCR(
        recognizedText: String,
        referenceDate: Date = Date()
    ) async -> ShowDraft? {
        let sanitized = regexParser.sanitizedText(from: recognizedText)
        guard !sanitized.isEmpty else { return nil }

        let regexDraft = regexParser.draft(fromRecognizedText: sanitized)
        let semanticPayload = await semanticEngine.extractShow(
            from: sanitized,
            referenceDate: referenceDate
        )
        return Self.merge(
            regexDraft: regexDraft,
            semanticPayload: semanticPayload,
            source: .screenshotOCR,
            referenceDate: referenceDate,
            calendar: calendar
        )
    }

    /// 用于用户直接粘贴的一段无链接演出公告文案（微信群 / 小红书文字）。
    /// 仅当同时识别出「名称/艺人 + 日期或场馆/城市」等至少 2 类高置信字段时才成立，避免把随便一句标题误当公告。
    func draftFromAnnouncementText(
        _ rawText: String,
        referenceDate: Date = Date()
    ) async -> ShowDraft? {
        let sanitized = regexParser.sanitizedText(from: rawText)
        guard sanitized.count >= 12 else { return nil }

        let regexDraft = regexParser.draft(fromRecognizedText: sanitized)
        let semanticPayload = await semanticEngine.extractShow(
            from: sanitized,
            referenceDate: referenceDate
        )
        guard let merged = Self.merge(
            regexDraft: regexDraft,
            semanticPayload: semanticPayload,
            source: .link,
            referenceDate: referenceDate,
            calendar: calendar
        ) else {
            return nil
        }
        let hasIdentity = merged.recognizedFields.contains(.name) || merged.recognizedFields.contains(.artist)
        let hasWhenOrWhere = merged.recognizedFields.contains(.date)
            || (merged.recognizedFields.contains(.city) && merged.recognizedFields.contains(.venueName))
        guard hasIdentity && hasWhenOrWhere else { return nil }
        return merged
    }

    /// 纯合并函数（便于单元测试覆盖各种正则/端侧组合）。
    static func merge(
        regexDraft: ShowDraft?,
        semanticPayload: OnDeviceExtractedShowPayload?,
        source: ShowDraftSource,
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) -> ShowDraft? {
        guard let semantic = semanticPayload else {
            return regexDraft
        }

        var recognizedFields = regexDraft?.recognizedFields ?? []

        // 日期策略：正则显式解析到的日期最稳；仅当正则未识别日期且非 TBA 时采用端侧 ISO 日期。
        let finalDate: Date
        if let regexDraft, regexDraft.recognizedFields.contains(.date) {
            finalDate = regexDraft.date
        } else if !semantic.isDateUnannounced,
                  let iso = semantic.dateISO,
                  let parsed = parseISODate(iso, calendar: calendar) {
            finalDate = parsed
            recognizedFields.insert(.date)
        } else if semantic.isDateUnannounced {
            finalDate = calendar.date(byAdding: .month, value: 1, to: calendar.startOfDay(for: referenceDate))
                ?? calendar.startOfDay(for: referenceDate)
        } else {
            finalDate = regexDraft?.date ?? calendar.startOfDay(for: referenceDate)
        }

        // 时间策略：正则优先，缺失时由端侧 HH:mm 补齐。
        var finalStartTime = regexDraft?.startTime
        if finalStartTime == nil,
           recognizedFields.contains(.date),
           let hhmm = semantic.startTimeHHmm,
           let parsedTime = parseTime(hhmm, on: finalDate, calendar: calendar) {
            finalStartTime = parsedTime
            recognizedFields.insert(.startTime)
        }

        // 演出名称：语义模型通常比 OCR 首行更干净，若语义给出有效名称优先采用，否则保留正则。
        let regexName = regexDraft?.name.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let semanticName = semantic.showName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let finalName = !semanticName.isEmpty ? semanticName : regexName
        if !finalName.isEmpty {
            recognizedFields.insert(.name)
        }

        // 城市与场馆：正则启发式容易带上整行噪音，端侧语义提取到有效值时优先采用，否则保留正则。
        let regexCity = regexDraft?.city.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let semanticCity = semantic.city?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let finalCity = !semanticCity.isEmpty ? semanticCity : regexCity
        if !finalCity.isEmpty {
            recognizedFields.insert(.city)
        }

        let regexVenue = regexDraft?.venueName.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let semanticVenue = semantic.venueName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let finalVenue = !semanticVenue.isEmpty ? semanticVenue : regexVenue
        if !finalVenue.isEmpty {
            recognizedFields.insert(.venueName)
        }

        // 艺人阵容：合并去重，语义模型补充的排在正则后面。
        let existingArtists = regexDraft?.artists ?? []
        let semanticSlots = semantic.artists.map { ArtistSlot(name: $0, avatarURL: nil) }
        let finalArtists = ShowDuplicateMatcher.mergedArtistSlots(
            existing: existingArtists,
            incoming: semanticSlots
        )
        if !finalArtists.isEmpty {
            recognizedFields.insert(.artist)
        }

        guard !finalName.isEmpty
                || !finalCity.isEmpty
                || !finalVenue.isEmpty
                || !finalArtists.isEmpty
                || recognizedFields.contains(.date) else {
            return nil
        }

        var draft = ShowDraft(name: finalName, date: finalDate, source: source)
        draft.startTime = finalStartTime
        draft.city = finalCity
        draft.venueName = finalVenue
        draft.artists = finalArtists
        draft.recognizedFields = recognizedFields
        return draft
    }

    private static func parseISODate(_ raw: String, calendar: Calendar) -> Date? {
        let parts = raw.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3,
              (2000...2100).contains(parts[0]),
              (1...12).contains(parts[1]),
              (1...31).contains(parts[2]) else {
            return nil
        }
        let comps = DateComponents(calendar: calendar, year: parts[0], month: parts[1], day: parts[2])
        guard let date = comps.date else { return nil }
        let check = calendar.dateComponents([.year, .month, .day], from: date)
        guard check.year == parts[0], check.month == parts[1], check.day == parts[2] else {
            return nil
        }
        return date
    }

    private static func parseTime(_ hhmm: String, on date: Date, calendar: Calendar) -> Date? {
        let parts = hhmm.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2,
              (0...23).contains(parts[0]),
              (0...59).contains(parts[1]) else {
            return nil
        }
        var comps = calendar.dateComponents([.year, .month, .day], from: date)
        comps.hour = parts[0]
        comps.minute = parts[1]
        return calendar.date(from: comps)
    }
}
