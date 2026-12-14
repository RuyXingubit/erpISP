package com.erpisp.contracts.internal;

import com.erpisp.contracts.*;
import com.erpisp.customers.CustomerLookupApi;
import com.erpisp.shared.AuditService;
import com.erpisp.shared.BusinessException;
import com.erpisp.shared.ProviderClock;
import com.erpisp.shared.ResourceNotFoundException;
import org.springframework.context.ApplicationEventPublisher;
import org.springframework.modulith.events.ApplicationModuleListener;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.math.BigDecimal;
import java.time.Instant;
import java.time.LocalDate;
import java.util.*;
import java.util.stream.Collectors;

@Service
public class ContractService implements ContractManagementApi {

    private static final Set<String> VALID_OPS = Set.of(":=", "=", "+=");

    private final PlanRepository planRepository;
    private final PlanRadiusAttributeRepository attributeRepository;
    private final SubscriberContractRepository contractRepository;
    private final CustomerLookupApi customerLookupApi;
    private final ProviderClock providerClock;
    private final AuditService auditService;
    private final ApplicationEventPublisher eventPublisher;

    public ContractService(PlanRepository planRepository,
                           PlanRadiusAttributeRepository attributeRepository,
                           SubscriberContractRepository contractRepository,
                           CustomerLookupApi customerLookupApi,
                           ProviderClock providerClock,
                           AuditService auditService,
                           ApplicationEventPublisher eventPublisher) {
        this.planRepository = planRepository;
        this.attributeRepository = attributeRepository;
        this.contractRepository = contractRepository;
        this.customerLookupApi = customerLookupApi;
        this.providerClock = providerClock;
        this.auditService = auditService;
        this.eventPublisher = eventPublisher;
    }

    public record PlanView(
            UUID id,
            String code,
            String name,
            int downloadKbps,
            int uploadKbps,
            BigDecimal monthlyPrice,
            boolean blockProfile,
            boolean active,
            List<RadiusAttributeSpec> radiusAttributes
    ) {}

    public record ContractView(
            UUID id,
            UUID customerId,
            String customerName,
            String customerDocument,
            UUID installationAddressId,
            String installationAddressSummary,
            BigDecimal latitude,
            BigDecimal longitude,
            UUID planId,
            String planCode,
            String planName,
            BigDecimal monthlyPrice,
            short billingDay,
            short daysToBlockAfterDue,
            BillingTiming billingTiming,
            BillingCycleMode billingCycleMode,
            ContractStatus status,
            LocalDate startDate,
            Instant activatedAt,
            LocalDate canceledAt,
            Instant createdAt
    ) {}

    @Transactional(readOnly = true)
    public List<PlanView> listPlans() {
        List<Plan> plans = planRepository.findAllByOrderByBlockProfileAscMonthlyPriceAsc();
        if (plans.isEmpty()) {
            return List.of();
        }
        Map<UUID, List<RadiusAttributeSpec>> attrsByPlan = attributeRepository
                .findByPlanIdIn(plans.stream().map(Plan::getId).toList())
                .stream()
                .collect(Collectors.groupingBy(
                        PlanRadiusAttribute::getPlanId,
                        Collectors.mapping(
                                a -> new RadiusAttributeSpec(a.getAttribute(), a.getOp(), a.getValue()),
                                Collectors.toList()
                        )
                ));

        return plans.stream()
                .map(p -> toPlanView(p, attrsByPlan.getOrDefault(p.getId(), List.of())))
                .toList();
    }

    @Transactional
    public PlanView createPlan(String code, String name, int downloadKbps, int uploadKbps,
                               BigDecimal monthlyPrice, List<RadiusAttributeSpec> radiusAttributes) {
        String normalizedCode = Plan.normalizeCode(code);
        if (planRepository.existsByCodeIgnoreCase(normalizedCode)) {
            throw new BusinessException("Já existe um plano com o código " + normalizedCode);
        }
        Plan plan = new Plan(UUID.randomUUID(), normalizedCode, name, downloadKbps, uploadKbps, monthlyPrice, false);
        planRepository.save(plan);

        List<RadiusAttributeSpec> savedSpecs = replacePlanAttributes(plan.getId(), radiusAttributes);
        eventPublisher.publishEvent(new PlanRadiusSyncedEvent(plan.getId(), plan.getCode(), false, savedSpecs));

        auditService.record(
                "PLAN_CREATE",
                "PLAN",
                plan.getId().toString(),
                Map.of("code", plan.getCode(), "monthlyPrice", plan.getMonthlyPrice())
        );
        return toPlanView(plan, savedSpecs);
    }

    @Transactional
    public PlanView updatePlan(UUID planId, String name, int downloadKbps, int uploadKbps,
                               BigDecimal monthlyPrice, boolean active, List<RadiusAttributeSpec> radiusAttributes) {
        Plan plan = planRepository.findById(planId)
                .orElseThrow(() -> new ResourceNotFoundException("Plano não encontrado."));
        plan.update(name, downloadKbps, uploadKbps, monthlyPrice, active);
        planRepository.save(plan);

        List<RadiusAttributeSpec> effectiveSpecs;
        if (radiusAttributes != null) {
            effectiveSpecs = replacePlanAttributes(plan.getId(), radiusAttributes);
            eventPublisher.publishEvent(new PlanRadiusSyncedEvent(plan.getId(), plan.getCode(), plan.isBlockProfile(), effectiveSpecs));
        } else {
            effectiveSpecs = attributeRepository.findByPlanId(plan.getId()).stream()
                    .map(a -> new RadiusAttributeSpec(a.getAttribute(), a.getOp(), a.getValue()))
                    .toList();
        }

        auditService.record(
                "PLAN_UPDATE",
                "PLAN",
                plan.getId().toString(),
                Map.of("code", plan.getCode(), "monthlyPrice", plan.getMonthlyPrice())
        );
        return toPlanView(plan, effectiveSpecs);
    }

    @Transactional
    public PlanView updatePlanRadiusAttributes(UUID planId, List<RadiusAttributeSpec> radiusAttributes) {
        Plan plan = planRepository.findById(planId)
                .orElseThrow(() -> new ResourceNotFoundException("Plano não encontrado."));
        List<RadiusAttributeSpec> savedSpecs = replacePlanAttributes(plan.getId(), radiusAttributes);
        eventPublisher.publishEvent(new PlanRadiusSyncedEvent(plan.getId(), plan.getCode(), plan.isBlockProfile(), savedSpecs));

        auditService.record(
                "PLAN_RADIUS_UPDATE",
                "PLAN",
                plan.getId().toString(),
                Map.of("code", plan.getCode(), "attributesCount", savedSpecs.size())
        );
        return toPlanView(plan, savedSpecs);
    }

    private List<RadiusAttributeSpec> replacePlanAttributes(UUID planId, List<RadiusAttributeSpec> specs) {
        attributeRepository.deleteByPlanId(planId);
        if (specs == null || specs.isEmpty()) {
            return List.of();
        }
        List<RadiusAttributeSpec> normalized = new ArrayList<>();
        for (RadiusAttributeSpec spec : specs) {
            if (spec.attribute() == null || spec.attribute().isBlank() || spec.value() == null || spec.value().isBlank()) {
                throw new BusinessException("Atributo RADIUS inválido: nome e valor são obrigatórios.");
            }
            String op = (spec.op() == null || spec.op().isBlank()) ? ":=" : spec.op().trim();
            if (!VALID_OPS.contains(op)) {
                throw new BusinessException("Operador RADIUS inválido (use :=, = ou +=).");
            }
            PlanRadiusAttribute entity = new PlanRadiusAttribute(
                    UUID.randomUUID(),
                    planId,
                    spec.attribute(),
                    op,
                    spec.value()
            );
            attributeRepository.save(entity);
            normalized.add(new RadiusAttributeSpec(entity.getAttribute(), entity.getOp(), entity.getValue()));
        }
        return normalized;
    }

    @Transactional(readOnly = true)
    public List<ContractView> listContracts(UUID customerId, ContractStatus status) {
        List<SubscriberContract> list;
        if (customerId != null) {
            list = contractRepository.findByCustomerIdOrderByCreatedAtDesc(customerId);
        } else if (status != null) {
            list = contractRepository.findByStatusOrderByCreatedAtDesc(status);
        } else {
            list = contractRepository.findAllByOrderByCreatedAtDesc();
        }
        return list.stream().map(this::enrichContractView).toList();
    }

    @Transactional(readOnly = true)
    public ContractView getContract(UUID contractId) {
        SubscriberContract contract = findContractOrThrow(contractId);
        return enrichContractView(contract);
    }

    @Transactional
    public ContractView createContract(UUID customerId, UUID installationAddressId, UUID planId,
                                       short billingDay, short daysToBlockAfterDue,
                                       BillingTiming billingTiming, BillingCycleMode billingCycleMode,
                                       LocalDate startDate, boolean activateImmediately) {
        customerLookupApi.requireActiveCustomer(customerId);
        customerLookupApi.requireAddressBelongingToCustomer(installationAddressId, customerId);

        Plan plan = findCommercialPlanOrThrow(planId);
        if (!plan.isActive()) {
            throw new BusinessException("O plano selecionado está inativo.");
        }

        Instant activatedAt = activateImmediately ? Instant.now() : null;
        ContractStatus initialStatus = activateImmediately ? ContractStatus.ACTIVE : ContractStatus.PENDING_ACTIVATION;
        LocalDate effectiveStartDate = startDate != null ? startDate : providerClock.today();

        SubscriberContract contract = new SubscriberContract(
                UUID.randomUUID(),
                customerId,
                installationAddressId,
                plan.getId(),
                billingDay,
                daysToBlockAfterDue,
                effectiveStartDate,
                billingTiming,
                billingCycleMode,
                initialStatus,
                activatedAt
        );
        contractRepository.save(contract);

        publishRadiusState(contract, plan);
        if (initialStatus == ContractStatus.ACTIVE && activatedAt != null) {
            eventPublisher.publishEvent(new ContractActivatedEvent(contract.getId(), activatedAt));
        }

        auditService.record(
                "CONTRACT_CREATE",
                "CONTRACT",
                contract.getId().toString(),
                Map.of(
                        "customerId", customerId.toString(),
                        "planCode", plan.getCode(),
                        "status", contract.getStatus().name(),
                        "billingTiming", contract.getBillingTiming().name(),
                        "billingCycleMode", contract.getBillingCycleMode().name()
                )
        );
        return enrichContractView(contract);
    }

    @Transactional
    public ContractView activateContract(UUID contractId) {
        SubscriberContract contract = findContractOrThrow(contractId);
        if (contract.getStatus() == ContractStatus.CANCELED) {
            throw new BusinessException("Contrato cancelado não pode ser reativado.");
        }
        Plan plan = findPlanOrThrow(contract.getPlanId());
        Instant now = Instant.now();
        boolean firstActivation = contract.activateAt(now);
        if (firstActivation) {
            contract.updateStartDate(providerClock.toLocalDate(now));
        }
        contractRepository.save(contract);
        publishRadiusState(contract, plan);
        if (firstActivation) {
            eventPublisher.publishEvent(new ContractActivatedEvent(contract.getId(), contract.getActivatedAt()));
        }

        auditService.record(
                "CONTRACT_ACTIVATE",
                "CONTRACT",
                contract.getId().toString(),
                Map.of("planCode", plan.getCode(), "activatedAt", contract.getActivatedAt().toString())
        );
        return enrichContractView(contract);
    }

    @Transactional
    public ContractView manualBlock(UUID contractId, String reason) {
        SubscriberContract contract = findContractOrThrow(contractId);
        if (contract.getStatus() == ContractStatus.CANCELED) {
            throw new BusinessException("Contrato cancelado não pode ser bloqueado.");
        }
        Plan plan = findPlanOrThrow(contract.getPlanId());
        contract.block();
        contractRepository.save(contract);
        publishRadiusState(contract, plan);

        auditService.record("CONTRACT_MANUAL_BLOCK", "CONTRACT", contract.getId().toString(), Map.of("reason", reason));
        return enrichContractView(contract);
    }

    @Transactional
    public ContractView manualUnblock(UUID contractId, String reason) {
        SubscriberContract contract = findContractOrThrow(contractId);
        if (contract.getStatus() == ContractStatus.CANCELED) {
            throw new BusinessException("Contrato cancelado não pode ser desbloqueado.");
        }
        Plan plan = findPlanOrThrow(contract.getPlanId());
        Instant now = Instant.now();
        boolean firstActivation = contract.activateAt(now);
        if (firstActivation) {
            contract.updateStartDate(providerClock.toLocalDate(now));
        }
        contractRepository.save(contract);
        publishRadiusState(contract, plan);
        if (firstActivation) {
            eventPublisher.publishEvent(new ContractActivatedEvent(contract.getId(), contract.getActivatedAt()));
        }

        auditService.record("CONTRACT_MANUAL_UNBLOCK", "CONTRACT", contract.getId().toString(), Map.of("reason", reason));
        return enrichContractView(contract);
    }

    @Transactional
    public ContractView cancelContract(UUID contractId, String reason) {
        SubscriberContract contract = findContractOrThrow(contractId);
        if (contract.getStatus() == ContractStatus.CANCELED) {
            return enrichContractView(contract);
        }
        Plan plan = findPlanOrThrow(contract.getPlanId());
        contract.cancel();
        contractRepository.save(contract);
        publishRadiusState(contract, plan);

        auditService.record("CONTRACT_CANCEL", "CONTRACT", contract.getId().toString(), Map.of("reason", reason));
        return enrichContractView(contract);
    }

    @Transactional
    public ContractView changePlan(UUID contractId, UUID newPlanId) {
        SubscriberContract contract = findContractOrThrow(contractId);
        if (contract.getStatus() == ContractStatus.CANCELED) {
            throw new BusinessException("Não é possível alterar o plano de um contrato cancelado.");
        }
        Plan newPlan = findCommercialPlanOrThrow(newPlanId);
        contract.changePlan(newPlan.getId());
        contractRepository.save(contract);
        publishRadiusState(contract, newPlan);

        auditService.record("CONTRACT_CHANGE_PLAN", "CONTRACT", contract.getId().toString(), Map.of("newPlanCode", newPlan.getCode()));
        return enrichContractView(contract);
    }

    @ApplicationModuleListener
    public void onFirstConnectionDetected(ContractFirstConnectionDetectedEvent event) {
        contractRepository.findById(event.contractId()).ifPresent(contract -> {
            if (contract.getStatus() != ContractStatus.PENDING_ACTIVATION) {
                return;
            }
            Instant connectedAt = event.connectedAt() != null ? event.connectedAt() : Instant.now();
            boolean firstActivation = contract.activateAt(connectedAt);
            if (firstActivation) {
                contract.updateStartDate(providerClock.toLocalDate(connectedAt));
            }
            contractRepository.save(contract);

            // Não dispara disconnect no RADIUS aqui porque PENDING_ACTIVATION já autentica no perfil do plano
            if (firstActivation) {
                eventPublisher.publishEvent(new ContractActivatedEvent(contract.getId(), contract.getActivatedAt()));
            }
            auditService.record(
                    "CONTRACT_FIRST_CONNECTION_ACTIVATE",
                    "CONTRACT",
                    contract.getId().toString(),
                    Map.of("username", event.username(), "connectedAt", connectedAt.toString())
            );
        });
    }

    @ApplicationModuleListener
    public void onCutoffReached(ContractCutoffReachedEvent event) {
        blockForOverdue(event.contractId(), event.triggeringInvoiceId());
    }

    @ApplicationModuleListener
    public void onPaymentUnblock(ContractPaymentUnblockEvent event) {
        unblockAfterPayment(event.contractId(), event.settledInvoiceId());
    }

    @ApplicationModuleListener
    public void onBillingDayChangeApproved(ContractBillingDayChangeApprovedEvent event) {
        contractRepository.findById(event.contractId()).ifPresent(contract -> {
            if (contract.getStatus() == ContractStatus.CANCELED) {
                return;
            }
            short oldDay = contract.getBillingDay();
            contract.updateBillingDay(event.newBillingDay());
            contractRepository.save(contract);
            auditService.record(
                    "CONTRACT_BILLING_DAY_CHANGE",
                    "CONTRACT",
                    contract.getId().toString(),
                    Map.of("oldBillingDay", oldDay, "newBillingDay", event.newBillingDay(), "reason", event.reason())
            );
        });
    }

    @ApplicationModuleListener
    public void onRetentionCancellationConfirmed(ContractRetentionCancellationConfirmedEvent event) {
        cancelContract(event.contractId(), event.reason());
    }

    @Override
    @Transactional(readOnly = true)
    public List<ContractBillingView> listBillableContracts() {
        List<SubscriberContract> contracts = contractRepository.findByStatusIn(
                List.of(ContractStatus.ACTIVE, ContractStatus.BLOCKED)
        );
        return contracts.stream().map(this::toBillingView).toList();
    }

    @Override
    @Transactional(readOnly = true)
    public List<ContractBillingView> listActiveContractsForBilling() {
        return contractRepository.findByStatusAndActivatedAtIsNotNull(ContractStatus.ACTIVE)
                .stream()
                .map(this::toBillingView)
                .toList();
    }

    @Override
    @Transactional(readOnly = true)
    public List<UUID> listPendingActivationContractIds() {
        return contractRepository.findIdsByStatus(ContractStatus.PENDING_ACTIVATION);
    }

    @Override
    @Transactional(readOnly = true)
    public ContractBillingView requireContractForBilling(UUID contractId) {
        return toBillingView(findContractOrThrow(contractId));
    }

    @Override
    @Transactional(readOnly = true)
    public ContractNetworkView requireContractForNetwork(UUID contractId) {
        SubscriberContract contract = findContractOrThrow(contractId);
        Plan plan = findPlanOrThrow(contract.getPlanId());
        return new ContractNetworkView(
                contract.getId(),
                contract.getStatus(),
                resolveEffectiveRadiusGroup(contract.getStatus(), plan)
        );
    }

    @Override
    @Transactional(readOnly = true)
    public ContractSupportView requireContractForSupport(UUID contractId) {
        SubscriberContract contract = findContractOrThrow(contractId);
        Plan plan = findPlanOrThrow(contract.getPlanId());
        CustomerLookupApi.CustomerSummary cust = customerLookupApi.findCustomer(contract.getCustomerId()).orElse(null);
        CustomerLookupApi.AddressSummary addr = customerLookupApi.requireAddressBelongingToCustomer(
                contract.getInstallationAddressId(),
                contract.getCustomerId()
        );
        return new ContractSupportView(
                contract.getId(),
                contract.getCustomerId(),
                cust != null ? cust.name() : "Cliente",
                plan.getName(),
                contract.getBillingDay(),
                contract.getStatus(),
                addr.formattedAddress(),
                addr.latitude(),
                addr.longitude()
        );
    }

    @Override
    @Transactional
    public void blockForOverdue(UUID contractId, UUID triggeringInvoiceId) {
        SubscriberContract contract = findContractOrThrow(contractId);
        if (contract.getStatus() != ContractStatus.ACTIVE) {
            return;
        }
        Plan plan = findPlanOrThrow(contract.getPlanId());
        contract.block();
        contractRepository.save(contract);
        publishRadiusState(contract, plan);

        auditService.record(
                "CONTRACT_OVERDUE_AUTO_BLOCK",
                "CONTRACT",
                contract.getId().toString(),
                Map.of("triggeringInvoiceId", triggeringInvoiceId.toString())
        );
    }

    @Override
    @Transactional
    public void unblockAfterPayment(UUID contractId, UUID settledInvoiceId) {
        SubscriberContract contract = findContractOrThrow(contractId);
        if (contract.getStatus() != ContractStatus.BLOCKED) {
            return;
        }
        Plan plan = findPlanOrThrow(contract.getPlanId());
        contract.activate();
        contractRepository.save(contract);
        publishRadiusState(contract, plan);

        auditService.record(
                "CONTRACT_PAYMENT_AUTO_UNBLOCK",
                "CONTRACT",
                contract.getId().toString(),
                Map.of("settledInvoiceId", settledInvoiceId.toString())
        );
    }

    private void publishRadiusState(SubscriberContract contract, Plan plan) {
        String effectiveGroup = resolveEffectiveRadiusGroup(contract.getStatus(), plan);
        eventPublisher.publishEvent(new ContractRadiusStateEvent(contract.getId(), contract.getStatus(), effectiveGroup));
    }

    private String resolveEffectiveRadiusGroup(ContractStatus status, Plan commercialPlan) {
        return switch (status) {
            case PENDING_ACTIVATION, ACTIVE -> commercialPlan.getCode();
            case BLOCKED -> planRepository.findByBlockProfileTrue()
                    .map(Plan::getCode)
                    .orElse("BLOQUEADO");
            case CANCELED -> null;
        };
    }

    private SubscriberContract findContractOrThrow(UUID id) {
        return contractRepository.findById(id)
                .orElseThrow(() -> new ResourceNotFoundException("Contrato não encontrado."));
    }

    private Plan findPlanOrThrow(UUID id) {
        return planRepository.findById(id)
                .orElseThrow(() -> new ResourceNotFoundException("Plano não encontrado."));
    }

    private Plan findCommercialPlanOrThrow(UUID id) {
        Plan plan = findPlanOrThrow(id);
        if (plan.isBlockProfile()) {
            throw new BusinessException("O perfil de bloqueio não pode ser vendido como plano comercial.");
        }
        return plan;
    }

    private ContractBillingView toBillingView(SubscriberContract c) {
        Plan plan = findPlanOrThrow(c.getPlanId());
        String customerName = customerLookupApi.findCustomer(c.getCustomerId())
                .map(CustomerLookupApi.CustomerSummary::name)
                .orElse("Cliente");
        return new ContractBillingView(
                c.getId(),
                c.getCustomerId(),
                customerName,
                plan.getCode(),
                plan.getName(),
                plan.getMonthlyPrice(),
                c.getBillingDay(),
                c.getDaysToBlockAfterDue(),
                c.getStatus(),
                c.getBillingTiming(),
                c.getBillingCycleMode(),
                c.getActivatedAt(),
                c.getStartDate()
        );
    }

    private ContractView enrichContractView(SubscriberContract c) {
        Plan plan = findPlanOrThrow(c.getPlanId());
        CustomerLookupApi.CustomerSummary cust = customerLookupApi.findCustomer(c.getCustomerId()).orElse(null);
        CustomerLookupApi.AddressSummary addr = customerLookupApi.requireAddressBelongingToCustomer(
                c.getInstallationAddressId(), c.getCustomerId()
        );
        return new ContractView(
                c.getId(),
                c.getCustomerId(),
                cust != null ? cust.name() : "N/D",
                cust != null ? cust.document() : "N/D",
                c.getInstallationAddressId(),
                addr.formattedAddress(),
                addr.latitude(),
                addr.longitude(),
                plan.getId(),
                plan.getCode(),
                plan.getName(),
                plan.getMonthlyPrice(),
                c.getBillingDay(),
                c.getDaysToBlockAfterDue(),
                c.getBillingTiming(),
                c.getBillingCycleMode(),
                c.getStatus(),
                c.getStartDate(),
                c.getActivatedAt(),
                c.getCanceledAt(),
                c.getCreatedAt()
        );
    }

    private static PlanView toPlanView(Plan p, List<RadiusAttributeSpec> attrs) {
        return new PlanView(
                p.getId(),
                p.getCode(),
                p.getName(),
                p.getDownloadKbps(),
                p.getUploadKbps(),
                p.getMonthlyPrice(),
                p.isBlockProfile(),
                p.isActive(),
                attrs
        );
    }
}
