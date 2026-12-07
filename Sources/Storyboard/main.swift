import Foundation

// Storyboard: renders artwork and scripted scenarios offscreen for review.
//
//   swift run Storyboard art [outDir]          character sheets, reassembled from parts
//   swift run Storyboard <scenario> [outDir]   contact sheet and GIF of one scenario
//   swift run Storyboard all [outDir]          everything
//
// Scenarios: crack, long-crack, drag, walk.

let arguments = Array(CommandLine.arguments.dropFirst())
let command = arguments.first ?? "all"
let output = URL(fileURLWithPath: arguments.count > 1 ? arguments[1] : "out", isDirectory: true)

do {
    switch command {
    case "art":
        try ArtBoard.render(to: output)
    case "all":
        try ArtBoard.render(to: output)
        for scenario in Scenario.all {
            try ScenarioRunner.run(scenario, to: output)
        }
    default:
        guard let scenario = Scenario.all.first(where: { $0.name == command }) else {
            let known = (["art", "all"] + Scenario.all.map(\.name)).joined(separator: ", ")
            FileHandle.standardError.write(Data("unknown command '\(command)'. Try one of: \(known)\n".utf8))
            exit(2)
        }
        try ScenarioRunner.run(scenario, to: output)
    }
} catch {
    FileHandle.standardError.write(Data("storyboard failed: \(error)\n".utf8))
    exit(1)
}
