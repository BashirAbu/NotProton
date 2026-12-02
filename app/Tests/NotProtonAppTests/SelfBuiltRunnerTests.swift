import Foundation
import Testing

@testable import NotProtonApp

@Suite("Self-built runner")
struct SelfBuiltRunnerTests {

    @Test("Only free-<dotted version> is a self-built id")
    func ids() {
        #expect(SelfBuiltRunner.isID("free-26.3.0"))
        #expect(SelfBuiltRunner.isID("free-27"))
        for bad in ["free-", "free-.26", "free-26.", "free-26.3.0-fex", "free-26 3", "free-26.3+x",
                    "26.3.0.39832", "Free-26.3.0", "free-２６"] {
            #expect(!SelfBuiltRunner.isID(bad), "\(bad)")
        }
    }

    @Test("A self-built id resolves to a Rosetta build with nothing pinned")
    func build() throws {
        let build = try #require(SupportedRunners.build(id: "free-26.3.0"))
        #expect(build.isSelfBuilt)
        #expect(build.id == "free-26.3.0")
        #expect(build.cleanNtdll.isEmpty && build.patchedNtdll.isEmpty)
        #expect(NtdllPatcher.patches(for: build).isEmpty)
        #expect(build.tools == [
            CompatTool(name: "notproton-free-26.3.0", flavor: .rosetta, display: "Free Wine 26.3.0 - Rosetta"),
        ])
        #expect(build.displayVersion == "Free Wine 26.3.0 Rosetta")
        #expect(SupportedRunners.all.allSatisfy { !$0.isSelfBuilt })
    }

    @Test("Ids the dylib and compat_run.sh accept")
    func idShape() throws {
        // compat_run.sh drops a build id with anything outside [A-Za-z0-9.-].
        let build = try #require(SupportedRunners.build(id: "free-26.3.0"))
        #expect(build.id.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "-") })
        #expect(!build.id.contains("+"))
    }

    @Test("A runner in runners/crossover-free-<version> is installed and gets its tool")
    func detected() throws {
        let work = try scratchDirectory("selfbuilt")
        defer { try? FileManager.default.removeItem(at: work) }
        let runners = work.appending(path: "runners")
        let root = SupportPaths.clonedRoot(forBuild: "free-26.3.0", runners: runners)
        try writeText("", to: root.appending(path: "lib/wine/x86_64-unix/wine"))
        // A CrossOver clone off the allow list stays unlisted.
        try writeText("", to: SupportPaths.clonedRoot(forBuild: "26.0.1.1234", runners: runners)
            .appending(path: "lib/wine/x86_64-unix/wine"))

        let installed = RunnerStore.installedBuilds(in: runners)
        #expect(installed.map(\.id) == ["free-26.3.0"])

        let tools = SupportedRunners.tools(for: installed)
        #expect(tools.map(\.name) == ["notproton-free-26.3.0"])
        #expect(tools.map(\.build) == ["free-26.3.0"])

        let list = work.appending(path: "tools")
        try CompatToolList.sync(runners: runners, bridge: work.appending(path: "bridge"),
                                file: list, compatTools: work.appending(path: "compatibilitytools.d"))
        #expect(try String(contentsOf: list, encoding: .utf8)
            == "notproton-free-26.3.0\tfree-26.3.0\trosetta\tFree Wine 26.3.0 - Rosetta\n")
    }

    @Test("Listed beside CrossOver builds, after them")
    func alongsideCrossOver() throws {
        let crossOver = try #require(SupportedRunners.build(id: "26.3.0.39832"))
        let free = try #require(SupportedRunners.build(id: "free-26.3.0"))
        let tools = SupportedRunners.tools(for: [free, crossOver])
        #expect(tools.map(\.name) == ["notproton-26.3", "notproton-free-26.3.0"])
    }

    @Test("The clone check wants a loader but no pinned hash")
    func verifyClone() throws {
        let work = try scratchDirectory("selfbuilt-verify")
        defer { try? FileManager.default.removeItem(at: work) }
        let build = try #require(SupportedRunners.build(id: "free-26.3.0"))

        #expect(throws: StepFailure.self) { try RunnerInstaller.verifyClone(build: build, root: work) }

        try writeText("any loader", to: work.appending(path: "lib/wine/x86_64-unix/wine"))
        try RunnerInstaller.verifyClone(build: build, root: work)
    }
}
