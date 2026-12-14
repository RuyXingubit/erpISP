package com.erpisp.billing.internal;

import com.erpisp.billing.InvoiceStatus;
import com.erpisp.billing.PaymentGatewayPort;
import com.erpisp.billing.PaymentMethod;
import com.erpisp.contracts.ContractManagementApi;
import com.erpisp.contracts.ContractStatus;
import com.erpisp.shared.AuditService;
import com.erpisp.shared.BusinessException;
import com.erpisp.shared.ResourceNotFoundException;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.math.BigDecimal;
import java.time.Instant;
import java.time.LocalDate;
import java.time.YearMonth;
import java.util.*;
import java.util.function.Function;
import java.util.stream.Collectors;

@Service
public class BillingService {

    private final InvoiceRepository invoiceRepository;
    private final WebhookEventRecordRepository webhookRepository;
    private final ContractManagementApi contractManagementApi;
    private final AuditService auditService;
    private final Map<String, PaymentGatewayPort> gatewaysByCode;

    public BillingService(InvoiceRepository invoiceRepository,
                          WebhookEventRecordRepository webhookRepository,
                          ContractManagementApi contractManagementApi,
                          AuditService auditService,
                          List<PaymentGatewayPort> gatewayAdapters) {
        this.invoiceRepository = invoiceRepository;
        this.webhookRepository = webhookRepository;
        this.contractManagementApi = contractManagementApi;
        this.auditService = auditService;
        this.gatewaysByCode = gatewayAdapters.stream()
                .collect(Collectors.toMap(
                        g -> g.gatewayCode().toUpperCase(),
                        Function.identity()
                ));
    }

    public record InvoiceView(
            UUID id,
            UUID contractId,
            UUID customerId,
            String customerName,
            String planName,
            LocalDate dueDate,
            BigDecimal amount,
            InvoiceStatus status,
            Instant paidAt,
            PaymentMethod paymentMethod,
            String externalGateway,
            String externalChargeId,
            String pixPayload,
            String paymentUrl,
            String manualSettlementNote,
            Instant createdAt
    ) {}

    public record BatchBillingSummary(String referenceMonth, int generatedCount, int skippedCount) {}

    public record OverdueSweepSummary(LocalDate referenceDate, int newlyMarkedOverdue, int contractsBlocked) {}

    public record BillingDashboardSummary(
            long pendingCount,
            BigDecimal pendingAmount,
            long overdueCount,
            BigDecimal overdueAmount,
            long paidCount,
            BigDecimal paidAmount,
            List<String> availableGateways
    ) {}

    @Transactional(readOnly = true)
    public BillingDashboardSummary getDashboardSummary() {
        List<Invoice> all = invoiceRepository.findAll();
        long pendingCount = 0, overdueCount = 0, paidCount = 0;
        BigDecimal pendingAmt = BigDecimal.ZERO;
        BigDecimal overdueAmt = BigDecimal.ZERO;
        BigDecimal paidAmt = BigDecimal.ZERO;

        for (Invoice inv : all) {
            switch (inv.getStatus()) {
                case PENDING -> {
                    pendingCount++;
                    pendingAmt = pendingAmt.add(inv.getAmount());
                }
                case OVERDUE -> {
                    overdueCount++;
                    overdueAmt = overdueAmt.add(inv.getAmount());
                }
                case PAID -> {
                    paidCount++;
                    paidAmt = paidAmt.add(inv.getAmount());
                }
                case CANCELED -> {}
            }
        }
        List<String> gateways = gatewaysByCode.keySet().stream().sorted().toList();
        return new BillingDashboardSummary(
                pendingCount, pendingAmt,
                overdueCount, overdueAmt,
                paidCount, paidAmt,
                gateways
        );
    }

    @Transactional(readOnly = true)
    public List<InvoiceView> listInvoices(UUID contractId, InvoiceStatus status) {
        List<Invoice> invoices;
        if (contractId != null) {
            invoices = invoiceRepository.findByContractIdOrderByDueDateDesc(contractId);
        } else if (status != null) {
            invoices = invoiceRepository.findByStatusOrderByDueDateAsc(status);
        } else {
            invoices = invoiceRepository.findAllByOrderByDueDateDesc();
        }
        return invoices.stream().map(this::enrichView).toList();
    }

    @Transactional
    public InvoiceView createSingleInvoice(UUID contractId, LocalDate dueDate,
                                           BigDecimal customAmount, String gatewayCode) {
        ContractManagementApi.ContractBillingView contract = contractManagementApi.requireContractForBilling(contractId);
        if (contract.status() == ContractStatus.CANCELED || contract.status() == ContractStatus.DRAFT) {
            throw new BusinessException("Só é possível emitir faturas para contratos ativos ou bloqueados.");
        }
        BigDecimal finalAmount = customAmount != null ? customAmount : contract.monthlyPrice();
        Invoice invoice = createInvoiceForContract(contract, dueDate, finalAmount, gatewayCode);

        auditService.record(
                "INVOICE_CREATE",
                "INVOICE",
                invoice.getId().toString(),
                Map.of("contractId", contractId.toString(), "dueDate", dueDate.toString(), "amount", finalAmount)
        );
        return enrichView(invoice);
    }

    @Transactional
    public BatchBillingSummary generateMonthlyBatch(YearMonth referenceMonth, String gatewayCode) {
        List<ContractManagementApi.ContractBillingView> contracts = contractManagementApi.listBillableContracts();
        LocalDate monthStart = referenceMonth.atDay(1);
        LocalDate monthEnd = referenceMonth.atEndOfMonth();

        int generated = 0;
        int skipped = 0;

        for (ContractManagementApi.ContractBillingView c : contracts) {
            if (invoiceRepository.existsActiveInvoiceInPeriod(c.contractId(), monthStart, monthEnd)) {
                skipped++;
                continue;
            }
            int day = Math.min(c.billingDay(), referenceMonth.lengthOfMonth());
            LocalDate dueDate = referenceMonth.atDay(day);
            createInvoiceForContract(c, dueDate, c.monthlyPrice(), gatewayCode);
            generated++;
        }

        auditService.record(
                "INVOICE_MONTHLY_BATCH",
                "BILLING_BATCH",
                referenceMonth.toString(),
                Map.of("generated", generated, "skipped", skipped)
        );
        return new BatchBillingSummary(referenceMonth.toString(), generated, skipped);
    }

    @Transactional
    public InvoiceView settleManual(UUID invoiceId, PaymentMethod method, String note) {
        Invoice invoice = invoiceRepository.findByIdForUpdate(invoiceId)
                .orElseThrow(() -> new ResourceNotFoundException("Fatura não encontrada."));

        if (invoice.getStatus() == InvoiceStatus.PAID) {
            throw new BusinessException("Esta fatura já consta como paga.");
        }
        if (invoice.getStatus() == InvoiceStatus.CANCELED) {
            throw new BusinessException("Não é possível baixar uma fatura cancelada.");
        }

        PaymentMethod effectiveMethod = method != null ? method : PaymentMethod.MANUAL;
        invoice.markPaid(effectiveMethod, note);
        invoiceRepository.save(invoice);

        auditService.record(
                "INVOICE_MANUAL_PAY",
                "INVOICE",
                invoice.getId().toString(),
                Map.of(
                        "contractId", invoice.getContractId().toString(),
                        "amount", invoice.getAmount(),
                        "paymentMethod", effectiveMethod.name(),
                        "note", note
                )
        );

        evaluateAutoUnblock(invoice.getContractId(), invoice.getId());
        return enrichView(invoice);
    }

    @Transactional
    public InvoiceView cancelInvoice(UUID invoiceId, String reason) {
        Invoice invoice = invoiceRepository.findByIdForUpdate(invoiceId)
                .orElseThrow(() -> new ResourceNotFoundException("Fatura não encontrada."));

        if (invoice.getStatus() == InvoiceStatus.PAID) {
            throw new BusinessException("Fatura já paga não pode ser cancelada.");
        }
        if (invoice.getStatus() == InvoiceStatus.CANCELED) {
            return enrichView(invoice);
        }

        if (invoice.getExternalGateway() != null && invoice.getExternalChargeId() != null) {
            PaymentGatewayPort gateway = gatewaysByCode.get(invoice.getExternalGateway().toUpperCase());
            if (gateway != null) {
                gateway.cancelCharge(invoice.getExternalChargeId());
            }
        }

        invoice.cancel(reason);
        invoiceRepository.save(invoice);

        auditService.record(
                "INVOICE_CANCEL",
                "INVOICE",
                invoice.getId().toString(),
                Map.of("contractId", invoice.getContractId().toString(), "reason", reason)
        );

        evaluateAutoUnblock(invoice.getContractId(), invoice.getId());
        return enrichView(invoice);
    }

    @Scheduled(cron = "0 15 3 * * *")
    @Transactional
    public void scheduledOverdueSweep() {
        runOverdueSweep(LocalDate.now());
    }

    @Transactional
    public OverdueSweepSummary runOverdueSweep(LocalDate referenceDate) {
        LocalDate effectiveDate = referenceDate != null ? referenceDate : LocalDate.now();

        List<Invoice> newlyOverdue = invoiceRepository.findByStatusAndDueDateBefore(InvoiceStatus.PENDING, effectiveDate);
        for (Invoice inv : newlyOverdue) {
            inv.markOverdue();
            invoiceRepository.save(inv);
        }

        List<Invoice> allOverdue = invoiceRepository.findByStatusIn(List.of(InvoiceStatus.OVERDUE));
        Set<UUID> blockedContractIds = new HashSet<>();

        for (Invoice inv : allOverdue) {
            ContractManagementApi.ContractBillingView contract =
                    contractManagementApi.requireContractForBilling(inv.getContractId());
            if (contract.status() != ContractStatus.ACTIVE) {
                continue;
            }
            LocalDate blockThresholdDate = inv.getDueDate().plusDays(contract.daysToBlockAfterDue());
            if (!effectiveDate.isBefore(blockThresholdDate)) {
                contractManagementApi.blockForOverdue(contract.contractId(), inv.getId());
                blockedContractIds.add(contract.contractId());
            }
        }

        return new OverdueSweepSummary(effectiveDate, newlyOverdue.size(), blockedContractIds.size());
    }

    @Transactional
    public void handleGatewayWebhook(String gatewayCode, String signatureHeader, String rawPayload) {
        String normalizedCode = gatewayCode.trim().toUpperCase();
        PaymentGatewayPort gateway = gatewaysByCode.get(normalizedCode);
        if (gateway == null) {
            throw new ResourceNotFoundException("Gateway de pagamento não configurado: " + normalizedCode);
        }

        PaymentGatewayPort.VerifiedWebhookEvent verified = gateway.verifyAndParseWebhook(signatureHeader, rawPayload);
        if (webhookRepository.existsByGatewayIgnoreCaseAndEventId(normalizedCode, verified.eventId())) {
            return; // Idempotente: evento já processado anteriormente
        }

        webhookRepository.save(new WebhookEventRecord(
                UUID.randomUUID(),
                normalizedCode,
                verified.eventId(),
                rawPayload
        ));

        if (!verified.paymentConfirmed()) {
            return;
        }

        invoiceRepository.findByGatewayChargeForUpdate(normalizedCode, verified.externalChargeId())
                .ifPresent(invoice -> {
                    if (invoice.getStatus() != InvoiceStatus.PAID && invoice.getStatus() != InvoiceStatus.CANCELED) {
                        PaymentMethod method = verified.paymentMethod() != null
                                ? verified.paymentMethod()
                                : PaymentMethod.PIX;
                        invoice.markPaid(method, "Baixa automática via Webhook " + normalizedCode);
                        invoiceRepository.save(invoice);

                        auditService.record(
                                "INVOICE_WEBHOOK_PAY",
                                "INVOICE",
                                invoice.getId().toString(),
                                Map.of("gateway", normalizedCode, "eventId", verified.eventId())
                        );
                        evaluateAutoUnblock(invoice.getContractId(), invoice.getId());
                    }
                });
    }

    private void evaluateAutoUnblock(UUID contractId, UUID settledInvoiceId) {
        ContractManagementApi.ContractBillingView contract =
                contractManagementApi.requireContractForBilling(contractId);
        if (contract.status() != ContractStatus.BLOCKED) {
            return;
        }
        LocalDate today = LocalDate.now();
        List<Invoice> remainingOpen = invoiceRepository.findByContractIdAndStatusIn(
                contractId,
                List.of(InvoiceStatus.PENDING, InvoiceStatus.OVERDUE)
        );
        boolean stillPastBlockThreshold = remainingOpen.stream().anyMatch(inv -> {
            LocalDate blockDate = inv.getDueDate().plusDays(contract.daysToBlockAfterDue());
            return !today.isBefore(blockDate);
        });
        if (!stillPastBlockThreshold) {
            contractManagementApi.unblockAfterPayment(contractId, settledInvoiceId);
        }
    }

    private Invoice createInvoiceForContract(ContractManagementApi.ContractBillingView contract,
                                             LocalDate dueDate,
                                             BigDecimal amount,
                                             String requestedGateway) {
        String code = (requestedGateway == null || requestedGateway.isBlank())
                ? "MANUAL"
                : requestedGateway.trim().toUpperCase();
        PaymentGatewayPort gateway = gatewaysByCode.get(code);
        if (gateway == null) {
            throw new BusinessException("Gateway não disponível: " + code);
        }

        Invoice invoice = new Invoice(UUID.randomUUID(), contract.contractId(), dueDate, amount);
        if (!"MANUAL".equals(code)) {
            PaymentGatewayPort.ChargeResponse charge = gateway.createCharge(new PaymentGatewayPort.ChargeRequest(
                    invoice.getId(),
                    contract.customerId(),
                    contract.customerName(),
                    amount,
                    dueDate
            ));
            invoice.attachGatewayCharge(code, charge.externalChargeId(), charge.pixPayload(), charge.paymentUrl());
        }
        return invoiceRepository.save(invoice);
    }

    private InvoiceView enrichView(Invoice i) {
        ContractManagementApi.ContractBillingView contract =
                contractManagementApi.requireContractForBilling(i.getContractId());
        return new InvoiceView(
                i.getId(),
                i.getContractId(),
                contract.customerId(),
                contract.customerName(),
                contract.planName(),
                i.getDueDate(),
                i.getAmount(),
                i.getStatus(),
                i.getPaidAt(),
                i.getPaymentMethod(),
                i.getExternalGateway(),
                i.getExternalChargeId(),
                i.getPixPayload(),
                i.getPaymentUrl(),
                i.getManualSettlementNote(),
                i.getCreatedAt()
        );
    }
}
