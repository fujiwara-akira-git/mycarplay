import Foundation

/// ドラレコが返す XML の一覧を、レコード(タグ名 → 文字列)の配列にする。
///
/// 安いカメラの XML は壊れていることがあるので、XMLParser が失敗したら
/// 正規表現で <record>...</record> を拾い直す。タグ名は小文字にそろえる。
enum RecordExtractor {
  static func records(in data: Data, recordTag: String) -> [[String: String]] {
    let collector = Collector(recordTag: recordTag.lowercased())
    let parser = XMLParser(data: data)
    parser.delegate = collector
    if parser.parse(), !collector.records.isEmpty {
      return collector.records
    }
    return regexRecords(in: data, recordTag: recordTag)
  }

  private static func regexRecords(in data: Data, recordTag: String) -> [[String: String]] {
    let text = String(decoding: data, as: UTF8.self)
    guard
      let block = try? NSRegularExpression(
        pattern: "<\(recordTag)>(.*?)</\(recordTag)>",
        options: [.caseInsensitive, .dotMatchesLineSeparators]),
      let field = try? NSRegularExpression(
        pattern: "<([A-Za-z0-9_]+)>([^<]*)</\\1>", options: [])
    else { return [] }
    let ns = text as NSString
    return block.matches(in: text, range: NSRange(location: 0, length: ns.length)).map { m in
      let inner = ns.substring(with: m.range(at: 1))
      let innerNS = inner as NSString
      var rec: [String: String] = [:]
      for f in field.matches(in: inner, range: NSRange(location: 0, length: innerNS.length)) {
        let key = innerNS.substring(with: f.range(at: 1)).lowercased()
        let value = innerNS.substring(with: f.range(at: 2))
          .trimmingCharacters(in: .whitespacesAndNewlines)
        rec[key] = decodeEntities(value)
      }
      return rec
    }
  }

  private static func decodeEntities(_ s: String) -> String {
    s.replacingOccurrences(of: "&lt;", with: "<")
      .replacingOccurrences(of: "&gt;", with: ">")
      .replacingOccurrences(of: "&quot;", with: "\"")
      .replacingOccurrences(of: "&apos;", with: "'")
      .replacingOccurrences(of: "&amp;", with: "&")
  }

  private final class Collector: NSObject, XMLParserDelegate {
    let recordTag: String
    var records: [[String: String]] = []
    private var current: [String: String]?
    private var text = ""

    init(recordTag: String) { self.recordTag = recordTag }

    func parser(
      _ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
      qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]
    ) {
      if elementName.lowercased() == recordTag { current = [:] }
      text = ""
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
      text += string
    }

    func parser(
      _ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?,
      qualifiedName qName: String?
    ) {
      let tag = elementName.lowercased()
      if tag == recordTag {
        if let current { records.append(current) }
        current = nil
      } else if current != nil {
        current?[tag] = text.trimmingCharacters(in: .whitespacesAndNewlines)
      }
      text = ""
    }
  }
}

/// AIT 系 CGI(MiVue 866 / Rider DC Pro と同じ方式)の応答の解析。
public enum AITParser {
  /// action=get&property=status などの応答が成功か。
  /// 形式は 1 行目が数字(0 なら成功)、2 行目が "OK"。
  public static func isOK(_ data: Data) -> Bool {
    let lines = String(decoding: data, as: UTF8.self)
      .split(whereSeparator: \.isNewline)
      .map { $0.trimmingCharacters(in: .whitespaces) }
      .filter { !$0.isEmpty }
    return lines.count >= 2 && lines[0] == "0" && lines[1] == "OK"
  }

  /// action=get の応答の "キー=値" 行を辞書にする。
  public static func properties(_ data: Data) -> [String: String] {
    var result: [String: String] = [:]
    for line in String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline) {
      guard let eq = line.firstIndex(of: "=") else { continue }
      let key = line[..<eq].trimmingCharacters(in: .whitespaces)
      let value = line[line.index(after: eq)...].trimmingCharacters(in: .whitespaces)
      if !key.isEmpty { result[key] = value }
    }
    return result
  }

  /// action=dir の応答(<DCIM><file><name>..</name><size>..</size><time>..</time></file>...)。
  public static func parseDir(_ data: Data, category: FileCategory) -> [DashcamFile] {
    RecordExtractor.records(in: data, recordTag: "file").compactMap { rec in
      guard let name = rec["name"], !name.isEmpty else { return nil }
      return DashcamFile(
        path: name,
        size: rec["size"].flatMap { Int64($0) },
        time: rec["time"],
        category: category)
    }
  }
}

/// Novatek 系(cmd=3015)の応答の解析。
public enum NovatekParser {
  /// <LIST><ALLFile><File><NAME>..</NAME><FPATH>A:\CARDV\MOVIE\..</FPATH>
  /// <SIZE>..</SIZE><TIME>2026/12/16 12:00:00</TIME></File>...
  public static func parseFileList(_ data: Data) -> [DashcamFile] {
    RecordExtractor.records(in: data, recordTag: "file").compactMap { rec in
      guard let fpath = rec["fpath"] ?? rec["name"], !fpath.isEmpty else { return nil }
      let path = httpPath(fromCameraPath: fpath)
      return DashcamFile(
        path: path,
        size: rec["size"].flatMap { Int64($0) },
        time: rec["time"],
        category: category(forPath: path))
    }
  }

  /// "A:\CARDV\MOVIE\X.MP4" → "/CARDV/MOVIE/X.MP4"
  public static func httpPath(fromCameraPath p: String) -> String {
    var s = p.replacingOccurrences(of: "\\", with: "/")
    if let colon = s.firstIndex(of: ":"), s.distance(from: s.startIndex, to: colon) == 1 {
      s = String(s[s.index(after: colon)...])
    }
    return s.hasPrefix("/") ? s : "/" + s
  }

  /// フォルダ名から種類を推定する。RO / EMR / EVENT はイベント、PARK は駐車、PHOTO は写真。
  public static func category(forPath path: String) -> FileCategory {
    let folders = path.uppercased().split(separator: "/").dropLast()
    if folders.contains(where: { $0 == "RO" || $0.hasPrefix("EMR") || $0.hasPrefix("EVENT") }) {
      return .event
    }
    if folders.contains(where: { $0.hasPrefix("PARK") }) { return .parking }
    if folders.contains(where: { $0.hasPrefix("PHOTO") }) { return .photo }
    return .normal
  }
}
