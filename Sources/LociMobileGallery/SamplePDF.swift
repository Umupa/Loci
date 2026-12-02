import Foundation

/// A small PDF written by hand, so the gallery can show a paper without drawing one.
enum SamplePDF {
  /// A letter-sized page for each list of lines, set in Helvetica from the top left.
  static func pages(_ pages: [[String]]) -> Data {
    let font = 3 + pages.count * 2
    var objects = [
      "<< /Type /Catalog /Pages 2 0 R >>",
      "<< /Type /Pages /Kids [\(pages.indices.map { "\(3 + $0 * 2) 0 R" }.joined(separator: " "))] /Count \(pages.count) >>",
    ]
    for (index, lines) in pages.enumerated() {
      let text = lines.enumerated().map { line, words in
        "BT /F1 \(line == 0 ? 18 : 12) Tf 72 \(720 - line * 22) Td (\(escaped(words))) Tj ET"
      }.joined(separator: "\n")
      objects.append(
        "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Resources << /Font << /F1 \(font) 0 R >> >> "
          + "/Contents \(4 + index * 2) 0 R >>")
      objects.append("<< /Length \(text.utf8.count) >>\nstream\n\(text)\nendstream")
    }
    objects.append("<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>")
    var file = "%PDF-1.4\n"
    var offsets: [Int] = []
    for (index, object) in objects.enumerated() {
      offsets.append(file.utf8.count)
      file += "\(index + 1) 0 obj\n\(object)\nendobj\n"
    }
    let table = file.utf8.count
    file += "xref\n0 \(objects.count + 1)\n0000000000 65535 f \n"
    file += offsets.map { String(repeating: "0", count: 10 - String($0).count) + "\($0) 00000 n \n" }.joined()
    file += "trailer\n<< /Size \(objects.count + 1) /Root 1 0 R >>\nstartxref\n\(table)\n%%EOF\n"
    return Data(file.utf8)
  }

  private static func escaped(_ words: String) -> String {
    words.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "(", with: "\\(")
      .replacingOccurrences(of: ")", with: "\\)")
  }
}
