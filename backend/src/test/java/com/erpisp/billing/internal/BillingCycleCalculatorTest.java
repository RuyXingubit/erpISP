package com.erpisp.billing.internal;

import com.erpisp.contracts.BillingCycleMode;
import com.erpisp.contracts.BillingTiming;
import org.junit.jupiter.api.Test;

import java.math.BigDecimal;
import java.time.LocalDate;

import static org.assertj.core.api.Assertions.assertThat;

class BillingCycleCalculatorTest {

    private final BillingCycleCalculator calculator = new BillingCycleCalculator();
    private final BigDecimal price = new BigDecimal("100.00");

    @Test
    void postpaidClosedMonthChargesDecemberDaysInJanuaryAndFullAfter() {
        // 14/12/2026 até 31/12/2026 = 18/31 dias, vencimento 10/01/2027
        BillingCycleCalculator.CycleResult first = calculator.computeFirstCycle(
                LocalDate.of(2026, 12, 14),
                price,
                (short) 10,
                BillingTiming.POSTPAID,
                BillingCycleMode.CLOSED_MONTH
        );

        assertThat(first.periodStart()).isEqualTo(LocalDate.of(2026, 12, 14));
        assertThat(first.periodEnd()).isEqualTo(LocalDate.of(2026, 12, 31));
        assertThat(first.dueDate()).isEqualTo(LocalDate.of(2027, 1, 10));
        assertThat(first.grossAmount()).isEqualByComparingTo("58.06");

        BillingCycleCalculator.CycleResult second = calculator.computeNextCycle(
                first.periodEnd(),
                price,
                (short) 10,
                BillingTiming.POSTPAID,
                BillingCycleMode.CLOSED_MONTH
        );

        assertThat(second.periodStart()).isEqualTo(LocalDate.of(2027, 1, 1));
        assertThat(second.periodEnd()).isEqualTo(LocalDate.of(2027, 1, 31));
        assertThat(second.dueDate()).isEqualTo(LocalDate.of(2027, 2, 10));
        assertThat(second.grossAmount()).isEqualByComparingTo("100.00");
    }

    @Test
    void postpaidOpenMonthChargesWindowUntilBillingDayMinusOne() {
        // 14/12/2026 até 09/01/2027 = 27/31 dias (ciclo referência 10/12..09/01), vencimento 10/01/2027
        BillingCycleCalculator.CycleResult first = calculator.computeFirstCycle(
                LocalDate.of(2026, 12, 14),
                price,
                (short) 10,
                BillingTiming.POSTPAID,
                BillingCycleMode.OPEN_MONTH
        );

        assertThat(first.periodStart()).isEqualTo(LocalDate.of(2026, 12, 14));
        assertThat(first.periodEnd()).isEqualTo(LocalDate.of(2027, 1, 9));
        assertThat(first.dueDate()).isEqualTo(LocalDate.of(2027, 1, 10));
        assertThat(first.grossAmount()).isEqualByComparingTo("87.10");

        BillingCycleCalculator.CycleResult second = calculator.computeNextCycle(
                first.periodEnd(),
                price,
                (short) 10,
                BillingTiming.POSTPAID,
                BillingCycleMode.OPEN_MONTH
        );

        assertThat(second.periodStart()).isEqualTo(LocalDate.of(2027, 1, 10));
        assertThat(second.periodEnd()).isEqualTo(LocalDate.of(2027, 2, 9));
        assertThat(second.dueDate()).isEqualTo(LocalDate.of(2027, 2, 10));
        assertThat(second.grossAmount()).isEqualByComparingTo("100.00");
    }

    @Test
    void prepaidClosedMonthSetsDueWithinSameMonthOrActivationDay() {
        // Ativou dia 14 (> dia 10): vence no dia que iniciou (14/12), próximo ciclo vence 10/01
        BillingCycleCalculator.CycleResult lateAct = calculator.computeFirstCycle(
                LocalDate.of(2026, 12, 14),
                price,
                (short) 10,
                BillingTiming.PREPAID,
                BillingCycleMode.CLOSED_MONTH
        );
        assertThat(lateAct.periodStart()).isEqualTo(LocalDate.of(2026, 12, 14));
        assertThat(lateAct.periodEnd()).isEqualTo(LocalDate.of(2026, 12, 31));
        assertThat(lateAct.dueDate()).isEqualTo(LocalDate.of(2026, 12, 14));
        assertThat(lateAct.grossAmount()).isEqualByComparingTo("58.06");

        // Ativou dia 05 (< dia 10): vence dia 10/12 dentro do mesmo mês
        BillingCycleCalculator.CycleResult earlyAct = calculator.computeFirstCycle(
                LocalDate.of(2026, 12, 5),
                price,
                (short) 10,
                BillingTiming.PREPAID,
                BillingCycleMode.CLOSED_MONTH
        );
        assertThat(earlyAct.dueDate()).isEqualTo(LocalDate.of(2026, 12, 10));
        assertThat(earlyAct.grossAmount()).isEqualByComparingTo("87.10");

        BillingCycleCalculator.CycleResult nextClosed = calculator.computeNextCycle(
                lateAct.periodEnd(),
                price,
                (short) 10,
                BillingTiming.PREPAID,
                BillingCycleMode.CLOSED_MONTH
        );
        assertThat(nextClosed.periodStart()).isEqualTo(LocalDate.of(2027, 1, 1));
        assertThat(nextClosed.periodEnd()).isEqualTo(LocalDate.of(2027, 1, 31));
        assertThat(nextClosed.dueDate()).isEqualTo(LocalDate.of(2027, 1, 10));
    }

    @Test
    void prepaidOpenMonthUsesPeriodStartAsDueDate() {
        BillingCycleCalculator.CycleResult first = calculator.computeFirstCycle(
                LocalDate.of(2026, 12, 14),
                price,
                (short) 10,
                BillingTiming.PREPAID,
                BillingCycleMode.OPEN_MONTH
        );
        assertThat(first.periodStart()).isEqualTo(LocalDate.of(2026, 12, 14));
        assertThat(first.periodEnd()).isEqualTo(LocalDate.of(2027, 1, 9));
        assertThat(first.dueDate()).isEqualTo(LocalDate.of(2026, 12, 14));
        assertThat(first.grossAmount()).isEqualByComparingTo("87.10");

        BillingCycleCalculator.CycleResult next = calculator.computeNextCycle(
                first.periodEnd(),
                price,
                (short) 10,
                BillingTiming.PREPAID,
                BillingCycleMode.OPEN_MONTH
        );
        assertThat(next.periodStart()).isEqualTo(LocalDate.of(2027, 1, 10));
        assertThat(next.periodEnd()).isEqualTo(LocalDate.of(2027, 2, 9));
        assertThat(next.dueDate()).isEqualTo(LocalDate.of(2027, 1, 10));
        assertThat(next.grossAmount()).isEqualByComparingTo("100.00");
    }
}
