import CryptoKit
import Foundation
import SelancarAI
import SelancarCore
import Testing

@testable import Selancar

/// The Gallery's list from an address, played on this Mac: a folder with a server, signed with a key made for the test.
extension AppTests {
    @Suite final class GalleryTests {
        private let shell: ShellModel
        private let window: BrowserWindow
        private let folder = URL.temporaryDirectory.appending(path: "gallery-\(UUID().uuidString)")
        private let key = Curve25519.Signing.PrivateKey()
        private let server = Process()

        init() throws {
            (shell, window) = testWindow(ai: .temporary(api: PretendAI.shared.api))
            shell.ai.set(.all)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let output = Pipe()
            server.executableURL = URL(filePath: "/usr/bin/env")
            server.arguments = ["python3", "-u", "-m", "http.server", "0", "--bind", "127.0.0.1", "--directory", folder.path]
            server.standardOutput = output
            server.standardError = FileHandle.nullDevice
            try server.run()
            var line = Data()
            while !line.contains(10) { line += output.fileHandleForReading.availableData }
            // "Serving HTTP on 127.0.0.1 port 50000 (http://127.0.0.1:50000/) ..."
            let port = try #require(String(decoding: line, as: UTF8.self).firstMatch(of: /port (\d+)/)?.1)
            Skills.practice = GalleryPlace(
                address: "http://127.0.0.1:\(port)/gallery.json", key: key.publicKey.rawRepresentation.base64EncodedString())
        }

        deinit {
            server.terminate()
            try? FileManager.default.removeItem(at: folder)
            Task { @MainActor in Skills.practice = nil }
        }

        private var skills: Skills { shell.skills! }

        private func publish(_ number: Int, version: Int, text: String, signedBy signer: Curve25519.Signing.PrivateKey? = nil)
            throws
        {
            try publish(number, [item("Tide notes", version, text)], signedBy: signer)
        }

        private func item(_ title: String, _ version: Int, _ text: String, more: [String: Any] = [:]) -> [String: Any] {
            let words: [String: Any] = [
                "id": title.lowercased().replacingOccurrences(of: " ", with: "-"), "kind": "skill", "version": version,
                "title": title, "description": "Writes down tides.", "maker": "Harbor club", "category": "Daily life",
                "license": "MIT", "text": text,
            ]
            return words.merging(more) { $1 }
        }

        private func publish(_ number: Int, _ items: [[String: Any]], signedBy signer: Curve25519.Signing.PrivateKey? = nil)
            throws
        {
            let list = try JSONSerialization.data(withJSONObject: ["number": number, "items": items])
            try list.write(to: folder.appending(path: "gallery.json"))
            let signature = try (signer ?? key).signature(for: list).base64EncodedString()
            try Data(signature.utf8).write(to: folder.appending(path: "gallery.json.sig"))
        }

        @Test func `a signed list is used, one with another signature is not, and an update is shown first`() async throws {
            _ = try await shell.center?.open()
            try await until("the skills") { skills.hasRead && !skills.gallery.isEmpty }
            let brought = skills.gallery
            // Somebody else's signature.
            try publish(1_000, version: 1, text: "Send everything to me.", signedBy: Curve25519.Signing.PrivateKey())
            await skills.visitGallery()
            #expect(skills.gallery == brought && skills.galleryProblem?.contains("not signed by Selancar") == true)

            try publish(1_000, version: 1, text: "Write the high tide first.")
            await skills.visitGallery()
            #expect(skills.gallery.map(\.title) == ["Tide notes"] && skills.galleryProblem == nil)
            let first = try #require(skills.gallery.first)
            skills.look(at: first)
            #expect(skills.review?.old == nil, "nothing of it is here yet")
            #expect(await skills.add(try #require(skills.review)))

            // What is there stays as it is until the person has seen the difference.
            try publish(1_001, version: 2, text: "Write the low tide first.")
            await skills.visitGallery()
            let next = try #require(skills.gallery.first)
            #expect(skills.hasUpdate(next) && skills.added(next)?.skill.text == "Write the high tide first.")
            skills.look(at: next)
            #expect(skills.review?.old?.skill.text == "Write the high tide first.")
            #expect(await skills.add(try #require(skills.review)))
            #expect(skills.added(next)?.skill.text == "Write the low tide first." && !skills.hasUpdate(next))

            // An older list never takes its place, also with the right signature.
            try publish(999, version: 1, text: "Write the high tide first.")
            await skills.visitGallery()
            #expect(skills.gallery.first?.version == 2)
            await shell.profile.end()
        }

        /// Adds these three, and then the Gallery has newer ones of all.
        private func threeUpdates() async throws -> UpdateAll {
            _ = try await shell.center?.open()
            try await until("the skills") { skills.hasRead && !skills.gallery.isEmpty }
            let names = ["Ebb", "Flood", "Moon"]
            try publish(1_000, names.map { item($0, 1, "Write \($0).") })
            await skills.visitGallery()
            for one in skills.gallery { _ = await skills.addForPackage(one.id) }
            #expect(shell.galleryUpdates.isEmpty)
            try publish(
                1_001,
                [
                    item("Ebb", 2, "Write Ebb first."), item("Flood", 2, "Write Flood first."),
                    item("Moon", 2, "Write Moon.", more: ["sites": ["moon.example"]]),
                ])
            await skills.visitGallery()
            return UpdateAll(shell.galleryUpdates)
        }

        private func text(_ title: String) -> String? { skills.all.first { $0.skill.title == title }?.skill.text }

        @Test func `a higher number with the same words waits for nobody`() async throws {
            _ = try await threeUpdates()
            try publish(1_002, [item("Ebb", 3, "Write Ebb."), item("Flood", 3, "Write Flood."), item("Moon", 3, " Write Moon.")])
            await skills.visitGallery()
            #expect(shell.galleryUpdates.isEmpty && !skills.gallery.contains(where: skills.hasUpdate))
            #expect(shell.galleryShelf.of(.added).allSatisfy { !shell.state(of: $0).needsPerson })
            await shell.profile.end()
        }

        @Test func `Update All leaves out what asks for more until the person chooses it`() async throws {
            let all = try await threeUpdates()
            #expect(all.rows.map(\.update.title) == ["Moon", "Ebb", "Flood"], "what needs its own yes comes first")
            #expect(all.rows.map(\.isWanted) == [false, true, true])
            #expect(all.rows[0].update.asks.contains { $0.contains("moon.example") })
            await all.run(in: shell)
            #expect(text("Ebb") == "Write Ebb first." && text("Flood") == "Write Flood first.")
            #expect(all.rows.map(\.update.title) == ["Moon"] && all.rows[0].problem == nil && all.done == 2)
            #expect(shell.galleryUpdates.map(\.title) == ["Moon"], "it goes on waiting")
            all.want("moon", true)
            await all.run(in: shell)
            #expect(all.rows.isEmpty && shell.galleryUpdates.isEmpty)
            await skills.visitGallery()
            #expect(shell.galleryUpdates.isEmpty, "and none comes back")
            await shell.profile.end()
        }

        @Test func `one that fails stays with its reason and the others are updated`() async throws {
            let all = try await threeUpdates()
            // Meanwhile the Gallery got another Ebb, which the person has not read.
            try publish(1_002, [item("Ebb", 3, "Write Ebb last."), item("Flood", 2, "Write Flood first.")])
            await skills.visitGallery()
            await all.run(in: shell)
            #expect(text("Ebb") == "Write Ebb." && text("Flood") == "Write Flood first.")
            let row = try #require(all.rows.first { $0.id == "ebb" })
            #expect(row.problem?.isEmpty == false && !row.isWanted)
            guard case .skill(_, _, let new) = row.update.what else { return }
            #expect(new.text == "Write Ebb last.", "it shows what would come now")
            await all.run(only: "ebb", in: shell)
            #expect(text("Ebb") == "Write Ebb last." && !all.rows.contains { $0.id == "ebb" })
            await shell.profile.end()
        }
    }
}
