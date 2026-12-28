import AW620MKit
import Foundation

let usage = """
    hidprobe — AW620M configuration-interface probe (see docs/protocol.md)

      list                                   HID interfaces of the mouse/dongle (no permission needed)
      listen  [--seconds N] [--out f.hex]    print every input report for N seconds (default 90)
      record  <f.jsonl> [--seconds N]        like listen, writing {t, dir, hex} lines
      status                                 c0 0a battery/link query
      rflink                                 c0 09 RF link query
      info                                   c0 00 device information (firmware, DPI, polling)
      buttons                                c0 02 button map
      send <hex…> [--wait ms] [--record f]   write one 64-byte packet and print replies
      script <file> [--wait ms] [--record f] one packet per line, `sleep <ms>`, `#` comments
      pollrate [--seconds N]                 measure pointer reports/s (does not touch the config channel)
      keys [f.jsonl] [--seconds N]           print reports of the mouse's keyboard interface (remap check)

      --dry-run   print what would be sent, send nothing
      --i-know    override the guard list for denied (never forbidden) packets
    """

func parse(_ args: [String]) throws -> (command: String, options: ProbeOptions) {
    guard let command = args.first else { throw ProbeError.usage(usage) }
    var options = ProbeOptions()
    var index = 1
    func value() throws -> String {
        index += 1
        guard index < args.count else { throw ProbeError.usage("missing value for \(args[index - 1])") }
        return args[index]
    }
    while index < args.count {
        switch args[index] {
        case "--seconds": options.seconds = Double(try value()) ?? options.seconds
        case "--wait": options.waitMilliseconds = Int(try value()) ?? options.waitMilliseconds
        case "--out": options.outPath = try value()
        case "--record": options.recordPath = try value()
        case "--dry-run": options.dryRun = true
        case "--i-know": options.iKnow = true
        case "-h", "--help": throw ProbeError.usage(usage)
        default: options.positional.append(args[index])
        }
        index += 1
    }
    return (command, options)
}

setvbuf(stdout, nil, _IOLBF, 0)

do {
    let (command, options) = try parse(Array(CommandLine.arguments.dropFirst()))
    switch command {
    case "list": ProbeCommands.list()
    case "listen": try await ProbeCommands.listen(options, jsonl: false)
    case "record": try await ProbeCommands.listen(options, jsonl: true)
    case "status": try await ProbeCommands.query(.requestStatus, options: options)
    case "rflink": try await ProbeCommands.query(.requestRFLink, options: options)
    case "info": try await ProbeCommands.query(.readDeviceInformation, options: options)
    case "buttons": try await ProbeCommands.query(.readButtonMap, options: options)
    case "send": try await ProbeCommands.send(options)
    case "script": try await ProbeCommands.script(options)
    case "pollrate": try await ProbeCommands.pollrate(options)
    case "keys": try await ProbeCommands.keys(options)
    default: throw ProbeError.usage(usage)
    }
} catch {
    FileHandle.standardError.write("error: \(error)\n".data(using: .utf8)!)
    exit(1)
}
