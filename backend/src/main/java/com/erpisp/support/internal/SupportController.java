package com.erpisp.support.internal;

import com.erpisp.billing.DiscountType;
import com.erpisp.shared.Department;
import com.erpisp.support.TicketRequestStage;
import com.erpisp.support.TicketRequestType;
import com.erpisp.support.TicketStatus;
import jakarta.validation.Valid;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import org.springframework.http.HttpStatus;
import org.springframework.web.bind.annotation.*;

import java.math.BigDecimal;
import java.util.List;
import java.util.UUID;

@RestController
@RequestMapping("/api/support")
public class SupportController {

    private final SupportService supportService;

    public SupportController(SupportService supportService) {
        this.supportService = supportService;
    }

    public record DispatchRequestInput(
            @NotNull TicketRequestType requestType,
            Department targetDepartment,
            UUID assignedUserId,
            @Min(1) @Max(28) Short requestedBillingDay,
            @NotBlank(message = "Informe a descrição do pedido") String requesterNotes
    ) {}

    public record CreateTicketRequest(
            @NotNull UUID contractId,
            @NotBlank(message = "Informe o assunto") String subject,
            @NotBlank(message = "Informe o relato do cliente") String customerReport,
            String resolutionNotes,
            boolean closeImmediately,
            @Valid List<DispatchRequestInput> requests
    ) {}

    public record CloseTicketRequest(
            String resolutionNotes,
            @Valid List<DispatchRequestInput> requests
    ) {}

    public record ReassignRequestBody(
            Department targetDepartment,
            UUID assignedUserId
    ) {}

    public record TechnicalReviewRequest(
            UUID networkEventId,
            @NotBlank(message = "Informe o parecer ou laudo técnico") String technicalOpinion
    ) {}

    public record FinancialDecisionRequest(
            boolean approved,
            DiscountType discountType,
            BigDecimal discountValue,
            @Min(1) @Max(28) Short newBillingDay,
            String notes
    ) {}

    public record RetentionDecisionRequest(
            boolean retained,
            DiscountType discountType,
            BigDecimal discountValue,
            @NotBlank(message = "Informe o resumo da tratativa de retenção") String notes
    ) {}

    @GetMapping("/tickets")
    public List<SupportService.SupportTicketView> listTickets(
            @RequestParam(required = false) UUID contractId,
            @RequestParam(required = false) TicketStatus status
    ) {
        return supportService.listTickets(contractId, status);
    }

    @PostMapping("/tickets")
    @ResponseStatus(HttpStatus.CREATED)
    public SupportService.SupportTicketView createTicket(@Valid @RequestBody CreateTicketRequest request) {
        return supportService.createTicket(
                request.contractId(),
                request.subject(),
                request.customerReport(),
                request.resolutionNotes(),
                request.closeImmediately(),
                mapSpecs(request.requests())
        );
    }

    @PostMapping("/tickets/{id}/close")
    public SupportService.SupportTicketView closeTicket(
            @PathVariable UUID id,
            @Valid @RequestBody(required = false) CloseTicketRequest request
    ) {
        return supportService.closeTicket(
                id,
                request != null ? request.resolutionNotes() : null,
                request != null ? mapSpecs(request.requests()) : List.of()
        );
    }

    @GetMapping("/requests")
    public List<SupportService.TicketRequestView> listRequests(
            @RequestParam(required = false) Department department,
            @RequestParam(required = false) TicketRequestType requestType,
            @RequestParam(required = false) TicketRequestStage stageStatus,
            @RequestParam(defaultValue = "false") boolean pendingOnly
    ) {
        return supportService.listRequests(department, requestType, stageStatus, pendingOnly);
    }

    @PostMapping("/requests/{id}/claim")
    public SupportService.TicketRequestView claimRequest(@PathVariable UUID id) {
        return supportService.claimRequest(id);
    }

    @PostMapping("/requests/{id}/reassign")
    public SupportService.TicketRequestView reassignRequest(
            @PathVariable UUID id,
            @RequestBody(required = false) ReassignRequestBody request
    ) {
        return supportService.reassignRequest(
                id,
                request != null ? request.targetDepartment() : null,
                request != null ? request.assignedUserId() : null
        );
    }

    @PostMapping("/requests/{id}/technical-review")
    public SupportService.TicketRequestView submitTechnicalReview(
            @PathVariable UUID id,
            @Valid @RequestBody TechnicalReviewRequest request
    ) {
        return supportService.submitTechnicalReview(
                id,
                request.networkEventId(),
                request.technicalOpinion()
        );
    }

    @PostMapping("/requests/{id}/financial-decision")
    public SupportService.TicketRequestView submitFinancialDecision(
            @PathVariable UUID id,
            @Valid @RequestBody FinancialDecisionRequest request
    ) {
        return supportService.submitFinancialDecision(
                id,
                request.approved(),
                request.discountType(),
                request.discountValue(),
                request.newBillingDay(),
                request.notes()
        );
    }

    @PostMapping("/requests/{id}/retention-decision")
    public SupportService.TicketRequestView submitRetentionDecision(
            @PathVariable UUID id,
            @Valid @RequestBody RetentionDecisionRequest request
    ) {
        return supportService.submitRetentionDecision(
                id,
                request.retained(),
                request.discountType(),
                request.discountValue(),
                request.notes()
        );
    }

    private static List<SupportService.DispatchRequestSpec> mapSpecs(List<DispatchRequestInput> inputs) {
        if (inputs == null || inputs.isEmpty()) {
            return List.of();
        }
        return inputs.stream()
                .map(i -> new SupportService.DispatchRequestSpec(
                        i.requestType(),
                        i.targetDepartment(),
                        i.assignedUserId(),
                        i.requestedBillingDay(),
                        i.requesterNotes()
                ))
                .toList();
    }
}
