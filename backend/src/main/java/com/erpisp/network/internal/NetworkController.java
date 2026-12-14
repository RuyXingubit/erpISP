package com.erpisp.network.internal;

import com.erpisp.network.AuthMode;
import com.erpisp.network.NetworkEventStatus;
import jakarta.validation.Valid;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.*;

import java.time.Instant;
import java.util.List;
import java.util.UUID;

@RestController
@RequestMapping("/api/network")
public class NetworkController {

    private final NetworkService networkService;

    public NetworkController(NetworkService networkService) {
        this.networkService = networkService;
    }

    public record CreateNasRequest(
            @NotBlank String name,
            @NotBlank String ipAddress,
            @NotBlank String secret,
            Integer coaPort,
            String nasType,
            String description
    ) {}

    public record UpdateNasRequest(
            @NotBlank String name,
            String secret,
            Integer coaPort,
            String nasType,
            String description,
            boolean active
    ) {}

    public record UpsertCredentialRequest(
            @NotNull AuthMode authMode,
            @NotBlank String username,
            String password,
            String staticIpv4,
            boolean enabled
    ) {}

    public record DisconnectRequest(@NotBlank String username) {}

    public record CreateNetworkEventRequest(
            @NotBlank(message = "Informe o título do evento") String title,
            String description,
            String affectedTarget,
            Instant startedAt,
            Instant resolvedAt,
            String source,
            String externalRef
    ) {}

    public record ResolveNetworkEventRequest(Instant resolvedAt) {}

    @GetMapping("/nas")
    @PreAuthorize("hasAnyRole('ADMIN', 'SUPORTE') or hasAuthority('DEPT_TECNICO')")
    public List<NetworkService.NasView> listNas() {
        return networkService.listNasDevices();
    }

    @PostMapping("/nas")
    @ResponseStatus(HttpStatus.CREATED)
    @PreAuthorize("hasRole('ADMIN')")
    public NetworkService.NasView createNas(@Valid @RequestBody CreateNasRequest request) {
        return networkService.createNas(
                request.name(),
                request.ipAddress(),
                request.secret(),
                request.coaPort(),
                request.nasType(),
                request.description()
        );
    }

    @PutMapping("/nas/{id}")
    @PreAuthorize("hasRole('ADMIN')")
    public NetworkService.NasView updateNas(@PathVariable UUID id,
                                            @Valid @RequestBody UpdateNasRequest request) {
        return networkService.updateNas(
                id,
                request.name(),
                request.secret(),
                request.coaPort(),
                request.nasType(),
                request.description(),
                request.active()
        );
    }

    @GetMapping("/contracts/{contractId}/credential")
    public ResponseEntity<NetworkService.CredentialView> getCredential(@PathVariable UUID contractId) {
        return networkService.findCredentialByContract(contractId)
                .map(ResponseEntity::ok)
                .orElseGet(() -> ResponseEntity.noContent().build());
    }

    @PutMapping("/contracts/{contractId}/credential")
    @PreAuthorize("hasAnyRole('ADMIN', 'SUPORTE') or hasAuthority('DEPT_TECNICO')")
    public NetworkService.CredentialView upsertCredential(@PathVariable UUID contractId,
                                                          @Valid @RequestBody UpsertCredentialRequest request) {
        return networkService.upsertCredential(
                contractId,
                request.authMode(),
                request.username(),
                request.password(),
                request.staticIpv4(),
                request.enabled()
        );
    }

    @GetMapping("/sessions")
    public List<RadiusSqlRepository.ActiveRadiusSession> listSessions(
            @RequestParam(required = false) String username
    ) {
        return networkService.listActiveSessions(username);
    }

    @GetMapping("/post-auth")
    public List<RadiusSqlRepository.RadiusPostAuthEntry> listPostAuth(
            @RequestParam(required = false) String username
    ) {
        return networkService.listRecentPostAuth(username);
    }

    @PostMapping("/sessions/disconnect")
    @PreAuthorize("hasAnyRole('ADMIN', 'SUPORTE') or hasAuthority('DEPT_TECNICO')")
    public NetworkService.DisconnectSummary disconnect(@Valid @RequestBody DisconnectRequest request) {
        return networkService.disconnectUserSessions(request.username());
    }

    @GetMapping("/events")
    public List<NetworkService.NetworkEventView> listEvents(
            @RequestParam(required = false) NetworkEventStatus status
    ) {
        return networkService.listNetworkEvents(status);
    }

    @PostMapping("/events")
    @ResponseStatus(HttpStatus.CREATED)
    @PreAuthorize("hasAnyRole('ADMIN', 'SUPORTE') or hasAuthority('DEPT_TECNICO')")
    public NetworkService.NetworkEventView createEvent(@Valid @RequestBody CreateNetworkEventRequest request) {
        return networkService.createNetworkEvent(
                request.title(),
                request.description(),
                request.affectedTarget(),
                request.startedAt(),
                request.resolvedAt(),
                request.source(),
                request.externalRef()
        );
    }

    @PostMapping("/events/{id}/resolve")
    @PreAuthorize("hasAnyRole('ADMIN', 'SUPORTE') or hasAuthority('DEPT_TECNICO')")
    public NetworkService.NetworkEventView resolveEvent(
            @PathVariable UUID id,
            @RequestBody(required = false) ResolveNetworkEventRequest request
    ) {
        return networkService.resolveNetworkEvent(id, request != null ? request.resolvedAt() : null);
    }

    @PostMapping("/check-first-connections")
    @PreAuthorize("hasAnyRole('ADMIN', 'SUPORTE') or hasAuthority('DEPT_TECNICO')")
    public NetworkService.FirstConnectionSweepSummary checkFirstConnections() {
        return networkService.detectFirstConnections();
    }
}
