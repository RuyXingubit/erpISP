package com.erpisp.shared;

import com.fasterxml.jackson.core.JsonProcessingException;
import com.fasterxml.jackson.databind.ObjectMapper;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.util.List;
import java.util.Map;

@Service
public class AuditService {

    private final AuditLogRepository repository;
    private final ActorContext actorContext;
    private final ObjectMapper objectMapper;

    public AuditService(AuditLogRepository repository, ActorContext actorContext, ObjectMapper objectMapper) {
        this.repository = repository;
        this.actorContext = actorContext;
        this.objectMapper = objectMapper;
    }

    @Transactional
    public void record(String action, String entityType, String entityId, Map<String, Object> details) {
        ActorContext.ActorInfo actor = actorContext.currentActor();
        recordAs(actor, action, entityType, entityId, details);
    }

    @Transactional
    public void recordAs(ActorContext.ActorInfo actor, String action, String entityType,
                         String entityId, Map<String, Object> details) {
        String json = null;
        if (details != null && !details.isEmpty()) {
            try {
                json = objectMapper.writeValueAsString(details);
            } catch (JsonProcessingException e) {
                json = details.toString();
            }
        }
        AuditLog entry = new AuditLog(
                actor.userId(),
                actor.email(),
                action,
                entityType,
                entityId,
                json,
                actor.ipAddress()
        );
        repository.save(entry);
    }

    @Transactional(readOnly = true)
    public List<AuditLog> latestLogs() {
        return repository.findTop100ByOrderByCreatedAtDesc();
    }
}
