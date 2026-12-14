package com.erpisp.shared;

import jakarta.servlet.http.HttpServletRequest;
import org.springframework.security.core.Authentication;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.stereotype.Component;
import org.springframework.web.context.request.RequestContextHolder;
import org.springframework.web.context.request.ServletRequestAttributes;

import java.util.UUID;

@Component
public class ActorContext {

    public record ActorInfo(UUID userId, String email, String ipAddress) {}

    public ActorInfo currentActor() {
        UUID userId = null;
        String email = "SYSTEM";

        Authentication auth = SecurityContextHolder.getContext().getAuthentication();
        if (auth != null && auth.isAuthenticated() && auth.getPrincipal() instanceof Jwt jwt) {
            try {
                userId = UUID.fromString(jwt.getSubject());
            } catch (IllegalArgumentException ignored) {
                // Subject não é UUID
            }
            String claimEmail = jwt.getClaimAsString("email");
            if (claimEmail != null && !claimEmail.isBlank()) {
                email = claimEmail;
            }
        }

        String ip = resolveClientIp();
        return new ActorInfo(userId, email, ip);
    }

    public String resolveClientIp() {
        if (RequestContextHolder.getRequestAttributes() instanceof ServletRequestAttributes attrs) {
            HttpServletRequest req = attrs.getRequest();
            String xff = req.getHeader("X-Forwarded-For");
            if (xff != null && !xff.isBlank()) {
                return xff.split(",")[0].trim();
            }
            return req.getRemoteAddr();
        }
        return "internal";
    }
}
