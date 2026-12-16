import Foundation
import Testing

@testable import DashcamKit

// 実機の応答はまだないので、MiVue 866 などで報告されている形に合わせた例で確かめる。
// ER20 の実際の応答が取れたら、ここに足す。

@Test func aitStatusOK() {
  #expect(AITParser.isOK(Data("0\nOK\n".utf8)))
  #expect(AITParser.isOK(Data("0\r\nOK\r\nCamera.Preview.MJPEG.status.record=Recording\r\n".utf8)))
  #expect(!AITParser.isOK(Data("<html>404 Not Found</html>".utf8)))
  #expect(!AITParser.isOK(Data("723\nOK\n".utf8)))  // 0 以外はエラー
}

@Test func aitProperties() {
  let data = Data("0\nOK\nVendor.DeviceInfo.Version.Firmware=1.0.2\n".utf8)
  #expect(AITParser.properties(data)["Vendor.DeviceInfo.Version.Firmware"] == "1.0.2")
}

@Test func aitDirList() {
  let xml = """
    <?xml version="1.0" encoding="UTF-8"?>
    <DCIM>
    <file>
    <name>/SD/Normal/F/FILE261216-120000F.MP4</name>
    <format>mov</format>
    <size>104857600</size>
    <attr>RW</attr>
    <time>2026-12-16 12:00:00</time>
    </file>
    <file>
    <name>/SD/Normal/F/FILE261216-120100F.MP4</name>
    <format>mov</format>
    <size>52428800</size>
    <attr>RW</attr>
    <time>2026-12-16 12:01:00</time>
    </file>
    <amount>2</amount>
    </DCIM>
    """
  let files = AITParser.parseDir(Data(xml.utf8), category: .normal)
  #expect(files.count == 2)
  #expect(files[0].path == "/SD/Normal/F/FILE261216-120000F.MP4")
  #expect(files[0].name == "FILE261216-120000F.MP4")
  #expect(files[0].size == 104_857_600)
  #expect(files[0].time == "2026-12-16 12:00:00")
  #expect(files[0].isVideo)
}

@Test func aitBrokenXMLFallsBackToRegex() {
  // & がエスケープされていない壊れた XML
  let xml = "<DCIM><file><name>/SD/Photo/A&B.JPG</name><size>10</size></file></DCIM>"
  let files = AITParser.parseDir(Data(xml.utf8), category: .photo)
  #expect(files.count == 1)
  #expect(files.first?.name == "A&B.JPG")
  #expect(files.first?.isPhoto == true)
}

@Test func aitEmptyList() {
  let files = AITParser.parseDir(Data("<DCIM><amount>0</amount></DCIM>".utf8), category: .event)
  #expect(files.isEmpty)
}

@Test func novatekList() {
  let xml = """
    <?xml version="1.0" encoding="UTF-8" ?>
    <LIST>
    <ALLFile><File>
    <NAME>2026_1216_120000_001.MP4</NAME>
    <FPATH>A:\\CARDV\\MOVIE\\2026_1216_120000_001.MP4</FPATH>
    <SIZE>1000</SIZE>
    <TIMECODE>1234</TIMECODE>
    <TIME>2026/12/16 12:00:00</TIME>
    <ATTR>32</ATTR></File>
    </ALLFile>
    <ALLFile><File>
    <NAME>2026_1216_120500_002.MP4</NAME>
    <FPATH>A:\\CARDV\\MOVIE\\RO\\2026_1216_120500_002.MP4</FPATH>
    <SIZE>2000</SIZE>
    <TIME>2026/12/16 12:05:00</TIME>
    </File></ALLFile>
    </LIST>
    """
  let files = NovatekParser.parseFileList(Data(xml.utf8))
  #expect(files.count == 2)
  #expect(files[0].path == "/CARDV/MOVIE/2026_1216_120000_001.MP4")
  #expect(files[0].category == .normal)
  #expect(files[1].category == .event)
}

@Test func downloadURLEncoding() throws {
  let client = DashcamClient(host: "192.72.1.1", kind: .ait)
  let url = try client.downloadURL(
    for: DashcamFile(path: "/SD/Normal/F/A B.MP4", category: .normal))
  #expect(url.absoluteString == "http://192.72.1.1/SD/Normal/F/A%20B.MP4")
}

@Test func pathGetsLeadingSlash() {
  #expect(DashcamFile(path: "SD/x.MP4", category: .normal).path == "/SD/x.MP4")
}

@Test func listResponseMustBeXML() {
  #expect(throws: DashcamError.self) {
    try DashcamClient.requireXML(Data("723\nUnknown property\n".utf8), root: "DCIM")
  }
  #expect(throws: Never.self) {
    try DashcamClient.requireXML(Data("<?xml version=\"1.0\"?>\n<DCIM>\n</DCIM>".utf8), root: "DCIM")
  }
}
