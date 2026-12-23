import Foundation
import IronTomatoCore

func usage() -> Never {
    let text = """
    usage:
      irontomato-ctl status
      irontomato-ctl start <workSeconds> <shortRestSeconds> <longRestSeconds> <worksPerSet> [domain ...]
      irontomato-ctl cancel          # cancels work or ends a rest early
    """
    FileHandle.standardError.write(Data((text + "\n").utf8))
    exit(2)
}

func describe(_ reply: HelperReply) {
    let now = Date()
    let state = reply.state
    var line = "phase=\(state.phase.rawValue) completed=\(state.completedWorks)/\(state.worksPerSet)"
    if let end = state.workEndsAt {
        line += String(format: " workRemaining=%.1fs", max(0, end.timeIntervalSince(now)))
    }
    if let end = state.restEndsAt {
        line += String(format: " restRemaining=%.1fs", max(0, end.timeIntervalSince(now)))
    }
    if state.phase == .working {
        line += " restAfter=\(state.plannedRestIsLong == true ? "long" : "short")"
        line += " blocked=\(state.blocklist.joined(separator: ","))"
    }
    print(line)
    if let blockingError = reply.blockingError {
        print("blockingError=\(blockingError)")
    }
    if let error = reply.error {
        print("error=\(error)")
    }
}

let arguments = Array(CommandLine.arguments.dropFirst())
guard let command = arguments.first else { usage() }
let client = HelperClient()

do {
    switch command {
    case "status":
        let reply = try client.fetchState()
        describe(reply)
        exit(reply.error == nil ? 0 : 1)

    case "start":
        guard arguments.count >= 5,
              let work = Double(arguments[1]),
              let shortRest = Double(arguments[2]),
              let longRest = Double(arguments[3]),
              let worksPerSet = Int(arguments[4]) else {
            usage()
        }
        let request = StartRequest(
            workSeconds: work,
            shortRestSeconds: shortRest,
            longRestSeconds: longRest,
            worksPerSet: worksPerSet,
            blocklist: Array(arguments.dropFirst(5))
        )
        let reply = try client.startWork(request)
        describe(reply)
        exit(reply.error == nil ? 0 : 1)

    case "cancel":
        let reply = try client.cancelWork()
        describe(reply)
        exit(reply.error == nil ? 0 : 1)

    default:
        usage()
    }
} catch {
    FileHandle.standardError.write(Data(("helper error: \(error.localizedDescription)\n").utf8))
    exit(1)
}
