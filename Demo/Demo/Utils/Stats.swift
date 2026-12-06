// Copyright 2018 Stephan Tolksdorf

import QuartzCore

struct Stats {
  let count: Int
  let min: Double
  let max: Double
  let mean: Double
  let stddev: Double
}

private struct IncrementalStatsCalculator {
  private var count = 0
  private var minimum = Double.infinity
  private var maximum = -Double.infinity
  private var mean = 0.0
  private var m2 = 0.0

  var stats: Stats {
    let variance = count <= 1 ? 0 : m2 / Double(count - 1)
    return Stats(count: count, min: minimum, max: maximum, mean: mean, stddev: sqrt(variance))
  }

  mutating func addMeasurement(_ value: Double) {
    count += 1
    minimum = min(minimum, value)
    maximum = max(maximum, value)
    // Welford's online algorithm for sample variance.
    let delta = value - mean
    mean += delta / Double(count)
    m2 += delta * (value - mean)
  }
}

func measureIterations(
  duration: CFTimeInterval, iterationCountModulo2: Int,
  _ measure: (Int) -> (start: CFTimeInterval, end: CFTimeInterval)
) -> Stats {
  precondition(duration > 0 && (0...1).contains(iterationCountModulo2))
  let warmupCount = 8
  for i in 0..<warmupCount { _ = measure(i) }

  let deadline = CACurrentMediaTime() + duration
  var calculator = IncrementalStatsCalculator()
  var iteration = warmupCount
  while true {
    let sample = measure(iteration)
    calculator.addMeasurement(sample.end - sample.start)
    iteration += 1
    if iteration % 2 == iterationCountModulo2 && sample.end > deadline {
      return calculator.stats
    }
  }
}
