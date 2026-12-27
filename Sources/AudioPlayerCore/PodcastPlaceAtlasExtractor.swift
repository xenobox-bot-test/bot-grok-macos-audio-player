import Foundation

public enum PodcastAtlasExtractor {
    struct KnownPlace {
        let name: String
        let aliases: [String]
        let region: String
        let country: String
        let category: PodcastAtlasCategory
        let latitude: Double
        let longitude: Double
    }

    static let known: [KnownPlace] = [
        KnownPlace(name: "Seoul", aliases: ["서울"], region: "East Asia", country: "South Korea", category: .city, latitude: 37.5665, longitude: 126.9780),
        KnownPlace(name: "Busan", aliases: ["부산"], region: "East Asia", country: "South Korea", category: .city, latitude: 35.1796, longitude: 129.0756),
        KnownPlace(name: "Incheon", aliases: ["인천"], region: "East Asia", country: "South Korea", category: .city, latitude: 37.4563, longitude: 126.7052),
        KnownPlace(name: "Jeju Island", aliases: ["Jeju", "제주도", "제주"], region: "East Asia", country: "South Korea", category: .nature, latitude: 33.4996, longitude: 126.5312),
        KnownPlace(name: "Tokyo", aliases: ["도쿄", "東京"], region: "East Asia", country: "Japan", category: .city, latitude: 35.6762, longitude: 139.6503),
        KnownPlace(name: "Kyoto", aliases: ["교토", "京都"], region: "East Asia", country: "Japan", category: .city, latitude: 35.0116, longitude: 135.7681),
        KnownPlace(name: "Osaka", aliases: ["오사카", "大阪"], region: "East Asia", country: "Japan", category: .city, latitude: 34.6937, longitude: 135.5023),
        KnownPlace(name: "Beijing", aliases: ["베이징"], region: "East Asia", country: "China", category: .city, latitude: 39.9042, longitude: 116.4074),
        KnownPlace(name: "Shanghai", aliases: ["상하이"], region: "East Asia", country: "China", category: .city, latitude: 31.2304, longitude: 121.4737),
        KnownPlace(name: "Hong Kong", aliases: ["홍콩"], region: "East Asia", country: "China", category: .city, latitude: 22.3193, longitude: 114.1694),
        KnownPlace(name: "Bangkok", aliases: ["방콕"], region: "Southeast Asia", country: "Thailand", category: .city, latitude: 13.7563, longitude: 100.5018),
        KnownPlace(name: "Singapore", aliases: ["싱가포르"], region: "Southeast Asia", country: "Singapore", category: .city, latitude: 1.3521, longitude: 103.8198),
        KnownPlace(name: "Hanoi", aliases: ["하노이"], region: "Southeast Asia", country: "Vietnam", category: .city, latitude: 21.0278, longitude: 105.8342),
        KnownPlace(name: "Mumbai", aliases: ["Bombay"], region: "South Asia", country: "India", category: .city, latitude: 19.0760, longitude: 72.8777),
        KnownPlace(name: "New Delhi", aliases: ["Delhi"], region: "South Asia", country: "India", category: .city, latitude: 28.6139, longitude: 77.2090),
        KnownPlace(name: "Taj Mahal", aliases: ["타지마할"], region: "South Asia", country: "India", category: .landmark, latitude: 27.1751, longitude: 78.0421),
        KnownPlace(name: "Dubai", aliases: ["두바이"], region: "Middle East", country: "United Arab Emirates", category: .city, latitude: 25.2048, longitude: 55.2708),
        KnownPlace(name: "Istanbul", aliases: ["이스탄불"], region: "Middle East", country: "Türkiye", category: .city, latitude: 41.0082, longitude: 28.9784),
        KnownPlace(name: "Jerusalem", aliases: ["예루살렘"], region: "Middle East", country: "Israel", category: .city, latitude: 31.7683, longitude: 35.2137),
        KnownPlace(name: "London", aliases: ["런던"], region: "Europe", country: "United Kingdom", category: .city, latitude: 51.5074, longitude: -0.1278),
        KnownPlace(name: "Edinburgh", aliases: ["에든버러"], region: "Europe", country: "United Kingdom", category: .city, latitude: 55.9533, longitude: -3.1883),
        KnownPlace(name: "Paris", aliases: ["파리"], region: "Europe", country: "France", category: .city, latitude: 48.8566, longitude: 2.3522),
        KnownPlace(name: "Eiffel Tower", aliases: ["에펠탑"], region: "Europe", country: "France", category: .landmark, latitude: 48.8584, longitude: 2.2945),
        KnownPlace(name: "Louvre", aliases: ["루브르"], region: "Europe", country: "France", category: .museum, latitude: 48.8606, longitude: 2.3376),
        KnownPlace(name: "Rome", aliases: ["로마"], region: "Europe", country: "Italy", category: .city, latitude: 41.9028, longitude: 12.4964),
        KnownPlace(name: "Florence", aliases: ["Firenze", "피렌체"], region: "Europe", country: "Italy", category: .city, latitude: 43.7696, longitude: 11.2558),
        KnownPlace(name: "Venice", aliases: ["Venezia", "베네치아"], region: "Europe", country: "Italy", category: .city, latitude: 45.4408, longitude: 12.3155),
        KnownPlace(name: "Colosseum", aliases: ["콜로세움"], region: "Europe", country: "Italy", category: .landmark, latitude: 41.8902, longitude: 12.4922),
        KnownPlace(name: "Berlin", aliases: ["베를린"], region: "Europe", country: "Germany", category: .city, latitude: 52.5200, longitude: 13.4050),
        KnownPlace(name: "Munich", aliases: ["München", "뮌헨"], region: "Europe", country: "Germany", category: .city, latitude: 48.1351, longitude: 11.5820),
        KnownPlace(name: "Barcelona", aliases: ["바르셀로나"], region: "Europe", country: "Spain", category: .city, latitude: 41.3874, longitude: 2.1686),
        KnownPlace(name: "Madrid", aliases: ["마드리드"], region: "Europe", country: "Spain", category: .city, latitude: 40.4168, longitude: -3.7038),
        KnownPlace(name: "Amsterdam", aliases: ["암스테르담"], region: "Europe", country: "Netherlands", category: .city, latitude: 52.3676, longitude: 4.9041),
        KnownPlace(name: "Lisbon", aliases: ["리스본"], region: "Europe", country: "Portugal", category: .city, latitude: 38.7223, longitude: -9.1393),
        KnownPlace(name: "Prague", aliases: ["프라하"], region: "Europe", country: "Czechia", category: .city, latitude: 50.0755, longitude: 14.4378),
        KnownPlace(name: "Vienna", aliases: [], region: "Europe", country: "Austria", category: .city, latitude: 48.2082, longitude: 16.3738),
        KnownPlace(name: "Athens", aliases: ["아테네"], region: "Europe", country: "Greece", category: .city, latitude: 37.9838, longitude: 23.7275),
        KnownPlace(name: "New York City", aliases: ["New York", "NYC", "뉴욕"], region: "North America", country: "United States", category: .city, latitude: 40.7128, longitude: -74.0060),
        KnownPlace(name: "San Francisco", aliases: ["샌프란시스코"], region: "North America", country: "United States", category: .city, latitude: 37.7749, longitude: -122.4194),
        KnownPlace(name: "Los Angeles", aliases: ["로스앤젤레스"], region: "North America", country: "United States", category: .city, latitude: 34.0522, longitude: -118.2437),
        KnownPlace(name: "Chicago", aliases: ["시카고"], region: "North America", country: "United States", category: .city, latitude: 41.8781, longitude: -87.6298),
        KnownPlace(name: "Boston", aliases: ["보스턴"], region: "North America", country: "United States", category: .city, latitude: 42.3601, longitude: -71.0589),
        KnownPlace(name: "Grand Canyon", aliases: ["그랜드캐니언"], region: "North America", country: "United States", category: .nature, latitude: 36.1069, longitude: -112.1129),
        KnownPlace(name: "Toronto", aliases: ["토론토"], region: "North America", country: "Canada", category: .city, latitude: 43.6532, longitude: -79.3832),
        KnownPlace(name: "Mexico City", aliases: ["멕시코시티"], region: "North America", country: "Mexico", category: .city, latitude: 19.4326, longitude: -99.1332),
        KnownPlace(name: "Rio de Janeiro", aliases: ["리우데자네이루"], region: "South America", country: "Brazil", category: .city, latitude:  -22.9068, longitude: -43.1729),
        KnownPlace(name: "Buenos Aires", aliases: ["부에노스아이레스"], region: "South America", country: "Argentina", category: .city, latitude: -34.6037, longitude: -58.3816),
        KnownPlace(name: "Machu Picchu", aliases: ["마추픽추"], region: "South America", country: "Peru", category: .landmark, latitude: -13.1631, longitude: -72.5450),
        KnownPlace(name: "Cairo", aliases: ["카이로"], region: "Africa", country: "Egypt", category: .city, latitude: 30.0444, longitude: 31.2357),
        KnownPlace(name: "Cape Town", aliases: ["케이프타운"], region: "Africa", country: "South Africa", category: .city, latitude:  -33.9249, longitude: 18.4241),
        KnownPlace(name: "Nairobi", aliases: ["나이로비"], region: "Africa", country: "Kenya", category: .city, latitude: -1.2921, longitude: 36.8219),
        KnownPlace(name: "Marrakech", aliases: ["Marrakesh"], region: "Africa", country: "Morocco", category: .city, latitude: 31.6295, longitude: -7.9811),
        KnownPlace(name: "Sydney", aliases: ["시드니"], region: "Oceania", country: "Australia", category: .city, latitude: -33.8688, longitude: 151.2093),
        KnownPlace(name: "Melbourne", aliases: ["멜버른"], region: "Oceania", country: "Australia", category: .city, latitude: -37.8136, longitude: 144.9631),
        KnownPlace(name: "Auckland", aliases: ["오클랜드"], region: "Oceania", country: "New Zealand", category: .city, latitude: -36.8485, longitude: 174.7633)
    ]

    struct Pattern {
        let regex: NSRegularExpression
        let place: PodcastAtlasPlace
        let targetID: UUID?
        let priority: Int
    }

    struct Match {
        let range: NSRange
        let place: PodcastAtlasPlace
        let targetID: UUID?
        let priority: Int
    }

    public static func knownLocation(named name: String) -> PodcastAtlasPlace? {
        let key = PodcastGlossaryText.key(name)
        guard !key.isEmpty else { return nil }
        guard let item = known.first(where: {
            PodcastGlossaryText.key($0.name) == key || $0.aliases.contains { PodcastGlossaryText.key($0) == key }
        }) else { return nil }
        return PodcastAtlasPlace(
            name: item.name,
            region: item.region,
            country: item.country,
            category: item.category,
            coordinate: PodcastAtlasCoordinate(latitude: item.latitude, longitude: item.longitude)
        )
    }

    static func isEastAsian(_ text: String) -> Bool {
        text.unicodeScalars.contains {
            (0xAC00...0xD7A3).contains($0.value) || (0x3040...0x30FF).contains($0.value) || (0x4E00...0x9FFF).contains($0.value)
        }
    }

    static func compile(_ name: String) -> NSRegularExpression? {
        let escaped = NSRegularExpression.escapedPattern(for: name)
        let ending: String
        if isEastAsian(name) {
            ending = "(?:에서는|에서|에는|으로|까지|부터|보다|처럼|에|은|는|이|가|을|를|의|와|과|도|로|만|で|に|の|は|を|へ)?(?![\\p{L}\\p{N}_])"
        } else {
            ending = "(?![\\p{L}\\p{N}_])"
        }
        return try? NSRegularExpression(
            pattern: "(?<![\\p{L}\\p{N}_])" + escaped + ending,
            options: [.caseInsensitive]
        )
    }

    static func patterns(for state: PodcastAtlasState) -> [Pattern] {
        var result: [Pattern] = []
        for saved in state.places {
            for name in saved.names {
                if let regex = compile(name) {
                    result.append(Pattern(regex: regex, place: saved, targetID: saved.id, priority: 2))
                }
            }
        }
        for item in known {
            let place = PodcastAtlasPlace(
                name: item.name,
                region: item.region,
                country: item.country,
                category: item.category,
                coordinate: PodcastAtlasCoordinate(latitude: item.latitude, longitude: item.longitude)
            )
            let savedIndex = state.matchingIndex(for: place)
            for name in [item.name] + item.aliases {
                guard let regex = compile(name) else { continue }
                if let savedIndex {
                    result.append(Pattern(regex: regex, place: state.places[savedIndex], targetID: state.places[savedIndex].id, priority: 1))
                } else {
                    result.append(Pattern(regex: regex, place: place, targetID: nil, priority: 1))
                }
            }
        }
        return result
    }

    static func category(for name: String) -> PodcastAtlasCategory {
        let key = PodcastGlossaryText.key(name)
        if key.contains("museum") || key.contains("gallery") || key.contains("박물관") { return .museum }
        if key.contains("restaurant") || key.contains("cafe") || key.contains("café") || key.contains("market") { return .food }
        if key.contains("park") || key.contains("beach") || key.contains("mountain") || key.contains("lake") { return .nature }
        if ["castle", "cathedral", "temple", "palace", "bridge", "tower"].contains(where: { key.contains($0) }) { return .landmark }
        return .other
    }

    static let contextualPatterns: [NSRegularExpression] = {
        let proper = #"\p{Lu}[\p{L}\p{M}'’-]*"#
        let sequence = proper + "(?:\\s+(?:(?:of|de|la|del)\\s+)?" + proper + "){0,3}"
        let triggers = "(?:visited|visiting|traveled to|travelled to|arrived in|arrived at|lived in|grew up in|born in|went to|walked through|stayed in|museum called|restaurant called|café called|cafe called|city of|town of|village of|island of)"
        let first = "(?i:" + triggers + ")\\s+(?:the\\s+)?(" + sequence + ")"
        let second = "()(" + proper + "(?:\\s+" + proper + "){0,2}\\s+(?:Museum|Park|Castle|Cathedral|Market|Temple|Palace|Bridge|Gallery|Beach|Restaurant|Library))(?![\\p{L}\\p{N}_])"
        return [first, second].compactMap { try? NSRegularExpression(pattern: $0) }
    }()

    static let ignoredNames: Set<String> = [
        "i", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday",
        "january", "february", "march", "april", "may", "june", "july", "august",
        "september", "october", "november", "december", "christmas", "the", "today", "tomorrow"
    ]

    public static func detect(in text: String, state: PodcastAtlasState) -> [PodcastAtlasSuggestionMatch] {
        detect(in: text, state: state, patterns: patterns(for: state))
    }

    static func detect(in text: String, state: PodcastAtlasState, patterns: [Pattern]) -> [PodcastAtlasSuggestionMatch] {
        let whole = NSRange(text.startIndex..<text.endIndex, in: text)
        var matches: [Match] = []
        for pattern in patterns {
            for result in pattern.regex.matches(in: text, range: whole) {
                matches.append(Match(range: result.range, place: pattern.place, targetID: pattern.targetID, priority: pattern.priority))
            }
        }
        for (patternIndex, regex) in contextualPatterns.enumerated() {
            for result in regex.matches(in: text, range: whole) {
                let group = patternIndex == 0 ? 1 : 2
                var range = result.range(at: group)
                guard range.location != NSNotFound, let swiftRange = Range(range, in: text) else { continue }
                var name = String(text[swiftRange])
                for prefix in ["The ", "In ", "At ", "We ", "Our ", "Visit ", "Visited "] where name.hasPrefix(prefix) {
                    let removed = (prefix as NSString).length
                    name = String(name.dropFirst(prefix.count))
                    range = NSRange(location: range.location + removed, length: range.length - removed)
                }
                if name.hasSuffix("'s") || name.hasSuffix("’s") {
                    name = String(name.dropLast(2))
                    range.length -= 2
                }
                guard !name.isEmpty, name.count <= 200, !ignoredNames.contains(PodcastGlossaryText.key(name)) else { continue }
                var place = PodcastAtlasPlace(name: name, category: category(for: name))
                let lowered = text.lowercased()
                if lowered.contains("city of " + name.lowercased()) || lowered.contains("town of " + name.lowercased()) {
                    place.category = .city
                }
                let target = state.matchingIndex(for: place)
                if let target {
                    place = state.places[target]
                } else if let item = known.first(where: {
                    PodcastGlossaryText.key($0.name) == PodcastGlossaryText.key(name) ||
                        $0.aliases.contains { PodcastGlossaryText.key($0) == PodcastGlossaryText.key(name) }
                }) {
                    place = PodcastAtlasPlace(
                        name: item.name, region: item.region, country: item.country, category: item.category,
                        coordinate: PodcastAtlasCoordinate(latitude: item.latitude, longitude: item.longitude)
                    )
                }
                matches.append(Match(range: range, place: place, targetID: target.map { state.places[$0].id }, priority: 0))
            }
        }
        matches.sort {
            if $0.range.length != $1.range.length { return $0.range.length > $1.range.length }
            if $0.priority != $1.priority { return $0.priority > $1.priority }
            return $0.range.location < $1.range.location
        }
        var accepted: [Match] = []
        for match in matches {
            let overlaps = accepted.contains { NSIntersectionRange($0.range, match.range).length > 0 }
            if !overlaps { accepted.append(match) }
        }
        accepted.sort { $0.range.location < $1.range.location }
        var result: [PodcastAtlasSuggestionMatch] = []
        var seen: Set<String> = []
        for match in accepted {
            guard let range = Range(match.range, in: text) else { continue }
            let identity = match.targetID?.uuidString ?? PodcastGlossaryText.key(match.place.name)
            if seen.insert(identity).inserted {
                result.append(PodcastAtlasSuggestionMatch(place: match.place, targetID: match.targetID, detectedText: String(text[range])))
            }
        }
        return result
    }

    public static func suggestions(cues: [TranscriptCue], track: AudioTrack, state: PodcastAtlasState) -> [PodcastAtlasSuggestion] {
        let compiled = patterns(for: state)
        var result: [PodcastAtlasSuggestion] = []
        for cue in cues {
            let text = PodcastGlossaryText.clean(cue.text)
            guard !text.isEmpty, let source = try? PodcastGlossarySource(track: track, timestamp: cue.startTime) else { continue }
            for match in detect(in: text, state: state, patterns: compiled) {
                var place = match.place
                let mention = PodcastAtlasMention(source: source, excerpt: String(text.prefix(3_000)))
                if let target = match.targetID,
                   let saved = state.places.first(where: { $0.id == target }),
                   saved.mentions.contains(where: { $0.sameMoment(as: mention) }) {
                    continue
                }
                place = PodcastAtlasPlace(
                    name: match.place.name,
                    region: match.place.region,
                    country: match.place.country,
                    category: match.place.category,
                    coordinate: match.place.coordinate
                )
                place.mentions = [mention]
                result.append(PodcastAtlasSuggestion(place: place, targetID: match.targetID, detectedText: match.detectedText))
            }
        }
        return result
    }
}

public struct PodcastAtlasSuggestionMatch: Equatable, Sendable {
    public let place: PodcastAtlasPlace
    public let targetID: UUID?
    public let detectedText: String
}
