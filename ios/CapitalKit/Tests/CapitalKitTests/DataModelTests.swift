import Foundation
import Testing

@testable import CapitalKit

struct DataModelTests {
  func check(_ json: String) -> Result<ImportFile.Summary, ImportFile.Problem> { ImportFile.check(Data(json.utf8)) }

  @Test func acceptsExportsFromEverySchemaVersion() {
    for version in 1...9 {
      let result = check(#"{"format":"capital-tracker","schema_version":\#(version),"accounts":[{}],"months":[{},{}]}"#)
      #expect(result == .success(ImportFile.Summary(accounts: 1, months: 2)))
    }
  }

  @Test func rejectsOtherFiles() {
    #expect(check("not json") == .failure(.notCapitalTracker))
    #expect(check(#"{"format":"other","schema_version":9,"accounts":[],"months":[]}"#) == .failure(.notCapitalTracker))
    #expect(check(#"{"format":"capital-tracker","schema_version":10,"accounts":[],"months":[]}"#) == .failure(.notCapitalTracker))
    #expect(check(#"{"format":"capital-tracker","schema_version":true,"accounts":[],"months":[]}"#) == .failure(.notCapitalTracker))
    #expect(check(#"{"format":"capital-tracker","schema_version":"9","accounts":[],"months":[]}"#) == .failure(.notCapitalTracker))
    #expect(check(#"{"format":"capital-tracker","schema_version":9,"accounts":{},"months":[]}"#) == .failure(.notCapitalTracker))
    #expect(ImportFile.check(Data(count: ImportFile.maxBytes + 1)) == .failure(.tooLarge))
  }

  @Test func updateVersionComparison() {
    let status = Fixture.decode(UpdateStatus.self, #"{"enabled":true,"release":{"version":"1.6.0"}}"#)
    #expect(status.canUpdate(from: "1.5.0"))
    #expect(status.canUpdate(from: "1.6.0-dev"))
    #expect(!status.canUpdate(from: "1.6.0"))
    #expect(!status.canUpdate(from: "1.10.0"))
    #expect(!Fixture.decode(UpdateStatus.self, #"{"enabled":false}"#).canUpdate(from: "1.0.0"))
  }

  @Test func backupDates() {
    let backup = Fixture.decode(
      BackupInfo.self, #"{"id":"a.sqlite","created_at":"2026-11-02T10:15:30.123456Z","kind":"manual","size":2048}"#)
    #expect(abs((backup.created?.timeIntervalSince1970 ?? 0) - 1_793_614_530.123456) < 0.0001)
    #expect(BackupInfo.parse("2026-11-02T10:15:30Z") == Date(timeIntervalSince1970: 1_793_614_530))
    #expect(abs((BackupInfo.parse("2026-11-02T11:15:30.5+01:00")?.timeIntervalSince1970 ?? 0) - 1_793_614_530.5) < 0.0001)
    let status = Fixture.decode(BackupStatus.self, #"{"backups":[],"limit":50,"next_at":null}"#)
    #expect(status.next == nil)
  }
}
