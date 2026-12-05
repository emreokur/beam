import Foundation

enum TranslatorService {
    static func googleTranslate(lang1: String, lang2: String, lang3: String?, text: String) async -> [String] {
        var targets = [lang1, lang2]
        if let lang3, !lang3.isEmpty {
            targets.append(lang3)
        }

        return await withTaskGroup(of: (Int, String).self) { group in
            for (idx, target) in targets.enumerated() {
                group.addTask {
                    let translated = await translateSingle(text: text, to: target)
                    return (idx, translated ?? "")
                }
            }
            var ordered = Array(repeating: "", count: targets.count)
            for await (idx, val) in group {
                if idx < ordered.count { ordered[idx] = val }
            }
            return ordered
        }
    }

    private static func translateSingle(text: String, to targetLang: String) async -> String? {
        guard var components = URLComponents(string: "https://translate.googleapis.com/translate_a/single") else {
            return nil
        }
        components.queryItems = [
            URLQueryItem(name: "client", value: "gtx"),
            URLQueryItem(name: "sl", value: "auto"),
            URLQueryItem(name: "tl", value: targetLang),
            URLQueryItem(name: "dt", value: "t"),
            URLQueryItem(name: "q", value: text),
        ]
        guard let url = components.url else { return nil }
        var req = URLRequest(url: url)
        req.timeoutInterval = 8
        req.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")

        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let json = try? JSONSerialization.jsonObject(with: data) as? [Any],
              let sentences = json.first as? [Any]
        else { return nil }

        var output = ""
        for entry in sentences {
            if let pair = entry as? [Any], let chunk = pair.first as? String {
                output += chunk
            }
        }
        return output.isEmpty ? nil : output
    }
}
