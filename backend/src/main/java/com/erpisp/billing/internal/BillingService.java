package com.erpisp.billing.internal;

import com.erpisp.billing.*;
import com.erpisp.contracts.ContractActivatedEvent;
import com.erpisp.contracts.ContractManagementApi;
import com.erpisp.contracts.ContractPaymentUnblockEvent;
import com.erpisp.contracts.ContractRetentionCancellationConfirmedEvent;
import com.erpisp.contracts.ContractStatus;
import com.erpisp.shared.AuditService;
import com.erpisp.shared.BusinessException;
import com.erpisp.shared.ProviderClock;
import com.erpisp.shared.ResourceNotFoundException;
import com.erpisp.shared.SecretCryptoService;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.context.ApplicationEventPublisher;
import org.springframework.data.domain.PageRequest;
import org.springframework.modulith.events.ApplicationModuleListener;
import org.springframework.modulith.events.CompletedEventPublications;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.math.BigDecimal;
import java.math.RoundingMode;
import java.time.Duration;
import java.time.Instant;
import java.time.LocalDate;
import java.time.YearMonth;
import java.util.*;
import java.util.function.Function;
import java.util.stream.Collectors;

@Service
public class BillingService {

    private static final Logger log = LoggerFactory.getLogger(BillingService.class);

    private final InvoiceRepository invoiceRepository;
    private final ContractDiscountRepository discountRepository;
    private final WebhookEventRecordRepository webhookRepository;
    private final PaymentGatewayConfigRepository gatewayConfigRepository;
    private final ContractManagementApi contractManagementApi;
    private final ProviderClock providerClock;
    private final SecretCryptoService secretCryptoService;
    private final AuditService auditService;
    private final ApplicationEventPublisher eventPublisher;
    private final CompletedEventPublications completedEventPublications;
    private final Map<String, PaymentGatewayPort> gatewaysByCode;
    private final BillingCycleCalculator cycleCalculator = new BillingCycleCalculator();
    private final int batchSize;

    public BillingService(InvoiceRepository invoiceRepository,
                          ContractDiscountRepository discountRepository,
                          WebhookEventRecordRepository webhookRepository,
                          PaymentGatewayConfigRepository gatewayConfigRepository,
                          ContractManagementApi contractManagementApi,
                          ProviderClock providerClock,
                          SecretCryptoService secretCryptoService,
                          AuditService auditService,
                          ApplicationEventPublisher eventPublisher,
                          CompletedEventPublications completedEventPublications,
                          List<PaymentGatewayPort> gatewayAdapters,
                          @Value("${erp.lifecycle.batch-size:200}") int batchSize) {
        this.invoiceRepository = invoiceRepository;
        this.discountRepository = discountRepository;
        this.webhookRepository = webhookRepository;
        this.gatewayConfigRepository = gatewayConfigRepository;
        this.contractManagementApi = contractManagementApi;
        this.providerClock = providerClock;
        this.secretCryptoService = secretCryptoService;
        this.auditService = auditService;
        this.eventPublisher = eventPublisher;
        this.completedEventPublications = completedEventPublications;
        this.batchSize = Math.max(10, batchSize);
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
            LocalDate periodStart,
            LocalDate periodEnd,
            LocalDate dueDate,
            BigDecimal grossAmount,
            BigDecimal discountAmount,
            String discountSummary,
            BigDecimal amount,
            InvoiceStatus status,
            Instant paidAt,
            PaymentMethod paymentMethod,
            String externalGateway,
            String externalChargeId,
            String pixPayload,
            String paymentUrl,
            String pixQrCodeImage,
            String manualSettlementNote,
            Instant createdAt
    ) {}

    public record ContractDiscountView(
            UUID id,
            UUID contractId,
            UUID customerId,
            String customerName,
            String planName,
            UUID sourceTicketRequestId,
            DiscountType discountType,
            BigDecimal discountValue,
            String reason,
            DiscountStatus status,
            UUID appliedInvoiceId,
            String grantedByEmail,
            Instant createdAt,
            Instant appliedAt
    ) {}

    public record BatchBillingSummary(String referenceMonth, int generatedCount, int skippedCount) {}

    public record OverdueSweepSummary(LocalDate referenceDate, int newlyMarkedOverdue, int contractsBlocked) {}

    public record LifecycleCycleSummary(
            LocalDate referenceDate,
            int overdueEventsPublished,
            int cutoffEventsPublished,
            int nextInvoiceEventsPublished
    ) {}

    public record BillingDashboardSummary(
            long pendingCount,
            BigDecimal pendingAmount,
            long overdueCount,
            BigDecimal overdueAmount,
            long paidCount,
            BigDecimal paidAmount,
            List<String> availableGateways
    ) {}

    public record GatewayConfigView(
            String gatewayCode,
            boolean enabled,
            boolean defaultGateway,
            String chargeModality,
            int validityAfterDueDays,
            BigDecimal finePercent,
            BigDecimal dailyInterestAmount,
            boolean hasClientId,
            boolean hasClientSecret,
            String maskedClientId,
            String baseUrlOverride,
            Instant updatedAt
    ) {}

    public record GatewayConnectionTestResult(boolean ok, String message) {}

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
    public List<GatewayConfigView> listGatewayConfigs() {
        Map<String, PaymentGatewayConfig> byCode = new LinkedHashMap<>();
        for (PaymentGatewayConfig cfg : gatewayConfigRepository.findAllByOrderByGatewayCodeAsc()) {
            byCode.put(cfg.getGatewayCode().toUpperCase(Locale.ROOT), cfg);
        }
        List<GatewayConfigView> result = new ArrayList<>();
        PaymentGatewayConfig xingubit = byCode.remove("XINGUBIT");
        result.add(xingubit != null
                ? toGatewayConfigView(xingubit)
                : new GatewayConfigView(
                        "XINGUBIT",
                        false,
                        false,
                        "COBV",
                        30,
                        new BigDecimal("0.00"),
                        new BigDecimal("0.00"),
                        false,
                        false,
                        null,
                        null,
                        null
                ));
        for (PaymentGatewayConfig other : byCode.values()) {
            result.add(toGatewayConfigView(other));
        }
        result.sort(Comparator.comparing(GatewayConfigView::gatewayCode));
        return result;
    }

    @Transactional
    public GatewayConfigView updateGatewayConfig(String gatewayCode,
                                                 boolean enabled,
                                                 boolean defaultGateway,
                                                 String chargeModality,
                                                 Integer validityAfterDueDays,
                                                 BigDecimal finePercent,
                                                 BigDecimal dailyInterestAmount,
                                                 String clientId,
                                                 String clientSecret,
                                                 String baseUrlOverride) {
        String normalizedCode = gatewayCode == null ? "" : gatewayCode.trim().toUpperCase(Locale.ROOT);
        if (normalizedCode.isBlank() || "MANUAL".equals(normalizedCode) || !gatewaysByCode.containsKey(normalizedCode)) {
            throw new BusinessException("Gateway de pagamento não suportado: " + normalizedCode);
        }
        String normalizedModality = (chargeModality == null || chargeModality.isBlank())
                ? "COBV"
                : chargeModality.trim().toUpperCase(Locale.ROOT);
        if (!"COB".equals(normalizedModality) && !"COBV".equals(normalizedModality)) {
            throw new BusinessException("Modalidade PIX inválida: use COB ou COBV.");
        }

        PaymentGatewayConfig config = gatewayConfigRepository.findByGatewayCodeIgnoreCase(normalizedCode)
                .orElseGet(() -> new PaymentGatewayConfig(normalizedCode));

        int effectiveValidityDays = validityAfterDueDays != null
                ? validityAfterDueDays
                : config.getValidityAfterDueDays();
        if (effectiveValidityDays < 1 || effectiveValidityDays > 365) {
            throw new BusinessException("Validade após vencimento deve estar entre 1 e 365 dias.");
        }

        BigDecimal effectiveFinePercent = finePercent != null
                ? finePercent.setScale(2, RoundingMode.HALF_UP)
                : config.getFinePercent();
        if (effectiveFinePercent.compareTo(BigDecimal.ZERO) < 0
                || effectiveFinePercent.compareTo(new BigDecimal("20.00")) > 0) {
            throw new BusinessException("Multa percentual deve estar entre 0% e 20%.");
        }

        BigDecimal effectiveDailyInterest = dailyInterestAmount != null
                ? dailyInterestAmount.setScale(2, RoundingMode.HALF_UP)
                : config.getDailyInterestAmount();
        if (effectiveDailyInterest.compareTo(BigDecimal.ZERO) < 0) {
            throw new BusinessException("Juros ao dia não pode ser negativo.");
        }

        String clientIdEncrypted = (clientId != null && !clientId.isBlank())
                ? secretCryptoService.encrypt(clientId.trim())
                : config.getClientIdEncrypted();
        String clientSecretEncrypted = (clientSecret != null && !clientSecret.isBlank())
                ? secretCryptoService.encrypt(clientSecret.trim())
                : config.getClientSecretEncrypted();

        boolean hasClientId = clientIdEncrypted != null && !clientIdEncrypted.isBlank();
        boolean hasClientSecret = clientSecretEncrypted != null && !clientSecretEncrypted.isBlank();
        if (enabled && (!hasClientId || !hasClientSecret)) {
            throw new BusinessException("Informe o Client ID e o Client Secret do gateway Xingubit Pay.");
        }

        if (defaultGateway) {
            for (PaymentGatewayConfig other : gatewayConfigRepository.findAll()) {
                if (!other.getGatewayCode().equalsIgnoreCase(normalizedCode) && other.isDefaultGateway()) {
                    other.setDefaultGateway(false);
                    gatewayConfigRepository.save(other);
                }
            }
        }

        String sanitizedBaseUrl = (baseUrlOverride != null && !baseUrlOverride.isBlank())
                ? baseUrlOverride.trim()
                : null;

        config.update(
                enabled,
                defaultGateway,
                normalizedModality,
                effectiveValidityDays,
                effectiveFinePercent,
                effectiveDailyInterest,
                sanitizedBaseUrl,
                clientIdEncrypted,
                clientSecretEncrypted
        );
        gatewayConfigRepository.save(config);

        if (gatewaysByCode.get(normalizedCode) instanceof XingubitPayGatewayAdapter xingubitAdapter) {
            xingubitAdapter.invalidateTokenCache();
        }

        auditService.record(
                "PAYMENT_GATEWAY_CONFIG_UPDATED",
                "PAYMENT_GATEWAY_CONFIG",
                normalizedCode,
                Map.of(
                        "enabled", config.isEnabled(),
                        "defaultGateway", config.isDefaultGateway(),
                        "chargeModality", config.getChargeModality(),
                        "validityAfterDueDays", config.getValidityAfterDueDays(),
                        "finePercent", config.getFinePercent(),
                        "dailyInterestAmount", config.getDailyInterestAmount()
                )
        );

        return toGatewayConfigView(config);
    }

    public GatewayConnectionTestResult testGatewayConnection(String gatewayCode) {
        String normalizedCode = gatewayCode == null ? "" : gatewayCode.trim().toUpperCase(Locale.ROOT);
        PaymentGatewayPort gateway = gatewaysByCode.get(normalizedCode);
        if (gateway instanceof XingubitPayGatewayAdapter xingubitAdapter) {
            return xingubitAdapter.testConnection();
        }
        throw new BusinessException("Teste de conexão não suportado para o gateway: " + normalizedCode);
    }

    @Transactional(readOnly = true)
    public List<InvoiceView> listInvoices(UUID contractId, InvoiceStatus status) {
        return listInvoices(contractId, status, null);
    }

    @Transactional(readOnly = true)
    public List<InvoiceView> listInvoices(UUID contractId, InvoiceStatus status, String q) {
        List<Invoice> invoices;
        if (contractId != null) {
            invoices = invoiceRepository.findByContractIdOrderByDueDateDesc(contractId);
        } else if (status != null) {
            invoices = invoiceRepository.findByStatusOrderByDueDateAsc(status);
        } else {
            invoices = invoiceRepository.findAllByOrderByDueDateDesc();
        }
        List<InvoiceView> views = invoices.stream().map(this::enrichView).toList();
        if (q == null || q.isBlank()) {
            return views;
        }
        String needle = q.trim().toLowerCase(Locale.ROOT);
        return views.stream()
                .filter(v -> (v.customerName() != null && v.customerName().toLowerCase(Locale.ROOT).contains(needle))
                        || (v.planName() != null && v.planName().toLowerCase(Locale.ROOT).contains(needle))
                        || (v.externalChargeId() != null && v.externalChargeId().toLowerCase(Locale.ROOT).contains(needle)))
                .toList();
    }

    @Transactional(readOnly = true)
    public List<ContractDiscountView> listDiscounts(UUID contractId) {
        List<ContractDiscount> list = contractId != null
                ? discountRepository.findByContractIdOrderByCreatedAtDesc(contractId)
                : discountRepository.findAllByOrderByCreatedAtDesc();
        return list.stream().map(this::enrichDiscountView).toList();
    }

    @Transactional
    public InvoiceView createSingleInvoice(UUID contractId, LocalDate dueDate,
                                           BigDecimal customAmount, String gatewayCode) {
        ContractManagementApi.ContractBillingView contract = contractManagementApi.requireContractForBilling(contractId);
        if (contract.status() == ContractStatus.CANCELED || contract.status() == ContractStatus.PENDING_ACTIVATION) {
            throw new BusinessException("Só é possível emitir faturas para contratos ativos ou bloqueados.");
        }
        BigDecimal finalAmount = (customAmount != null ? customAmount : contract.monthlyPrice())
                .setScale(2, RoundingMode.HALF_UP);
        Invoice invoice = createManualOrAvulsaInvoice(contract, dueDate, finalAmount, gatewayCode);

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
            createManualOrAvulsaInvoice(c, dueDate, c.monthlyPrice(), gatewayCode);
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

        eventPublisher.publishEvent(new InvoicePaidEvent(invoice.getId(), invoice.getContractId()));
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

        cancelAtGatewayIfPresent(invoice);
        invoice.cancel(reason);
        invoiceRepository.save(invoice);

        auditService.record(
                "INVOICE_CANCEL",
                "INVOICE",
                invoice.getId().toString(),
                Map.of("contractId", invoice.getContractId().toString(), "reason", reason)
        );

        eventPublisher.publishEvent(new InvoiceCanceledEvent(invoice.getId(), invoice.getContractId()));
        evaluateAutoUnblock(invoice.getContractId(), invoice.getId());
        return enrichView(invoice);
    }

    @Transactional
    public InvoiceView emitInvoiceCharge(UUID invoiceId, String gatewayCode) {
        Invoice invoice = invoiceRepository.findByIdForUpdate(invoiceId)
                .orElseThrow(() -> new ResourceNotFoundException("Fatura não encontrada."));

        if (invoice.getStatus() == InvoiceStatus.PAID || invoice.getStatus() == InvoiceStatus.CANCELED) {
            throw new BusinessException("Somente faturas em aberto podem emitir cobrança externa.");
        }
        if (invoice.getAmount().compareTo(BigDecimal.ZERO) <= 0) {
            throw new BusinessException("Não é possível emitir cobrança externa para fatura zerada.");
        }

        String code;
        if (gatewayCode == null || gatewayCode.isBlank()) {
            code = resolveDefaultGatewayCode();
            if ("MANUAL".equals(code)) {
                boolean xingubitEnabled = gatewayConfigRepository.findByGatewayCodeIgnoreCase("XINGUBIT")
                        .map(PaymentGatewayConfig::isEnabled)
                        .orElse(false);
                if (xingubitEnabled) {
                    code = "XINGUBIT";
                }
            }
        } else {
            code = gatewayCode.trim().toUpperCase(Locale.ROOT);
        }
        if ("MANUAL".equals(code)) {
            throw new BusinessException("Ative e configure o gateway Xingubit Pay em Configurações -> Cobrança.");
        }
        PaymentGatewayPort gateway = gatewaysByCode.get(code);
        if (gateway == null) {
            throw new BusinessException("Gateway não disponível: " + code);
        }

        ContractManagementApi.ContractBillingView contract =
                contractManagementApi.requireContractForBilling(invoice.getContractId());

        PaymentGatewayPort.ChargeResponse charge = gateway.createCharge(new PaymentGatewayPort.ChargeRequest(
                invoice.getId(),
                contract.customerId(),
                contract.customerName(),
                invoice.getAmount(),
                invoice.getDueDate()
        ));
        invoice.attachGatewayCharge(
                code,
                charge.externalChargeId(),
                charge.pixPayload(),
                charge.paymentUrl(),
                charge.pixQrCodeImage()
        );
        invoiceRepository.save(invoice);

        auditService.record(
                "INVOICE_CHARGE_EMITTED",
                "INVOICE",
                invoice.getId().toString(),
                Map.of(
                        "contractId", invoice.getContractId().toString(),
                        "gateway", code,
                        "externalChargeId", charge.externalChargeId() != null ? charge.externalChargeId() : ""
                )
        );
        return enrichView(invoice);
    }

    @Scheduled(
            fixedDelayString = "${erp.lifecycle.interval-ms:1800000}",
            initialDelayString = "${erp.lifecycle.initial-delay-ms:20000}"
    )
    @Transactional
    public LifecycleCycleSummary runContinuousLifecycleCycle() {
        LocalDate today = providerClock.today();

        // 1. Faturas em aberto cujo vencimento já passou -> dispara evento de atraso
        List<Invoice> pendingOverdue = invoiceRepository.findByStatusAndDueDateBeforeOrderByDueDateAsc(
                InvoiceStatus.PENDING,
                today,
                PageRequest.of(0, batchSize)
        );
        Set<UUID> contractsJustMarkedOverdue = new HashSet<>();
        for (Invoice inv : pendingOverdue) {
            eventPublisher.publishEvent(new InvoiceOverdueDetectedEvent(
                    inv.getId(),
                    inv.getContractId(),
                    inv.getDueDate()
            ));
            contractsJustMarkedOverdue.add(inv.getContractId());
        }

        List<ContractManagementApi.ContractBillingView> activeContracts =
                contractManagementApi.listActiveContractsForBilling();
        if (activeContracts.isEmpty()) {
            return new LifecycleCycleSummary(today, pendingOverdue.size(), 0, 0);
        }

        Map<UUID, ContractManagementApi.ContractBillingView> activeById = activeContracts.stream()
                .collect(Collectors.toMap(ContractManagementApi.ContractBillingView::contractId, Function.identity()));
        List<UUID> activeIds = new ArrayList<>(activeById.keySet());

        // 2. Contratos ativos com fatura em atraso que atingiram a data de corte -> dispara evento de corte
        List<Invoice> activeOverdueInvoices = invoiceRepository.findByContractIdInAndStatusOrderByDueDateAsc(
                activeIds,
                InvoiceStatus.OVERDUE
        );
        Set<UUID> cutoffPublishedContracts = new HashSet<>();
        for (Invoice inv : activeOverdueInvoices) {
            if (cutoffPublishedContracts.size() >= batchSize) {
                break;
            }
            if (cutoffPublishedContracts.contains(inv.getContractId())) {
                continue;
            }
            ContractManagementApi.ContractBillingView contract = activeById.get(inv.getContractId());
            if (contract == null) {
                continue;
            }
            LocalDate blockThreshold = inv.getDueDate().plusDays(contract.daysToBlockAfterDue());
            if (!today.isBefore(blockThreshold)) {
                eventPublisher.publishEvent(new com.erpisp.contracts.ContractCutoffReachedEvent(
                        contract.contractId(),
                        inv.getId()
                ));
                cutoffPublishedContracts.add(contract.contractId());
            }
        }

        // 3. Contratos ativos sem faturas abertas (anterior paga ou recém-ativados) -> dispara geração da próxima
        Set<UUID> contractsWithOpenInvoices = new HashSet<>(
                invoiceRepository.findDistinctContractIdsWithStatusIn(
                        activeIds,
                        List.of(InvoiceStatus.PENDING, InvoiceStatus.OVERDUE)
                )
        );
        contractsWithOpenInvoices.addAll(contractsJustMarkedOverdue);

        int nextInvoiceEvents = 0;
        for (ContractManagementApi.ContractBillingView c : activeContracts) {
            if (nextInvoiceEvents >= batchSize) {
                break;
            }
            if (contractsWithOpenInvoices.contains(c.contractId())) {
                continue;
            }
            Optional<Invoice> lastCycle = invoiceRepository
                    .findTopByContractIdAndPeriodEndIsNotNullAndStatusNotOrderByPeriodEndDesc(
                            c.contractId(),
                            InvoiceStatus.CANCELED
                    );
            if (lastCycle.isPresent()) {
                Invoice prev = lastCycle.get();
                if (prev.getStatus() != InvoiceStatus.PAID) {
                    continue;
                }
                if (prev.getPeriodEnd().plusDays(1).isAfter(today.plusMonths(2))) {
                    continue;
                }
            }
            eventPublisher.publishEvent(new NextInvoiceRequestedEvent(c.contractId(), "LIFECYCLE_30M"));
            nextInvoiceEvents++;
        }

        return new LifecycleCycleSummary(
                today,
                pendingOverdue.size(),
                cutoffPublishedContracts.size(),
                nextInvoiceEvents
        );
    }

    @Scheduled(cron = "0 30 4 * * *")
    public void cleanupCompletedEventPublications() {
        completedEventPublications.deletePublicationsOlderThan(Duration.ofDays(30));
    }

    @Transactional
    public OverdueSweepSummary runOverdueSweep(LocalDate referenceDate) {
        LocalDate effectiveDate = referenceDate != null ? referenceDate : providerClock.today();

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

    @ApplicationModuleListener
    public void onContractActivated(ContractActivatedEvent event) {
        eventPublisher.publishEvent(new NextInvoiceRequestedEvent(event.contractId(), "CONTRACT_ACTIVATED"));
    }

    @ApplicationModuleListener
    public void onInvoiceOverdueDetected(InvoiceOverdueDetectedEvent event) {
        invoiceRepository.findByIdForUpdate(event.invoiceId()).ifPresent(invoice -> {
            if (invoice.getStatus() != InvoiceStatus.PENDING) {
                return;
            }
            invoice.markOverdue();
            invoiceRepository.save(invoice);
            auditService.record(
                    "INVOICE_AUTO_OVERDUE",
                    "INVOICE",
                    invoice.getId().toString(),
                    Map.of("contractId", invoice.getContractId().toString(), "dueDate", invoice.getDueDate().toString())
            );

            ContractManagementApi.ContractBillingView contract =
                    contractManagementApi.requireContractForBilling(invoice.getContractId());
            if (contract.status() == ContractStatus.ACTIVE) {
                LocalDate today = providerClock.today();
                LocalDate threshold = invoice.getDueDate().plusDays(contract.daysToBlockAfterDue());
                if (!today.isBefore(threshold)) {
                    eventPublisher.publishEvent(new com.erpisp.contracts.ContractCutoffReachedEvent(
                            contract.contractId(),
                            invoice.getId()
                    ));
                }
            }
        });
    }

    @ApplicationModuleListener
    public void onInvoicePaid(InvoicePaidEvent event) {
        evaluateAutoUnblock(event.contractId(), event.invoiceId());

        ContractManagementApi.ContractBillingView contract =
                contractManagementApi.requireContractForBilling(event.contractId());
        if (contract.status() != ContractStatus.ACTIVE && contract.status() != ContractStatus.BLOCKED) {
            return;
        }
        boolean hasOpen = invoiceRepository.existsByContractIdAndStatusIn(
                event.contractId(),
                List.of(InvoiceStatus.PENDING, InvoiceStatus.OVERDUE)
        );
        if (!hasOpen) {
            eventPublisher.publishEvent(new NextInvoiceRequestedEvent(event.contractId(), "INVOICE_PAID"));
        }
    }

    @ApplicationModuleListener
    public void onDiscountGrantCommand(DiscountGrantCommandEvent event) {
        if (event.sourceTicketRequestId() != null
                && discountRepository.findBySourceTicketRequestId(event.sourceTicketRequestId()).isPresent()) {
            return;
        }
        if (event.discountValue() == null || event.discountValue().compareTo(BigDecimal.ZERO) <= 0) {
            throw new BusinessException("Valor de desconto inválido.");
        }
        if (event.discountType() == DiscountType.PERCENTAGE
                && event.discountValue().compareTo(new BigDecimal("100.00")) > 0) {
            throw new BusinessException("Desconto percentual não pode ultrapassar 100%.");
        }

        ContractDiscount discount = new ContractDiscount(
                UUID.randomUUID(),
                event.contractId(),
                event.sourceTicketRequestId(),
                event.discountType(),
                event.discountValue().setScale(2, RoundingMode.HALF_UP),
                event.reason(),
                event.grantedByEmail()
        );
        discountRepository.save(discount);

        auditService.record(
                "CONTRACT_DISCOUNT_GRANTED",
                "CONTRACT_DISCOUNT",
                discount.getId().toString(),
                Map.of(
                        "contractId", discount.getContractId().toString(),
                        "type", discount.getDiscountType().name(),
                        "value", discount.getDiscountValue(),
                        "reason", discount.getReason()
                )
        );

        eventPublisher.publishEvent(new ContractDiscountGrantedEvent(
                discount.getId(),
                discount.getContractId(),
                discount.getDiscountType(),
                discount.getDiscountValue(),
                discount.getReason()
        ));
    }

    @ApplicationModuleListener
    public void onNextInvoiceRequested(NextInvoiceRequestedEvent event) {
        ContractManagementApi.ContractBillingView contract =
                contractManagementApi.requireContractForBilling(event.contractId());

        if (contract.status() != ContractStatus.ACTIVE || contract.activatedAt() == null) {
            return;
        }
        if (invoiceRepository.existsByContractIdAndStatusIn(
                contract.contractId(),
                List.of(InvoiceStatus.PENDING, InvoiceStatus.OVERDUE)
        )) {
            return;
        }

        Optional<Invoice> lastCycleOpt = invoiceRepository
                .findTopByContractIdAndPeriodEndIsNotNullAndStatusNotOrderByPeriodEndDesc(
                        contract.contractId(),
                        InvoiceStatus.CANCELED
                );

        BillingCycleCalculator.CycleResult cycle;
        if (lastCycleOpt.isEmpty()) {
            LocalDate activationDate = providerClock.toLocalDate(contract.activatedAt());
            cycle = cycleCalculator.computeFirstCycle(
                    activationDate,
                    contract.monthlyPrice(),
                    contract.billingDay(),
                    contract.billingTiming(),
                    contract.billingCycleMode()
            );
        } else {
            Invoice prev = lastCycleOpt.get();
            if (prev.getStatus() != InvoiceStatus.PAID) {
                return;
            }
            cycle = cycleCalculator.computeNextCycle(
                    prev.getPeriodEnd(),
                    contract.monthlyPrice(),
                    contract.billingDay(),
                    contract.billingTiming(),
                    contract.billingCycleMode()
            );
        }

        LocalDate today = providerClock.today();
        if (cycle.periodStart().isAfter(today.plusMonths(2))) {
            return;
        }
        if (invoiceRepository.existsActiveCycle(contract.contractId(), cycle.periodStart())) {
            return;
        }

        BigDecimal gross = cycle.grossAmount();
        List<ContractDiscount> pendingDiscounts = discountRepository
                .findByContractIdAndStatusOrderByCreatedAtAscForUpdate(
                        contract.contractId(),
                        DiscountStatus.PENDING_APPLICATION
                );

        BigDecimal remaining = gross;
        BigDecimal totalDiscount = BigDecimal.ZERO;
        List<ContractDiscount> appliedDiscounts = new ArrayList<>();
        List<ContractDiscount> residualCredits = new ArrayList<>();
        List<String> summaryParts = new ArrayList<>();

        for (ContractDiscount d : pendingDiscounts) {
            if (remaining.compareTo(BigDecimal.ZERO) <= 0) {
                continue;
            }
            if (d.getDiscountType() == DiscountType.PERCENTAGE) {
                BigDecimal rawOff = gross.multiply(d.getDiscountValue())
                        .divide(BigDecimal.valueOf(100), 2, RoundingMode.HALF_UP);
                BigDecimal appliedOff = rawOff.min(remaining);
                remaining = remaining.subtract(appliedOff);
                totalDiscount = totalDiscount.add(appliedOff);
                appliedDiscounts.add(d);
                summaryParts.add(d.getDiscountValue().stripTrailingZeros().toPlainString() + "%: " + d.getReason());
            } else {
                BigDecimal appliedOff = d.getDiscountValue().min(remaining);
                BigDecimal residual = d.getDiscountValue().subtract(appliedOff);
                remaining = remaining.subtract(appliedOff);
                totalDiscount = totalDiscount.add(appliedOff);
                appliedDiscounts.add(d);
                summaryParts.add("R$ " + appliedOff.toPlainString() + ": " + d.getReason());
                if (residual.compareTo(BigDecimal.ZERO) > 0) {
                    residualCredits.add(new ContractDiscount(
                            UUID.randomUUID(),
                            contract.contractId(),
                            null,
                            DiscountType.FIXED_AMOUNT,
                            residual,
                            "Saldo residual: " + d.getReason(),
                            d.getGrantedByEmail()
                    ));
                }
            }
        }

        BigDecimal netAmount = gross.subtract(totalDiscount).max(BigDecimal.ZERO).setScale(2, RoundingMode.HALF_UP);
        String summary = summaryParts.isEmpty() ? null : String.join(" | ", summaryParts);
        if (summary != null && summary.length() > 255) {
            summary = summary.substring(0, 252) + "...";
        }

        Invoice invoice = new Invoice(
                UUID.randomUUID(),
                contract.contractId(),
                cycle.periodStart(),
                cycle.periodEnd(),
                cycle.dueDate(),
                gross,
                netAmount,
                totalDiscount,
                summary,
                today
        );

        if (netAmount.compareTo(BigDecimal.ZERO) == 0) {
            invoice.markPaid(PaymentMethod.MANUAL, "Quitada integralmente por desconto/bonificação");
        } else {
            String defaultGateway = resolveDefaultGatewayCode();
            if (!"MANUAL".equals(defaultGateway)) {
                PaymentGatewayPort gateway = gatewaysByCode.get(defaultGateway);
                if (gateway != null) {
                    try {
                        PaymentGatewayPort.ChargeResponse charge = gateway.createCharge(
                                new PaymentGatewayPort.ChargeRequest(
                                        invoice.getId(),
                                        contract.customerId(),
                                        contract.customerName(),
                                        netAmount,
                                        cycle.dueDate()
                                )
                        );
                        invoice.attachGatewayCharge(
                                defaultGateway,
                                charge.externalChargeId(),
                                charge.pixPayload(),
                                charge.paymentUrl(),
                                charge.pixQrCodeImage()
                        );
                    } catch (Exception ex) {
                        log.warn("Falha ao emitir cobrança automática no gateway {} para fatura {}: {}",
                                defaultGateway, invoice.getId(), ex.getMessage());
                    }
                }
            }
        }
        invoiceRepository.save(invoice);

        for (ContractDiscount applied : appliedDiscounts) {
            applied.markApplied(invoice.getId());
            discountRepository.save(applied);
        }
        for (ContractDiscount residual : residualCredits) {
            discountRepository.save(residual);
        }

        auditService.record(
                "INVOICE_CYCLE_GENERATED",
                "INVOICE",
                invoice.getId().toString(),
                Map.of(
                        "contractId", contract.contractId().toString(),
                        "trigger", event.triggerSource(),
                        "periodStart", cycle.periodStart().toString(),
                        "periodEnd", cycle.periodEnd().toString(),
                        "dueDate", cycle.dueDate().toString(),
                        "grossAmount", gross,
                        "discountAmount", totalDiscount,
                        "netAmount", netAmount
                )
        );

        if (invoice.getStatus() == InvoiceStatus.PAID) {
            eventPublisher.publishEvent(new InvoicePaidEvent(invoice.getId(), contract.contractId()));
        }
    }

    @ApplicationModuleListener
    public void onInvoiceCanceled(InvoiceCanceledEvent event) {
        ContractManagementApi.ContractBillingView contract =
                contractManagementApi.requireContractForBilling(event.contractId());
        if (contract.status() == ContractStatus.CANCELED) {
            return;
        }
        List<ContractDiscount> appliedDiscounts = discountRepository
                .findByAppliedInvoiceIdAndStatus(event.invoiceId(), DiscountStatus.APPLIED);
        for (ContractDiscount d : appliedDiscounts) {
            d.revertToPending();
            discountRepository.save(d);
        }
    }

    @ApplicationModuleListener
    public void onRetentionCancellationConfirmed(ContractRetentionCancellationConfirmedEvent event) {
        List<Invoice> openInvoices = invoiceRepository.findByContractIdAndStatusIn(
                event.contractId(),
                List.of(InvoiceStatus.PENDING, InvoiceStatus.OVERDUE)
        );
        for (Invoice inv : openInvoices) {
            if (event.cancellationRequestedAt() == null
                    || !inv.getCreatedAt().isBefore(event.cancellationRequestedAt())) {
                cancelAtGatewayIfPresent(inv);
                inv.cancel("Cancelamento confirmado pela retenção");
                invoiceRepository.save(inv);
                auditService.record(
                        "INVOICE_CANCEL_ON_RETENTION",
                        "INVOICE",
                        inv.getId().toString(),
                        Map.of("contractId", event.contractId().toString())
                );
            }
        }
        List<ContractDiscount> pendingDiscounts = discountRepository
                .findByContractIdAndStatusOrderByCreatedAtAscForUpdate(
                        event.contractId(),
                        DiscountStatus.PENDING_APPLICATION
                );
        for (ContractDiscount d : pendingDiscounts) {
            d.cancel();
            discountRepository.save(d);
        }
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
            return;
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
                        eventPublisher.publishEvent(new InvoicePaidEvent(invoice.getId(), invoice.getContractId()));
                    }
                });
    }

    private void evaluateAutoUnblock(UUID contractId, UUID settledInvoiceId) {
        ContractManagementApi.ContractBillingView contract =
                contractManagementApi.requireContractForBilling(contractId);
        if (contract.status() != ContractStatus.BLOCKED) {
            return;
        }
        LocalDate today = providerClock.today();
        List<Invoice> remainingOpen = invoiceRepository.findByContractIdAndStatusIn(
                contractId,
                List.of(InvoiceStatus.PENDING, InvoiceStatus.OVERDUE)
        );
        boolean stillPastBlockThreshold = remainingOpen.stream().anyMatch(inv -> {
            LocalDate blockDate = inv.getDueDate().plusDays(contract.daysToBlockAfterDue());
            return !today.isBefore(blockDate);
        });
        if (!stillPastBlockThreshold) {
            eventPublisher.publishEvent(new ContractPaymentUnblockEvent(contractId, settledInvoiceId));
        }
    }

    private Invoice createManualOrAvulsaInvoice(ContractManagementApi.ContractBillingView contract,
                                                LocalDate dueDate,
                                                BigDecimal amount,
                                                String requestedGateway) {
        String code = (requestedGateway == null || requestedGateway.isBlank())
                ? resolveDefaultGatewayCode()
                : requestedGateway.trim().toUpperCase(Locale.ROOT);
        PaymentGatewayPort gateway = gatewaysByCode.get(code);
        if (gateway == null) {
            throw new BusinessException("Gateway não disponível: " + code);
        }

        Invoice invoice = new Invoice(
                UUID.randomUUID(),
                contract.contractId(),
                null,
                null,
                dueDate,
                amount,
                amount,
                BigDecimal.ZERO,
                null,
                providerClock.today()
        );
        if (!"MANUAL".equals(code) && amount.compareTo(BigDecimal.ZERO) > 0) {
            PaymentGatewayPort.ChargeResponse charge = gateway.createCharge(new PaymentGatewayPort.ChargeRequest(
                    invoice.getId(),
                    contract.customerId(),
                    contract.customerName(),
                    amount,
                    dueDate
            ));
            invoice.attachGatewayCharge(
                    code,
                    charge.externalChargeId(),
                    charge.pixPayload(),
                    charge.paymentUrl(),
                    charge.pixQrCodeImage()
            );
        }
        return invoiceRepository.save(invoice);
    }

    private String resolveDefaultGatewayCode() {
        return gatewayConfigRepository.findFirstByEnabledTrueAndDefaultGatewayTrue()
                .map(cfg -> cfg.getGatewayCode().trim().toUpperCase(Locale.ROOT))
                .filter(gatewaysByCode::containsKey)
                .orElse("MANUAL");
    }

    private GatewayConfigView toGatewayConfigView(PaymentGatewayConfig cfg) {
        boolean hasClientId = cfg.getClientIdEncrypted() != null && !cfg.getClientIdEncrypted().isBlank();
        boolean hasClientSecret = cfg.getClientSecretEncrypted() != null && !cfg.getClientSecretEncrypted().isBlank();
        String maskedClientId = null;
        if (hasClientId) {
            String plainClientId = secretCryptoService.decrypt(cfg.getClientIdEncrypted());
            if (plainClientId != null && !plainClientId.isBlank()) {
                String trimmed = plainClientId.trim();
                maskedClientId = trimmed.length() > 8
                        ? trimmed.substring(0, 8) + "****"
                        : trimmed.substring(0, Math.max(1, trimmed.length() / 2)) + "****";
            }
        }
        return new GatewayConfigView(
                cfg.getGatewayCode(),
                cfg.isEnabled(),
                cfg.isDefaultGateway(),
                cfg.getChargeModality(),
                cfg.getValidityAfterDueDays(),
                cfg.getFinePercent(),
                cfg.getDailyInterestAmount(),
                hasClientId,
                hasClientSecret,
                maskedClientId,
                cfg.getBaseUrlOverride(),
                cfg.getUpdatedAt()
        );
    }

    private void cancelAtGatewayIfPresent(Invoice invoice) {
        if (invoice.getExternalGateway() != null && invoice.getExternalChargeId() != null) {
            PaymentGatewayPort gateway = gatewaysByCode.get(invoice.getExternalGateway().toUpperCase());
            if (gateway != null) {
                gateway.cancelCharge(invoice.getExternalChargeId());
            }
        }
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
                i.getPeriodStart(),
                i.getPeriodEnd(),
                i.getDueDate(),
                i.getGrossAmount(),
                i.getDiscountAmount(),
                i.getDiscountSummary(),
                i.getAmount(),
                i.getStatus(),
                i.getPaidAt(),
                i.getPaymentMethod(),
                i.getExternalGateway(),
                i.getExternalChargeId(),
                i.getPixPayload(),
                i.getPaymentUrl(),
                i.getPixQrCodeImage(),
                i.getManualSettlementNote(),
                i.getCreatedAt()
        );
    }

    private ContractDiscountView enrichDiscountView(ContractDiscount d) {
        ContractManagementApi.ContractBillingView contract =
                contractManagementApi.requireContractForBilling(d.getContractId());
        return new ContractDiscountView(
                d.getId(),
                d.getContractId(),
                contract.customerId(),
                contract.customerName(),
                contract.planName(),
                d.getSourceTicketRequestId(),
                d.getDiscountType(),
                d.getDiscountValue(),
                d.getReason(),
                d.getStatus(),
                d.getAppliedInvoiceId(),
                d.getGrantedByEmail(),
                d.getCreatedAt(),
                d.getAppliedAt()
        );
    }
}
