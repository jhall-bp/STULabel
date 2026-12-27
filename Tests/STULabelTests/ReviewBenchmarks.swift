import Darwin
import Foundation
import STULabelSwift
import Testing

@MainActor
struct ReviewWorkload {
  let name: String
  let iterations: Int
  let operation: @MainActor () -> Int

  init(_ name: String, _ iterations: Int, _ operation: @escaping @MainActor () -> Int) {
    self.name = name
    self.iterations = iterations
    self.operation = operation
  }
}

/// Run alone in a fresh Release test process. Keep the main queue occupied so that the
/// published layout fixtures remain between worker completion and image delivery.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["STU_LAYOUT_BENCHMARKS"] == "1"))
struct ReviewBenchmarks {
  @Test func libraryChanges() throws {
    try measure { _ in reviewLayoutWorkloads() + reviewRenderWorkloads() + reviewUIWorkloads() }
  }

  @Test func textOperations() throws {
    try measure { reviewTextWorkloads(roundsIncludingWarmup: $0) }
  }

  @Test func textInteraction() throws {
    try measure { _ in reviewInteractionWorkloads() }
  }

  private func measure(_ makeWorkloads: (Int) -> [ReviewWorkload]) throws {
    #if DEBUG
    Issue.record("Review benchmarks require a Release build.")
    #else
    let thermalStart = ProcessInfo.processInfo.thermalState.rawValue
    let text = NSAttributedString(string: "News 中 😃 مرحبا", attributes: [
      .font: UIFont(name: "HelveticaNeue", size: 18)!
    ])
    let size = CGSize(width: 320, height: 160)
    let start = DispatchTime.now().uptimeNanoseconds
    let shaped = STUShapedString(text, defaultBaseWritingDirection: .leftToRight)
    let split = DispatchTime.now().uptimeNanoseconds
    let frame = STUTextFrame(shaped, size: size, displayScale: 2)
    let width = frame.imageBounds(frameOrigin: .zero).width
    let end = DispatchTime.now().uptimeNanoseconds
    #expect(width > 0)

    let rounds = 9
    let workloads = makeWorkloads(rounds + 1)
    var times = [[Double]](repeating: [], count: workloads.count)
    var cpuTimes = times
    var checksums = [[Int]](repeating: [], count: workloads.count)
    for round in 0...rounds {
      for index in workloads.indices {
        let i = (round * 7 + index) % workloads.count
        let job = workloads[i]
        var checksum = 0
        let wall = DispatchTime.now().uptimeNanoseconds
        let cpu = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        for _ in 0..<job.iterations {
          checksum += autoreleasepool(invoking: job.operation)
        }
        let elapsedCPU = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - cpu
        let elapsed = DispatchTime.now().uptimeNanoseconds - wall
        CATransaction.flush()
        if round == 0 { continue }
        times[i].append(Double(elapsed) / Double(job.iterations))
        cpuTimes[i].append(Double(elapsedCPU) / Double(job.iterations))
        checksums[i].append(checksum)
      }
    }

    func report(_ record: [String: Any]) throws {
      let data = try JSONSerialization.data(withJSONObject: record, options: [.sortedKeys])
      print("STU_REVIEW_BENCHMARK " + String(decoding: data, as: UTF8.self))
    }
    let label = STULabel(frame: .zero)
    try report([
      "workload": "first-use", "shapeNs": split - start, "layoutAndBoundsNs": end - split,
      "allocatedLabelBytes": malloc_size(Unmanaged.passUnretained(label).toOpaque()),
      "width": width, "thermalStart": thermalStart,
      "thermalEnd": ProcessInfo.processInfo.thermalState.rawValue,
      "os": ProcessInfo.processInfo.operatingSystemVersionString,
    ])
    for (i, job) in workloads.enumerated() {
      #expect(cpuTimes[i].allSatisfy { $0 > 0 })
      #expect(Set(checksums[i]).count == 1, "\(job.name) output changed between rounds")
      try report([
        "workload": job.name, "iterations": job.iterations, "wallNs": times[i],
        "cpuNs": cpuTimes[i], "checksums": checksums[i],
      ])
    }
    #endif
  }
}
