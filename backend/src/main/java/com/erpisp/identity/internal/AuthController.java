package com.erpisp.identity.internal;

import com.erpisp.identity.UserLookupApi;
import com.erpisp.identity.UserRole;
import com.erpisp.shared.Department;
import jakarta.validation.Valid;
import jakarta.validation.constraints.Email;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Size;
import org.springframework.http.HttpStatus;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.web.bind.annotation.*;

import java.util.List;
import java.util.UUID;

@RestController
@RequestMapping("/api")
public class AuthController {

    private final IdentityService identityService;

    public AuthController(IdentityService identityService) {
        this.identityService = identityService;
    }

    public record InitialSetupRequest(
            @NotBlank(message = "Informe o Token de Instalação") String setupToken,
            @NotBlank(message = "Informe o nome do provedor") @Size(max = 120) String providerName,
            boolean logoOnlyHeader,
            String lightLogoBase64,
            String darkLogoBase64,
            @NotBlank(message = "Informe o nome do administrador") String fullName,
            @NotBlank @Email String email,
            @NotBlank @Size(min = 10, message = "A senha deve ter no mínimo 10 caracteres") String password
    ) {}

    public record LoginRequest(
            @NotBlank @Email String email,
            @NotBlank String password
    ) {}

    public record ChangePasswordRequest(
            @NotBlank String currentPassword,
            @NotBlank @Size(min = 8, message = "A nova senha deve ter no mínimo 8 caracteres") String newPassword
    ) {}

    public record CreateUserRequest(
            @NotBlank @Email String email,
            @NotBlank @Size(min = 8, message = "A senha deve ter no mínimo 8 caracteres") String password,
            @NotBlank String fullName,
            @NotNull UserRole role,
            List<Department> departments
    ) {}

    public record UpdateUserStatusRequest(boolean active) {}
    public record UpdateUserDepartmentsRequest(@NotNull List<Department> departments) {}
    public record AdminResetPasswordRequest(
            @NotBlank @Size(min = 8, message = "A nova senha deve ter no mínimo 8 caracteres") String newPassword
    ) {}

    @GetMapping("/auth/setup-status")
    public IdentityService.SetupStatusResponse setupStatus() {
        return identityService.getSetupStatus();
    }

    @PostMapping("/auth/setup")
    @ResponseStatus(HttpStatus.CREATED)
    public IdentityService.LoginResult completeSetup(@Valid @RequestBody InitialSetupRequest request) {
        return identityService.completeInitialSetup(
                request.setupToken(),
                request.providerName(),
                request.logoOnlyHeader(),
                request.lightLogoBase64(),
                request.darkLogoBase64(),
                request.fullName(),
                request.email(),
                request.password()
        );
    }

    @PostMapping("/auth/login")
    public IdentityService.LoginResult login(@Valid @RequestBody LoginRequest request) {
        return identityService.authenticate(request.email(), request.password());
    }

    @PostMapping("/auth/change-password")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public void changePassword(@AuthenticationPrincipal Jwt jwt,
                               @Valid @RequestBody ChangePasswordRequest request) {
        identityService.changeOwnPassword(
                UUID.fromString(jwt.getSubject()),
                request.currentPassword(),
                request.newPassword()
        );
    }

    @GetMapping("/auth/me")
    public IdentityService.UserSummary me(@AuthenticationPrincipal Jwt jwt) {
        return identityService.findById(UUID.fromString(jwt.getSubject()));
    }

    @GetMapping("/users")
    @PreAuthorize("hasRole('ADMIN')")
    public List<IdentityService.UserSummary> listUsers() {
        return identityService.listAll();
    }

    @GetMapping("/users/assignable")
    public List<UserLookupApi.OperatorInfo> listAssignable() {
        return identityService.listActiveOperators();
    }

    @PostMapping("/users")
    @ResponseStatus(HttpStatus.CREATED)
    @PreAuthorize("hasRole('ADMIN')")
    public IdentityService.UserSummary createUser(@Valid @RequestBody CreateUserRequest request) {
        return identityService.createUser(
                request.email(),
                request.password(),
                request.fullName(),
                request.role(),
                request.departments()
        );
    }

    @PatchMapping("/users/{id}/departments")
    @PreAuthorize("hasRole('ADMIN')")
    public IdentityService.UserSummary updateDepartments(
            @PathVariable UUID id,
            @Valid @RequestBody UpdateUserDepartmentsRequest request
    ) {
        return identityService.updateDepartments(id, request.departments());
    }

    @PatchMapping("/users/{id}/status")
    @PreAuthorize("hasRole('ADMIN')")
    public IdentityService.UserSummary updateStatus(
            @PathVariable UUID id,
            @RequestBody UpdateUserStatusRequest request
    ) {
        return identityService.updateStatus(id, request.active());
    }

    @PostMapping("/users/{id}/reset-password")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    @PreAuthorize("hasRole('ADMIN')")
    public void resetPassword(
            @PathVariable UUID id,
            @Valid @RequestBody AdminResetPasswordRequest request
    ) {
        identityService.resetUserPasswordByAdmin(id, request.newPassword());
    }
}
