import Foundation

/// A remote MCP (Model Context Protocol) server speaking the Streamable
/// HTTP transport. HTTP is used instead of stdio because Desire is a
/// sandboxed app — spawned child processes would inherit the sandbox and
/// could not run arbitrary MCP servers; local servers can be exposed over
/// HTTP with any stdio-to-HTTP bridge outside the app.
struct MCPServer: Identifiable, Codable, Equatable {
    let id: UUID
    var name: String
    /// Streamable HTTP endpoint, e.g. http://127.0.0.1:3000/mcp
    var url: String
    var isEnabled: Bool = true
    /// Optional Bearer token sent as `Authorization: Bearer <token>`.
    /// Optional so configs saved before this field decode as nil.
    var authToken: String? = nil
    /// 传输层（2026-10-02 完整 MCP）：nil/"http" = Streamable HTTP（url 字段）；
    /// "stdio" = 本地子进程（command argv + 可选 env）。Optional = 旧配置解码安全。
    var transport: String? = nil
    /// stdio argv：argv[0] = 可执行文件路径，其余为参数。
    var command: [String]? = nil
    /// stdio 子进程的额外环境变量。
    var env: [String: String]? = nil
    /// 不暴露给模型的工具（raw 工具名；v0.8.99 工具级开关）。
    var disabledTools: [String]? = nil
    /// 该服务器的所有工具都强制每次审批（v0.8.99；nil/关 = 按工具注解分级）。
    var requireApproval: Bool? = nil
    /// 是否把应用的全部环境变量交给 stdio 子进程（v0.8.97）。
    /// nil = 旧配置（保持继承）；新建服务器写 false（最小环境）。
    var inheritEnvironment: Bool? = nil
    /// 允许服务器借用本地模型做 sampling（v0.8.100；默认关）。
    var allowSampling: Bool? = nil
    /// sampling 每次请求都问用户（默认是；"始终允许"后写 false）。
    var samplingRequireApproval: Bool? = nil
    /// 允许服务器通过 roots/list 读取 Agent 工作目录（默认关）。
    var allowRoots: Bool? = nil
    /// roots/list 额外暴露的目录（v0.9.0 件 5；绝对路径，用户显式添加）。
    /// 只有 allowRoots 打开时才生效；工作目录始终排第一。
    var rootDirectories: [String]? = nil
    /// 工具参数守卫（v0.8.100；nil = 不限制）。
    var argumentGuards: [MCPArgumentGuard]? = nil

    var isStdio: Bool { transport == "stdio" }
    var inheritsAppEnvironment: Bool { inheritEnvironment ?? true }
}
