import Foundation

/// The one pricing function (spec: "Pricing engine and quote builder").
///
/// It must stay in lock-step with the TypeScript copy used by the Phase 2 shop page.
/// Both implementations run the cases in `shared/pricing-cases.json`.
///
///     cost  = ingredients + packaging + overhead + hours × rate
///     price = roundToStep(cost × (1 + margin), step)      // half-up; step 0 = no rounding
///     wage  = (price − ingredients − packaging − overhead) ÷ hours
///
/// Worked example (8″ two-layer, Detailed): 14 + 4 + 3 + 3.5 × 25 = 108.50 → × 1.2 = 130.20 → $130; wage ≈ $31.14/h.
enum PricingEngine {
    struct Input: Equatable, Codable {
        var ingredientCost: Decimal
        var packagingCost: Decimal
        var overheadPerOrder: Decimal
        var laborHours: Decimal
        var hourlyRate: Decimal
        /// 0.20 = 20 %
        var marginPct: Decimal
        /// Default $5. 0 disables rounding.
        var roundingStep: Decimal
    }

    struct Breakdown: Equatable {
        var ingredientCost: Decimal
        var packagingCost: Decimal
        var overheadPerOrder: Decimal
        var laborHours: Decimal
        var hourlyRate: Decimal
        var laborCost: Decimal
        /// Everything the baker spends, including paying themselves the hourly rate.
        var cost: Decimal
        var marginPct: Decimal
        var marginAmount: Decimal
        /// cost × (1 + margin), before rounding
        var rawPrice: Decimal
        var price: Decimal
        /// (price − materials − overhead) ÷ hours; nil when hours is 0.
        var effectiveHourly: Decimal?

        var hardCosts: Decimal { ingredientCost + packagingCost + overheadPerOrder }
    }

    static func price(_ input: Input) -> Breakdown {
        let laborCost = input.laborHours * input.hourlyRate
        let hardCosts = input.ingredientCost + input.packagingCost + input.overheadPerOrder
        let cost = hardCosts + laborCost
        let marginAmount = cost * input.marginPct
        let rawPrice = cost + marginAmount
        let price = roundToStep(rawPrice, step: input.roundingStep)
        let wage: Decimal? = input.laborHours > 0 ? (price - hardCosts) / input.laborHours : nil

        return Breakdown(
            ingredientCost: input.ingredientCost,
            packagingCost: input.packagingCost,
            overheadPerOrder: input.overheadPerOrder,
            laborHours: input.laborHours,
            hourlyRate: input.hourlyRate,
            laborCost: laborCost,
            cost: cost,
            marginPct: input.marginPct,
            marginAmount: marginAmount,
            rawPrice: rawPrice,
            price: price,
            effectiveHourly: wage
        )
    }

    /// Rounds half-up to the nearest multiple of `step`. A step ≤ 0 rounds to cents instead.
    static func roundToStep(_ value: Decimal, step: Decimal) -> Decimal {
        guard step > 0 else { return round(value, scale: 2) }
        let units = round(value / step, scale: 0)
        return units * step
    }

    /// Half-up rounding (ties away from zero for positives), matching `Math.round` on non-negative values in TS.
    static func round(_ value: Decimal, scale: Int) -> Decimal {
        var input = value
        var result = Decimal()
        NSDecimalRound(&result, &input, scale, .plain)
        return result
    }

    /// Range shown by the Phase 2 quote builder: price at the chosen level → price one level up.
    static func quoteRange(lower: Input, upper: Input?) -> ClosedRange<Decimal> {
        let low = price(lower).price
        guard let upper else { return low...low }
        let high = price(upper).price
        return min(low, high)...max(low, high)
    }

    /// Batch multiplier for round pans by area, relative to an 8″ layer (= 1.0). 10″ → 1.5625.
    static func panScale(diameterInches: Decimal, baseDiameter: Decimal = 8) -> Decimal {
        guard baseDiameter > 0 else { return 1 }
        return (diameterInches * diameterInches) / (baseDiameter * baseDiameter)
    }
}

// MARK: - Deposits

enum DepositCalculator {
    /// Deposit rounded to whole dollars (half-up), never more than the total.
    static func deposit(total: Decimal, pct: Decimal) -> Decimal {
        guard total > 0, pct > 0 else { return 0 }
        return min(total, PricingEngine.round(total * pct, scale: 0))
    }
}
