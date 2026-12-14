package com.erpisp.shared;

import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import java.time.Instant;
import java.util.List;
import java.util.UUID;

@RestController
@RequestMapping("/api/audit-logs")
public class AuditLogController {

    private final AuditService auditService;

    public AuditLogController(AuditService auditService) {
        this.auditService = auditService;
    }

    public record AuditLogResponse(
            Long id,
            UUID actorUserId,
            String actorEmail,
            String action,
            String entityType,
            String entityId,
            String detailsJson,
            String ipAddress,
            Instant createdAt
    ) {}

    @GetMapping
    @PreAuthorize("hasRole('ADMIN')")
    public List<AuditLogResponse> listRecent() {
        return auditService.latestLogs().stream()
                .map(l -> new AuditLogResponse(
                        l.getId(),
                        l.getActorUserId(),
                        l.getActorEmail(),
                        l.getAction(),
                        l.getEntityType(),
                        l.getEntityId(),
                        l.getDetailsJson(),
                        l.getIpAddress(),
                        l.getCreatedAt()
                ))
                .toList();
    }
}
