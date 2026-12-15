package com.erpisp.billing.internal;

import com.erpisp.billing.InvoiceStatus;
import com.erpisp.billing.PaymentMethod;
import jakarta.validation.Valid;
import jakarta.validation.constraints.DecimalMin;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Pattern;
import org.springframework.http.HttpStatus;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.*;

import java.math.BigDecimal;
import java.time.LocalDate;
import java.time.YearMonth;
import java.util.List;
import java.util.Map;
import java.util.UUID;

@RestController
@RequestMapping("/api/billing")
public class BillingController {

    private final BillingService billingService;

    public BillingController(BillingService billingService) {
        this.billingService = billingService;
    }

    public record CreateInvoiceRequest(
            @NotNull UUID contractId,
            @NotNull LocalDate dueDate,
            @DecimalMin("0.00") BigDecimal customAmount,
            String gatewayCode
    ) {}

    public record GenerateMonthlyBatchRequest(
            @NotBlank @Pattern(regexp = "\\d{4}-\\d{2}", message = "Use o formato YYYY-MM") String referenceMonth,
            String gatewayCode
    ) {}

    public record ManualSettleRequest(
            PaymentMethod paymentMethod,
            @NotBlank(message = "Informe uma observação/comprovante para auditoria") String note
    ) {}

    public record CancelInvoiceRequest(
            @NotBlank(message = "Informe o motivo do cancelamento para auditoria") String reason
    ) {}

    public record UpdateGatewayConfigRequest(
            boolean enabled,
            boolean defaultGateway,
            String chargeModality,
            Integer validityAfterDueDays,
            BigDecimal finePercent,
            BigDecimal dailyInterestAmount,
            String clientId,
            String clientSecret,
            String baseUrlOverride
    ) {}

    public record EmitChargeRequest(String gatewayCode) {}

    @GetMapping("/dashboard")
    public BillingService.BillingDashboardSummary dashboard() {
        return billingService.getDashboardSummary();
    }

    @GetMapping("/gateways")
    @PreAuthorize("hasRole('ADMIN')")
    public List<BillingService.GatewayConfigView> listGateways() {
        return billingService.listGatewayConfigs();
    }

    @PutMapping("/gateways/{code}")
    @PreAuthorize("hasRole('ADMIN')")
    public BillingService.GatewayConfigView updateGateway(
            @PathVariable String code,
            @Valid @RequestBody UpdateGatewayConfigRequest request
    ) {
        return billingService.updateGatewayConfig(
                code,
                request.enabled(),
                request.defaultGateway(),
                request.chargeModality(),
                request.validityAfterDueDays(),
                request.finePercent(),
                request.dailyInterestAmount(),
                request.clientId(),
                request.clientSecret(),
                request.baseUrlOverride()
        );
    }

    @PostMapping("/gateways/{code}/test-connection")
    @PreAuthorize("hasRole('ADMIN')")
    public BillingService.GatewayConnectionTestResult testGatewayConnection(@PathVariable String code) {
        return billingService.testGatewayConnection(code);
    }

    @GetMapping("/invoices")
    public List<BillingService.InvoiceView> listInvoices(
            @RequestParam(required = false) UUID contractId,
            @RequestParam(required = false) InvoiceStatus status,
            @RequestParam(required = false) String q
    ) {
        return billingService.listInvoices(contractId, status, q);
    }

    @GetMapping("/discounts")
    public List<BillingService.ContractDiscountView> listDiscounts(
            @RequestParam(required = false) UUID contractId
    ) {
        return billingService.listDiscounts(contractId);
    }

    @PostMapping("/invoices")
    @ResponseStatus(HttpStatus.CREATED)
    @PreAuthorize("hasAnyRole('ADMIN', 'FINANCEIRO') or hasAuthority('DEPT_FINANCEIRO')")
    public BillingService.InvoiceView createSingle(@Valid @RequestBody CreateInvoiceRequest request) {
        return billingService.createSingleInvoice(
                request.contractId(),
                request.dueDate(),
                request.customAmount(),
                request.gatewayCode()
        );
    }

    @PostMapping("/generate-monthly")
    @PreAuthorize("hasAnyRole('ADMIN', 'FINANCEIRO') or hasAuthority('DEPT_FINANCEIRO')")
    public BillingService.BatchBillingSummary generateMonthly(@Valid @RequestBody GenerateMonthlyBatchRequest request) {
        return billingService.generateMonthlyBatch(
                YearMonth.parse(request.referenceMonth()),
                request.gatewayCode()
        );
    }

    @PostMapping("/invoices/{id}/emit-charge")
    @PreAuthorize("hasAnyRole('ADMIN', 'FINANCEIRO') or hasAuthority('DEPT_FINANCEIRO')")
    public BillingService.InvoiceView emitCharge(@PathVariable UUID id,
                                                 @RequestBody(required = false) EmitChargeRequest request) {
        return billingService.emitInvoiceCharge(id, request != null ? request.gatewayCode() : null);
    }

    @PostMapping("/invoices/{id}/settle-manual")
    @PreAuthorize("hasAnyRole('ADMIN', 'FINANCEIRO') or hasAuthority('DEPT_FINANCEIRO')")
    public BillingService.InvoiceView settleManual(@PathVariable UUID id,
                                                   @Valid @RequestBody ManualSettleRequest request) {
        return billingService.settleManual(id, request.paymentMethod(), request.note());
    }

    @PostMapping("/invoices/{id}/cancel")
    @PreAuthorize("hasAnyRole('ADMIN', 'FINANCEIRO') or hasAuthority('DEPT_FINANCEIRO')")
    public BillingService.InvoiceView cancelInvoice(@PathVariable UUID id,
                                                    @Valid @RequestBody CancelInvoiceRequest request) {
        return billingService.cancelInvoice(id, request.reason());
    }

    @PostMapping("/run-overdue-check")
    @PreAuthorize("hasAnyRole('ADMIN', 'FINANCEIRO') or hasAuthority('DEPT_FINANCEIRO')")
    public BillingService.OverdueSweepSummary runOverdueCheck(
            @RequestParam(required = false) LocalDate referenceDate
    ) {
        return billingService.runOverdueSweep(referenceDate);
    }

    @PostMapping("/run-lifecycle")
    @PreAuthorize("hasAnyRole('ADMIN', 'FINANCEIRO') or hasAuthority('DEPT_FINANCEIRO')")
    public BillingService.LifecycleCycleSummary runLifecycle() {
        return billingService.runContinuousLifecycleCycle();
    }

    @PostMapping("/webhooks/{gateway}")
    public Map<String, Object> receiveWebhook(
            @PathVariable String gateway,
            @RequestHeader(value = "X-Webhook-Signature", required = false) String xSignature,
            @RequestBody String rawPayload
    ) {
        billingService.handleGatewayWebhook(gateway, xSignature, rawPayload);
        return Map.of("received", true);
    }
}
