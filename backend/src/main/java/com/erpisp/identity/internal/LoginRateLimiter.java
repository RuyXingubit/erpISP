package com.erpisp.identity.internal;

import com.erpisp.shared.BusinessException;
import org.springframework.stereotype.Component;

import java.time.Duration;
import java.time.Instant;
import java.util.ArrayDeque;
import java.util.Deque;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;

/**
 * Proteção simples e sem dependências externas contra força bruta no login.
 */
@Component
public class LoginRateLimiter {

    private static final int MAX_FAILED_ATTEMPTS = 8;
    private static final Duration WINDOW = Duration.ofMinutes(5);

    private final Map<String, Deque<Instant>> failuresByIp = new ConcurrentHashMap<>();

    public void checkAllowed(String ipAddress) {
        Deque<Instant> bucket = failuresByIp.get(ipAddress);
        if (bucket == null) {
            return;
        }
        Instant cutoff = Instant.now().minus(WINDOW);
        synchronized (bucket) {
            while (!bucket.isEmpty() && bucket.peekFirst().isBefore(cutoff)) {
                bucket.pollFirst();
            }
            if (bucket.size() >= MAX_FAILED_ATTEMPTS) {
                throw new BusinessException("Muitas tentativas de login falharam. Aguarde 5 minutos e tente novamente.");
            }
        }
    }

    public void recordFailure(String ipAddress) {
        Deque<Instant> bucket = failuresByIp.computeIfAbsent(ipAddress, k -> new ArrayDeque<>());
        synchronized (bucket) {
            bucket.addLast(Instant.now());
        }
    }

    public void reset(String ipAddress) {
        failuresByIp.remove(ipAddress);
    }
}
