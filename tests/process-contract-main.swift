import Foundation

// N15 进程契约（v0.9.18）：只证明"写入 → SIGKILL → 解码"的文件/编解码契约，
// 不冒充应用进程测试。run.sh 会把它与 Foundation-only 的队列核一起编译。
let args = CommandLine.arguments
guard args.count >= 3 else {
    print("usage: process-contract <write|read> <path>")
    exit(2)
}
let mode = args[1]
let path = args[2]

switch mode {
case "write":
    let plugin = UUID()
    let queue = (0..<8).map { index in
        ExtensionEventQueueCore.Entry(
            pluginID: plugin,
            event: "commands.onCommand",
            payloadJSON: "{\"index\":\(index),\"mark\":\"contract\"}",
            enqueuedAt: Date())
    }
    print("ready")
    fflush(stdout)
    // 反复原子重写；父进程在任意时刻 SIGKILL，读回必须仍是一份完整 JSON。
    while true {
        do {
            let data = try JSONEncoder().encode(queue)
            try data.write(to: URL(fileURLWithPath: path), options: .atomic)
        } catch {
            print("write failed: \(error)")
            exit(3)
        }
        Thread.sleep(forTimeInterval: 0.01)
    }
case "read":
    guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)) else {
        print("missing file")
        exit(4)
    }
    guard let queue = try? JSONDecoder().decode(
        [ExtensionEventQueueCore.Entry].self, from: data), queue.count == 8 else {
        print("decode failed")
        exit(5)
    }
    let ok = queue.allSatisfy {
        $0.event == "commands.onCommand" && $0.payloadJSON.contains("contract")
    }
    guard ok else {
        print("payload mismatch")
        exit(6)
    }
    print("decoded \(queue.count)")
default:
    print("unknown mode")
    exit(2)
}
