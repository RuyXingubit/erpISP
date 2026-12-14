package com.erpisp.billing.internal;

import com.erpisp.contracts.BillingCycleMode;
import com.erpisp.contracts.BillingTiming;

import java.math.BigDecimal;
import java.math.RoundingMode;
import java.time.LocalDate;
import java.time.YearMonth;
import java.time.temporal.ChronoUnit;

final class BillingCycleCalculator {

    record CycleResult(
            LocalDate periodStart,
            LocalDate periodEnd,
            LocalDate dueDate,
            BigDecimal grossAmount
    ) {}

    CycleResult computeFirstCycle(LocalDate activationDate,
                                  BigDecimal monthlyPrice,
                                  short billingDay,
                                  BillingTiming timing,
                                  BillingCycleMode cycleMode) {
        BillingTiming effectiveTiming = timing != null ? timing : BillingTiming.POSTPAID;
        BillingCycleMode effectiveMode = cycleMode != null ? cycleMode : BillingCycleMode.CLOSED_MONTH;
        BigDecimal fullPrice = monthlyPrice.setScale(2, RoundingMode.HALF_UP);

        if (effectiveMode == BillingCycleMode.CLOSED_MONTH) {
            YearMonth ym = YearMonth.from(activationDate);
            LocalDate periodStart = activationDate;
            LocalDate periodEnd = ym.atEndOfMonth();

            LocalDate dueDate;
            if (effectiveTiming == BillingTiming.POSTPAID) {
                YearMonth dueYm = ym.plusMonths(1);
                dueDate = dueYm.atDay(Math.min(billingDay, dueYm.lengthOfMonth()));
            } else {
                LocalDate candidate = ym.atDay(Math.min(billingDay, ym.lengthOfMonth()));
                dueDate = candidate.isBefore(activationDate) ? activationDate : candidate;
            }

            long totalDays = ym.lengthOfMonth();
            long usedDays = ChronoUnit.DAYS.between(periodStart, periodEnd) + 1;
            BigDecimal amount = activationDate.getDayOfMonth() == 1
                    ? fullPrice
                    : proRata(fullPrice, usedDays, totalDays);
            return new CycleResult(periodStart, periodEnd, dueDate, amount);
        }

        // OPEN_MONTH
        if (effectiveTiming == BillingTiming.POSTPAID) {
            LocalDate dueDate = nextStrictlyAfter(activationDate, billingDay);
            LocalDate periodStart = activationDate;
            LocalDate periodEnd = dueDate.minusDays(1);
            LocalDate prevAnchor = previousMonthlyAnchor(dueDate, billingDay);
            long totalDays = ChronoUnit.DAYS.between(prevAnchor, dueDate);
            long usedDays = ChronoUnit.DAYS.between(periodStart, periodEnd) + 1;
            BigDecimal amount = activationDate.equals(prevAnchor)
                    ? fullPrice
                    : proRata(fullPrice, usedDays, totalDays);
            return new CycleResult(periodStart, periodEnd, dueDate, amount);
        } else {
            YearMonth actYm = YearMonth.from(activationDate);
            int targetDay = Math.min(billingDay, actYm.lengthOfMonth());
            if (activationDate.getDayOfMonth() == targetDay) {
                YearMonth nextYm = actYm.plusMonths(1);
                LocalDate nextAnchor = nextYm.atDay(Math.min(billingDay, nextYm.lengthOfMonth()));
                return new CycleResult(activationDate, nextAnchor.minusDays(1), activationDate, fullPrice);
            }
            LocalDate nextAnchor = nextStrictlyAfter(activationDate, billingDay);
            LocalDate periodStart = activationDate;
            LocalDate periodEnd = nextAnchor.minusDays(1);
            LocalDate prevAnchor = previousMonthlyAnchor(nextAnchor, billingDay);
            long totalDays = ChronoUnit.DAYS.between(prevAnchor, nextAnchor);
            long usedDays = ChronoUnit.DAYS.between(periodStart, periodEnd) + 1;
            BigDecimal amount = proRata(fullPrice, usedDays, totalDays);
            return new CycleResult(periodStart, periodEnd, activationDate, amount);
        }
    }

    CycleResult computeNextCycle(LocalDate previousPeriodEnd,
                                 BigDecimal monthlyPrice,
                                 short billingDay,
                                 BillingTiming timing,
                                 BillingCycleMode cycleMode) {
        BillingTiming effectiveTiming = timing != null ? timing : BillingTiming.POSTPAID;
        BillingCycleMode effectiveMode = cycleMode != null ? cycleMode : BillingCycleMode.CLOSED_MONTH;
        BigDecimal fullPrice = monthlyPrice.setScale(2, RoundingMode.HALF_UP);
        LocalDate periodStart = previousPeriodEnd.plusDays(1);

        if (effectiveMode == BillingCycleMode.CLOSED_MONTH) {
            YearMonth ym = YearMonth.from(periodStart);
            LocalDate periodEnd = ym.atEndOfMonth();
            YearMonth dueYm = effectiveTiming == BillingTiming.POSTPAID ? ym.plusMonths(1) : ym;
            LocalDate dueDate = dueYm.atDay(Math.min(billingDay, dueYm.lengthOfMonth()));
            return new CycleResult(periodStart, periodEnd, dueDate, fullPrice);
        }

        YearMonth nextYm = YearMonth.from(periodStart).plusMonths(1);
        LocalDate nextAnchor = nextYm.atDay(Math.min(billingDay, nextYm.lengthOfMonth()));
        LocalDate periodEnd = nextAnchor.minusDays(1);
        LocalDate dueDate = effectiveTiming == BillingTiming.POSTPAID ? nextAnchor : periodStart;
        return new CycleResult(periodStart, periodEnd, dueDate, fullPrice);
    }

    private static LocalDate nextStrictlyAfter(LocalDate ref, short billingDay) {
        YearMonth ym = YearMonth.from(ref);
        LocalDate candidate = ym.atDay(Math.min(billingDay, ym.lengthOfMonth()));
        if (candidate.isAfter(ref)) {
            return candidate;
        }
        YearMonth nextYm = ym.plusMonths(1);
        return nextYm.atDay(Math.min(billingDay, nextYm.lengthOfMonth()));
    }

    private static LocalDate previousMonthlyAnchor(LocalDate anchor, short billingDay) {
        YearMonth prevYm = YearMonth.from(anchor).minusMonths(1);
        return prevYm.atDay(Math.min(billingDay, prevYm.lengthOfMonth()));
    }

    private static BigDecimal proRata(BigDecimal monthlyPrice, long usedDays, long totalDays) {
        if (totalDays <= 0 || usedDays <= 0) {
            return BigDecimal.ZERO.setScale(2, RoundingMode.HALF_UP);
        }
        if (usedDays >= totalDays) {
            return monthlyPrice.setScale(2, RoundingMode.HALF_UP);
        }
        return monthlyPrice
                .multiply(BigDecimal.valueOf(usedDays))
                .divide(BigDecimal.valueOf(totalDays), 2, RoundingMode.HALF_UP);
    }
}
