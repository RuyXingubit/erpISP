package com.erpisp.network.internal;

import com.erpisp.contracts.ContractFirstConnectionDetectedEvent;
import com.erpisp.contracts.ContractManagementApi;
import com.erpisp.contracts.ContractRadiusStateEvent;
import com.erpisp.contracts.ContractStatus;
import com.erpisp.contracts.PlanRadiusSyncedEvent;
import com.erpisp.network.AuthMode;
import com.erpisp.network.NetworkEventLookupApi;
import com.erpisp.network.NetworkEventStatus;
import com.erpisp.shared.ActorContext;
import com.erpisp.shared.AuditService;
import com.erpisp.shared.BusinessException;
import com.erpisp.shared.ResourceNotFoundException;
import com.erpisp.shared.SecretCryptoService;
import org.springframework.context.ApplicationEventPublisher;
import org.springframework.modulith.events.ApplicationModuleListener;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.Instant;
import java.util.*;

@Service
public class NetworkService implements NetworkEventLookupApi {

    private final NasDeviceRepository nasRepository;
    private final AccessCredentialRepository credentialRepository;
    private final NetworkEventRepository networkEventRepository;
    private final RadiusSqlRepository radiusSqlRepository;
    private final RadiusDisconnectClient disconnectClient;
    private final ContractManagementApi contractManagementApi;
    private final SecretCryptoService cryptoService;
    private final ActorContext actorContext;
    private final AuditService auditService;
    private final ApplicationEventPublisher eventPublisher;

    public NetworkService(NasDeviceRepository nasRepository,
                          AccessCredentialRepository credentialRepository,
                          NetworkEventRepository networkEventRepository,
                          RadiusSqlRepository radiusSqlRepository,
                          RadiusDisconnectClient disconnectClient,
                          ContractManagementApi contractManagementApi,
                          SecretCryptoService cryptoService,
                          ActorContext actorContext,
                          AuditService auditService,
                          ApplicationEventPublisher eventPublisher) {
        this.nasRepository = nasRepository;
        this.credentialRepository = credentialRepository;
        this.networkEventRepository = networkEventRepository;
        this.radiusSqlRepository = radiusSqlRepository;
        this.disconnectClient = disconnectClient;
        this.contractManagementApi = contractManagementApi;
        this.cryptoService = cryptoService;
        this.actorContext = actorContext;
        this.auditService = auditService;
        this.eventPublisher = eventPublisher;
    }

    public record NasView(
            UUID id,
            String name,
            String ipAddress,
            int coaPort,
            String nasType,
            String description,
            boolean active,
            Instant createdAt
    ) {}

    public record CredentialView(
            UUID id,
            UUID contractId,
            AuthMode authMode,
            String username,
            boolean hasPassword,
            String staticIpv4,
            boolean enabled,
            String effectiveRadiusGroup,
            Instant createdAt
    ) {}

    public record DisconnectSummary(
            String username,
            int activeSessionsFound,
            List<String> details
    ) {}

    public record NetworkEventView(
            UUID id,
            String title,
            String description,
            String affectedTarget,
            Instant startedAt,
            Instant resolvedAt,
            NetworkEventStatus status,
            String source,
            String externalRef,
            String createdByEmail,
            Instant createdAt
    ) {}

    public record FirstConnectionSweepSummary(int checkedContracts, int activatedDetected) {}

    @ApplicationModuleListener
    public void onPlanRadiusSynced(PlanRadiusSyncedEvent event) {
        radiusSqlRepository.syncGroupAttributes(event.groupCode(), event.attributes());
    }

    @ApplicationModuleListener
    public void onContractRadiusStateChanged(ContractRadiusStateEvent event) {
        credentialRepository.findByContractId(event.contractId()).ifPresent(cred -> {
            String plainPass = cred.getPasswordEncrypted() != null
                    ? cryptoService.decrypt(cred.getPasswordEncrypted())
                    : null;
            radiusSqlRepository.syncSubscriber(
                    cred.getUsername(),
                    cred.getAuthMode(),
                    plainPass,
                    cred.getStaticIpv4(),
                    event.effectiveRadiusGroupCode(),
                    cred.isEnabled()
            );
            disconnectActiveSessionsInternal(cred.getUsername());
        });
    }

    @Scheduled(
            fixedDelayString = "${erp.network.first-connection-poll-ms:15000}",
            initialDelayString = "${erp.network.first-connection-initial-delay-ms:10000}"
    )
    @Transactional
    public FirstConnectionSweepSummary detectFirstConnections() {
        List<UUID> pendingContractIds = contractManagementApi.listPendingActivationContractIds();
        if (pendingContractIds.isEmpty()) {
            return new FirstConnectionSweepSummary(0, 0);
        }
        List<AccessCredential> credentials = credentialRepository.findByContractIdInAndEnabledTrue(pendingContractIds);
        int activated = 0;
        for (AccessCredential cred : credentials) {
            Optional<Instant> firstConn = radiusSqlRepository.findEarliestConnectionSince(
                    cred.getUsername(),
                    cred.getCreatedAt()
            );
            if (firstConn.isPresent()) {
                eventPublisher.publishEvent(new ContractFirstConnectionDetectedEvent(
                        cred.getContractId(),
                        cred.getUsername(),
                        firstConn.get()
                ));
                activated++;
            }
        }
        return new FirstConnectionSweepSummary(credentials.size(), activated);
    }

    @Transactional(readOnly = true)
    public List<NetworkEventView> listNetworkEvents(NetworkEventStatus status) {
        List<NetworkEvent> list = status != null
                ? networkEventRepository.findByStatusOrderByStartedAtDesc(status)
                : networkEventRepository.findAllByOrderByStartedAtDesc();
        return list.stream().map(NetworkService::toNetworkEventView).toList();
    }

    @Transactional
    public NetworkEventView createNetworkEvent(String title, String description, String affectedTarget,
                                                 Instant startedAt, Instant resolvedAt,
                                                 String source, String externalRef) {
        String actorEmail = actorContext.currentActor().email();
        NetworkEvent entity = new NetworkEvent(
                UUID.randomUUID(),
                title,
                description,
                affectedTarget,
                startedAt,
                resolvedAt,
                source,
                externalRef,
                actorEmail
        );
        networkEventRepository.save(entity);
        auditService.record(
                "NETWORK_EVENT_CREATE",
                "NETWORK_EVENT",
                entity.getId().toString(),
                Map.of("title", entity.getTitle(), "status", entity.getStatus().name())
        );
        return toNetworkEventView(entity);
    }

    @Transactional
    public NetworkEventView resolveNetworkEvent(UUID id, Instant resolvedAt) {
        NetworkEvent entity = networkEventRepository.findById(id)
                .orElseThrow(() -> new ResourceNotFoundException("Evento de rede não encontrado."));
        entity.resolve(resolvedAt);
        networkEventRepository.save(entity);
        auditService.record(
                "NETWORK_EVENT_RESOLVE",
                "NETWORK_EVENT",
                entity.getId().toString(),
                Map.of("title", entity.getTitle(), "resolvedAt", entity.getResolvedAt().toString())
        );
        return toNetworkEventView(entity);
    }

    @Override
    @Transactional(readOnly = true)
    public Optional<NetworkEventSummary> findEvent(UUID id) {
        if (id == null) {
            return Optional.empty();
        }
        return networkEventRepository.findById(id).map(e -> new NetworkEventSummary(
                e.getId(),
                e.getTitle(),
                e.getAffectedTarget(),
                e.getStatus(),
                e.getStartedAt(),
                e.getResolvedAt()
        ));
    }

    @Transactional(readOnly = true)
    public List<NasView> listNasDevices() {
        return nasRepository.findAllByOrderByNameAsc().stream()
                .map(NetworkService::toNasView)
                .toList();
    }

    @Transactional
    public NasView createNas(String name, String ipAddress, String rawSecret,
                             Integer coaPort, String nasType, String description) {
        String cleanIp = ipAddress.trim();
        if (nasRepository.existsByIpAddress(cleanIp)) {
            throw new BusinessException("Já existe um concentrador NAS cadastrado com o IP " + cleanIp);
        }
        String encryptedSecret = cryptoService.encrypt(rawSecret.trim());
        NasDevice nas = new NasDevice(
                UUID.randomUUID(),
                name,
                cleanIp,
                encryptedSecret,
                coaPort != null ? coaPort : 3799,
                nasType,
                description
        );
        nasRepository.save(nas);
        radiusSqlRepository.syncNas(
                nas.getIpAddress(),
                nas.getName(),
                nas.getNasType(),
                rawSecret.trim(),
                nas.getDescription(),
                nas.isActive()
        );

        auditService.record(
                "NAS_CREATE",
                "NAS_DEVICE",
                nas.getId().toString(),
                Map.of("name", nas.getName(), "ipAddress", nas.getIpAddress(), "coaPort", nas.getCoaPort())
        );
        return toNasView(nas);
    }

    @Transactional
    public NasView updateNas(UUID nasId, String name, String newRawSecret,
                             Integer coaPort, String nasType, String description, boolean active) {
        NasDevice nas = nasRepository.findById(nasId)
                .orElseThrow(() -> new ResourceNotFoundException("Concentrador NAS não encontrado."));
        String encryptedSecret = (newRawSecret != null && !newRawSecret.isBlank())
                ? cryptoService.encrypt(newRawSecret.trim())
                : null;

        nas.update(name, encryptedSecret, coaPort != null ? coaPort : nas.getCoaPort(), nasType, description, active);
        nasRepository.save(nas);

        String currentPlainSecret = cryptoService.decrypt(nas.getSecretEncrypted());
        radiusSqlRepository.syncNas(
                nas.getIpAddress(),
                nas.getName(),
                nas.getNasType(),
                currentPlainSecret,
                nas.getDescription(),
                nas.isActive()
        );

        auditService.record(
                "NAS_UPDATE",
                "NAS_DEVICE",
                nas.getId().toString(),
                Map.of("name", nas.getName(), "active", nas.isActive(), "secretRotated", encryptedSecret != null)
        );
        return toNasView(nas);
    }

    @Transactional(readOnly = true)
    public Optional<CredentialView> findCredentialByContract(UUID contractId) {
        ContractManagementApi.ContractNetworkView contract = contractManagementApi.requireContractForNetwork(contractId);
        return credentialRepository.findByContractId(contractId)
                .map(c -> toCredentialView(c, contract.effectiveRadiusGroupCode()));
    }

    @Transactional
    public CredentialView upsertCredential(UUID contractId, AuthMode authMode, String username,
                                           String rawPassword, String staticIpv4, boolean enabled) {
        ContractManagementApi.ContractNetworkView contract = contractManagementApi.requireContractForNetwork(contractId);
        String cleanUsername = username.trim();

        AccessCredential existing = credentialRepository.findByContractId(contractId).orElse(null);

        credentialRepository.findByUsernameIgnoreCase(cleanUsername).ifPresent(other -> {
            if (existing == null || !other.getId().equals(existing.getId())) {
                throw new BusinessException("O identificador/usuário '" + cleanUsername + "' já está em uso em outro contrato.");
            }
        });

        String oldUsername = existing != null ? existing.getUsername() : null;
        String encryptedPassword;

        if (rawPassword != null && !rawPassword.isBlank()) {
            encryptedPassword = cryptoService.encrypt(rawPassword);
        } else if (existing != null && existing.getPasswordEncrypted() != null && authMode == existing.getAuthMode()) {
            encryptedPassword = existing.getPasswordEncrypted();
        } else {
            if (authMode == AuthMode.PPPOE) {
                throw new BusinessException("A senha é obrigatória para credenciais PPPoE.");
            }
            encryptedPassword = null;
        }

        AccessCredential saved;
        if (existing == null) {
            saved = new AccessCredential(
                    UUID.randomUUID(),
                    contractId,
                    authMode,
                    cleanUsername,
                    encryptedPassword,
                    staticIpv4,
                    enabled
            );
        } else {
            existing.update(authMode, cleanUsername, encryptedPassword, staticIpv4, enabled);
            saved = existing;
        }
        credentialRepository.save(saved);

        if (oldUsername != null && !oldUsername.equals(saved.getUsername())) {
            radiusSqlRepository.removeSubscriber(oldUsername);
            disconnectActiveSessionsInternal(oldUsername);
        }

        String plainPass = saved.getPasswordEncrypted() != null
                ? cryptoService.decrypt(saved.getPasswordEncrypted())
                : null;

        radiusSqlRepository.syncSubscriber(
                saved.getUsername(),
                saved.getAuthMode(),
                plainPass,
                saved.getStaticIpv4(),
                contract.effectiveRadiusGroupCode(),
                saved.isEnabled()
        );

        if (contract.status() == ContractStatus.PENDING_ACTIVATION && saved.isEnabled()) {
            radiusSqlRepository.findEarliestConnectionSince(saved.getUsername(), saved.getCreatedAt())
                    .ifPresent(ts -> eventPublisher.publishEvent(
                            new ContractFirstConnectionDetectedEvent(contractId, saved.getUsername(), ts)
                    ));
        }

        auditService.record(
                "ACCESS_CREDENTIAL_UPSERT",
                "CONTRACT",
                contractId.toString(),
                Map.of("authMode", saved.getAuthMode().name(), "username", saved.getUsername(), "enabled", saved.isEnabled())
        );

        return toCredentialView(saved, contract.effectiveRadiusGroupCode());
    }

    @Transactional(readOnly = true)
    public List<RadiusSqlRepository.ActiveRadiusSession> listActiveSessions(String usernameFilter) {
        return radiusSqlRepository.findActiveSessions(usernameFilter);
    }

    @Transactional(readOnly = true)
    public List<RadiusSqlRepository.RadiusPostAuthEntry> listRecentPostAuth(String usernameFilter) {
        return radiusSqlRepository.findRecentPostAuth(usernameFilter);
    }

    @Transactional
    public DisconnectSummary disconnectUserSessions(String username) {
        DisconnectSummary summary = disconnectActiveSessionsInternal(username.trim());
        auditService.record(
                "RADIUS_MANUAL_DISCONNECT",
                "SUBSCRIBER_SESSION",
                username.trim(),
                Map.of("sessionsFound", summary.activeSessionsFound(), "details", summary.details())
        );
        return summary;
    }

    private DisconnectSummary disconnectActiveSessionsInternal(String username) {
        List<RadiusSqlRepository.ActiveRadiusSession> sessions = radiusSqlRepository.findActiveSessions(username);
        if (sessions.isEmpty()) {
            return new DisconnectSummary(username, 0, List.of("Nenhuma sessão aberta no radacct."));
        }
        List<String> details = new ArrayList<>();
        for (RadiusSqlRepository.ActiveRadiusSession s : sessions) {
            Optional<NasDevice> nasOpt = nasRepository.findByIpAddress(s.nasIpAddress());
            if (nasOpt.isEmpty() || !nasOpt.get().isActive()) {
                details.add("Sessão " + s.acctSessionId() + ": NAS " + s.nasIpAddress() + " não cadastrado/ativo no ERP.");
                continue;
            }
            NasDevice nas = nasOpt.get();
            String secret = cryptoService.decrypt(nas.getSecretEncrypted());
            RadiusDisconnectClient.DisconnectOutcome outcome = disconnectClient.sendDisconnect(
                    nas.getIpAddress(),
                    nas.getCoaPort(),
                    secret,
                    s.username(),
                    s.acctSessionId()
            );
            details.add("Sessão " + s.acctSessionId() + ": " + outcome.message());
        }
        return new DisconnectSummary(username, sessions.size(), details);
    }

    private static NasView toNasView(NasDevice n) {
        return new NasView(
                n.getId(),
                n.getName(),
                n.getIpAddress(),
                n.getCoaPort(),
                n.getNasType(),
                n.getDescription(),
                n.isActive(),
                n.getCreatedAt()
        );
    }

    private static NetworkEventView toNetworkEventView(NetworkEvent e) {
        return new NetworkEventView(
                e.getId(),
                e.getTitle(),
                e.getDescription(),
                e.getAffectedTarget(),
                e.getStartedAt(),
                e.getResolvedAt(),
                e.getStatus(),
                e.getSource(),
                e.getExternalRef(),
                e.getCreatedByEmail(),
                e.getCreatedAt()
        );
    }

    private static CredentialView toCredentialView(AccessCredential c, String effectiveGroup) {
        return new CredentialView(
                c.getId(),
                c.getContractId(),
                c.getAuthMode(),
                c.getUsername(),
                c.getPasswordEncrypted() != null,
                c.getStaticIpv4(),
                c.isEnabled(),
                effectiveGroup,
                c.getCreatedAt()
        );
    }
}
