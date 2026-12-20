import Foundation
import HealthKit

struct HealthSummaryPayload: Codable, Equatable {
    let stepsToday: Double?
    let activeEnergyTodayKcal: Double?
    let latestHeartRateBPM: Double?
    let generatedAt: String
}

/// HealthKit read/write used by the connector command dispatcher
/// (`health.summary`, `health.logWater`, `health.logBodyMass`).
struct HealthService {
    private let store = HKHealthStore()

    private var readTypes: Set<HKObjectType> {
        var types = Set<HKObjectType>()
        for identifier in [
            HKQuantityTypeIdentifier.stepCount,
            .activeEnergyBurned,
            .heartRate,
            .dietaryWater,
            .bodyMass
        ] {
            if let type = HKObjectType.quantityType(forIdentifier: identifier) {
                types.insert(type)
            }
        }
        return types
    }

    private var shareTypes: Set<HKSampleType> {
        var types = Set<HKSampleType>()
        for identifier in [HKQuantityTypeIdentifier.dietaryWater, .bodyMass] {
            if let type = HKObjectType.quantityType(forIdentifier: identifier) {
                types.insert(type)
            }
        }
        return types
    }

    func requestAccess() async throws {
        guard HKHealthStore.isHealthDataAvailable() else {
            throw NativeServiceError.unavailable("Health data is not available on this device.")
        }
        do {
            try await store.requestAuthorization(toShare: shareTypes, read: readTypes)
        } catch {
            throw NativeServiceError.failed("Health permission failed: \(error.localizedDescription)")
        }
    }

    func summary(days: Int = 1) async throws -> HealthSummaryPayload {
        try await requestAccess()
        let calendar = Calendar.current
        let end = Date()
        let dayCount = max(1, min(days, 30))
        let startDay = calendar.date(byAdding: .day, value: -(dayCount - 1), to: calendar.startOfDay(for: end)) ?? calendar.startOfDay(for: end)
        let steps = try await cumulativeSum(identifier: .stepCount, unit: .count(), start: startDay, end: end)
        let energy = try await cumulativeSum(identifier: .activeEnergyBurned, unit: .kilocalorie(), start: startDay, end: end)
        let heart = try await latestSample(identifier: .heartRate, unit: HKUnit.count().unitDivided(by: HKUnit.minute()))
        return HealthSummaryPayload(
            stepsToday: steps,
            activeEnergyTodayKcal: energy,
            latestHeartRateBPM: heart,
            generatedAt: ServiceDates.iso(Date())
        )
    }

    func logWater(liters: Double) async throws -> [String: Any] {
        guard liters > 0, liters <= 20 else {
            throw NativeServiceError.invalidInput("Water amount must be between 0 and 20 litres.")
        }
        try await requestAccess()
        guard let type = HKQuantityType.quantityType(forIdentifier: .dietaryWater) else {
            throw NativeServiceError.unavailable("Water intake is unavailable on this device.")
        }
        let quantity = HKQuantity(unit: .liter(), doubleValue: liters)
        let sample = HKQuantitySample(type: type, quantity: quantity, start: Date(), end: Date())
        do {
            try await store.save(sample)
        } catch {
            throw NativeServiceError.failed("Could not save water intake: \(error.localizedDescription)")
        }
        return ["logged_liters": liters, "type": "dietaryWater"]
    }

    func logBodyMass(kilograms: Double) async throws -> [String: Any] {
        guard kilograms >= 20, kilograms <= 500 else {
            throw NativeServiceError.invalidInput("Body mass must be between 20 and 500 kg.")
        }
        try await requestAccess()
        guard let type = HKQuantityType.quantityType(forIdentifier: .bodyMass) else {
            throw NativeServiceError.unavailable("Body mass is unavailable on this device.")
        }
        let quantity = HKQuantity(unit: HKUnit.gramUnit(with: .kilo), doubleValue: kilograms)
        let sample = HKQuantitySample(type: type, quantity: quantity, start: Date(), end: Date())
        do {
            try await store.save(sample)
        } catch {
            throw NativeServiceError.failed("Could not save body mass: \(error.localizedDescription)")
        }
        return ["logged_kilograms": kilograms, "type": "bodyMass"]
    }

    private func cumulativeSum(
        identifier: HKQuantityTypeIdentifier,
        unit: HKUnit,
        start: Date,
        end: Date
    ) async throws -> Double? {
        guard let type = HKQuantityType.quantityType(forIdentifier: identifier) else { return nil }
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
        do {
            return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Double?, Error>) in
                let query = HKStatisticsQuery(
                    quantityType: type,
                    quantitySamplePredicate: predicate,
                    options: .cumulativeSum
                ) { _, statistics, error in
                    if let error {
                        continuation.resume(throwing: error)
                        return
                    }
                    let value = statistics?.sumQuantity()?.doubleValue(for: unit)
                    continuation.resume(returning: value)
                }
                self.store.execute(query)
            }
        } catch {
            throw NativeServiceError.failed("Health query failed: \(error.localizedDescription)")
        }
    }

    private func latestSample(identifier: HKQuantityTypeIdentifier, unit: HKUnit) async throws -> Double? {
        guard let type = HKQuantityType.quantityType(forIdentifier: identifier) else { return nil }
        let sort = NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)
        do {
            return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Double?, Error>) in
                let query = HKSampleQuery(
                    sampleType: type,
                    predicate: nil,
                    limit: 1,
                    sortDescriptors: [sort]
                ) { _, samples, error in
                    if let error {
                        continuation.resume(throwing: error)
                        return
                    }
                    let sample = samples?.first as? HKQuantitySample
                    continuation.resume(returning: sample?.quantity.doubleValue(for: unit))
                }
                self.store.execute(query)
            }
        } catch {
            throw NativeServiceError.failed("Health query failed: \(error.localizedDescription)")
        }
    }
}
