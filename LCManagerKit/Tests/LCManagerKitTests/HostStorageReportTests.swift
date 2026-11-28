import Foundation
import Testing
@testable import LCManagerKit

struct HostStorageReportTests {
    @Test
    func decodesVisibleStorageAndRejectsInvalidMeasurements() throws {
        let categories = """
        "categories":{"bundles":50,"containers":20,"temporary":5,"appGroup":10,"tweaks":15,"other":30}
        """
        let app = """
        "scope":"private","directory":"Reader.app","name":"Reader","bundleIdentifier":"test.reader","version":"1",
        "containers":[{"id":"local","name":"Default"},{"id":"external","name":"External","isExternal":true}]
        """
        let valid = Data("""
        {"version":1,\(categories),"apps":[{\(app),"bundleBytes":50,"containerBytes":{"local":20}}]}
        """.utf8)
        let report = try #require(HostStorageReport.decode(valid))
        #expect(report.totalBytes == 130)
        #expect(report.apps.first?.totalBytes == 70)
        #expect(report.apps.first?.containerBytes == ["local": 20])

        for invalidUsage in [
            #""isHidden":true,"bundleBytes":50,"containerBytes":{"local":20}"#,
            #""bundleBytes":50,"containerBytes":{"external":20}"#,
            #""bundleBytes":50,"containerBytes":{"local":-1}"#,
            #""bundleBytes":9223372036854775807,"containerBytes":{"local":20}"#
        ] {
            let invalid = Data("""
            {"version":1,\(categories),"apps":[{\(app),\(invalidUsage)}]}
            """.utf8)
            #expect(HostStorageReport.decode(invalid) == nil)
        }
    }
}
