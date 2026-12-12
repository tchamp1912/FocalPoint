// FocalPoint menu-bar app — protocol model (states, styles, defaults).
// See /Users/tommy/Documents/Projects/focalpoint/PROTOCOL.md §1 and §3.
// MIT License.

import SwiftUI

// MARK: - Agent states (PROTOCOL.md §1)

enum AgentState: String, CaseIterable, Identifiable, Codable {
    case idle, thinking, running, waiting, approval, done, error
    /// Transient: a Claude Code session between a `PreCompact` hook and its
    /// post-compaction continuation claiming the slot (PROTOCOL.md §1/§3).
    /// Never set by a user action — only ever arrives via a `session` event.
    case compacting
    var id: String { rawValue }

    /// Aggregate ordering: error > approval > waiting > running > thinking >
    /// done > compacting > idle. `compacting` sits just above idle — it's
    /// bookkeeping, not agent work, so it shouldn't read as alarming while a
    /// session waits (typically under a second) to be reunited with its
    /// continuation.
    var severity: Int {
        switch self {
        case .error:      return 7
        case .approval:   return 6
        case .waiting:    return 5
        case .running:    return 4
        case .thinking:   return 3
        case .done:       return 2
        case .compacting: return 1
        case .idle:       return 0
        }
    }

    var display: String {
        switch self {
        case .idle:       return "Idle"
        case .thinking:   return "Thinking"
        case .running:    return "Running"
        case .waiting:    return "Waiting"
        case .approval:   return "Approval Needed"
        case .done:       return "Done"
        case .error:      return "Error"
        case .compacting: return "Compacting"
        }
    }

    /// True when this state should raise a menu-bar attention badge.
    var needsAttention: Bool { self == .waiting || self == .approval || self == .error }

    /// SF Symbol shown instead of a plain color dot — a distinct outline
    /// shape reads faster at a glance than color alone. Tinted with the
    /// state's configured color, so "colored" carries over from the dot.
    var symbolName: String {
        switch self {
        case .idle:       return "moon.zzz"
        case .thinking:   return "brain"
        case .running:    return "bolt"
        case .waiting:    return "hourglass"
        case .approval:   return "hand.raised.fill"
        case .done:       return "checkmark"
        case .error:      return "exclamationmark.triangle"
        case .compacting: return "arrow.triangle.2.circlepath"
        }
    }
}

// MARK: - Render patterns (PROTOCOL.md §2 SET_STATE_STYLE / §3 Styles)

enum Pattern: String, CaseIterable, Identifiable {
    case solid, breathe, blink, strobe, off
    var id: String { rawValue }
    var display: String { rawValue.capitalized }
}

// MARK: - A per-state render style

struct StateStyle: Equatable {
    var rgb: [Int]          // 0-255, length 3
    var pattern: Pattern
    var periodMs: Int

    var color: Color {
        let r = Double(rgb.count > 0 ? rgb[0] : 0) / 255.0
        let g = Double(rgb.count > 1 ? rgb[1] : 0) / 255.0
        let b = Double(rgb.count > 2 ? rgb[2] : 0) / 255.0
        return Color(red: r, green: g, blue: b)
    }
}

// MARK: - Default styles (PROTOCOL.md §1 "Default LED effect")

// The §1 table gives effects in words; these are the concrete RGB + pattern +
// period the app ships as defaults and sends on "reset to defaults". The
// waiting entry matches the example in PROTOCOL.md §3/§5 (dodger blue blink).
let defaultStyles: [AgentState: StateStyle] = [
    .idle:       StateStyle(rgb: [64, 64, 64],   pattern: .breathe, periodMs: 4000),
    .thinking:   StateStyle(rgb: [160, 32, 240], pattern: .breathe, periodMs: 2500),
    .running:    StateStyle(rgb: [255, 176, 0],  pattern: .breathe, periodMs: 800),
    .waiting:    StateStyle(rgb: [30, 144, 255], pattern: .blink,   periodMs: 800),
    .approval:   StateStyle(rgb: [255, 105, 30], pattern: .blink,   periodMs: 500),
    .done:       StateStyle(rgb: [0, 200, 0],    pattern: .solid,   periodMs: 1000),
    .error:      StateStyle(rgb: [255, 0, 0],    pattern: .blink,   periodMs: 250),
    // Slate/lavender grey — distinct from idle's plain grey, matching the
    // daemon's default (daemon/src/styles.rs) — but still muted, since it's
    // transient bookkeeping rather than agent activity.
    .compacting: StateStyle(rgb: [110, 110, 140], pattern: .breathe, periodMs: 3000),
]

func defaultStyle(_ s: AgentState) -> StateStyle {
    defaultStyles[s] ?? StateStyle(rgb: [128, 128, 128], pattern: .solid, periodMs: 1000)
}

// MARK: - Live session record

enum SessionHealth: String, Codable {
    case healthy, suspect, unknown, detached

    var display: String { rawValue.capitalized }
}

// MARK: - Roadmap architecture seams

/// Explicit identity for every new managed launch. Agent type and model are
/// always concrete; the daemon rejects omitted/default/auto sentinels.
struct ManagedLaunchSpec: Equatable {
    var agentType: String
    var provider: String
    var model: String
    var cwd: String
    var taskID: String
    var title: String
    var task: String
    var role: String
    var managerTaskID: String?
    var channelID: String?
    var workflow: WorkflowLaunchContext?
    var terminalColor: String? = nil
    var customLauncher: String? = nil

    var request: [String: Any] {
        var value: [String: Any] = [
            "cmd": "launch-session", "agent_type": agentType,
            "provider": provider, "model": model, "cwd": cwd,
            "task_id": taskID, "title": title, "task": task, "role": role,
        ]
        if let terminalColor { value["terminal_color"] = terminalColor }
        if let customLauncher { value["custom_launcher"] = customLauncher }
        if let managerTaskID { value["manager_task_id"] = managerTaskID }
        if let channelID { value["channel_id"] = channelID }
        if let workflow {
            value.merge(workflow.requestFields) { _, new in new }
        }
        return value
    }
}

enum WorkflowGate: String, Codable {
    case authorized, confirm, auto
}

/// Workflow worker claim carried by a managed launch. The daemon checks every
/// field against the initial orchestrator's persisted assignment ledger.
struct WorkflowLaunchContext: Equatable {
    var workflowID: String
    var runID: String
    var phase: String
    var gate: WorkflowGate
    var fanout: Bool
    var assignmentID: String

    var requestFields: [String: Any] {
        let value: [String: Any] = [
            "workflow_id": workflowID, "workflow_run_id": runID,
            "workflow_phase": phase, "workflow_gate": gate.rawValue,
            "workflow_fanout": fanout,
            "workflow_assignment": assignmentID,
        ]
        return value
    }
}

struct WorkflowRunSummary: Identifiable, Equatable {
    var id: String { runID }
    var runID: String
    var workflowID: String
    var sessions: [WorkflowRunSession]
}

struct WorkflowRunSession: Identifiable, Equatable {
    var id: String { sessionID }
    var sessionID: String
    var taskID: String?
    var agentType: String?
    var provider: String?
    var model: String?
    var phase: String?
    var assignmentID: String?
    var gate: WorkflowGate?
    var fanout: Bool
    var state: AgentState
    var connected: Bool
}

struct DaemonDiagnostics: Equatable {
    var devicePresent: Bool
    var liveSessions: Int
    var disconnectedSessions: Int
    var sessionsNeedingDiagnostics: Int
    var providerUsageSources: Int
    var openChannels: Int
    var checkedAt: Date
}

enum TriageUrgency: String, Codable, CaseIterable {
    case low, normal, high, critical
}

struct SessionTriageMetadata: Equatable {
    var reason: String
    var urgency: TriageUrgency
    var summary: String?
    var source: String?
    var updatedAt: Date?
}

enum HistoryAction: String, CaseIterable {
    case resume, rerun, pin, delete
}

struct HistoryActionEligibility: Equatable {
    var action: HistoryAction
    var allowed: Bool
    var reason: String?
}

/// A well-known optional per-session stat an adapter may report via
/// `set-state --meta key=value` (PROTOCOL.md §4). Every stat is opt-in on
/// both ends: an adapter reports whatever it can, and the UI (Settings →
/// Claude & Codex) shows a badge only for stats the user has enabled AND
/// the current session actually has data for.
enum SessionStat: String, CaseIterable, Identifiable {
    case tokensIn = "tokens_in"
    case tokensOut = "tokens_out"
    case toolCalls = "tool_calls"
    case turns = "turns"
    case subagents = "subagents"
    case cost = "cost_usd"
    case compactions = "compactions"
    case planCompactions = "plan_compactions"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .tokensIn:  return "Tokens in"
        case .tokensOut: return "Tokens out"
        case .toolCalls: return "Tool calls"
        case .turns:     return "Turns"
        case .subagents: return "Subagents"
        case .cost:      return "Cost"
        case .compactions: return "Compactions"
        case .planCompactions: return "Plan compactions"
        }
    }

    var symbol: String {
        switch self {
        case .tokensIn:  return "arrow.down.circle"
        case .tokensOut: return "arrow.up.circle"
        case .toolCalls: return "wrench.and.screwdriver"
        case .turns:     return "arrow.triangle.2.circlepath"
        case .subagents: return "person.2"
        case .cost:      return "dollarsign.circle"
        case .compactions, .planCompactions: return "arrow.triangle.2.circlepath"
        }
    }

    /// Compact display for a badge: "12.4k" instead of "12421".
    func format(_ value: Double) -> String {
        switch self {
        case .tokensIn, .tokensOut, .toolCalls, .turns, .subagents, .compactions, .planCompactions:
            return compactCount(value)
        case .cost:
            // Below a cent, "$0.00" reads as "free" — show the extra digit.
            if value >= 0.01 { return String(format: "$%.2f", value) }
            return String(format: "$%.3f", value)
        }
    }
}

/// Compact k/M formatting for the plain-count stats (tokens in/out, tool
/// calls, turns, subagents), capped at 3 significant figures so badges stay
/// a predictable width regardless of magnitude:
///   42       -> "42"      (under 1000: plain integer, no scaling)
///   999      -> "999"
///   1234     -> "1.23k"   (1000...999999: scaled by 1k, "k" suffix)
///   12345    -> "12.3k"
///   123456   -> "123k"
///   1234567  -> "1.23M"   (1,000,000+: scaled by 1M, "M" suffix)
private func compactCount(_ value: Double) -> String {
    let scaled: Double
    let suffix: String
    if value >= 1_000_000 {
        scaled = value / 1_000_000
        suffix = "M"
    } else if value >= 1000 {
        scaled = value / 1000
        suffix = "k"
    } else {
        return String(Int(value))
    }
    // Decimal places chosen so the scaled number keeps ~3 significant
    // figures: 1 integer digit -> 2 decimals, 2 -> 1 decimal, 3+ -> 0.
    // (A value that rounds up into a new digit count at that precision,
    // e.g. 999,500 -> "1000k", is an accepted rare edge case.)
    let integerDigits = String(Int(scaled)).count
    let decimals = max(0, min(2, 3 - integerDigits))
    return String(format: "%.\(decimals)f%@", scaled, suffix)
}

struct SessionInfo: Identifiable, Equatable {
    /// Mutable, unlike most `Identifiable.id`s: a `session-rekeyed` event
    /// (PROTOCOL.md §3) reunites a `compacting` session with its
    /// post-compaction continuation under a new id, and the whole point is
    /// to relabel this record in place — preserving name/history/stats —
    /// rather than end this one and create a fresh one.
    var id: String          // session id
    var kind: String
    var label: String?
    /// User-assigned name from `rename-session` (PROTOCOL.md §3). Distinct
    /// from `label`, which adapters overwrite on every state change.
    var name: String?
    var slot: Int?          // 1-12, or nil for slotless
    var state: AgentState
    /// False when the daemon reaped this session via a sweep (TTL/dead-tty/
    /// dead-pid/stuck-compacting) rather than an explicit end — a
    /// `session-disconnected` event or a `connected: false` row from
    /// `list-sessions` (PROTOCOL.md §3). It stays rendered (dimmed, with a
    /// disconnected glyph) until it's explicitly ended, the user dismisses
    /// it, it reconnects/recovers, or its tombstone TTL expires. `state`
    /// holds its last-known state at the moment it was reaped.
    var connected: Bool = true
    var health: SessionHealth = .unknown
    var healthReason: String?
    var attachmentID: String?
    var attachmentType: String?
    var lastVerified: Date?
    /// True when the user parked this session in the backlog via
    /// `set-session-backlogged` (PROTOCOL.md §3): still registered and
    /// focusable by id, but it released its numbered-key slot (slot is nil)
    /// and left the aggregate/attention routing. Rendered in a separate
    /// Backlog section, not the active list. Top-level DTO field, never
    /// part of `meta`.
    var backlogged: Bool = false
    /// True for a row inserted optimistically by History → Resume, before the
    /// reopened agent's `SessionStart` hook has re-registered it with the
    /// daemon. Rendered as "Reopening…"; cleared the moment any real `session`
    /// event for this id arrives (the resumed agent keeps the same id), and
    /// removed by a timeout if that never happens (resume failed / new id).
    var pendingReopen: Bool = false
    var cwd: String?
    /// Raw model id reported by the adapter (e.g. "claude-opus-4-8-..."),
    /// straight from `meta["model"]` (PROTOCOL.md §4). Use `modelBadge` for
    /// display. Claude Code and Codex report it; Cursor currently does not.
    var model: String?
    var customLauncher: String? = nil
    /// When this session was first seen (session registration), distinct
    /// from `lastChange` (last state transition). Used only for history's
    /// duration column — nothing in the live UI needs it.
    var firstSeen: Date
    var lastChange: Date
    var stats: [SessionStat: Double] = [:]
    /// Current context-window occupancy from `meta["context_tokens"]`
    /// (PROTOCOL.md §4) — the latest usage snapshot, not the cumulative
    /// `tokens_in` stat. Rendered as a bar (`contextFraction`), not a badge,
    /// so it's a plain field like `model`/`cwd` rather than a `SessionStat`.
    var contextTokens: Double?
    /// Adapter-reported total context-window capacity from
    /// `meta["context_window"]`. Preferred over the model-name fallback.
    var reportedContextWindow: Double?
    /// True when `meta.managed` (PROTOCOL.md §4) is truthy — the adapter's
    /// SessionStart hook detected it's running inside a multiplexer (tmux)
    /// and reported a precise, background-capable input channel (`mux_pane`),
    /// by adapter hooks. Drives the managed badge.
    var managed: Bool = false
    /// Stable identity and relationship assigned by `fpctl-agent launch`.
    /// These are deliberately independent of the mutable session id so a
    /// compacted/relaunched agent stays in the same orchestration group.
    var orchestratorTaskID: String?
    var orchestrationRole: String?
    var managerTaskID: String?
    var agentType: String?
    var provider: String?
    var workflowID: String?
    var workflowRunID: String?
    var workflowPhase: String?
    var workflowGate: WorkflowGate?
    var workflowFanout: Bool = false
    var triage: SessionTriageMetadata?

    /// Single source of truth for managed-ness presentation.
    var isManaged: Bool { managed }
    /// A managed launch always has a stable task id.  Older launchers (and
    /// sessions that registered during a launcher upgrade) can omit the role
    /// on their first event, though.  Such a root task has no manager, so keep
    /// its orchestrator badge rather than making the badge depend on one
    /// optional display field arriving first.  A worker with an explicit
    /// `worker` role and no manager remains an independent worker.
    var isOrchestrator: Bool {
        orchestrationRole == "orchestrator"
            || (orchestrationRole == nil
                && !(orchestratorTaskID ?? "").isEmpty
                && managerTaskID == nil)
    }

    /// Display precedence per PROTOCOL.md §3: name → label → kind.
    var title: String {
        for candidate in [name, label] where !(candidate ?? "").isEmpty {
            return candidate!
        }
        return kind
    }

    /// True when the user has renamed this session (drives "Reset name").
    var isRenamed: Bool { !(name ?? "").isEmpty }

    /// Short display label for `model` (e.g. "claude-opus-4-8-..." → "Opus"),
    /// or nil when no model has been reported yet.
    var modelBadge: String? { model.map(shortModelLabel) }

    /// How full the model's context window currently is, 0...1+, or nil when
    /// either `contextTokens` or a window size is unknown — or, critically,
    /// when `contextTokens` already *exceeds* the adapter-reported window
    /// (but not a user-set per-kind override — see below).
    ///
    /// `kindOverride` is the user's per-provider cap from Settings (rot
    /// preference). When set it wins over `reportedContextWindow`. When only
    /// the adapter-reported window is available and occupancy exceeds it,
    /// returns nil and callers fall back to `contextTokensDisplay` — proof
    /// the assumption is wrong. A user override always renders the bar,
    /// capping the fill at 100% once past their chosen limit.
    func contextFraction(kindOverride: Int?) -> Double? {
        guard let tokens = contextTokens,
              let window = effectiveContextWindow(kindOverride: kindOverride),
              window > 0 else {
            return nil
        }
        if kindOverride == nil && tokens > window { return nil }
        return tokens / window
    }

    /// Window size used by `contextFraction` / `ContextMeterView`.
    /// Precedence: user per-kind override → adapter report → none.
    func effectiveContextWindow(kindOverride: Int?) -> Double? {
        if let kindOverride { return Double(kindOverride) }
        if let reported = reportedContextWindow, reported > 0 { return reported }
        return nil
    }

    /// Plain "389k ctx" formatting of `contextTokens`, shown when
    /// `contextFraction` is nil but a raw count is still available —
    /// unknown/exceeded window, not unknown usage.
    var contextTokensDisplay: String? {
        guard let tokens = contextTokens else { return nil }
        if tokens >= 1000 { return String(format: "%.0fk ctx", (tokens / 1000).rounded()) }
        return "\(Int(tokens)) ctx"
    }
}

/// Shortens a raw model id into a compact display label. Matches on the
/// well-known Claude family names case-insensitively; anything else passes
/// through truncated rather than being hidden, so a future/unknown model
/// still shows *something*.
func shortModelLabel(_ raw: String) -> String {
    let lower = raw.lowercased()
    if lower.contains("fable") { return "Fable" }
    if lower.contains("opus") { return "Opus" }
    if lower.contains("sonnet") { return "Sonnet" }
    if lower.contains("haiku") { return "Haiku" }
    return raw.count > 20 ? String(raw.prefix(20)) + "…" : raw
}

// MARK: - Session history (persisted locally; see AppModel.sessionHistory)

/// A completed session, snapshotted at `"session-ended"` (explicit
/// `end-session` or TTL expiry — see PROTOCOL.md §3) before it's dropped from
/// the live `sessions` list. Persisted client-side; the daemon itself keeps
/// no history (PROTOCOL.md §3: session state "is not persisted across
/// `end-session`, TTL expiry, or a daemon restart").
struct SessionHistoryEntry: Identifiable, Codable, Equatable {
    let id: String          // fresh UUID; a session id could in principle repeat
    var sessionID: String
    var title: String
    var kind: String
    var cwd: String?
    /// Last concrete model reported by the provider. Resume itself delegates
    /// model/context restoration to the provider's exact session token.
    var model: String? = nil
    var customLauncher: String? = nil
    var finalState: AgentState
    var startedAt: Date
    var endedAt: Date
    /// Keyed by `SessionStat.rawValue` rather than `[SessionStat: Double]`
    /// directly, to keep `Codable` conformance unambiguous.
    var statValues: [String: Double]

    var stats: [SessionStat: Double] {
        Dictionary(uniqueKeysWithValues: statValues.compactMap { key, value in
            SessionStat(rawValue: key).map { ($0, value) }
        })
    }
}

// MARK: - Provider account usage (PROTOCOL.md §3 Account usage)

/// Last-known provider account telemetry. This is either a subscription quota
/// from a supported local interface or an explicitly authorized API billing
/// total; it is never inferred from session token counts.
struct ProviderUsage: Identifiable, Equatable {
    let provider: String
    var values: [String: Double]
    var updatedAt: Date

    var id: String { provider }
    var isAPIAccount: Bool { provider == "openai-api" || provider == "claude-api" || provider == "cursor-api" }

    var fiveHourUsed: Double? { values["five_hour_used"] }
    var fiveHourResetsAt: Date? { epochDate("five_hour_resets_at") }
    var sevenDayUsed: Double? { values["seven_day_used"] }
    var sevenDayResetsAt: Date? { epochDate("seven_day_resets_at") }
    var primaryUsed: Double? { values["primary_used"] }
    var primaryResetsAt: Date? { epochDate("primary_resets_at") }
    var secondaryUsed: Double? { values["secondary_used"] }
    var secondaryResetsAt: Date? { epochDate("secondary_resets_at") }
    var apiSpendUSD: Double? { values["api_spend_usd"] }
    var apiSpendPeriodStartedAt: Date? { epochDate("api_spend_period_started_at") }
    var apiSpendPeriodEndsAt: Date? { epochDate("api_spend_period_ends_at") }
    var apiInputTokens: Double? { values["api_input_tokens"] }
    var apiOutputTokens: Double? { values["api_output_tokens"] }

    var displayName: String {
        switch provider {
        case "openai-api": return "OpenAI API"
        case "claude-api": return "Claude API"
        case "cursor-api": return "Cursor API"
        default: return provider.capitalized
        }
    }

    var apiSpendPeriodLabel: String {
        provider == "cursor-api" ? "this cycle" : "today"
    }

    /// Short meter label for the provider's primary quota window.
    var primaryMeterLabel: String {
        switch provider {
        case "cursor": return "API"
        case "codex": return "Primary"
        default: return "Primary"
        }
    }

    /// Short meter label for the provider's secondary quota window.
    var secondaryMeterLabel: String {
        switch provider {
        case "cursor": return "Auto"
        case "codex": return "Secondary"
        default: return "Secondary"
        }
    }

    private func epochDate(_ key: String) -> Date? {
        guard let seconds = values[key], seconds > 0 else { return nil }
        return Date(timeIntervalSince1970: seconds)
    }
}

// MARK: - Relative time formatting

func elapsedString(since date: Date, now: Date = Date()) -> String {
    let s = max(0, Int(now.timeIntervalSince(date)))
    if s < 60 { return "\(s)s" }
    let m = s / 60
    if m < 60 { return "\(m)m" }
    let h = m / 60
    if h < 24 { return "\(h)h" }
    return "\(h / 24)d"
}

/// A fixed span (e.g. a completed session's total duration), unlike
/// `elapsedString`, which measures from a date to now.
func durationString(_ seconds: TimeInterval) -> String {
    let s = max(0, Int(seconds))
    if s < 60 { return "\(s)s" }
    let m = s / 60
    if m < 60 { return "\(m)m \(s % 60)s" }
    let h = m / 60
    if h < 24 { return "\(h)h \(m % 60)m" }
    let d = h / 24
    return "\(d)d \(h % 24)h"
}
