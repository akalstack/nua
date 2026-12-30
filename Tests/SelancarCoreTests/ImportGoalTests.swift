import Foundation
import Testing

@testable import SelancarCore

/// Which profile an import goes into, before anybody chooses.
@Suite struct ImportGoalTests {
    private let personal = Profile(name: "Personal", color: .blue), work = Profile(name: "Work", color: .green)
    private var all: [Profile] { [personal, work] }

    @Test func `the profile with the same name comes first, then the one in view`() {
        #expect(ImportGoal.suggested(for: " work ", in: all, current: personal.id) == .profile(work.id))
        #expect(ImportGoal.suggested(for: "School", in: all, current: work.id) == .profile(work.id))
    }

    @Test func `where it went before counts more than a name, as long as that profile is there`() {
        #expect(ImportGoal.suggested(for: "Work", in: all, current: work.id, before: personal.id) == .profile(personal.id))
        #expect(ImportGoal.suggested(for: "Work", in: all, current: personal.id, before: Profile.ID()) == .profile(work.id))
    }

    @Test func `a new profile is offered only when no other has its name`() {
        #expect(ImportGoal.new(for: " School ", in: all) == .new("School"))
        #expect(ImportGoal.new(for: "WORK", in: all) == nil && ImportGoal.new(for: "  ", in: all) == nil)
    }

    @Test func `the pair of the last time is kept, and goes with its profile`() throws {
        let home = ImportPairs.Source(browser: "chrome", profile: "Default")
        let office = ImportPairs.Source(browser: "chrome", profile: "Profile 1")
        var pairs = ImportPairs()
        pairs.remember(home, into: personal.id)
        pairs.remember(office, into: personal.id)
        #expect(pairs.source(into: personal.id) == office && pairs.goal(of: home) == personal.id)
        pairs.remember(office, into: work.id)
        #expect(pairs.source(into: personal.id) == home, "it goes to the other one now")
        let read = try JSONDecoder().decode(ImportPairs.self, from: JSONEncoder().encode(pairs))
        #expect(read == pairs)
        pairs.forget(work.id)
        #expect(pairs.goal(of: office) == nil && pairs.goal(of: home) == personal.id)
    }
}
