import Foundation
import IronTomatoCore
import os

let logger = Logger(subsystem: "com.irontomato.helper", category: "main")

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

guard geteuid() == 0 else {
    fail("IronTomato helper must run as root (installed by install-helper.sh).")
}

let stateDirectory = URL(fileURLWithPath: HelperConstants.stateDirectoryPath, isDirectory: true)
let hostsURL = URL(fileURLWithPath: "/etc/hosts").resolvingSymlinksInPath()

if CommandLine.arguments.contains("--cleanup") {
    let engine = HelperEngine(stateDirectory: stateDirectory, hostsFileURL: hostsURL)
    do {
        try engine.cleanup()
        print("IronTomato: managed hosts section removed and state deleted.")
        exit(0)
    } catch {
        fail("IronTomato cleanup failed: \(error.localizedDescription)")
    }
}

let engine = HelperEngine(
    stateDirectory: stateDirectory,
    hostsFileURL: hostsURL,
    backupURL: stateDirectory.appendingPathComponent("hosts.backup")
)
let service = HelperService(engine: engine)
service.start()

let listener = NSXPCListener(machServiceName: HelperConstants.machServiceName)
let delegate = ListenerDelegate(service: service)
listener.delegate = delegate
listener.resume()

logger.info("helper \(HelperConstants.helperVersion, privacy: .public) listening on \(HelperConstants.machServiceName, privacy: .public)")
dispatchMain()
