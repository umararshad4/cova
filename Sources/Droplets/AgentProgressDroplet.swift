import Foundation

/// What Claude Code, Codex and Cursor are doing, at a glance.
///
/// None of them publish an API, so this reads the one thing they all leave behind: a session
/// transcript that grows while the agent works. A file that changed in the last few seconds means
/// something is happening; one that has not changed in a minute means it stopped. That is the whole
/// signal, and it is deliberately not dressed up as more than it is — no token counts, no progress
/// bars it cannot actually know.
@MainActor
final class AgentProgressDroplet: Droplet, ObservableObject {
    let id = "agents"
    let title = L("Coding agents")
    let symbol = "chevron.left.forwardslash.chevron.right"
    let summary = L("Shows when Claude Code, Codex or Cursor is working, and in which project.")

    let enabled = Pref(key: "agents.enabled", path: \Settings.agentsEnabled)
    let slots = ["agents"]

    var state = DropletState()

    struct Session: Identifiable, Equatable {
        let id: String
        var agent: String
        var project: String
        var lastActivity: Date

        /// Anything quiet for longer than this has stopped, whatever the process list says.
        static let activeWindow: TimeInterval = 45

        func isActive(now: Date) -> Bool {
            now.timeIntervalSince(lastActivity) < Self.activeWindow
        }
    }

    @Published private(set) var sessions: [Session] = []

    private var token: Heartbeat.Token?

    /// Where each agent leaves its transcripts. Missing directories are simply skipped, so having
    /// none of them installed costs nothing.
    static var roots: [(agent: String, path: String)] {
        let home = NSHomeDirectory()
        return [
            ("Claude", "\(home)/.claude/projects"),
            ("Codex", "\(home)/.codex/sessions"),
            ("Cursor", "\(home)/.cursor/sessions"),
        ]
    }

    func attach(to context: DropletContext) { state.context = context }

    func start() {
        refresh()
        token = Heartbeat.shared.subscribe(.slow) { [weak self] in self?.refresh() }
    }

    func stop() {
        if let token { Heartbeat.shared.cancel(token) }
        token = nil
        sessions = []
    }

    private func refresh() {
        let roots = Self.roots
        Task.detached(priority: .utility) {
            let found = Self.scan(roots: roots, now: Date())
            await MainActor.run { [weak self] in
                guard let self else { return }
                guard found != self.sessions else { return }
                self.sessions = found
                let active = found.filter { $0.isActive(now: Date()) }
                if let first = active.first {
                    self.ctx.islands.push(.agent(name: first.agent, project: first.project,
                                                 count: active.count))
                } else {
                    self.ctx.islands.withdraw(slot: "agents")
                }
            }
        }
    }

    /// Off the main actor: this walks directories, and a project folder with a long history has a
    /// lot of files in it.
    nonisolated static func scan(roots: [(agent: String, path: String)], now: Date) -> [Session] {
        let manager = FileManager.default
        var found: [Session] = []

        for root in roots {
            guard let projects = try? manager.contentsOfDirectory(atPath: root.path) else { continue }
            for project in projects {
                let directory = (root.path as NSString).appendingPathComponent(project)
                guard let files = try? manager.contentsOfDirectory(atPath: directory) else { continue }
                var newest: Date?
                for file in files {
                    let path = (directory as NSString).appendingPathComponent(file)
                    guard let attributes = try? manager.attributesOfItem(atPath: path),
                          let modified = attributes[.modificationDate] as? Date
                    else { continue }
                    if newest == nil || modified > newest! { newest = modified }
                }
                guard let newest, now.timeIntervalSince(newest) < 3_600 else { continue }
                found.append(Session(
                    id: "\(root.agent)/\(project)",
                    agent: root.agent,
                    project: prettyProject(project),
                    lastActivity: newest
                ))
            }
        }
        return found.sorted { $0.lastActivity > $1.lastActivity }
    }

    /// Claude Code encodes a project path as `-Users-me-Work-thing`. Showing that raw is unreadable;
    /// the last component is what anyone would call the project.
    nonisolated static func prettyProject(_ raw: String) -> String {
        let cleaned = raw.hasPrefix("-") ? String(raw.dropFirst()) : raw
        let parts = cleaned.split(separator: "-")
        return parts.last.map(String.init) ?? raw
    }
}
