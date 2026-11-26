import Foundation

public struct Evaluation: Equatable, Sendable {
    public var health: SystemHealth
    public var alerts: [ResourceAlert]

    public init(health: SystemHealth, alerts: [ResourceAlert]) {
        self.health = health
        self.alerts = alerts
    }
}

public struct AlertEngine: Sendable {
    public var thresholds: AlertThresholds
    private var cpuHighStreak = 0
    private var pressureWarningStreak = 0
    private var lastDelivered: [AlertKind: Date] = [:]

    public var isCPUConditionSustained: Bool {
        cpuHighStreak >= thresholds.sustainedSamples
    }

    public init(thresholds: AlertThresholds) {
        self.thresholds = thresholds
    }

    public mutating func evaluate(
        snapshot: ResourceSnapshot,
        now: Date,
        notificationsEnabled: Bool,
        snoozedUntil: Date?
    ) -> Evaluation {
        if snapshot.cpu.isValid {
            if snapshot.cpu.usageFraction >= thresholds.cpuWarningFraction {
                cpuHighStreak += 1
            } else {
                cpuHighStreak = 0
            }
        }

        if snapshot.memory.pressure >= .urgent {
            pressureWarningStreak = 0
        } else if snapshot.memory.pressure >= .warning {
            pressureWarningStreak += 1
        } else {
            pressureWarningStreak = 0
        }

        let health = health(for: snapshot)
        let alerts = notificationsEnabled && !isSnoozed(at: now, until: snoozedUntil)
            ? dueAlerts(for: snapshot, now: now)
            : []
        return Evaluation(health: health, alerts: alerts)
    }

    public mutating func markDelivered(_ kinds: [AlertKind], at date: Date) {
        for kind in kinds {
            lastDelivered[kind] = date
        }
    }

    public func health(for snapshot: ResourceSnapshot) -> SystemHealth {
        var health = SystemHealth.healthy

        if snapshot.disk.availableBytes <= thresholds.diskCriticalBytes {
            health = max(health, .critical)
        } else if snapshot.disk.availableBytes <= thresholds.diskWarningBytes {
            health = max(health, .warning)
        }

        if snapshot.memory.pressure >= .urgent {
            health = max(health, .critical)
        } else if snapshot.memory.pressure >= .warning {
            health = max(health, .warning)
        }

        if snapshot.cpu.isValid,
           cpuHighStreak >= thresholds.sustainedSamples,
           snapshot.cpu.usageFraction >= thresholds.cpuWarningFraction {
            health = max(health, .warning)
        }

        if snapshot.memory.swapUsedBytes >= thresholds.swapHighlightBytes {
            health = max(health, .warning)
        }

        return health
    }

    private func dueAlerts(for snapshot: ResourceSnapshot, now: Date) -> [ResourceAlert] {
        var alerts: [ResourceAlert] = []
        let topApp = snapshot.applications.max { $0.memoryBytes < $1.memoryBytes }
        let topName = topApp.map { "\($0.name) is using about \(Format.memory($0.memoryBytes))." }

        if snapshot.disk.availableBytes <= thresholds.diskCriticalBytes {
            if cooledDown(.diskCritical, now: now) {
                alerts.append(ResourceAlert(
                    kind: .diskCritical,
                    severity: .critical,
                    title: "Disk space is critically low",
                    body: "Only \(Format.disk(snapshot.disk.availableBytes)) free. Save your work, then review large files. ResourceGuard will not delete anything."
                ))
            }
        } else if snapshot.disk.availableBytes <= thresholds.diskWarningBytes {
            if cooledDown(.diskWarning, now: now) {
                alerts.append(ResourceAlert(
                    kind: .diskWarning,
                    severity: .warning,
                    title: "Disk space is getting low",
                    body: "\(Format.disk(snapshot.disk.availableBytes)) free. Freeing space now avoids a full disk. ResourceGuard will not delete anything."
                ))
            }
        }

        if snapshot.memory.pressure >= .urgent {
            if cooledDown(.memoryPressureCritical, now: now) {
                let level = snapshot.memory.pressure == .critical ? "critical" : "urgent"
                var body = "macOS reports \(level) memory pressure. Save your work now, then quit apps you are not using."
                if snapshot.memory.swapUsedBytes > 0 {
                    body += " Swap in use: \(Format.memory(snapshot.memory.swapUsedBytes))."
                }
                if let topName {
                    body += " \(topName)"
                }
                alerts.append(ResourceAlert(
                    kind: .memoryPressureCritical,
                    severity: .critical,
                    title: "Memory pressure is \(level)",
                    body: body
                ))
            }
        } else if snapshot.memory.pressure >= .warning,
                  pressureWarningStreak >= thresholds.sustainedSamples,
                  cooledDown(.memoryPressureWarning, now: now) {
            var body = "macOS has stayed under elevated memory pressure. Save your work and quit apps you are not using."
            if snapshot.memory.swapUsedBytes > 0 {
                body += " Swap in use: \(Format.memory(snapshot.memory.swapUsedBytes))."
            }
            if let topName {
                body += " \(topName)"
            }
            alerts.append(ResourceAlert(
                kind: .memoryPressureWarning,
                severity: .warning,
                title: "Memory pressure is elevated",
                body: body
            ))
        }

        if snapshot.cpu.isValid,
           cpuHighStreak >= thresholds.sustainedSamples,
           snapshot.cpu.usageFraction >= thresholds.cpuWarningFraction,
           cooledDown(.cpuSustained, now: now) {
            let percent = Format.percent(thresholds.cpuWarningFraction)
            var body = "CPU has stayed above \(percent) for \(thresholds.sustainedSamples) checks in a row."
            if let busiest = snapshot.applications.max(by: { ($0.cpuFractionOfOneCore ?? 0) < ($1.cpuFractionOfOneCore ?? 0) }),
               let cpu = busiest.cpuFractionOfOneCore, cpu > 0.2 {
                body += " \(busiest.name) is the busiest."
            }
            alerts.append(ResourceAlert(
                kind: .cpuSustained,
                severity: .warning,
                title: "High CPU for a sustained period",
                body: body
            ))
        }

        return alerts
    }

    private func cooledDown(_ kind: AlertKind, now: Date) -> Bool {
        guard let last = lastDelivered[kind] else { return true }
        return now.timeIntervalSince(last) >= thresholds.cooldown
    }

    private func isSnoozed(at now: Date, until snoozedUntil: Date?) -> Bool {
        guard let snoozedUntil else { return false }
        return now < snoozedUntil
    }
}
