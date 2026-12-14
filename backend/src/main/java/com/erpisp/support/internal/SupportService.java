package com.erpisp.support.internal;

import com.erpisp.billing.DiscountGrantCommandEvent;
import com.erpisp.billing.DiscountType;
import com.erpisp.contracts.ContractBillingDayChangeApprovedEvent;
import com.erpisp.contracts.ContractManagementApi;
import com.erpisp.contracts.ContractRetentionCancellationConfirmedEvent;
import com.erpisp.contracts.ContractStatus;
import com.erpisp.identity.UserLookupApi;
import com.erpisp.identity.UserRole;
import com.erpisp.network.NetworkEventLookupApi;
import com.erpisp.shared.*;
import com.erpisp.support.*;
import org.springframework.context.ApplicationEventPublisher;
import org.springframework.security.access.AccessDeniedException;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.math.BigDecimal;
import java.math.RoundingMode;
import java.time.Instant;
import java.util.*;
import java.util.stream.Collectors;

@Service
public class SupportService {

    private final SupportTicketRepository ticketRepository;
    private final TicketRequestRepository requestRepository;
    private final ContractManagementApi contractManagementApi;
    private final UserLookupApi userLookupApi;
    private final NetworkEventLookupApi networkEventLookupApi;
    private final ActorContext actorContext;
    private final AuditService auditService;
    private final ApplicationEventPublisher eventPublisher;

    public SupportService(SupportTicketRepository ticketRepository,
                          TicketRequestRepository requestRepository,
                          ContractManagementApi contractManagementApi,
                          UserLookupApi userLookupApi,
                          NetworkEventLookupApi networkEventLookupApi,
                          ActorContext actorContext,
                          AuditService auditService,
                          ApplicationEventPublisher eventPublisher) {
        this.ticketRepository = ticketRepository;
        this.requestRepository = requestRepository;
        this.contractManagementApi = contractManagementApi;
        this.userLookupApi = userLookupApi;
        this.networkEventLookupApi = networkEventLookupApi;
        this.actorContext = actorContext;
        this.auditService = auditService;
        this.eventPublisher = eventPublisher;
    }

    public record DispatchRequestSpec(
            TicketRequestType requestType,
            Department targetDepartment,
            UUID assignedUserId,
            Short requestedBillingDay,
            String requesterNotes
    ) {}

    public record TicketRequestView(
            UUID id,
            long version,
            UUID ticketId,
            UUID customerId,
            UUID contractId,
            String customerName,
            String planName,
            short billingDay,
            String installationAddressSummary,
            BigDecimal latitude,
            BigDecimal longitude,
            TicketRequestType requestType,
            TicketRequestStage stageStatus,
            Department targetDepartment,
            UUID assignedUserId,
            String assignedUserName,
            String requesterNotes,
            Short requestedBillingDay,
            UUID networkEventId,
            String networkEventTitle,
            String technicalOpinion,
            String technicalReviewerName,
            Instant technicalReviewedAt,
            String financialDecisionNotes,
            DiscountType discountType,
            BigDecimal discountValue,
            String resolvedByName,
            Instant resolvedAt,
            Instant createdAt
    ) {}

    public record SupportTicketView(
            UUID id,
            UUID customerId,
            UUID contractId,
            String customerName,
            String planName,
            String installationAddressSummary,
            String subject,
            String customerReport,
            String resolutionNotes,
            TicketStatus status,
            String openedByName,
            Instant closedAt,
            Instant createdAt,
            List<TicketRequestView> requests
    ) {}

    @Transactional(readOnly = true)
    public List<SupportTicketView> listTickets(UUID contractId, TicketStatus status) {
        List<SupportTicket> tickets;
        if (contractId != null) {
            tickets = ticketRepository.findByContractIdOrderByCreatedAtDesc(contractId);
        } else if (status != null) {
            tickets = ticketRepository.findByStatusOrderByCreatedAtDesc(status);
        } else {
            tickets = ticketRepository.findAllByOrderByCreatedAtDesc();
        }
        if (tickets.isEmpty()) {
            return List.of();
        }
        Map<UUID, List<TicketRequest>> reqsByTicket = requestRepository
                .findByTicketIdInOrderByCreatedAtAsc(tickets.stream().map(SupportTicket::getId).toList())
                .stream()
                .collect(Collectors.groupingBy(TicketRequest::getTicketId));

        Map<UUID, ContractManagementApi.ContractSupportView> contractCache = new HashMap<>();
        Map<UUID, String> networkEventTitleCache = new HashMap<>();

        return tickets.stream()
                .map(t -> toTicketView(
                        t,
                        reqsByTicket.getOrDefault(t.getId(), List.of()),
                        contractCache,
                        networkEventTitleCache
                ))
                .toList();
    }

    @Transactional(readOnly = true)
    public List<TicketRequestView> listRequests(Department department,
                                                TicketRequestType requestType,
                                                TicketRequestStage stageStatus,
                                                boolean pendingOnly) {
        List<TicketRequest> all = requestRepository.findAllByOrderByCreatedAtDesc();
        Map<UUID, ContractManagementApi.ContractSupportView> contractCache = new HashMap<>();
        Map<UUID, String> networkEventTitleCache = new HashMap<>();

        return all.stream()
                .filter(r -> department == null || r.getTargetDepartment() == department)
                .filter(r -> requestType == null || r.getRequestType() == requestType)
                .filter(r -> stageStatus == null || r.getStageStatus() == stageStatus)
                .filter(r -> !pendingOnly || !r.getStageStatus().isTerminal())
                .map(r -> toRequestView(r, contractCache, networkEventTitleCache))
                .toList();
    }

    @Transactional
    public SupportTicketView createTicket(UUID contractId,
                                          String subject,
                                          String customerReport,
                                          String resolutionNotes,
                                          boolean closeImmediately,
                                          List<DispatchRequestSpec> requests) {
        ContractManagementApi.ContractSupportView contract = contractManagementApi.requireContractForSupport(contractId);
        if (contract.status() == ContractStatus.CANCELED) {
            throw new BusinessException("Não é possível abrir atendimento para um contrato cancelado.");
        }
        UserLookupApi.OperatorInfo operator = requireCurrentOperator();

        SupportTicket ticket = new SupportTicket(
                UUID.randomUUID(),
                contract.customerId(),
                contract.contractId(),
                subject,
                customerReport,
                operator.id(),
                operator.fullName()
        );
        if (closeImmediately) {
            ticket.close(resolutionNotes);
        }
        ticketRepository.save(ticket);

        List<TicketRequest> dispatched = dispatchRequests(ticket, requests);

        auditService.record(
                closeImmediately ? "SUPPORT_TICKET_CREATE_AND_CLOSE" : "SUPPORT_TICKET_CREATE",
                "SUPPORT_TICKET",
                ticket.getId().toString(),
                Map.of(
                        "contractId", contractId.toString(),
                        "subject", ticket.getSubject(),
                        "dispatchedCount", dispatched.size()
                )
        );

        return toTicketView(ticket, dispatched, new HashMap<>(), new HashMap<>());
    }

    @Transactional
    public SupportTicketView closeTicket(UUID ticketId,
                                         String resolutionNotes,
                                         List<DispatchRequestSpec> requests) {
        requireCurrentOperator();
        SupportTicket ticket = ticketRepository.findById(ticketId)
                .orElseThrow(() -> new ResourceNotFoundException("Atendimento não encontrado."));
        if (ticket.getStatus() == TicketStatus.CLOSED) {
            throw new BusinessException("Este atendimento já foi encerrado.");
        }
        ticket.close(resolutionNotes);
        ticketRepository.save(ticket);

        List<TicketRequest> dispatched = dispatchRequests(ticket, requests);

        auditService.record(
                "SUPPORT_TICKET_CLOSE",
                "SUPPORT_TICKET",
                ticket.getId().toString(),
                Map.of("dispatchedCount", dispatched.size())
        );

        List<TicketRequest> allReqs = requestRepository.findByTicketIdInOrderByCreatedAtAsc(List.of(ticket.getId()));
        return toTicketView(ticket, allReqs, new HashMap<>(), new HashMap<>());
    }

    @Transactional
    public TicketRequestView claimRequest(UUID requestId) {
        UserLookupApi.OperatorInfo operator = requireCurrentOperator();
        TicketRequest req = findRequestOrThrow(requestId);
        if (req.getStageStatus().isTerminal()) {
            throw new BusinessException("Esta solicitação já foi concluída.");
        }
        if (operator.role() != UserRole.ADMIN
                && !operator.departments().contains(req.getTargetDepartment())
                && !operator.id().equals(req.getAssignedUserId())) {
            throw new AccessDeniedException("Seu operador não pertence ao setor " + req.getTargetDepartment().name());
        }
        if (req.getAssignedUserId() != null && !req.getAssignedUserId().equals(operator.id())
                && operator.role() != UserRole.ADMIN) {
            throw new BusinessException("Esta solicitação já foi assumida por " + req.getAssignedUserName() + ". Use Redirecionar.");
        }

        req.claim(operator.id(), operator.fullName());
        requestRepository.save(req);
        auditService.record(
                "TICKET_REQUEST_CLAIM",
                "TICKET_REQUEST",
                req.getId().toString(),
                Map.of("assignedUser", operator.fullName())
        );
        return toRequestView(req, new HashMap<>(), new HashMap<>());
    }

    @Transactional
    public TicketRequestView reassignRequest(UUID requestId, Department targetDepartment, UUID assignedUserId) {
        UserLookupApi.OperatorInfo operator = requireCurrentOperator();
        TicketRequest req = findRequestOrThrow(requestId);
        if (req.getStageStatus().isTerminal()) {
            throw new BusinessException("Não é possível redirecionar uma solicitação já encerrada.");
        }
        boolean canReassign = operator.role() == UserRole.ADMIN
                || operator.departments().contains(req.getTargetDepartment())
                || operator.departments().contains(Department.ATENDIMENTO)
                || operator.id().equals(req.getAssignedUserId());
        if (!canReassign) {
            throw new AccessDeniedException("Sem permissão para redirecionar esta solicitação.");
        }

        UserLookupApi.OperatorInfo assignee = resolveAssignee(assignedUserId);
        Department nextDept = targetDepartment != null ? targetDepartment : req.getTargetDepartment();
        req.reassign(nextDept, assignee != null ? assignee.id() : null, assignee != null ? assignee.fullName() : null);
        requestRepository.save(req);

        auditService.record(
                "TICKET_REQUEST_REASSIGN",
                "TICKET_REQUEST",
                req.getId().toString(),
                Map.of(
                        "targetDepartment", req.getTargetDepartment().name(),
                        "assignedUser", assignee != null ? assignee.fullName() : "FILA_SETOR"
                )
        );
        return toRequestView(req, new HashMap<>(), new HashMap<>());
    }

    @Transactional
    public TicketRequestView submitTechnicalReview(UUID requestId, UUID networkEventId, String technicalOpinion) {
        UserLookupApi.OperatorInfo operator = requireCurrentOperator();
        TicketRequest req = findRequestOrThrow(requestId);
        ensureStageOperatorPermission(operator, req, Department.TECNICO);

        if (networkEventId != null && networkEventLookupApi.findEvent(networkEventId).isEmpty()) {
            throw new ResourceNotFoundException("Evento de rede selecionado não encontrado.");
        }

        if (req.getRequestType() == TicketRequestType.DISCOUNT
                && req.getStageStatus() == TicketRequestStage.PENDING_TECH_OPINION) {
            req.recordTechnicalOpinionAndForwardToFinancial(networkEventId, technicalOpinion, operator.fullName());
            requestRepository.save(req);
            eventPublisher.publishEvent(new DiscountTechnicalReviewedEvent(
                    req.getId(),
                    req.getContractId(),
                    networkEventId,
                    req.getTechnicalOpinion()
            ));
            auditService.record(
                    "DISCOUNT_TECHNICAL_REVIEW",
                    "TICKET_REQUEST",
                    req.getId().toString(),
                    Map.of(
                            "contractId", req.getContractId().toString(),
                            "networkEventId", networkEventId != null ? networkEventId.toString() : "NONE"
                    )
            );
        } else if ((req.getRequestType() == TicketRequestType.TECH_VISIT
                || req.getRequestType() == TicketRequestType.TECH_OPINION)
                && req.getStageStatus() == TicketRequestStage.OPEN) {
            req.completeTechnicalRequest(networkEventId, technicalOpinion, operator.fullName());
            requestRepository.save(req);
            auditService.record(
                    "TECH_REQUEST_COMPLETE",
                    "TICKET_REQUEST",
                    req.getId().toString(),
                    Map.of("type", req.getRequestType().name())
            );
        } else {
            throw new BusinessException("Esta solicitação não está aguardando parecer/execução técnica.");
        }

        return toRequestView(req, new HashMap<>(), new HashMap<>());
    }

    @Transactional
    public TicketRequestView submitFinancialDecision(UUID requestId,
                                                     boolean approved,
                                                     DiscountType discountType,
                                                     BigDecimal discountValue,
                                                     Short newBillingDay,
                                                     String notes) {
        UserLookupApi.OperatorInfo operator = requireCurrentOperator();
        TicketRequest req = findRequestOrThrow(requestId);
        ensureStageOperatorPermission(operator, req, Department.FINANCEIRO);

        if (req.getRequestType() == TicketRequestType.DISCOUNT
                && req.getStageStatus() == TicketRequestStage.PENDING_FINANCIAL) {
            if (approved) {
                validateDiscountParameters(discountType, discountValue);
                BigDecimal normalizedVal = discountValue.setScale(2, RoundingMode.HALF_UP);
                req.approveDiscount(discountType, normalizedVal, notes, operator.fullName());
                requestRepository.save(req);

                String combinedReason = (notes != null && !notes.isBlank())
                        ? notes.trim()
                        : req.getRequesterNotes();
                eventPublisher.publishEvent(new DiscountGrantCommandEvent(
                        req.getContractId(),
                        req.getId(),
                        discountType,
                        normalizedVal,
                        combinedReason,
                        operator.email()
                ));
                auditService.record(
                        "DISCOUNT_FINANCIAL_APPROVE",
                        "TICKET_REQUEST",
                        req.getId().toString(),
                        Map.of("discountType", discountType.name(), "discountValue", normalizedVal)
                );
            } else {
                if (notes == null || notes.isBlank()) {
                    throw new BusinessException("Informe o motivo da recusa financeira.");
                }
                req.rejectFinancial(notes, operator.fullName());
                requestRepository.save(req);
                auditService.record(
                        "DISCOUNT_FINANCIAL_REJECT",
                        "TICKET_REQUEST",
                        req.getId().toString(),
                        Map.of("notes", notes.trim())
                );
            }
        } else if (req.getRequestType() == TicketRequestType.FINANCIAL_REVIEW
                && req.getStageStatus() == TicketRequestStage.OPEN) {
            if (approved) {
                Short effectiveDay = newBillingDay != null ? newBillingDay : req.getRequestedBillingDay();
                if (effectiveDay != null && (effectiveDay < 1 || effectiveDay > 28)) {
                    throw new BusinessException("Dia de vencimento deve estar entre 1 e 28.");
                }
                req.approveFinancialReview(notes, operator.fullName());
                requestRepository.save(req);

                if (effectiveDay != null) {
                    String changeReason = (notes != null && !notes.isBlank())
                            ? notes.trim()
                            : req.getRequesterNotes();
                    eventPublisher.publishEvent(new ContractBillingDayChangeApprovedEvent(
                            req.getContractId(),
                            effectiveDay,
                            changeReason
                    ));
                }
                auditService.record(
                        "FINANCIAL_REVIEW_APPROVE",
                        "TICKET_REQUEST",
                        req.getId().toString(),
                        Map.of("newBillingDay", effectiveDay != null ? effectiveDay.toString() : "NONE")
                );
            } else {
                if (notes == null || notes.isBlank()) {
                    throw new BusinessException("Informe o motivo da recusa.");
                }
                req.rejectFinancial(notes, operator.fullName());
                requestRepository.save(req);
                auditService.record(
                        "FINANCIAL_REVIEW_REJECT",
                        "TICKET_REQUEST",
                        req.getId().toString(),
                        Map.of("notes", notes.trim())
                );
            }
        } else {
            throw new BusinessException("Esta solicitação não está aguardando deliberação financeira.");
        }

        return toRequestView(req, new HashMap<>(), new HashMap<>());
    }

    @Transactional
    public TicketRequestView submitRetentionDecision(UUID requestId,
                                                     boolean retained,
                                                     DiscountType discountType,
                                                     BigDecimal discountValue,
                                                     String notes) {
        UserLookupApi.OperatorInfo operator = requireCurrentOperator();
        TicketRequest req = findRequestOrThrow(requestId);
        ensureStageOperatorPermission(operator, req, Department.RETENCAO);

        if (req.getRequestType() != TicketRequestType.CANCELLATION
                || req.getStageStatus() != TicketRequestStage.OPEN) {
            throw new BusinessException("Esta solicitação não está aberta para tratativa de retenção.");
        }
        if (notes == null || notes.isBlank()) {
            throw new BusinessException("Informe o resumo da tratativa de retenção.");
        }

        if (retained) {
            BigDecimal normalizedDiscount = null;
            if (discountType != null && discountValue != null && discountValue.compareTo(BigDecimal.ZERO) > 0) {
                validateDiscountParameters(discountType, discountValue);
                normalizedDiscount = discountValue.setScale(2, RoundingMode.HALF_UP);
            }
            req.resolveRetention(true, normalizedDiscount != null ? discountType : null, normalizedDiscount, notes, operator.fullName());
            requestRepository.save(req);

            if (normalizedDiscount != null) {
                eventPublisher.publishEvent(new DiscountGrantCommandEvent(
                        req.getContractId(),
                        req.getId(),
                        discountType,
                        normalizedDiscount,
                        "Desconto de retenção: " + notes.trim(),
                        operator.email()
                ));
            }
            auditService.record(
                    "RETENTION_SAVED",
                    "TICKET_REQUEST",
                    req.getId().toString(),
                    Map.of("notes", notes.trim(), "hasDiscount", normalizedDiscount != null)
            );
        } else {
            req.resolveRetention(false, null, null, notes, operator.fullName());
            requestRepository.save(req);
            eventPublisher.publishEvent(new ContractRetentionCancellationConfirmedEvent(
                    req.getContractId(),
                    req.getCreatedAt(),
                    notes.trim()
            ));
            auditService.record(
                    "RETENTION_CANCEL_CONFIRMED",
                    "TICKET_REQUEST",
                    req.getId().toString(),
                    Map.of("contractId", req.getContractId().toString(), "notes", notes.trim())
            );
        }

        return toRequestView(req, new HashMap<>(), new HashMap<>());
    }

    private List<TicketRequest> dispatchRequests(SupportTicket ticket, List<DispatchRequestSpec> specs) {
        if (specs == null || specs.isEmpty()) {
            return List.of();
        }
        List<TicketRequest> created = new ArrayList<>();
        for (DispatchRequestSpec spec : specs) {
            if (spec.requesterNotes() == null || spec.requesterNotes().isBlank()) {
                throw new BusinessException("Informe a descrição/motivo do encaminhamento.");
            }
            if (spec.requestedBillingDay() != null
                    && (spec.requestedBillingDay() < 1 || spec.requestedBillingDay() > 28)) {
                throw new BusinessException("Dia de vencimento solicitado deve estar entre 1 e 28.");
            }
            UserLookupApi.OperatorInfo assignee = resolveAssignee(spec.assignedUserId());

            Department targetDept;
            TicketRequestStage stage;
            switch (spec.requestType()) {
                case DISCOUNT -> {
                    // Fluxo obrigatório: passa pelo Parecer Técnico antes do Financeiro
                    targetDept = Department.TECNICO;
                    stage = TicketRequestStage.PENDING_TECH_OPINION;
                }
                case TECH_VISIT, TECH_OPINION -> {
                    targetDept = spec.targetDepartment() != null ? spec.targetDepartment() : Department.TECNICO;
                    stage = TicketRequestStage.OPEN;
                }
                case FINANCIAL_REVIEW -> {
                    targetDept = spec.targetDepartment() != null ? spec.targetDepartment() : Department.FINANCEIRO;
                    stage = TicketRequestStage.OPEN;
                }
                case CANCELLATION -> {
                    targetDept = spec.targetDepartment() != null ? spec.targetDepartment() : Department.RETENCAO;
                    stage = TicketRequestStage.OPEN;
                }
                default -> throw new BusinessException("Tipo de encaminhamento não suportado.");
            }

            TicketRequest entity = new TicketRequest(
                    UUID.randomUUID(),
                    ticket.getId(),
                    ticket.getCustomerId(),
                    ticket.getContractId(),
                    spec.requestType(),
                    stage,
                    targetDept,
                    assignee != null ? assignee.id() : null,
                    assignee != null ? assignee.fullName() : null,
                    spec.requesterNotes(),
                    spec.requestedBillingDay()
            );
            requestRepository.save(entity);
            created.add(entity);
            publishDispatchEvent(entity);
        }
        return created;
    }

    private void publishDispatchEvent(TicketRequest entity) {
        switch (entity.getRequestType()) {
            case DISCOUNT -> eventPublisher.publishEvent(new DiscountRequestedEvent(
                    entity.getId(),
                    entity.getTicketId(),
                    entity.getContractId(),
                    entity.getCustomerId(),
                    entity.getTargetDepartment(),
                    entity.getAssignedUserId(),
                    entity.getRequesterNotes()
            ));
            case TECH_VISIT -> eventPublisher.publishEvent(new TechVisitRequestedEvent(
                    entity.getId(),
                    entity.getTicketId(),
                    entity.getContractId(),
                    entity.getTargetDepartment(),
                    entity.getAssignedUserId(),
                    entity.getRequesterNotes()
            ));
            case TECH_OPINION -> eventPublisher.publishEvent(new TechOpinionRequestedEvent(
                    entity.getId(),
                    entity.getTicketId(),
                    entity.getContractId(),
                    entity.getTargetDepartment(),
                    entity.getAssignedUserId(),
                    entity.getRequesterNotes()
            ));
            case FINANCIAL_REVIEW -> eventPublisher.publishEvent(new FinancialReviewRequestedEvent(
                    entity.getId(),
                    entity.getTicketId(),
                    entity.getContractId(),
                    entity.getTargetDepartment(),
                    entity.getAssignedUserId(),
                    entity.getRequestedBillingDay(),
                    entity.getRequesterNotes()
            ));
            case CANCELLATION -> eventPublisher.publishEvent(new CancellationRetentionRequestedEvent(
                    entity.getId(),
                    entity.getTicketId(),
                    entity.getContractId(),
                    entity.getTargetDepartment(),
                    entity.getAssignedUserId(),
                    entity.getRequesterNotes()
            ));
        }
    }

    private UserLookupApi.OperatorInfo requireCurrentOperator() {
        ActorContext.ActorInfo actor = actorContext.currentActor();
        if (actor.userId() == null) {
            throw new AccessDeniedException("Operador não autenticado.");
        }
        return userLookupApi.findActiveOperator(actor.userId())
                .orElseThrow(() -> new AccessDeniedException("Operador inativo ou não encontrado."));
    }

    private UserLookupApi.OperatorInfo resolveAssignee(UUID assignedUserId) {
        if (assignedUserId == null) {
            return null;
        }
        return userLookupApi.findActiveOperator(assignedUserId)
                .orElseThrow(() -> new BusinessException("Usuário selecionado para direcionamento não está ativo."));
    }

    private static void ensureStageOperatorPermission(UserLookupApi.OperatorInfo operator,
                                                    TicketRequest req,
                                                    Department requiredDept) {
        if (operator.role() == UserRole.ADMIN) {
            return;
        }
        if (operator.departments().contains(requiredDept)) {
            return;
        }
        if (operator.id().equals(req.getAssignedUserId())) {
            return;
        }
        throw new AccessDeniedException("Ação restrita ao setor " + requiredDept.name() + ".");
    }

    private static void validateDiscountParameters(DiscountType type, BigDecimal value) {
        if (type == null || value == null || value.compareTo(BigDecimal.ZERO) <= 0) {
            throw new BusinessException("Informe o tipo e um valor positivo para o desconto.");
        }
        if (type == DiscountType.PERCENTAGE && value.compareTo(new BigDecimal("100.00")) > 0) {
            throw new BusinessException("Desconto percentual deve ser de até 100%.");
        }
    }

    private TicketRequest findRequestOrThrow(UUID id) {
        return requestRepository.findById(id)
                .orElseThrow(() -> new ResourceNotFoundException("Solicitação não encontrada."));
    }

    private SupportTicketView toTicketView(SupportTicket t,
                                           List<TicketRequest> reqs,
                                           Map<UUID, ContractManagementApi.ContractSupportView> contractCache,
                                           Map<UUID, String> networkEventTitleCache) {
        ContractManagementApi.ContractSupportView c = contractCache.computeIfAbsent(
                t.getContractId(),
                contractManagementApi::requireContractForSupport
        );
        List<TicketRequestView> reqViews = reqs.stream()
                .map(r -> toRequestView(r, contractCache, networkEventTitleCache))
                .toList();
        return new SupportTicketView(
                t.getId(),
                t.getCustomerId(),
                t.getContractId(),
                c.customerName(),
                c.planName(),
                c.installationAddressSummary(),
                t.getSubject(),
                t.getCustomerReport(),
                t.getResolutionNotes(),
                t.getStatus(),
                t.getOpenedByName(),
                t.getClosedAt(),
                t.getCreatedAt(),
                reqViews
        );
    }

    private TicketRequestView toRequestView(TicketRequest r,
                                            Map<UUID, ContractManagementApi.ContractSupportView> contractCache,
                                            Map<UUID, String> networkEventTitleCache) {
        ContractManagementApi.ContractSupportView c = contractCache.computeIfAbsent(
                r.getContractId(),
                contractManagementApi::requireContractForSupport
        );
        String eventTitle = null;
        if (r.getNetworkEventId() != null) {
            eventTitle = networkEventTitleCache.computeIfAbsent(
                    r.getNetworkEventId(),
                    id -> networkEventLookupApi.findEvent(id)
                            .map(NetworkEventLookupApi.NetworkEventSummary::title)
                            .orElse(null)
            );
        }
        return new TicketRequestView(
                r.getId(),
                r.getVersion(),
                r.getTicketId(),
                r.getCustomerId(),
                r.getContractId(),
                c.customerName(),
                c.planName(),
                c.billingDay(),
                c.installationAddressSummary(),
                c.latitude(),
                c.longitude(),
                r.getRequestType(),
                r.getStageStatus(),
                r.getTargetDepartment(),
                r.getAssignedUserId(),
                r.getAssignedUserName(),
                r.getRequesterNotes(),
                r.getRequestedBillingDay(),
                r.getNetworkEventId(),
                eventTitle,
                r.getTechnicalOpinion(),
                r.getTechnicalReviewerName(),
                r.getTechnicalReviewedAt(),
                r.getFinancialDecisionNotes(),
                r.getDiscountType(),
                r.getDiscountValue(),
                r.getResolvedByName(),
                r.getResolvedAt(),
                r.getCreatedAt()
        );
    }
}
