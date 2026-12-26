import AppKit
import Darwin
import KolomCore

/// Measures for "why is my Mac slow": two readings a second apart, only when asked.
enum MacCheckup {
    static func read(stopped: [String], done: @escaping (MacReading) -> Void) {
        let monitor = ResourceMonitor.shared
        let (apps, labels, _) = ResourceMonitor.runningApps()
        // Only open apps: a database that runs by itself is measured, never offered.
        let quittable = Set(AppDelegate.quittableApps().compactMap(\.localizedName))
        let memory = monitor.memory ?? 0, processor = monitor.cpu ?? 0
        DispatchQueue.global(qos: .userInitiated).async {
            let sampler = ProcessResourceSampler()
            _ = sampler.sample(apps: apps, labels: labels, network: nil)
            Thread.sleep(forTimeInterval: 1)
            let nodes = sampler.sample(apps: apps, labels: labels, network: nil).nodes
            let reading = MacReading(
                memory: memory, processor: processor, pressure: number("kern.memorystatus_vm_pressure_level") >= 2, swap: swap(),
                stopped: stopped,
                apps: nodes.filter { $0.kind == .app || $0.kind == .system }.map { node in
                    MacReading.App(
                        name: node.title, memory: node.memory ?? 0, processor: node.cpu ?? 0,
                        canQuit: node.kind == .app && node.stoppable && quittable.contains(node.title), sessions: sessions(node))
                })
            DispatchQueue.main.async { done(reading) }
        }
    }
    private static func sessions(_ node: ProcessNode) -> Int {
        node.children.reduce(0) { $0 + ($1.kind == .session ? 1 : sessions($1)) }
    }
    private static func number(_ name: String) -> Int32 {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        return sysctlbyname(name, &value, &size, nil, 0) == 0 ? value : 0
    }
    private static func swap() -> Double {
        var usage = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        return sysctlbyname("vm.swapusage", &usage, &size, nil, 0) == 0 ? Double(usage.xsu_used) : 0
    }
}
