package com.erpisp.identity.internal;

import com.erpisp.identity.UserLookupApi;
import com.erpisp.identity.UserRole;
import com.erpisp.settings.ProviderBrandingApi;
import com.erpisp.shared.ActorContext;
import com.erpisp.shared.AuditService;
import com.erpisp.shared.BusinessException;
import com.erpisp.shared.Department;
import com.erpisp.shared.ResourceNotFoundException;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.security.authentication.BadCredentialsException;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.security.oauth2.jose.jws.MacAlgorithm;
import org.springframework.security.oauth2.jwt.JwsHeader;
import org.springframework.security.oauth2.jwt.JwtClaimsSet;
import org.springframework.security.oauth2.jwt.JwtEncoder;
import org.springframework.security.oauth2.jwt.JwtEncoderParameters;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.Duration;
import java.time.Instant;
import java.util.Comparator;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.UUID;

@Service
public class IdentityService implements UserLookupApi {

    private final AppUserRepository userRepository;
    private final PasswordEncoder passwordEncoder;
    private final JwtEncoder jwtEncoder;
    private final LoginRateLimiter rateLimiter;
    private final InitialSetupTokenManager setupTokenManager;
    private final ProviderBrandingApi providerBrandingApi;
    private final ActorContext actorContext;
    private final AuditService auditService;
    private final long jwtExpirationMinutes;

    public IdentityService(
            AppUserRepository userRepository,
            PasswordEncoder passwordEncoder,
            JwtEncoder jwtEncoder,
            LoginRateLimiter rateLimiter,
            InitialSetupTokenManager setupTokenManager,
            ProviderBrandingApi providerBrandingApi,
            ActorContext actorContext,
            AuditService auditService,
            @Value("${erp.security.jwt-expiration-minutes:480}") long jwtExpirationMinutes
    ) {
        this.userRepository = userRepository;
        this.passwordEncoder = passwordEncoder;
        this.jwtEncoder = jwtEncoder;
        this.rateLimiter = rateLimiter;
        this.setupTokenManager = setupTokenManager;
        this.providerBrandingApi = providerBrandingApi;
        this.actorContext = actorContext;
        this.auditService = auditService;
        this.jwtExpirationMinutes = jwtExpirationMinutes;
    }

    public record SetupStatusResponse(boolean setupRequired) {}
    public record LoginResult(String accessToken, Instant expiresAt, UserSummary user) {}
    public record UserSummary(
            UUID id,
            String email,
            String fullName,
            UserRole role,
            List<Department> departments,
            boolean active,
            Instant createdAt
    ) {}

    @Transactional(readOnly = true)
    public SetupStatusResponse getSetupStatus() {
        return new SetupStatusResponse(userRepository.count() == 0);
    }

    @Transactional
    public synchronized LoginResult completeInitialSetup(String setupToken,
                                                         String providerName,
                                                         boolean logoOnlyHeader,
                                                         String lightLogoBase64,
                                                         String darkLogoBase64,
                                                         String fullName,
                                                         String email,
                                                         String rawPassword) {
        String clientIp = actorContext.resolveClientIp();
        rateLimiter.checkAllowed(clientIp);

        if (userRepository.count() > 0) {
            setupTokenManager.invalidate();
            throw new BusinessException("O setup inicial deste servidor já foi concluído.");
        }

        if (!setupTokenManager.verifyConstantTime(setupToken)) {
            rateLimiter.recordFailure(clientIp);
            throw new BadCredentialsException("Token de instalação inválido. Consulte os logs do container backend.");
        }

        providerBrandingApi.initializeFromSetup(providerName, logoOnlyHeader, lightLogoBase64, darkLogoBase64);

        AppUser admin = new AppUser(
                UUID.randomUUID(),
                email,
                passwordEncoder.encode(rawPassword),
                fullName,
                UserRole.ADMIN,
                List.of(Department.values())
        );
        userRepository.save(admin);
        setupTokenManager.invalidate();
        rateLimiter.reset(clientIp);

        auditService.recordAs(
                new ActorContext.ActorInfo(admin.getId(), admin.getEmail(), clientIp),
                "INITIAL_ADMIN_SETUP",
                "USER",
                admin.getId().toString(),
                Map.of("email", admin.getEmail(), "providerName", providerName.trim())
        );

        return issueTokenForUser(admin);
    }

    @Transactional
    public LoginResult authenticate(String email, String rawPassword) {
        String clientIp = actorContext.resolveClientIp();
        rateLimiter.checkAllowed(clientIp);

        if (userRepository.count() == 0) {
            throw new BusinessException("O sistema ainda não foi inicializado. Conclua o Setup Inicial primeiro.");
        }

        AppUser user = userRepository.findByEmailIgnoreCase(email == null ? "" : email.trim())
                .orElse(null);

        if (user == null || !user.isActive() || !passwordEncoder.matches(rawPassword, user.getPasswordHash())) {
            rateLimiter.recordFailure(clientIp);
            throw new BadCredentialsException("Credenciais inválidas ou usuário inativo.");
        }

        rateLimiter.reset(clientIp);
        auditService.recordAs(
                new ActorContext.ActorInfo(user.getId(), user.getEmail(), clientIp),
                "USER_LOGIN",
                "USER",
                user.getId().toString(),
                Map.of("role", user.getRole().name())
        );

        return issueTokenForUser(user);
    }

    @Transactional
    public void changeOwnPassword(UUID userId, String currentPassword, String newPassword) {
        AppUser user = userRepository.findById(userId)
                .orElseThrow(() -> new ResourceNotFoundException("Usuário não encontrado."));
        if (!passwordEncoder.matches(currentPassword, user.getPasswordHash())) {
            throw new BadCredentialsException("A senha atual informada está incorreta.");
        }
        user.setPasswordHash(passwordEncoder.encode(newPassword));
        userRepository.save(user);
        auditService.record(
                "USER_PASSWORD_CHANGE",
                "USER",
                user.getId().toString(),
                Map.of("email", user.getEmail())
        );
    }

    @Transactional
    public void resetUserPasswordByAdmin(UUID userId, String newPassword) {
        AppUser user = userRepository.findById(userId)
                .orElseThrow(() -> new ResourceNotFoundException("Usuário não encontrado."));
        user.setPasswordHash(passwordEncoder.encode(newPassword));
        userRepository.save(user);
        auditService.record(
                "USER_PASSWORD_ADMIN_RESET",
                "USER",
                user.getId().toString(),
                Map.of("email", user.getEmail())
        );
    }

    @Transactional(readOnly = true)
    public UserSummary findById(UUID id) {
        AppUser user = userRepository.findById(id)
                .orElseThrow(() -> new ResourceNotFoundException("Usuário não encontrado."));
        return toSummary(user);
    }

    @Transactional(readOnly = true)
    public List<UserSummary> listAll() {
        return userRepository.findAll().stream()
                .sorted(Comparator.comparing(AppUser::getFullName, String.CASE_INSENSITIVE_ORDER))
                .map(IdentityService::toSummary)
                .toList();
    }

    @Transactional
    public UserSummary createUser(String email, String rawPassword, String fullName, UserRole role) {
        return createUser(email, rawPassword, fullName, role, null);
    }

    @Transactional
    public UserSummary createUser(String email, String rawPassword, String fullName,
                                  UserRole role, List<Department> departments) {
        if (userRepository.existsByEmailIgnoreCase(email.trim())) {
            throw new BusinessException("Já existe um operador cadastrado com este e-mail.");
        }
        AppUser user = new AppUser(
                UUID.randomUUID(),
                email,
                passwordEncoder.encode(rawPassword),
                fullName,
                role,
                departments
        );
        userRepository.save(user);
        auditService.record(
                "USER_CREATE",
                "USER",
                user.getId().toString(),
                Map.of(
                        "email", user.getEmail(),
                        "role", user.getRole().name(),
                        "departments", user.getDepartmentList().stream().map(Department::name).toList()
                )
        );
        return toSummary(user);
    }

    @Transactional
    public UserSummary updateDepartments(UUID userId, List<Department> departments) {
        AppUser user = userRepository.findById(userId)
                .orElseThrow(() -> new ResourceNotFoundException("Usuário não encontrado."));
        user.setDepartments(departments);
        userRepository.save(user);
        auditService.record(
                "USER_DEPARTMENTS_CHANGE",
                "USER",
                user.getId().toString(),
                Map.of(
                        "email", user.getEmail(),
                        "departments", user.getDepartmentList().stream().map(Department::name).toList()
                )
        );
        return toSummary(user);
    }

    @Transactional
    public UserSummary updateStatus(UUID userId, boolean active) {
        AppUser user = userRepository.findById(userId)
                .orElseThrow(() -> new ResourceNotFoundException("Usuário não encontrado."));
        user.setActive(active);
        userRepository.save(user);
        auditService.record(
                "USER_STATUS_CHANGE",
                "USER",
                user.getId().toString(),
                Map.of("email", user.getEmail(), "active", active)
        );
        return toSummary(user);
    }

    @Override
    @Transactional(readOnly = true)
    public Optional<OperatorInfo> findActiveOperator(UUID id) {
        return userRepository.findById(id)
                .filter(AppUser::isActive)
                .map(IdentityService::toOperatorInfo);
    }

    @Override
    @Transactional(readOnly = true)
    public List<OperatorInfo> listActiveOperators() {
        return userRepository.findAll().stream()
                .filter(AppUser::isActive)
                .sorted(Comparator.comparing(AppUser::getFullName, String.CASE_INSENSITIVE_ORDER))
                .map(IdentityService::toOperatorInfo)
                .toList();
    }

    private LoginResult issueTokenForUser(AppUser user) {
        Instant now = Instant.now();
        Instant expiresAt = now.plus(Duration.ofMinutes(jwtExpirationMinutes));
        List<String> deptNames = user.getDepartmentList().stream().map(Department::name).toList();

        JwsHeader header = JwsHeader.with(MacAlgorithm.HS256).build();
        JwtClaimsSet claims = JwtClaimsSet.builder()
                .issuer("erpisp")
                .issuedAt(now)
                .expiresAt(expiresAt)
                .subject(user.getId().toString())
                .claim("email", user.getEmail())
                .claim("name", user.getFullName())
                .claim("role", user.getRole().name())
                .claim("departments", deptNames)
                .build();

        String token = jwtEncoder.encode(JwtEncoderParameters.from(header, claims)).getTokenValue();
        return new LoginResult(token, expiresAt, toSummary(user));
    }

    private static UserSummary toSummary(AppUser u) {
        return new UserSummary(
                u.getId(),
                u.getEmail(),
                u.getFullName(),
                u.getRole(),
                u.getDepartmentList(),
                u.isActive(),
                u.getCreatedAt()
        );
    }

    private static OperatorInfo toOperatorInfo(AppUser u) {
        return new OperatorInfo(u.getId(), u.getFullName(), u.getEmail(), u.getRole(), u.getDepartmentList());
    }
}
