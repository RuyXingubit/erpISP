package com.erpisp.contracts.internal;

import com.erpisp.contracts.BillingCycleMode;
import com.erpisp.contracts.BillingTiming;
import com.erpisp.contracts.ContractStatus;
import com.erpisp.contracts.RadiusAttributeSpec;
import jakarta.validation.Valid;
import jakarta.validation.constraints.*;
import org.springframework.http.HttpStatus;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.*;

import java.math.BigDecimal;
import java.time.LocalDate;
import java.util.List;
import java.util.UUID;

@RestController
@RequestMapping("/api")
public class PlanAndContractController {

    private final ContractService contractService;

    public PlanAndContractController(ContractService contractService) {
        this.contractService = contractService;
    }

    public record CreatePlanRequest(
            @NotBlank String code,
            @NotBlank String name,
            @Min(1) int downloadKbps,
            @Min(1) int uploadKbps,
            @NotNull @DecimalMin("0.00") BigDecimal monthlyPrice,
            List<RadiusAttributeSpec> radiusAttributes
    ) {}

    public record UpdatePlanRequest(
            @NotBlank String name,
            @Min(1) int downloadKbps,
            @Min(1) int uploadKbps,
            @NotNull @DecimalMin("0.00") BigDecimal monthlyPrice,
            boolean active,
            List<RadiusAttributeSpec> radiusAttributes
    ) {}

    public record CreateContractRequest(
            @NotNull UUID customerId,
            @NotNull UUID installationAddressId,
            @NotNull UUID planId,
            @Min(1) @Max(28) short billingDay,
            @Min(0) @Max(90) short daysToBlockAfterDue,
            BillingTiming billingTiming,
            BillingCycleMode billingCycleMode,
            LocalDate startDate,
            boolean activateImmediately
    ) {}

    public record ReasonRequest(@NotBlank(message = "Informe o motivo para registro na auditoria") String reason) {}
    public record ChangePlanRequest(@NotNull UUID planId) {}

    @GetMapping("/plans")
    public List<ContractService.PlanView> listPlans() {
        return contractService.listPlans();
    }

    @PostMapping("/plans")
    @ResponseStatus(HttpStatus.CREATED)
    @PreAuthorize("hasRole('ADMIN')")
    public ContractService.PlanView createPlan(@Valid @RequestBody CreatePlanRequest request) {
        return contractService.createPlan(
                request.code(),
                request.name(),
                request.downloadKbps(),
                request.uploadKbps(),
                request.monthlyPrice(),
                request.radiusAttributes()
        );
    }

    @PutMapping("/plans/{id}")
    @PreAuthorize("hasRole('ADMIN')")
    public ContractService.PlanView updatePlan(@PathVariable UUID id,
                                               @Valid @RequestBody UpdatePlanRequest request) {
        return contractService.updatePlan(
                id,
                request.name(),
                request.downloadKbps(),
                request.uploadKbps(),
                request.monthlyPrice(),
                request.active(),
                request.radiusAttributes()
        );
    }

    public record UpdateRadiusAttributesRequest(List<RadiusAttributeSpec> radiusAttributes) {}

    @PutMapping("/plans/{id}/radius-attributes")
    @PreAuthorize("hasRole('ADMIN')")
    public ContractService.PlanView updatePlanRadiusAttributes(
            @PathVariable UUID id,
            @RequestBody UpdateRadiusAttributesRequest request
    ) {
        return contractService.updatePlanRadiusAttributes(id, request.radiusAttributes());
    }

    @GetMapping("/contracts")
    public List<ContractService.ContractView> listContracts(
            @RequestParam(required = false) UUID customerId,
            @RequestParam(required = false) ContractStatus status
    ) {
        return contractService.listContracts(customerId, status);
    }

    @GetMapping("/contracts/{id}")
    public ContractService.ContractView getContract(@PathVariable UUID id) {
        return contractService.getContract(id);
    }

    @PostMapping("/contracts")
    @ResponseStatus(HttpStatus.CREATED)
    public ContractService.ContractView createContract(@Valid @RequestBody CreateContractRequest request) {
        return contractService.createContract(
                request.customerId(),
                request.installationAddressId(),
                request.planId(),
                request.billingDay(),
                request.daysToBlockAfterDue(),
                request.billingTiming(),
                request.billingCycleMode(),
                request.startDate(),
                request.activateImmediately()
        );
    }

    @PostMapping("/contracts/{id}/activate")
    public ContractService.ContractView activate(@PathVariable UUID id) {
        return contractService.activateContract(id);
    }

    @PostMapping("/contracts/{id}/block")
    @PreAuthorize("hasAnyRole('ADMIN', 'FINANCEIRO') or hasAuthority('DEPT_FINANCEIRO')")
    public ContractService.ContractView block(@PathVariable UUID id,
                                              @Valid @RequestBody ReasonRequest request) {
        return contractService.manualBlock(id, request.reason());
    }

    @PostMapping("/contracts/{id}/unblock")
    @PreAuthorize("hasAnyRole('ADMIN', 'FINANCEIRO') or hasAuthority('DEPT_FINANCEIRO')")
    public ContractService.ContractView unblock(@PathVariable UUID id,
                                                @Valid @RequestBody ReasonRequest request) {
        return contractService.manualUnblock(id, request.reason());
    }

    @PostMapping("/contracts/{id}/cancel")
    @PreAuthorize("hasAnyRole('ADMIN', 'FINANCEIRO') or hasAuthority('DEPT_FINANCEIRO')")
    public ContractService.ContractView cancel(@PathVariable UUID id,
                                               @Valid @RequestBody ReasonRequest request) {
        return contractService.cancelContract(id, request.reason());
    }

    @PutMapping("/contracts/{id}/plan")
    @PreAuthorize("hasAnyRole('ADMIN', 'FINANCEIRO') or hasAuthority('DEPT_FINANCEIRO')")
    public ContractService.ContractView changePlan(@PathVariable UUID id,
                                                   @Valid @RequestBody ChangePlanRequest request) {
        return contractService.changePlan(id, request.planId());
    }
}
