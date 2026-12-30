import Foundation
import SwitchCLOCore

let input = FileHandle.standardInput.readDataToEndOfFile()
let runner = HookRunner(paths: .live, environment: ProcessInfo.processInfo.environment)
let result = runner.run(input: input)
if let warning = result.warning {
    FileHandle.standardError.write(Data("switchclo-hook: \(warning)\n".utf8))
}
FileHandle.standardOutput.write(result.output)
exit(result.exitCode)
