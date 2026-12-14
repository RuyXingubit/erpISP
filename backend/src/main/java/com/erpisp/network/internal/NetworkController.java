package com.erpisp.network.internal;

import com.erpisp.network.AuthMode;
import jakarta.validation.Valid;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.*;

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

    @GetMapping("/nas")
    @PreAuthorize("hasAnyRole('ADMIN', 'SUPORTE')")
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
    @PreAuthorize("hasAnyRole('ADMIN', 'SUPORTE')")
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
    @PreAuthorize("hasAnyRole('ADMIN', 'SUPORTE')")
    public NetworkService.DisconnectSummary disconnect(@Valid @RequestBody DisconnectRequest request) {
        return networkService.disconnectUserSessions(request.username());
    }
}
