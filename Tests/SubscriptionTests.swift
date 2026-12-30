import Foundation
import Testing
@testable import SideHopCore

@Test func bothReportsMustBelongToSameActiveHost() {
    let a = UUID(), b = UUID()
    var subscriptions = Subscriptions(ids: [a: [1, 5, 6], b: [2]], suspended: [])
    #expect(subscriptions.eligible.isEmpty)
    subscriptions.ids[a]?.insert(2)
    #expect(subscriptions.eligible == [a])
    subscriptions.suspended.insert(a)
    #expect(subscriptions.eligible.isEmpty)
}

@MainActor @Test func profileAndWireFormat() {
    let identity = Combo().identity
    #expect(identity.reports.map(\.id) == [5, 6, 1, 2, 3])
    for report in Report.releases {
        let (id, data) = report.payload
        #expect(identity.seedReports[id.rawValue] == data)
    }
    #expect(MouseReport(buttons: .left, dX: -127, dY: 127, wheel: -1).data == Data([1, 129, 127, 255]))
    #expect(KeyboardReport(modifiers: .rightAlt, keys: [.kana]).data == Data([64,0,144,0,0,0,0,0]))
}
