import CoreLocation
import Foundation
import MapKit
import Observation

// MARK: - User City Location & Catalog Matching

struct UserLocatedPlace: Equatable, Sendable {
    let city: String
    let administrativeArea: String?
    let subLocality: String?
    let fullContext: String?

    init(
        city: String,
        administrativeArea: String? = nil,
        subLocality: String? = nil,
        fullContext: String? = nil
    ) {
        self.city = city
        self.administrativeArea = administrativeArea
        self.subLocality = subLocality
        self.fullContext = fullContext
    }
}

enum ApprovedShowCatalogLocationMatcher {
    enum MatchResult: Equatable, Sendable {
        case city(String)
        case region(String, displayCity: String)
        case unmatched(displayCity: String)

        var displayLabel: String {
            switch self {
            case let .city(city): return city
            case let .region(_, displayCity): return displayCity
            case let .unmatched(displayCity): return displayCity
            }
        }

        var matchedCity: String? {
            if case let .city(city) = self { return city }
            return nil
        }

        var matchedRegion: String? {
            if case let .region(region, _) = self { return region }
            return nil
        }
    }

    struct SectionedCatalog: Equatable {
        let nearbyTitle: String?
        let nearbyShows: [ApprovedCatalogShow]
        let otherShows: [ApprovedCatalogShow]
    }

    static let regionByProvince: [String: String] = [
        "北京": "华北", "天津": "华北", "河北": "华北", "山西": "华北", "内蒙古": "华北",
        "辽宁": "东北", "吉林": "东北", "黑龙江": "东北",
        "上海": "华东", "江苏": "华东", "浙江": "华东", "安徽": "华东", "福建": "华东", "江西": "华东", "山东": "华东",
        "河南": "华中", "湖北": "华中", "湖南": "华中",
        "广东": "华南", "广西": "华南", "海南": "华南",
        "重庆": "西南", "四川": "西南", "贵州": "西南", "云南": "西南", "西藏": "西南",
        "陕西": "西北", "甘肃": "西北", "青海": "西北", "宁夏": "西北", "新疆": "西北"
    ]

    private static let latinPlaceAliases: [String: String] = [
        "beijing": "北京", "peking": "北京", "shanghai": "上海", "guangzhou": "广州", "canton": "广州",
        "shenzhen": "深圳", "chengdu": "成都", "hangzhou": "杭州", "nanjing": "南京", "wuhan": "武汉",
        "suzhou": "苏州", "chongqing": "重庆", "xi'an": "西安", "xian": "西安", "changsha": "长沙",
        "tianjin": "天津", "qingdao": "青岛", "xiamen": "厦门", "ningbo": "宁波", "zhengzhou": "郑州",
        "fuzhou": "福州", "jinan": "济南", "hefei": "合肥", "foshan": "佛山", "dongguan": "东莞",
        "kunming": "昆明", "guiyang": "贵阳", "nanning": "南宁", "haikou": "海口", "sanya": "三亚",
        "shenyang": "沈阳", "dalian": "大连", "harbin": "哈尔滨", "changchun": "长春", "taiyuan": "太原",
        "shijiazhuang": "石家庄", "nanchang": "南昌", "lanzhou": "兰州", "urumqi": "乌鲁木齐",
        "wuxi": "无锡", "changzhou": "常州", "wenzhou": "温州", "shaoxing": "绍兴", "jiaxing": "嘉兴",
        "zhuhai": "珠海", "zhongshan": "中山", "huizhou": "惠州", "quanzhou": "泉州", "yiwu": "义乌",
        "chengmai": "澄迈县", "guangdong": "广东", "zhejiang": "浙江", "jiangsu": "江苏", "sichuan": "四川",
        "hubei": "湖北", "hunan": "湖南", "henan": "河南", "shandong": "山东", "fujian": "福建",
        "anhui": "安徽", "jiangxi": "江西", "hebei": "河北", "shanxi": "山西", "shaanxi": "陕西",
        "liaoning": "辽宁", "jilin": "吉林", "heilongjiang": "黑龙江", "guangxi": "广西", "hainan": "海南",
        "yunnan": "云南", "guizhou": "贵州", "gansu": "甘肃", "xinjiang": "新疆"
    ]

    static func normalizePlaceToken(_ raw: String?) -> String? {
        guard var value = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else {
            return nil
        }
        let lower = value.lowercased()
            .replacingOccurrences(of: " city", with: "")
            .replacingOccurrences(of: " province", with: "")
            .replacingOccurrences(of: " municipality", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if let mapped = latinPlaceAliases[lower] {
            return mapped
        }
        let suffixes = [
            "维吾尔自治区", "壮族自治区", "回族自治区", "自治区", "特别行政区",
            "土家族苗族自治州", "苗族侗族自治州", "藏族羌族自治州",
            "彝族自治州", "白族自治州", "傣族自治州", "朝鲜族自治州",
            "蒙古族自治州", "哈萨克自治州", "自治州", "地区"
        ]
        for suffix in suffixes where value.hasSuffix(suffix) && value.count > suffix.count {
            value = String(value.dropLast(suffix.count))
            break
        }
        if value.hasSuffix("省") && value.count > 1 {
            value = String(value.dropLast())
        } else if value.hasSuffix("市") && value.count > 1 {
            value = String(value.dropLast())
        }
        value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }

    static func placeFromAddressParts(
        cityName: String?,
        cityWithContext: String?,
        fullAddress: String?
    ) -> UserLocatedPlace? {
        let contextTokens = (cityWithContext ?? "")
            .split(whereSeparator: { $0 == "," || $0 == "，" || $0 == " " })
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        let primaryRaw = cityName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let primary = (primaryRaw?.isEmpty == false ? primaryRaw : contextTokens.first)
        guard let normalizedPrimary = normalizePlaceToken(primary) else { return nil }

        let admin = contextTokens.dropFirst().first.flatMap(normalizePlaceToken)
            ?? provinceFromFullAddress(fullAddress)
        return UserLocatedPlace(
            city: normalizedPrimary,
            administrativeArea: admin,
            subLocality: nil,
            fullContext: fullAddress ?? cityWithContext
        )
    }

    static func match(_ place: UserLocatedPlace, in shows: [ApprovedCatalogShow]) -> MatchResult {
        let availableCities = Array(Set(shows.map(\.city).filter { !$0.isEmpty }))
        let catalogLookup = buildCityLookup(from: availableCities)

        let rawCandidates: [String?] = [
            place.city,
            place.subLocality,
            place.administrativeArea
        ] + contextTokens(from: place.fullContext)

        for raw in rawCandidates {
            if let matched = lookupCity(raw, in: catalogLookup) {
                return .city(matched)
            }
        }

        if let context = place.fullContext, !context.isEmpty {
            let sortedCatalog = availableCities.sorted { $0.count > $1.count }
            for catalogCity in sortedCatalog {
                let stem = catalogCity.hasSuffix("县") ? String(catalogCity.dropLast()) : catalogCity
                guard stem.count >= 2 else { continue }
                if context.contains(catalogCity) || context.contains(stem) {
                    return .city(catalogCity)
                }
            }
        }

        let displayCity = normalizePlaceToken(place.city) ?? place.city
        let availableRegions = Set(shows.map(\.region))
        for raw in [place.administrativeArea, place.city, provinceFromFullAddress(place.fullContext)] {
            if let token = normalizePlaceToken(raw),
               let region = regionByProvince[token],
               availableRegions.contains(region) {
                return .region(region, displayCity: displayCity)
            }
        }

        return .unmatched(displayCity: displayCity)
    }

    static func section(_ shows: [ApprovedCatalogShow], near match: MatchResult?) -> SectionedCatalog {
        switch match {
        case let .city(city):
            let nearby = shows.filter { $0.city == city }
            let others = shows.filter { $0.city != city }
            guard !nearby.isEmpty else {
                return SectionedCatalog(nearbyTitle: nil, nearbyShows: [], otherShows: shows)
            }
            return SectionedCatalog(nearbyTitle: city, nearbyShows: nearby, otherShows: others)
        case let .region(region, _):
            let nearby = shows.filter { $0.region == region }
            let others = shows.filter { $0.region != region }
            guard !nearby.isEmpty else {
                return SectionedCatalog(nearbyTitle: nil, nearbyShows: [], otherShows: shows)
            }
            return SectionedCatalog(nearbyTitle: region, nearbyShows: nearby, otherShows: others)
        case .unmatched, .none:
            return SectionedCatalog(nearbyTitle: nil, nearbyShows: [], otherShows: shows)
        }
    }

    private static func buildCityLookup(from cities: [String]) -> [String: String] {
        var map: [String: String] = [:]
        for city in cities {
            if let norm = normalizePlaceToken(city)?.lowercased() {
                map[norm] = city
                if norm.hasSuffix("县") && norm.count > 2 {
                    map[String(norm.dropLast())] = city
                }
            }
            map[city.lowercased()] = city
        }
        return map
    }

    private static func lookupCity(_ raw: String?, in lookup: [String: String]) -> String? {
        guard let norm = normalizePlaceToken(raw)?.lowercased() else { return nil }
        if let direct = lookup[norm] { return direct }
        if norm.hasSuffix("县") && norm.count > 2, let withoutCounty = lookup[String(norm.dropLast())] {
            return withoutCounty
        }
        if let withCounty = lookup[norm + "县"] {
            return withCounty
        }
        return nil
    }

    private static func contextTokens(from fullContext: String?) -> [String?] {
        guard let fullContext, !fullContext.isEmpty else { return [] }
        return fullContext
            .split(whereSeparator: { $0 == "," || $0 == "，" || $0 == " " })
            .map { String($0) }
    }

    private static func provinceFromFullAddress(_ address: String?) -> String? {
        guard let address, !address.isEmpty else { return nil }
        for province in regionByProvince.keys.sorted(by: { $0.count > $1.count }) {
            if address.contains(province) {
                return province
            }
        }
        return nil
    }
}

// MARK: - CoreLocation City Resolver

@MainActor
@Observable
final class UserCityLocationController {
    enum Status: Equatable {
        case idle
        case locating
        case located(UserLocatedPlace)
        case denied
        case unavailable
    }

    private static let cacheTTL: TimeInterval = 10 * 60
    private static var cachedResult: (place: UserLocatedPlace, timestamp: Date)?

    private(set) var status: Status = .idle

    var locatedPlace: UserLocatedPlace? {
        if case let .located(place) = status { return place }
        return nil
    }

    var isLocating: Bool {
        status == .locating
    }

    @ObservationIgnored private let manager: CLLocationManager
    @ObservationIgnored private let delegateProxy: LocationDelegateProxy
    @ObservationIgnored private var pendingRequestAfterAuth = false
    @ObservationIgnored private var geocodeTask: Task<Void, Never>?
    @ObservationIgnored private var timeoutTask: Task<Void, Never>?

    init() {
        let manager = CLLocationManager()
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
        let proxy = LocationDelegateProxy()
        self.manager = manager
        self.delegateProxy = proxy
        manager.delegate = proxy

        proxy.onAuthorizationChange = { [weak self] authStatus in
            Task { @MainActor [weak self] in
                self?.handleAuthorizationChange(authStatus)
            }
        }
        proxy.onLocation = { [weak self] location in
            Task { @MainActor [weak self] in
                self?.handleLocation(location)
            }
        }
        proxy.onError = { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleLocationFailure()
            }
        }

        if let cached = Self.cachedResult, Date().timeIntervalSince(cached.timestamp) < Self.cacheTTL {
            status = .located(cached.place)
        }
    }

    /// 仅在已授权时静默刷新位置，不在页面打开时自动弹出系统定位权限窗。
    func refreshIfAuthorized() {
        if let cached = Self.cachedResult, Date().timeIntervalSince(cached.timestamp) < Self.cacheTTL {
            status = .located(cached.place)
            return
        }
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            beginLocationFix()
        case .denied, .restricted:
            status = .denied
        case .notDetermined:
            break
        @unknown default:
            break
        }
    }

    /// 用户主动点选「定位城市」时触发权限请求或刷新位置。
    func requestAndLocate() {
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            beginLocationFix()
        case .notDetermined:
            pendingRequestAfterAuth = true
            status = .locating
            manager.requestWhenInUseAuthorization()
        case .denied, .restricted:
            status = .denied
        @unknown default:
            status = .unavailable
        }
    }

    private func handleAuthorizationChange(_ authStatus: CLAuthorizationStatus) {
        switch authStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            if pendingRequestAfterAuth {
                pendingRequestAfterAuth = false
                beginLocationFix()
            }
        case .denied, .restricted:
            pendingRequestAfterAuth = false
            timeoutTask?.cancel()
            status = .denied
        case .notDetermined:
            break
        @unknown default:
            pendingRequestAfterAuth = false
        }
    }

    private func beginLocationFix() {
        status = .locating
        timeoutTask?.cancel()
        timeoutTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(8))
            guard !Task.isCancelled, let self, self.status == .locating else { return }
            self.handleLocationFailure()
        }
        manager.requestLocation()
    }

    private func handleLocation(_ location: CLLocation) {
        timeoutTask?.cancel()
        geocodeTask?.cancel()
        geocodeTask = Task { @MainActor [weak self] in
            let place = await Self.reverseGeocode(location)
            guard !Task.isCancelled, let self else { return }
            if let place {
                Self.cachedResult = (place, Date())
                self.status = .located(place)
            } else {
                self.handleLocationFailure()
            }
        }
    }

    private func handleLocationFailure() {
        timeoutTask?.cancel()
        if let cached = Self.cachedResult {
            status = .located(cached.place)
        } else if manager.authorizationStatus == .denied || manager.authorizationStatus == .restricted {
            status = .denied
        } else {
            status = .unavailable
        }
    }

    private static func reverseGeocode(_ location: CLLocation) async -> UserLocatedPlace? {
        let zhLocale = Locale(identifier: "zh_Hans_CN")
        if #available(iOS 26, *) {
            guard let request = MKReverseGeocodingRequest(location: location) else { return nil }
            request.preferredLocale = zhLocale
            guard let item = try? await request.mapItems.first,
                  let reps = item.addressRepresentations else {
                return nil
            }
            return ApprovedShowCatalogLocationMatcher.placeFromAddressParts(
                cityName: reps.cityName,
                cityWithContext: reps.cityWithContext(.short),
                fullAddress: reps.fullAddress(includingRegion: false, singleLine: true)
            )
        } else {
            guard let placemark = try? await CLGeocoder()
                .reverseGeocodeLocation(location, preferredLocale: zhLocale)
                .first else {
                return nil
            }
            let city = ApprovedShowCatalogLocationMatcher.normalizePlaceToken(placemark.locality)
                ?? ApprovedShowCatalogLocationMatcher.normalizePlaceToken(placemark.administrativeArea)
            guard let city else { return nil }
            return UserLocatedPlace(
                city: city,
                administrativeArea: ApprovedShowCatalogLocationMatcher.normalizePlaceToken(placemark.administrativeArea),
                subLocality: ApprovedShowCatalogLocationMatcher.normalizePlaceToken(placemark.subLocality),
                fullContext: [placemark.administrativeArea, placemark.locality, placemark.subLocality]
                    .compactMap { $0 }
                    .joined(separator: " ")
            )
        }
    }
}

private final class LocationDelegateProxy: NSObject, CLLocationManagerDelegate {
    var onAuthorizationChange: ((CLAuthorizationStatus) -> Void)?
    var onLocation: ((CLLocation) -> Void)?
    var onError: ((Error) -> Void)?

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        onAuthorizationChange?(manager.authorizationStatus)
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        if let location = locations.last {
            onLocation?(location)
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        onError?(error)
    }
}
