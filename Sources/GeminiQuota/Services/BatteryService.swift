import Foundation
import IOKit.ps

struct MacBatteryStatus {
    let percentage: Int
    let isCharging: Bool
    let hasBattery: Bool
}

enum BatteryService {
    static func currentStatus() -> MacBatteryStatus {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [CFTypeRef],
              !sources.isEmpty else {
            return MacBatteryStatus(percentage: 100, isCharging: false, hasBattery: false)
        }

        for ps in sources {
            guard let info = IOPSGetPowerSourceDescription(snapshot, ps)?.takeUnretainedValue() as? [String: Any] else {
                continue
            }
            if let current = info[kIOPSCurrentCapacityKey as String] as? Int,
               let maxCap = info[kIOPSMaxCapacityKey as String] as? Int,
               maxCap > 0 {
                let pct = max(0, min(100, Int(round(Double(current) / Double(maxCap) * 100.0))))
                let isCharging = (info[kIOPSIsChargingKey as String] as? Bool) ?? false
                return MacBatteryStatus(percentage: pct, isCharging: isCharging, hasBattery: true)
            }
        }
        return MacBatteryStatus(percentage: 100, isCharging: false, hasBattery: false)
    }
}
